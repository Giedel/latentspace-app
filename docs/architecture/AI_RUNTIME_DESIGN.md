# LatentSpace AI Runtime Technical Architecture & Implementation Plan

**Version:** 1.4.1 (Reconciled with the implemented Phase C4.1 shared inference coordinator)
**Status:** Runtime and shared inference coordinator implemented; real-device benchmarking pending (see Current status)
**Target Platform:** Android (ARM64-v8a)  
**Primary Hardware:** Xiaomi Pad 8 (Snapdragon 8s Gen 4)  
**Minimum Baseline Hardware:** Realme RMX3085 (MediaTek Helio G95)  

---

## 1. Executive Summary & Objective

The **LatentSpace AI Runtime** is an on-device, fully offline inference subsystem for the LatentSpace Flutter application. Its primary objective is to execute Google's **Gemma 4 E2B IT** foundation model and its companion **Gemma 4 E2B IT Assistant** Multi-Token Prediction (MTP) draft model on consumer Android devices.

The architecture prioritizes:
1. **Completely Offline Operation:** Zero network calls or external cloud dependencies during execution.
2. **Dual-Runtime Evaluation:** Equal, rigorous evaluation of **LiteRT-LM** (Google AI Edge) and **llama.cpp** (ggml-org) before locking native implementations.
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
| **Android Version** | Android 15 / 16 | Android 13 (observed on RMX3085, 2026-12-26) |

### 2.2 Physical RAM vs. Virtual Memory Extension
Modern Android OEM distributions (MIUI/HyperOS, Realme UI) offer "RAM Expansion" or "Memory Extension" (virtual swap on flash storage or compressed zRAM).  
- **Architectural Policy:** Virtual memory extension **MUST NOT** be treated as physical RAM.
- **Technical Reason:** Paging deep learning tensor weights to flash storage causes massive I/O stalls (increasing token latency from milliseconds to several seconds) and accelerates flash storage degradation. All memory budgets and allocation thresholds are anchored strictly to **actual physical RAM**.

---

## 3. Selected Models & Exact Gemma 4 Architecture Details

### 3.1 Model Identification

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
  implementation("com.google.ai.edge.litertlm:litertlm-android:0.19.1")
  ```
  *(Pinned to `0.19.1` — the current stable release as of November 2026. Version 0.19.1 adds multimodal Gemma 4 GPU backend support and stabilizes the C API; the Kotlin Android API is backward-compatible with 0.18.0. Never use unpinned `latest.release` in production).*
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

### 6.2 Model Selection and Startup

The Flutter model catalog pins one Gemma 4 E2B `.litertlm` artifact. An explicit
selection starts a resumable download into the same app-private directory used by the
SAF importer. The downloader checks available storage, expected file size, and SHA-256
before promoting the partial file; only then is the selected model ID persisted.

`ModelRuntimeController` checks the saved selection, installed file, Android API floor,
and current physical-memory headroom after the first frame, then loads through the
existing shared `InferenceCoordinator`. The Home and Assistant surfaces reflect the
controller's truthful lifecycle state; Chat submissions remain blocked until native
loading succeeds, with drafts retained and a user-facing explanation. Advanced import
and diagnostics remain under Settings troubleshooting.

Automated tests cover the setup, recovery, and readiness paths. A physical Realme
RMX3085 smoke test verified app launch and access to the setup screen only; the large
model download, native load, inference, and performance remain unverified on hardware.

---

## 7. Dynamic Memory Management & OOM Defense

### 7.1 Principles
1. **No Hardcoded Universal Memory Limits:** Memory thresholds must adapt dynamically to available device RAM, background load, context length, and quantization.
2. **Measurement-Based Decisions:** Query Android OS `ActivityManager.MemoryInfo` before loading models and monitor consumption during generation via `Debug.getMemoryInfo()`.

### 7.2 Android 14+ Memory Signal Changes

> **IMPORTANT:** `ComponentCallbacks2.TRIM_MEMORY_RUNNING_MODERATE`, `TRIM_MEMORY_RUNNING_LOW`, and `TRIM_MEMORY_RUNNING_CRITICAL` are **no longer delivered to foreground applications from Android 14 onward** (AOSP change). Any code that depends on these three levels to trigger model eviction will silently fail on the Xiaomi Pad 8 (Android 15/16). The connected Realme RMX3085 was observed running Android 13 on 2026-12-26; model runtime and memory behavior on that device remain unverified.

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

## 8. Model Storage Strategy

The two runtimes use distinct, non-interchangeable model artifacts:

```
/data/user/0/com.latentspace.app/files/
└── models/
    ├── litert/
    │   ├── gemma-4-E2B-it.litertlm               # Main + MTP bundle
    │   └── manifests/
    │       └── litert_manifest.json              # SHA-256, format version, source
    └── gguf/
        ├── gemma-4-E2B-it-Q4_K_M.gguf            # Main model
        ├── gemma-4-E2B-it-assistant-Q4.gguf      # Assistant MTP drafter
        └── manifests/
            └── gguf_manifest.json                # SHA-256, tensor count, arch tag
```

### 8.1 Debug Installation Protocol (via Android `run-as`)
On standard Android devices, the application private files directory (`/data/user/0/<applicationId>/files/`) cannot be written directly by standard `adb push` due to Linux user sandbox permission enforcement.

For debug builds (`android:debuggable="true"`), use `run-as` to install model files directly into the private storage:

**Method A (Direct Stream):**
```bash
# 1. Create target folder inside app internal storage
adb exec-out run-as com.latentspace.app mkdir -p files/models/litert

# 2. Stream model file directly from host machine into app private sandbox
adb exec-out run-as com.latentspace.app sh -c 'cat > files/models/litert/gemma-4-E2B-it.litertlm' < gemma-4-E2B-it.litertlm
```

**Method B (Staging via `/data/local/tmp/`):**
```bash
# 1. Push model to accessible staging directory
adb push gemma-4-E2B-it.litertlm /data/local/tmp/gemma-4-E2B-it.litertlm

# 2. Copy staged model to app sandbox and remove staging file
adb shell "run-as com.latentspace.app mkdir -p files/models/litert && run-as com.latentspace.app cp /data/local/tmp/gemma-4-E2B-it.litertlm files/models/litert/ && rm /data/local/tmp/gemma-4-E2B-it.litertlm"
```

### 8.2 Pre-Load Validation
Before initiating model loading, the runtime must:
1. Check that the file exists and has read permissions (`file.exists() && file.canRead()`).
2. Verify that internal flash storage has sufficient headroom (`file.parentFile.usableSpace`).
3. For `.litertlm`: verify FlatBuffer magic bytes and schema version.
4. For `.gguf`: verify GGUF magic bytes (`0x46554747`) and architecture metadata (`general.architecture == "gemma4"`).

---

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
  implementation("com.google.ai.edge.litertlm:litertlm-android:0.19.1")
  ```
  *(Pinned to `0.19.1`, released November 5, 2026. Introduces multimodal Gemma 4 GPU backend support, stabilizes the C API, and is fully compatible with AGP 9.3.1 and Kotlin 2.4.20. No breaking changes to the Kotlin Android API relative to 0.18.0).*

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
| LiteRT-LM 0.19.1 is compatible with AGP 9.3.1 and Kotlin 2.4.20 | **Confirmed Fact** | POM inspection: depends on `kotlin-reflect:2.4.0` and `kotlinx-coroutines-android:1.11.0` |
| Main model weights memory on 4-bit quantization | **Estimate** | ~1.8 – 2.2 GB based on 4-bit tensor math |
| Assistant MTP model weights memory on 4-bit quantization | **Estimate** | ~200 – 350 MB based on 4-layer parameter count |
| MTP acceptance rate on high-entropy chat vs. code generation | **Needs Testing** | Must be empirically benchmarked per device, backend, and task type — no percentages claimed |
| GPU inference stability on MediaTek Helio G95 Mali-G76 | **Needs Testing** | Mali OpenCL drivers must be tested on Realme RMX3085 |
| llama.cpp exact MTP compatibility with Gemma 4 GGUF weights | **Needs Testing** | Dual-model draft loading must be verified on hardware |

---

## 12. Recommended Implementation Order

### Phase 1: Prototype and Benchmark LiteRT-LM First
**Recommendation:** Implement and benchmark **LiteRT-LM** first.

**Technical Justification:**
1. **First-Party Support:** Google AI Edge officially packages Gemma 4 E2B IT with MTP in `.litertlm` bundles.
2. **Zero NDK Toolchain Friction:** Integrates as a standard Gradle AAR dependency without custom CMake build maintenance.
3. **Official Baseline:** Establishes Google's reference performance for TTFT, tokens/sec, and memory on both test devices.

### Phase 2: Prototype and Benchmark llama.cpp Second
1. Build `llama.cpp` using the Android NDK and CMake.
2. Validate Gemma 4 E2B GGUF loading and test whether the assistant GGUF correctly activates `--spec-type draft-mtp`.
3. Measure head-to-head performance against the LiteRT-LM baseline on identical prompts.
### Phase 3: Final Production Engine Selection

Based on the empirical benchmark data from Phases 1 and 2, select the final production engine (or retain both behind the `InferenceEngine` interface).

---

## 13. Shared Inference Coordinator (Implemented)

**Status:** Implemented in `lib/core/ai/runtime/inference_coordinator.dart`. Chat and
Agent Tasks use it through `inferenceCoordinatorProvider`; the runtime test currently
owns a separate coordinator and engine instance.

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
at a time, identifies the owning operation (`chat`, `agentTask`, or `runtimeTest`),
cancels only the owner's request, rejects model load/unload while work is active or
queued, and cancels active work on disposal. Chat and `AgentRunner` share the instance
from `inferenceCoordinatorProvider`. The runtime test screen also generates through an
`InferenceCoordinator`, but `AiRuntimeTestNotifier` constructs its own instance (with its
own `LiteRtEngine` when none is injected) instead of reading the application provider.
Whether that isolation is intentional is tracked in `C4_UNIFIED_ASSISTANT.md` §14.

**Code cleanup follow-up:** the class doc comment in
`lib/core/ai/runtime/inference_coordinator.dart` says Chat, Agent Tasks, and AI Runtime
Test all generate through this service. That is inaccurate for the runtime test's
separate instance and should be corrected in a future code change, not during M0.

---

## Current status

**Current status:** LiteRT-LM, the shared inference coordinator, pinned model setup,
verified resumable download, and post-frame selected-model loading are implemented.
On 2026-12-26 the app launched on a Realme RMX3085 (Android 13) and displayed the
first-run setup screen. Automated verification reports no analyzer issues and all
2,248 tests passing; the debug APK also built and installed. A device resource snapshot
reported 2,713,980 kB `MemAvailable` and 13 GB free on `/data`, only about 75 MiB above
the app's 2.7-billion-byte peak-memory estimate. This is a variable system snapshot and
an estimate, not a certified device requirement. No model was downloaded or loaded on
that device; compatibility, inference, runtime memory behavior, and performance remain
unverified.
