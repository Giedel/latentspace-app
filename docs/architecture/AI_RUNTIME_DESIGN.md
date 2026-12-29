# LatentSpace AI Runtime Technical Architecture & Implementation Plan

**Version:** 1.5.0
**Status:** Runtime, shared inference coordinator, and inference budgeting implemented (M7-T7)
**Target Platform:** Android (ARM64-v8a)  
**Primary Hardware:** Xiaomi Pad 8 (Snapdragon 8s Gen 4)  
**Minimum Baseline Hardware:** Realme RMX3085 (MediaTek Helio G95)  

---

## 1. Executive Summary & Objective

The **LatentSpace AI Runtime** is an on-device inference subsystem for the LatentSpace Flutter application. The current Android implementation runs Google's **Gemma 4 E2B IT** foundation model through LiteRT-LM using the single `.litertlm` artifact documented in §8.

> **Current product decision (2026-12-27):** Android supports only the pinned
> `gemma-4-E2B-it.litertlm` artifact through LiteRT-LM. There is no model selector,
> second runtime, companion-model download, GGUF installation, or manual importer.
> The llama.cpp/GGUF comparisons and benchmark notes below are historical technical
> research and do not describe supported application behavior. Installation and startup
> lifecycle are defined in §8.

The architecture prioritizes:
1. **Completely Offline Operation:** Zero network calls or external cloud dependencies during execution.
2. **Historical Runtime Evaluation:** Earlier versions of this document compared **LiteRT-LM** (Google AI Edge) and **llama.cpp** (ggml-org); the current product decision is LiteRT-LM only.
3. **Decoupled Architecture:** Strict separation between Flutter domain logic, AI Agent workflows, and the underlying inference runtime.
4. **Resilient Speculative Execution:** Multi-Token Prediction is treated as an optional acceleration layer with seamless fallback to standard autoregressive decoding.
5. **Measurement-Driven Memory Management:** Rejection of hardcoded limits in favor of runtime inspection of actual physical RAM and Android system memory pressure signals.

---

## 2. Target Hardware Envelopes

The runtime is designed to operate stably across two distinct hardware tiers:

### 2.1 Hardware Profiles

| Parameter | Primary Development Device (Flagship) | Minimum Performance Test Device (Mid-Range) |
| :--- | :--- | :--- |
| **Device Model** | Xiaomi Pad 8 | Realme RMX3085 |
| **SoC / Chipset** | Qualcomm Snapdragon 8s Gen 4 (4nm) | MediaTek Helio G95 (12nm) |
| **CPU Architecture** | 1x Cortex-X4 + 4x Cortex-A720 + 3x Cortex-A520 | 2x Cortex-A76 (2.05 GHz) + 6x Cortex-A55 (2.0 GHz) |
| **GPU / Acceleration** | Qualcomm Adreno 825 / 830 (OpenCL 3.0, Vulkan 1.3/1.4) | ARM Mali-G76 MC4 (OpenCL 2.0, Vulkan 1.1) |
| **Physical RAM** | 12 GB LPDDR5X | 8 GB LPDDR4X |
| **Theoretical Memory Bandwidth** | ~64 GB/s | ~17 GB/s |
| **Memory Extension** | Not treated as physical RAM. See §2.2 for architectural policy. | N/A |
| **Android Version** | Android 15 / 16 | Android 11 / 12 |

### 2.2 Physical RAM vs. Virtual Memory Extension
Modern Android OEM distributions (MIUI/HyperOS, Realme UI) offer "RAM Expansion" or "Memory Extension" (virtual swap on flash storage or compressed zRAM).  
- **Architectural Policy:** Virtual memory extension **MUST NOT** be treated as physical RAM.
- **Technical Reason:** Paging deep learning tensor weights to flash storage causes massive I/O stalls (increasing token latency from milliseconds to several seconds) and accelerates flash storage degradation. All memory budgets and allocation thresholds are anchored strictly to **actual physical RAM**.

---

## 3. Selected Models & Exact Gemma 4 Architecture Details

### 3.1 Model Identification

These references record historical runtime evaluation. Only Gemma 4 E2B IT in the
pinned LiteRT-LM artifact in §8 is installed or supported by the application. The
companion assistant model below is not downloaded or loaded.

- **Target Main Model:** [`google/gemma-4-E2B-it`](https://huggingface.co/google/gemma-4-E2B-it)
- **Companion Assistant Model:** [`google/gemma-4-E2B-it-assistant`](https://huggingface.co/google/gemma-4-E2B-it-assistant)

### 3.2 Exact Architecture Configuration (from Official Google Model Files)

Gemma 4 E2B IT utilizes an edge-optimized, heterogeneous dense transformer architecture that combines local sliding-window attention and global full attention:

| Architectural Parameter | Exact Official Specification | Technical Impact on Runtime |
| :--- | :--- | :--- |
| **Total Hidden Layers** | **35 Transformer Layers** | 35 text decoder blocks in the backbone |
| **Attention Layer Distribution** | **28 Sliding-Window Layers + 7 Global Full-Attention Layers** | Repeating 5-layer macro block: 4 local sliding layers followed by 1 global layer ($i \pmod 5 == 4$) |
| **Sliding Window Size** | **512 Tokens** | For the 28 local layers, KV cache is strictly bounded to the most recent 512 tokens |
| **Attention Mechanism** | **Grouped-Query Attention (GQA)** | Reduces KV head count relative to query heads |
| **Vocabulary Size** | **256,000 Tokens** | Large embedding table constitutes a significant portion of base model parameter weight (~700 MB) |
| **Context Window Capacity** | **Up to 128K Tokens** | Requires dynamic context clamping on constrained mobile devices |
| **Multimodal Subcomponents** | Audio Encoder (12 layers) & Vision Encoder | Subcomponents are dynamically loaded or decoupled for text-first agent workflows |

### 3.3 KV Cache Design & Why Generic Linear Formulas Are Invalid

In standard architectures (e.g. Llama 2), all layers are full global attention, permitting simple linear estimation ($2 \times n_{\text{layers}} \times n_{\text{heads}} \times d_{\text{head}} \times L_{\text{ctx}}$).  
**For Gemma 4 E2B, this generic formula is fundamentally inaccurate because:**
1. **Window-Bounded Ring Buffers:** In the 28 sliding-window layers, the KV cache does not grow with context length $L_{\text{ctx}}$; it is hard-capped at 512 tokens.
2. **Global Layers Only:** Only the 7 global attention layers allocate KV states proportional to the total context length $L_{\text{ctx}}$.
3. **Engine-Specific Cache Layout:** Both LiteRT-LM and llama.cpp implement specialized cache layouts (ring buffers, chunked paging, and quantization options) that deviate from naive matrix allocations.

**Policy:** The runtime will not rely on theoretical simple formulas for memory budgeting. Actual KV cache overhead must be measured directly from runtime allocations under specific context lengths (e.g. 1,024, 2,048, 4,096 tokens).

### 3.4 Separating Model File Size from Resident RAM Usage

Model file size on disk does **not** equal RAM consumption:
- **`mmap` Behavior:** When loaded via `mmap()`, weights reside in virtual address space. Only accessed pages occupy physical RAM (Resident Set Size).
- **Runtime Allocations:** Compute graphs, activation scratchpads, temporary buffers, and tokenization buffers allocate separate dirty RAM not reflected in the file size.
- **Quantization:** An Int4 model file (~1.8–2.2 GB) may require ~2.3–2.7 GB of peak physical RAM during generation when activations, KV buffers, and engine metadata are included.

---

## 4. Multi-Token Prediction (MTP) & Task-Specific Behavior

### 4.1 MTP Drafter Characteristics

The `google/gemma-4-E2B-it-assistant` is a lightweight ~4-layer auxiliary model designed to predict candidate tokens in parallel; it is **not** a standalone chatbot.

```
                               ┌────────────────────────────────────────┐
                               │ Prompt Context / KV Cache (Shared)     │
                               └───────────────────┬────────────────────┘
                                                   │
                    ┌──────────────────────────────┴──────────────────────────────┐
                    ▼                                                             ▼
      ┌───────────────────────────┐                                 ┌───────────────────────────┐
      │ Assistant (MTP Drafter)   │                                 │ Main Target Model         │
      │ (Fast draft generation)   │                                 │ (Verification pass)       │
      └─────────────┬─────────────┘                                 └─────────────┬─────────────┘
                    │ Drafts K tokens (e.g. K=2)                                  │
                    └───────────────────────────────►┌────────────────────────────┤
                                                     │ Parallel verification of   │
                                                     │ all candidate tokens       │
                                                     └─────────────┬──────────────┘
                                                                   ▼
                                                     Accepted Tokens + 1 Bonus Token
```

### 4.2 Bundle Dependency Requirement
- **MTP is only active if the selected model bundle explicitly supports it.**
- In LiteRT-LM, MTP requires bundles packaged with the integrated drafter from `litert-community` on Hugging Face. If a standard base `.litertlm` is loaded without the drafter, MTP remains inactive.
- In llama.cpp, MTP requires both the main model GGUF and the companion assistant GGUF with matching `gemma4-assistant` architecture metadata.

### 4.3 Why MTP Does Not Always Improve Speed

Speculative decoding introduces computational trade-offs:
1. **Drafting Overhead:** The assistant model must execute forward passes to generate candidate tokens.
2. **Rejection Penalty:** When the main model rejects draft tokens, the compute spent drafting is wasted, and the engine falls back to generating a single token.
3. **Task & Entropy Variance:**
   - MTP acceptance rates vary significantly across tasks, devices, backends, and model quantization levels. No pre-measured acceptance rate is claimed here. Rates **must be measured empirically** on each device (Realme RMX3085 and Xiaomi Pad 8), on each backend (CPU and GPU), and across each task type in the benchmark suite.
   - **Low-Entropy Tasks (Coding, Summarization, Extraction, Rewriting):** Expected to yield higher acceptance rates. MTP is more likely to accelerate throughput on these tasks.
   - **High-Entropy Tasks (Free-form chat, creative writing, brainstorming):** Expected to yield lower acceptance rates. MTP overhead can result in no speedup or a net slowdown compared to standard decoding.
   - Actual speedup ratios and acceptance rates will be recorded during Phase 1 hardware benchmarking.
4. **Hardware Backend Dependency:** MTP must be benchmarked on CPU and GPU separately. On memory-bandwidth-constrained devices (Realme RMX3085 @ 17 GB/s), drafting overhead can saturate the memory bus faster.

---

## 5. In-Depth Runtime Comparison: LiteRT-LM vs. llama.cpp

Both candidates are evaluated on equal footing:

### 5.1 LiteRT-LM (Google AI Edge)

Official references:
- [Google Edge LiteRT-LM Documentation](https://developers.google.com/edge/litert-lm)
- [LiteRT-LM Android Integration Guide](https://developers.google.com/edge/litert-lm/android)
- [Gemma 4 Models on LiteRT-LM](https://developers.google.com/edge/litert-lm/models/gemma-4)

- **Gemma 4 E2B Support:** Official first-party target optimized by Google AI Edge.
- **MTP Support:** Native support when using pre-packaged `.litertlm` bundles from `litert-community` on Hugging Face.
- **Model Format:** `.litertlm` (FlatBuffer container bundling weights, tokenizer, metadata, and optional drafter).
- **Android Dependency:** Standard Maven artifact pinned to a stable release:
  ```kotlin
  implementation("com.google.ai.edge.litertlm:litertlm-android:0.21.0")
  ```
  *(Pinned to `0.21.0`. The installed Gemma 4 model asks for `0.20.0` or newer, and `0.19.1` empties free-form object arguments under constrained decoding. Never use unpinned `latest.release` in production.)*
- **GPU Backend:** Supports **OpenCL and OpenGL ES compute shaders**, NOT Vulkan.
  - **Android Manifest Requirement:** To allow OpenCL driver loading across diverse vendor chipsets without installation failure on unsupported devices, `AndroidManifest.xml` must declare:
    ```xml
    <application ...>
        <uses-native-library android:name="libvndksupport.so" android:required="false"/>
        <uses-native-library android:name="libOpenCL.so" android:required="false"/>
    </application>
    ```
- **CPU Fallback:** XNNPack with ARM NEON / fp16 kernels. Mandatory fallback when GPU acceleration encounters driver issues or memory limits.
- **Flutter Integration:** Clean and robust via Android Platform Channels (`MethodChannel` for controls, `EventChannel` for streaming tokens).

### 5.2 llama.cpp (ggml-org)

Official repository:
- [ggml-org/llama.cpp](https://github.com/ggml-org/llama.cpp)

- **Gemma 4 E2B Support:** Supported in upstream `llama.cpp` under the `gemma4` architecture implementation.
- **MTP Support:** Supported via the speculative decoding flag (`--model-draft <path> --spec-type draft-mtp`).
  - *Caveat:* Requires that the assistant model GGUF has verified `gemma4-assistant` metadata and matching vocabulary. Must be verified with actual files before production use.
- **Model Format:** GGUF (Universal community format). Requires separate main and assistant GGUF files.
- **Android Integration:** Requires custom Android NDK CMake build configuration (`android/app/CMakeLists.txt`), compiling `libllama.so` and `libggml.so` for `arm64-v8a`.
- **GPU Backend:** Vulkan compute (`ggml-vulkan`).
- **CPU Fallback:** High-performance ARM NEON, dotprod, and fp16 assembly.
- **Flutter Integration:** Dart FFI directly to C headers (`llama.h`) with a background Dart isolate.

### 5.3 Comparative Matrix

| Evaluation Criteria | LiteRT-LM (Google AI Edge) | llama.cpp (ggml-org) |
| :--- | :--- | :--- |
| **Gemma 4 E2B IT Support** | **Official First-Party** (Fully optimized) | **Community Upstream** (`gemma4` arch) |
| **Gemma 4 MTP Support** | **Native** (Bundled in `.litertlm`) | **Conditional** (Requires exact GGUF metadata) |
| **Model Packaging** | Single `.litertlm` file | Two separate `.gguf` files |
| **GPU Backends on Android** | **OpenCL / OpenGL ES** | **Vulkan** |
| **GPU Manifest Requirements** | Requires `libOpenCL.so` native lib entries | None (Standard Vulkan loader) |
| **Android Tooling Overhead** | **Low** (Gradle AAR dependency) | **High** (CMake NDK build scripts) |
| **Flutter Bridge Simplicity** | **Kotlin Platform Channels** (`EventChannel`) | **Dart FFI** + Background Isolate |
| **Mandatory Fallback** | CPU (XNNPack) | CPU (ARM NEON) |
| **Quantization Variety** | Standard Google AI Edge quants (Int4/Int8) | Broad community quants (Q4_0, Q4_K_M, Q8_0) |

---

## 6. Native Integration & Thread Safety

### 6.1 Flutter to Native Communication

| Architecture Component | LiteRT-LM Integration | llama.cpp Integration |
| :--- | :--- | :--- |
| **Bridge Type** | Android Platform Channels | Dart FFI (`dart:ffi`) |
| **Command Channel** | `MethodChannel("com.latentspace/inference")` | Direct C function calls |
| **Token Streaming** | `EventChannel("com.latentspace/token_stream")` | Native port messaging (`Dart_PostCObject`) |
| **Memory Transfer Behavior** | Kotlin marshals string events to platform message buffer | `Dart_PostCObject` **marshals and copies** data into Dart VM heap |
| **Threading Model** | Model runs on `Dispatchers.IO` / dedicated background thread | Model runs on native worker thread spawned by Dart isolate |
| **UI Thread Protection** | UI thread never blocked; events delivered via asynchronous sink | UI thread never blocked; isolate processes port messages |
| **Cancellation** | Coroutine `Job.cancel()` via `MethodChannel` | Atomic flag check (`std::atomic<bool>`) in C++ generation loop |
| **Resource Cleanup** | Managed via `LlmEngine.close()` | Managed via `llama_free()`, `llama_free_model()` |

---

## 7. Dynamic Memory Management & OOM Defense

### 7.1 Principles
1. **No Hardcoded Universal Memory Limits:** Memory thresholds must adapt dynamically to available device RAM, background load, context length, and quantization.
2. **Measurement-Based Decisions:** Query Android OS `ActivityManager.MemoryInfo` before loading models and monitor consumption during generation via `Debug.getMemoryInfo()`.

### 7.2 Android 14+ Memory Signal Changes

> **IMPORTANT:** `ComponentCallbacks2.TRIM_MEMORY_RUNNING_MODERATE`, `TRIM_MEMORY_RUNNING_LOW`, and `TRIM_MEMORY_RUNNING_CRITICAL` are **no longer delivered to foreground applications from Android 14 onward** (AOSP change). Any code that depends on these three levels to trigger model eviction will silently fail on the Xiaomi Pad 8 (Android 15/16) and will be unreliable on the Realme RMX3085 (Android 11/12).

**Supported memory signals across all target Android versions:**

| Signal | Android Version | Reliability | Usage in LatentSpace |
| :--- | :--- | :--- | :--- |
| `ActivityManager.getMemoryInfo()` polled on background thread | All | **Reliable** | Primary memory monitor — poll every ~5 s during active inference |
| `Debug.MemoryInfo.getTotalPss()` | All | **Reliable** | Measure the app's own RSS/PSS during generation |
| `ComponentCallbacks2.onLowMemory()` | All | **Reliable** | Trigger emergency full model unload |
| `onTrimMemory(TRIM_MEMORY_COMPLETE)` | All | **Reliable** | Trigger full unload when app goes background |
| `onTrimMemory(TRIM_MEMORY_UI_HIDDEN)` | All | **Reliable** | Unload assistant drafter when UI is hidden |
| `ActivityManager.isLowRamDevice()` | All | **Reliable** | Detect low-RAM devices at startup for conservative defaults |
| `TRIM_MEMORY_RUNNING_MODERATE/LOW/CRITICAL` | Android ≤ 13 only | **Unreliable on 14+** | **Do NOT use as a primary eviction trigger** |

### 7.3 Dynamic Resource Management Architecture

```mermaid
flowchart TD
    AppStart["App Request: Load Model"] --> CheckRam["Query ActivityManager.getMemoryInfo()"]
    CheckRam --> EvalBudget{"Is Safe Headroom Available?"}
    EvalBudget -- Yes --> LoadBase["Load Main Model (mmap)"]
    EvalBudget -- No --> FailGraceful["Report Low Memory Error / Refuse Load"]

    LoadBase --> CheckMTP{"Is MTP Drafter Available & Safe?"}
    CheckMTP -- Yes --> LoadMTP["Load Assistant Model"]
    CheckMTP -- No --> SkipMTP["Run Main Model in Standard Mode"]

    LoadMTP --> RunInference["Inference Session Active"]
    SkipMTP --> RunInference

    RunInference --> BgPoll["Background Thread: Poll getMemoryInfo() every ~5s"]
    BgPoll --> PressureCheck{"Memory Pressure Detected?"}
    PressureCheck -- No --> BgPoll
    PressureCheck -- "Low Headroom" --> UnloadMTP["Send Eviction Request to Runtime Worker"]
    UnloadMTP --> WaitSafe{"Inference Active?"}
    WaitSafe -- Yes --> WaitSafe
    WaitSafe -- No --> EvictModel["Unload MTP Drafter or Full Model"]

    RunInference --> LowMem["onLowMemory() or onTrimMemory(COMPLETE)"]
    LowMem --> FullUnload["Send Full Unload Request to Runtime Worker"]
```

### 7.4 Eviction Rules

The following eviction sequence applies when memory pressure is detected through the supported signals above:

1. **Low available headroom detected (polled `getMemoryInfo()`):** Send an eviction request to the runtime worker thread to unload the optional MTP assistant model. The main model remains loaded. Inference must complete before unloading begins — the runtime worker uses a state flag to prevent unloading during active generation.
2. **`onTrimMemory(TRIM_MEMORY_UI_HIDDEN)`:** Unload the MTP assistant model when the app moves to the background. The main model may remain resident unless RAM is critically low.
3. **`onLowMemory()` or `onTrimMemory(TRIM_MEMORY_COMPLETE)`:** Send a full unload request. The runtime worker completes or cancels the current inference before releasing all model resources.

**Safety constraint:** The runtime worker **must never unload a model while an inference operation is using it.** All eviction requests are communicated through a state flag or message queue; the worker decides when it is safe to proceed.

---

## 8. Required Model Installation & Lifecycle (Android)

LatentSpace supports one required model: Gemma 4 E2B IT in LiteRT-LM format. A
`ModelLifecycleManager` owns installation readiness and delegates actual model loading to
the existing `InferenceCoordinator`. Chat and Agent inference is rejected until that
coordinator has loaded the model successfully.

### 8.1 Pinned Artifact and Integrity

- File: `gemma-4-E2B-it.litertlm`
- Official repository: `litert-community/gemma-4-E2B-it-litert-lm`
- Immutable revision: `ee5aff3ceb300961612fa38b314dd4ff8dfabea0`
- Size: `2,481,831,936` bytes
- SHA-256: `3bbd6af6e175fec302cf1a0ebbbf13a0dd15a446215e20abec980042d9f27415`
- License: Apache-2.0; retain the upstream license and Gemma attribution when
  redistributing the artifact.
- Official model documentation: <https://developers.google.com/edge/litert-lm/models/gemma-4>
- Artifact revision: <https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/tree/ee5aff3ceb300961612fa38b314dd4ff8dfabea0>

The artifact is downloaded to a `.part` file under the app-private
`files/models/litert/` directory. The app checks exact byte size and SHA-256 before
renaming it to the final path. A failed integrity check never reaches the inference
loader, and a valid existing final model is not overwritten during download or failed
verification.

### 8.2 Durable Download Choice

AndroidX WorkManager runs a unique, network-constrained long-running worker with an
ongoing system notification while LatentSpace is backgrounded. The notification reports
the actual downloaded size and progress, and is removed while the app is visible. The app
requests Android notification permission when the initial download begins. It stores
progress in WorkManager and streams directly to app-private internal storage. The worker
resumes using HTTP Range when the pinned server returns a matching `Content-Range`; otherwise
it safely truncates and restarts. The Dart service reconnects to persisted work after app
process restart and observes actual state.
The Android enqueue and worker boundaries both check for an already-installed artifact to
avoid continuing or starting a redundant download during startup races.

DownloadManager offers durable system-managed downloads, but its normal destination
choices are public Downloads or a provider-managed destination. The required artifact
must remain in private `filesDir` throughout download and promotion, so WorkManager gives
this app the direct private-path and lifecycle integration it needs. Android can defer
or stop background work because of network, storage, battery, foreground-service, and
scheduler limits; WorkManager retries and app restart recovery do not guarantee an
uninterrupted transfer.

### 8.3 Startup and Readiness

On startup, the lifecycle manager checks the final artifact. If present, it verifies the
file and silently asks `InferenceCoordinator` to load it. If absent or invalid, it starts
or reconnects to the unique background download, verifies the temporary artifact, and
loads only after atomic promotion. Readiness states exposed to Flutter are checking,
not installed, downloading, verifying, loading, ready, download failed, verification
failed, loading failed, and insufficient storage. Retry reuses or safely restarts work;
there are no pause, cancel, alternate model, or file import controls.

## 9. Comprehensive Benchmark & Evaluation Plan

### 9.1 Test Hardware Profiles

1. **Realme RMX3085:** MediaTek Helio G95, 8 GB physical RAM, Mali-G76 MC4 GPU.
2. **Xiaomi Pad 8:** Qualcomm Snapdragon 8s Gen 4, 12 GB physical RAM, Adreno 825/830 GPU.

### 9.2 Test Configurations per Runtime

Evaluate both LiteRT-LM and llama.cpp across four configurations:
1. **Config 1:** Main model only on CPU.
2. **Config 2:** Main model + MTP Assistant model on CPU.
3. **Config 3:** Main model only on GPU (OpenCL/OpenGL for LiteRT-LM, Vulkan for llama.cpp).
4. **Config 4:** Main model + MTP Assistant model on GPU.

### 9.3 Task Diversity Suite (Evaluating MTP Entropy Sensitivity)

1. **Task A (Free-form Chat / High Entropy):** Open-ended conversational queries (creative, multi-directional).
2. **Task B (Summarization / Medium Entropy):** 1,500-token article condensation.
3. **Task C (Rewriting & Structuring / Low Entropy):** JSON formatting, text cleanup, grammatical transformation.
4. **Task D (Code Generation / Low Entropy):** Writing structured Dart/Python functions with strict syntax.

### 9.4 Mandatory Metrics to Record

For every benchmark iteration, record:
- **Model Details:** Exact file name, commit, format (`.litertlm` vs. `.gguf`), and quantization level.
- **Context & Sampling Parameters:** Input prompt length, generation length, temperature, top-p, top-k.
- **Runtime Details:** Exact engine version and active backend (CPU vs. OpenCL vs. Vulkan).
- **Latency & Throughput:**
  - Cold load time (first disk read) vs. warm load time (`mmap` cached).
  - Time to first token (TTFT in milliseconds).
  - Sustained tokens per second (TPS) during decode.
- **MTP Efficacy:** Draft acceptance rate (%) and net speedup ratio ($\text{TPS}_{\text{mtp}} / \text{TPS}_{\text{baseline}}$).
- **Resource Footprint:** Peak PSS and RSS memory usage (via `Debug.getMemoryInfo()`).
- **Hardware Telemetry:** CPU load per core, GPU utilization, battery drain ($\mu\text{Ah}$ / 1,000 tokens), SoC temperature (°C) and thermal throttling onset time.
- **Output Quality & Stability:** Perplexity or qualitative rating ensuring speed was not achieved at the expense of coherence.

---

## 10. Android Project Integration Check

The current Android project configuration in `latentspace/android` was inspected:
- **Android Gradle Plugin (AGP):** `9.3.1` (Compatible with modern LiteRT-LM AAR packaging).
- **Kotlin Gradle Plugin:** `2.4.20` (Supports modern Kotlin Coroutines and Flows).
- **Java Compatibility:** Java 17 toolchain.
- **Dependency Specification:** Target Maven artifact pinned to the current stable release:
  ```kotlin
  implementation("com.google.ai.edge.litertlm:litertlm-android:0.21.0")
  ```
  *(Pinned to `0.21.0`; see section 5.1 for why.)*

---

## 11. Confirmed Facts, Estimates, and Items Needing Hardware Testing

| Statement / Claim | Classification | Evidence / Verification Method |
| :--- | :--- | :--- |
| Gemma 4 E2B IT text backbone has 35 layers (28 sliding + 7 global) | **Confirmed Fact** | Official Google Hugging Face model configuration |
| Gemma 4 E2B sliding window attention is bounded to 512 tokens | **Confirmed Fact** | Official Google model configuration |
| LiteRT-LM GPU backend uses OpenCL and OpenGL ES (not Vulkan) | **Confirmed Fact** | Google AI Edge documentation and native library specifications |
| OpenCL requires `libOpenCL.so` native library declaration in manifest | **Confirmed Fact** | Android NDK / LiteRT-LM deployment guide |
| `TRIM_MEMORY_RUNNING_MODERATE/LOW/CRITICAL` not delivered from Android 14+ | **Confirmed Fact** | AOSP Android 14 behavioral change |
| `ActivityManager.getMemoryInfo()` polling is reliable on all target Android versions | **Confirmed Fact** | Android developer documentation |
| `onLowMemory()` and `onTrimMemory(COMPLETE/UI_HIDDEN)` are still delivered on Android 14+ | **Confirmed Fact** | Android developer documentation |
| Virtual RAM extension degrades inference latency | **Confirmed Fact** | Storage-backed paging introduces multi-second I/O stalls |
| `Dart_PostCObject` copies data into the Dart VM heap | **Confirmed Fact** | Dart SDK FFI specification |
| LiteRT-LM 0.21.0 is compatible with AGP 9.3.1 and Kotlin 2.4.20 | **Confirmed Fact** | Debug APK build and POM inspection: depends on `kotlin-reflect:2.4.0` and `kotlinx-coroutines-android:1.11.0` |
| Main model weights memory on 4-bit quantization | **Estimate** | ~1.8 – 2.2 GB based on 4-bit tensor math |
| Assistant MTP model weights memory on 4-bit quantization | **Estimate** | ~200 – 350 MB based on 4-layer parameter count |
| MTP acceptance rate on high-entropy chat vs. code generation | **Needs Testing** | Must be empirically benchmarked per device, backend, and task type — no percentages claimed |
| GPU inference stability on MediaTek Helio G95 Mali-G76 | **Needs Testing** | Mali OpenCL drivers must be tested on Realme RMX3085 |
| llama.cpp exact MTP compatibility with Gemma 4 GGUF weights | **Needs Testing** | Dual-model draft loading must be verified on hardware |

---

## 12. Runtime Selection (Current)

LiteRT-LM is the implemented and supported Android runtime. LatentSpace downloads one
pinned Gemma 4 E2B IT `.litertlm` artifact and loads it through the shared
`InferenceCoordinator`. The historical llama.cpp/GGUF prototype recommendation in earlier
versions of this document is superseded; it is not an additional runtime or model
management path in the current product.

## 13. Shared Inference Coordinator (Implemented)

**Status:** Implemented in `lib/core/ai/runtime/inference_coordinator.dart`. Chat and
Agent Tasks use it through `inferenceCoordinatorProvider`.

Chat and `AgentRunner` share one **application-level Inference Coordinator**. The
coordinator sits above the existing `InferenceEngine`; it does not replace or duplicate
the low-level runtime contract.

### 13.1 Responsibilities

- Provide shared access to the single local inference runtime for Chat and Agent Tasks.
- Allow **one active generation at a time initially**. Additional requests must wait,
  queue in an explicit order, or be rejected with a clear busy state; the policy must be
  deterministic and user-visible.
- Track **operation ownership** (which conversation or agent task owns the current
  generation).
- Scope **cancellation** to the owning operation only; cancelling one conversation must
  not cancel an unrelated agent task, and vice versa.
- Coordinate **safe model loading and unloading** so Chat and Agent Tasks do not race to
  load, unload, or replace the model.
- **Prevent runtime disposal during active generation.**
- Surface **runtime errors** (model not loaded, out-of-memory, native failure) as
  explicit failures to the owning operation, preserving partial output where allowed.

### 13.2 Boundaries

- `InferenceEngine` remains the low-level interface (`loadModel`, `generate`, `cancel`,
  `dispose`).
- The coordinator must not implement prompt building, tool execution, permission
  policy, or conversation storage; those belong to their respective services.
- The first C4.1 release does not add cloud inference. Inference remains on-device.

### 13.3 Current state (implemented)

`InferenceCoordinator` queues requests first-in, first-out, allows one active generation
at a time, identifies the owning operation (`chat` or `agentTask`),
cancels only the owner's request, rejects model load/unload while work is active or
queued, and cancels active work on disposal. Chat and `AgentRunner` share the instance
from `inferenceCoordinatorProvider`.

### 13.4 Structured turns

`StructuredInferenceEngine` adds `generateTurn` for native tool calling. One request
holds the system instruction, message history, and tool declarations; the result is a
stream of text deltas and tool calls. Direct chat (13.5) uses it; the agent does not yet.

- Cancelling ends the owner's stream at once. LiteRT-LM cannot interrupt a prompt it is
  reading, so the runtime stays reserved, and the next request waits, until it has stopped.
- `InferenceCoordinator.generateTurn` shares the queue, budget guard, and cancellation
  of `generate`.
- Requests are always complete. The native side keeps the last structured conversation
  open and continues it only when the engine names its id, which it does only when the
  instruction, tools, and history are identical. Otherwise it rebuilds the conversation.
- `prepareTurn` reads the instruction, tools, and history ahead of the next message. It
  waits in the same queue and cannot be interrupted once running.
- Cancellation, errors, prompt-only generation, and closing the engine discard the open
  conversation.
- Automatic tool calling is off. The native side only relays calls; validation,
  permission, and audit stay in Dart.
- Constrained decoding is on only for turns that declare tools.
- Events carry a turn id, so late events from a cancelled turn are ignored.

### 13.5 Direct chat (off by default)

With `--dart-define=DIRECT_CHAT=true`, and always in a voice conversation, Chat skips the
intent router. `DirectChatSession`
sends the message to the model with `inspectDomain` and six common read-only lookups
(schedule, notes, transactions, budgets, spending):

- Text is the answer and streams immediately.
- A tool call hands the request to `AgentRunner` with native steps (13.7), including
  permissions and audit. The call itself authorizes nothing.
- The instruction and domain list come from `ApplicationKnowledgeCatalog` and never
  change. Time, page, and memories travel with each message, so the prepared part stays
  valid. The app's line is in square brackets and spells out the weekday and month: with
  digits only the model said it did not know the date, and unmarked it repeated the line.
- Preparation runs when the model is ready, a chat is opened, an Agent Task ends, or an
  answer is cancelled or fails.
- History is cut at once when it uses more than half of what the instruction and tools
  leave free in the input budget.

### 13.6 Action directory and gateway

- `ActionDirectory` groups the available registry tools by `ApplicationKnowledgeCatalog`
  area. Direct chat takes its domain list and `inspectDomain` declaration from it.
- `ActionGateway` starts with the common lookups. `inspectDomain(domain, action)` replaces
  them with the domain's lookups plus the tools for one action: `read`, `add`, `change`,
  or `delete`. Opening another closes the first; the number per request is limited.
- It checks each call against the tool's schema and returns either a reply for the model
  or an `ActionRequested`. It never runs a tool, and a request is not an authorization:
  `ToolExecutor`, permissions, and audit still apply.
- `ActionValues` shows the model decimal amounts and local times instead of minor units
  and UTC, and converts amounts back with `Money`. Opening a domain that uses dates
  includes common dates already worked out, and dated items in results name their day,
  such as "Wednesday, tomorrow".
- Ready lookups take no date range or limit. The model filled them in unasked and missed
  the item. They are offered once the domain is opened to read.
- A tool that implements `FindsCategory` takes the category's name, not an id. Only an exact
  name of the matching kind is used; otherwise the entry has no category. `create_category`
  is offered only when the request mentions a category or budget.
- A UTC mark on a time from the model is dropped, because it means the user's local time.
  "7:00" is read as "07:00", and an empty value counts as not given.
- A domain with one action opens for any requested action.
- Declarations stay under 1,000 estimated tokens for any opened action, and the starting
  set leaves room for at least four earlier exchanges. Tests enforce both.

### 13.7 Native agent steps (`DIRECT_CHAT` builds)

- When the model calls a function, `DirectChatSession` returns an `ActionSession` holding
  the conversation and that call. The first call has a required `assistant_reply`, the
  model's own sentence about what it will do; tools never receive it. The app has a
  fallback sentence if it is empty or repeats the question.
- If the request plainly starts with changing or deleting (`RequestWords`, English only) and
  the model opened "add" or only looked something up, the session opens the right action
  instead. The same goes for a request that only asks for a page. This changes nothing by
  itself: the model still has to call the function.
- That sentence is saved with the task's first event. Chat shows it, then the steps, then
  the outcome. The steps are read from the stored task through its assistant message, both
  live and after a restart.
- `AgentRunner.runTask(actions: ...)` asks the session for each next step instead of
  prompting for JSON. Permission, `ToolExecutor`, audit, and cancellation are the same
  code for both kinds of step.
- There is no understanding card, and the task is created only when the model asks to run
  a tool. A reply without any action returns an empty task id and leaves no activity.
- A failed last step fails the task, and the model's own text is not shown, because it may
  claim success. An identical successful change is not run twice.
- An answer such as "I have deleted it" is not shown when no change succeeded in the
  request. The model is corrected once; if it insists, the app says nothing was changed.
  The check knows English wording only.
- A reply that only announces an action is sent back once with the request to do it, in
  direct chat and during a task. This check is English only as well.
- If the model answers a change or deletion without having called a function for it, it is
  told once to pass on the user's words, which continues the same conversation. If the
  request contains an item's whole name, the app tells the model which item is meant. If it
  still does not, or the function needs an id, the session runs the domain's `list_` tools
  as if the model had called them. They take the same permission and audit path, but the
  model then reads the request again, which takes much longer.
- `create_event` and `create_reminder` run only when the user named a time of day in the
  request or the one it completes. Otherwise the app asks for it once (`TimeWords`). If the
  request names one day, a new event or reminder is moved to that day.
- If the user wrote one clear time ("to 4 pm"), a new or moved event or reminder gets that
  time, whatever the model sent. A moved one also keeps its length, and its day unless the
  user named another. This check knows English and clock times only (`TimeWords.timeIn`).
- A time without a date gets the day the user named. If the user named none, a changed event
  or reminder keeps its own day. If the day is unclear, the model is asked for the date.
- Two domains opened in one turn are used one after the other. If the model answers after only
  one part, or without using a domain it opened, it is reminded once.
- When the user asks for a note with a title and the model picks a planner tool for it, the
  session saves it as a note, or opens the notes domain if the call has no text for it. The
  answer cannot say that the note was saved when it was not.
- `create_note` does not run when the user only asked for a text to be written. The check
  knows English wording only.
- Opening a domain to read right after one of its ready lookups is refused once, so the
  model answers from the result it already has.
- A tool that implements `FindsTarget` (changing or deleting a transaction, event, to-do,
  reminder, or note) asks the model for `item`, the user's own words, instead of an id. The
  session finds the id through the domain service before permission is asked. If nothing
  fits, several fit, or only part of the words fit, the app itself asks the user with a
  short list and runs nothing. For "Delete it", the item is the one named in the exchange
  before, if there is exactly one. Command words such as "mark" or "done" help to choose but
  never make a match uncertain. Repeating the item's name as its title does not rename it.
- Denying a permission ends the request without another model turn. The task is stored as
  completed, with the app's own text and the denied call, and chat shows "Skipped". It is
  not stored as cancelled, because that would undo earlier steps and remove the messages.
- A common lookup keeps the instruction, tools, and history as they were, so the engine
  continues without reading anything again, also for the next message. Opening a domain
  changes them, so that turn is read from the start, with only the last two exchanges.
- A successful lookup tells the model that the user sees only its answer. Without that it
  replied "Here are your notes" and named none.
- The composer's files button gives one message access to workspace files. That message
  uses a separate `DirectChatSession` that declares the file tools, so the ordinary
  conversation never does. It is read from the start, which takes longer.
- JSON steps and the understanding card are used only without `DIRECT_CHAT`. That path
  follows the same rules for ending a task: a denial ends it with the app's own text, and an
  answer without a successful last step is questioned once and then stored as failed. Its
  prompts state the date, and the intent prompt lists every available tool, with shorter
  descriptions when there are many. The intent may be wrapped in one Markdown code block;
  any other text around it makes it invalid.

### 13.8 Device evaluation

`tool/device_evaluation` runs a fixed set of everyday requests through the real chat,
model, and tools on a phone, with made-up data, and scores the outcome. A change nobody
asked for counts separately from a wrong answer. See its README. Run it after changing
instructions, declarations, or the model, because unit tests cannot show how the model
reacts to them.

---

## 14. Inference Budgeting & Prompt Compaction (M7-T7)

The agent operates with a 4096-token input limit (using a ~3840-token safe budget).
To ensure reliability even with complex tasks and many tools, the following
deterministic budget-management subsystem is implemented:

### 14.1 InferenceInputBudget

A centralized budget manager (`InferenceInputBudget`) ensures that generated prompts
never exceed the physical token limit. It uses:

- **Token Estimation:** Conservative character-to-token ratio estimation.
- **Section Priority:** A clear priority order for trimming (e.g., conversation history
  is trimmed before safety guidance).
- **Deterministic Trimming:** Hard limits on context turns and line lengths.
- **Protected Content:** Core system instructions and safety guidance are protected
  from trimming.

### 14.2 Tool Compaction (AgentToolPromptFormatter)

When the full tool schemas are too large for the budget, the system automatically
falls back to a **compact tool representation** (`AgentToolPromptFormatter`):

- Uses shorthand type notation (e.g., `req(p:string)`).
- Clips long descriptions to 72 characters.
- Replaces full JSON schemas with a dense, readable format.
- Reduces the tool spec size by ~60% while maintaining agent understanding.
- When the latest result is longer than 1,000 characters, tools are listed by name and
  required arguments only, so that the model can read more of the result.

### 14.3 Observation Compaction

For long-running tasks with many steps, the `AgentPromptBuilder` compacts earlier
successful tool observations:

- **Latest result:** Kept in full if it fits. Otherwise its longest text is shortened to
  the room that is left (`shortenToolOutput`). The cut is marked, and the end is kept
  because it can hold the marker that closes untrusted content.
- **Error results:** Kept in full.
- **Historical successful results:** Compacted to `ToolName: Outcome`.
- **Large results:** Automatically clipped to a safe maximum size.

**Current status:** Phase 1 runtime implementation was completed. Real-device benchmarking remains unverified. LiteRT-LM is the currently implemented runtime.

### 14.4 Structured Turn Budget

`InferenceTurnBudget` estimates a whole structured turn, including declarations, calls,
and results. `fitTurn` drops the oldest complete exchanges first, then the bodies of
older tool results while keeping their status and error. It never changes the
instruction, the declarations, the current request, or the latest message.
