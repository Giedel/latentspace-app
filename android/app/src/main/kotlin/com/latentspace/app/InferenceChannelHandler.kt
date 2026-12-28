package com.latentspace.app

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import com.google.ai.edge.litertlm.Content
import com.google.ai.edge.litertlm.Conversation
import com.google.ai.edge.litertlm.ConversationConfig
import com.google.ai.edge.litertlm.Engine
import com.google.ai.edge.litertlm.EngineConfig
import com.google.ai.edge.litertlm.ExperimentalApi
import com.google.ai.edge.litertlm.ExperimentalFlags
import com.google.ai.edge.litertlm.Message
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.onCompletion
import kotlinx.coroutines.launch
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Coordinates LiteRT-LM runtime operations with the Flutter platform.
 *
 * Concurrency:
 *  - Native Engine and Conversation initialization/closing run sequentially on [workerScope].
 *  - Cancellation calls [conversation.cancelProcess()] immediately from the calling thread,
 *    ensuring cancellation signals never queue behind an active generation loop.
 *  - All state transitions safely reset the conversation upon cancellation.
 */
class InferenceChannelHandler(
    private val context: Context
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    companion object {
        private const val TAG = "InferenceChannelHandler"
        const val METHOD_CHANNEL = "com.latentspace/inference"
        const val EVENT_CHANNEL = "com.latentspace/token_stream"

        const val ERR_MODEL_NOT_LOADED = "MODEL_NOT_LOADED"
        const val ERR_LOAD_FAILED = "LOAD_FAILED"
        const val ERR_GENERATE_FAILED = "GENERATE_FAILED"
        const val ERR_ALREADY_RUNNING = "ALREADY_RUNNING"
        const val ERR_FILE_NOT_FOUND = "FILE_NOT_FOUND"
        const val ERR_INSUFFICIENT_STORAGE = "INSUFFICIENT_STORAGE"

        const val SENTINEL_END_OF_STREAM = "endOfStream"
        private const val MIN_HEADROOM_BYTES = 256L * 1024 * 1024 // 256 MB minimum storage headroom
    }

    private val mainHandler = Handler(Looper.getMainLooper())

    private val executor = Executors.newSingleThreadExecutor { runnable ->
        Thread(runnable, "litert-runtime-worker").apply { isDaemon = true }
    }
    private val workerDispatcher = executor.asCoroutineDispatcher()
    private val workerScope = CoroutineScope(SupervisorJob() + workerDispatcher)

    @Volatile private var engine: Engine? = null
    @Volatile private var conversation: Conversation? = null
    @Volatile private var generationJob: Job? = null
    @Volatile private var isGenerating = false
    @Volatile private var wasCancelled = false
    private val isEngineClosed = AtomicBoolean(true)

    private var eventSink: EventChannel.EventSink? = null

    override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
        eventSink = sink
        Log.d(TAG, "EventChannel token listener attached.")
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
        Log.d(TAG, "EventChannel token listener detached.")
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getDefaultModelDir" -> {
                val modelDir = File(context.filesDir, "models/litert")
                result.success(modelDir.absolutePath)
            }
            "loadModel" -> {
                val modelPath = call.argument<String>("modelPath")
                if (modelPath.isNullOrBlank()) {
                    result.error(ERR_LOAD_FAILED, "modelPath argument is required.", null)
                    return
                }
                handleLoadModel(modelPath, result)
            }
            "generate" -> {
                val prompt = call.argument<String>("prompt")
                if (prompt.isNullOrBlank()) {
                    result.error(ERR_GENERATE_FAILED, "prompt argument is required.", null)
                    return
                }
                handleGenerate(prompt, result)
            }
            "generateTurn" -> handleGenerateTurn(call.arguments, result)
            "cancel" -> handleCancel(result)
            "closeEngine" -> handleCloseEngine(result)
            else -> result.notImplemented()
        }
    }

    private fun resolveModelFile(path: String): File {
        val file = File(path)
        return if (file.isAbsolute) file else File(context.filesDir, path)
    }

    private fun handleLoadModel(modelPath: String, result: MethodChannel.Result) {
        workerScope.launch {
            var initializationStartedAt: Long? = null
            try {
                val modelFile = resolveModelFile(modelPath)
                if (!modelFile.exists()) {
                    throw FileNotFoundException("Model file does not exist at: ${modelFile.absolutePath}")
                }
                if (!modelFile.canRead()) {
                    throw IOException("Model file is not readable (permission denied): ${modelFile.absolutePath}")
                }

                // Check model file sanity: a valid .litertlm file must be > 100 MB
                val fileBytes = modelFile.length()
                if (fileBytes < 100L * 1024 * 1024) {
                    throw IOException("Model file appears truncated or invalid (size: ${fileBytes / (1024 * 1024)} MB).")
                }

                // Storage headroom check
                val usableBytes = modelFile.parentFile?.usableSpace ?: context.filesDir.usableSpace
                if (usableBytes < MIN_HEADROOM_BYTES) {
                    throw IOException("Insufficient storage headroom: ${usableBytes / (1024 * 1024)} MB remaining.")
                }

                Log.i(TAG, "Loading model: ${fileBytes / (1024 * 1024)} MB (avail: ${usableBytes / (1024 * 1024)} MB)")

                initializationStartedAt = SystemClock.elapsedRealtimeNanos()
                Log.i(TAG, "event=native.engine.initialization.begin")
                closeEngineInternal()

                val config = EngineConfig(modelPath = modelFile.absolutePath)
                val newEngine = Engine(config).apply { initialize() }
                val newConversation = newEngine.createConversation(ConversationConfig())

                engine = newEngine
                conversation = newConversation
                isEngineClosed.set(false)

                val startedAt = initializationStartedAt
                if (startedAt != null) {
                    val durationMs =
                        (SystemClock.elapsedRealtimeNanos() - startedAt) / 1_000_000
                    Log.i(
                        TAG,
                        "event=native.engine.initialization.complete durationMs=$durationMs outcome=ready"
                    )
                }
                Log.i(TAG, "LiteRT-LM Model loaded successfully.")
                mainHandler.post { result.success(null) }
            } catch (e: Throwable) {
                val startedAt = initializationStartedAt
                if (startedAt != null) {
                    val durationMs =
                        (SystemClock.elapsedRealtimeNanos() - startedAt) / 1_000_000
                    Log.i(
                        TAG,
                        "event=native.engine.initialization.complete durationMs=$durationMs outcome=failed"
                    )
                }
                Log.e(TAG, "Failed to load model: ${e.message}", e)
                val code = when {
                    e is FileNotFoundException -> ERR_FILE_NOT_FOUND
                    e.message?.contains("storage", ignoreCase = true) == true -> ERR_INSUFFICIENT_STORAGE
                    else -> ERR_LOAD_FAILED
                }
                mainHandler.post { result.error(code, e.message ?: "Failed to load model", null) }
            }
        }
    }

    private fun handleGenerate(prompt: String, result: MethodChannel.Result) {
        startGeneration(
            result = result,
            open = { conv -> conv.sendMessageAsync(prompt) },
            onMessage = { message ->
                val text = textOf(message)
                if (text.isNotEmpty()) emit(text)
            },
            onEnd = { emit(SENTINEL_END_OF_STREAM) }
        )
    }

    /** Runs one structured turn in its own conversation. Tool calls are relayed, never executed. */
    private fun handleGenerateTurn(arguments: Any?, result: MethodChannel.Result) {
        val turn = try {
            StructuredTurnMapper.parse(arguments)
        } catch (e: RuntimeException) {
            result.error(ERR_GENERATE_FAILED, "Invalid structured turn: ${e.message}", null)
            return
        }
        startGeneration(
            result = result,
            open = { openTurnConversation(turn).sendMessageAsync(turn.message) },
            onMessage = { message ->
                val text = textOf(message)
                if (text.isNotEmpty()) emit(mapOf("turnId" to turn.id, "text" to text))
                if (message.toolCalls.isNotEmpty()) {
                    emit(
                        mapOf(
                            "turnId" to turn.id,
                            "toolCalls" to StructuredTurnMapper.encodeToolCalls(message.toolCalls)
                        )
                    )
                }
            },
            onEnd = { emit(mapOf("turnId" to turn.id, "done" to true)) }
        )
    }

    /**
     * Replaces the idle conversation, because the engine holds one at a time. The normal reset
     * after generation restores the plain one.
     */
    @OptIn(ExperimentalApi::class)
    private fun openTurnConversation(turn: StructuredTurn): Conversation {
        val activeEngine = checkNotNull(engine) { "No model loaded." }
        conversation?.close()
        conversation = null
        // Global flag, read only while a conversation is created.
        ExperimentalFlags.enableConversationConstrainedDecoding = turn.hasTools
        return try {
            activeEngine.createConversation(turn.config).also { conversation = it }
        } finally {
            ExperimentalFlags.enableConversationConstrainedDecoding = false
        }
    }

    private fun textOf(message: Message): String =
        message.contents.contents.filterIsInstance<Content.Text>().joinToString("") { it.text }

    private fun emit(event: Any) {
        mainHandler.post { eventSink?.success(event) }
    }

    private fun startGeneration(
        result: MethodChannel.Result,
        open: (Conversation) -> Flow<Message>,
        onMessage: (Message) -> Unit,
        onEnd: () -> Unit
    ) {
        workerScope.launch {
            val conv = conversation
            if (conv == null || isEngineClosed.get()) {
                mainHandler.post { result.error(ERR_MODEL_NOT_LOADED, "No model loaded. Call loadModel first.", null) }
                return@launch
            }
            if (isGenerating) {
                mainHandler.post { result.error(ERR_ALREADY_RUNNING, "Generation in progress. Call cancel first.", null) }
                return@launch
            }

            isGenerating = true
            wasCancelled = false
            mainHandler.post { result.success(null) }

            generationJob = launch {
                var didResetConversation = false
                try {
                    open(conv)
                        .catch { error ->
                            Log.e(TAG, "Error in message stream: ${error.message}", error)
                            mainHandler.post { eventSink?.error(ERR_GENERATE_FAILED, error.message ?: "Stream error", null) }
                        }
                        .onCompletion { cause ->
                            isGenerating = false
                            if (!isEngineClosed.get() && !didResetConversation) {
                                didResetConversation = true
                                Log.i(
                                    TAG,
                                    if (wasCancelled) {
                                        "Cancelled; resetting conversation state for clean subsequent inference."
                                    } else {
                                        "Turn completed; resetting conversation state for stateless inference."
                                    }
                                )
                                recreateConversationSafe()
                            }
                            onEnd()
                            Log.i(TAG, "Generation finished (cause=$cause).")
                        }
                        .collect { message -> onMessage(message) }
                } catch (e: Throwable) {
                    isGenerating = false
                    if (!isEngineClosed.get() && !didResetConversation) {
                        didResetConversation = true
                        Log.i(TAG, "Synchronous generation error; resetting conversation state.")
                        recreateConversationSafe()
                    }
                    Log.e(TAG, "Generation collect error: ${e.message}", e)
                    mainHandler.post { eventSink?.error(ERR_GENERATE_FAILED, e.message ?: "Generation failed", null) }
                }
            }
        }
    }

    /**
     * Cancellation triggers [conversation.cancelProcess()] IMMEDIATELY on the calling thread,
     * without queuing behind the generation loop, breaking the C++ inference loop synchronously.
     */
    private fun handleCancel(result: MethodChannel.Result) {
        if (isGenerating) {
            Log.i(TAG, "Immediate cancellation requested...")
            wasCancelled = true
            try {
                conversation?.cancelProcess()
            } catch (e: Throwable) {
                Log.w(TAG, "Notice during cancelProcess: ${e.message}")
            }
            generationJob?.cancel()
        }
        result.success(null)
    }

    private fun handleCloseEngine(result: MethodChannel.Result) {
        workerScope.launch {
            closeEngineInternal()
            Log.i(TAG, "Engine closed successfully.")
            mainHandler.post { result.success(null) }
        }
    }

    private fun recreateConversationSafe() {
        try { conversation?.close() } catch (e: Throwable) { Log.w(TAG, "Closing old conv: ${e.message}") }
        conversation = null
        val eng = engine
        if (eng != null && !isEngineClosed.get()) {
            try {
                conversation = eng.createConversation(ConversationConfig())
                Log.i(TAG, "Conversation recreated successfully.")
            } catch (e: Throwable) {
                Log.e(TAG, "Failed recreating conversation: ${e.message}", e)
            }
        }
    }

    private suspend fun closeEngineInternal() {
        if (isEngineClosed.compareAndSet(false, true)) {
            if (isGenerating) {
                wasCancelled = true
                try { conversation?.cancelProcess() } catch (e: Throwable) { Log.w(TAG, "Cancel on close: ${e.message}") }
                generationJob?.cancel()
                generationJob?.join()
                isGenerating = false
            }
            try { conversation?.close() } catch (e: Throwable) { Log.w(TAG, "Closing conv: ${e.message}") }
            conversation = null
            try { engine?.close() } catch (e: Throwable) { Log.w(TAG, "Closing engine: ${e.message}") }
            engine = null
        }
    }

    fun dispose() {
        workerScope.launch {
            closeEngineInternal()
            workerScope.cancel()
            executor.shutdown()
            Log.i(TAG, "InferenceChannelHandler disposed.")
        }
    }
}
