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

    /** Structured turn that [conversation] ended with, or null for a plain conversation. */
    @Volatile private var openTurnId: Int? = null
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
            "prepareTurn" -> handlePrepareTurn(call.arguments, result)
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
            open = {
                if (openTurnId != null) recreateConversationSafe()
                checkNotNull(conversation) { "No conversation available." }.sendMessageAsync(prompt)
            },
            onMessage = { message ->
                val text = textOf(message)
                if (text.isNotEmpty()) emit(text)
            },
            onEnd = { emit(SENTINEL_END_OF_STREAM) }
        )
    }

    /** Runs one structured turn. Tool calls are relayed, never executed. */
    private fun handleGenerateTurn(arguments: Any?, result: MethodChannel.Result) {
        val turn = parseTurn(arguments, result) ?: return
        val message = turn.message
        if (message == null) {
            result.error(ERR_GENERATE_FAILED, "message is required.", null)
            return
        }
        startGeneration(
            result = result,
            turnId = turn.id,
            open = { openTurnConversation(turn).sendMessageAsync(message) },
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
            onEnd = {
                emit(mapOf("turnId" to turn.id, "done" to true, "tokens" to heldTokens(turn.id)))
            }
        )
    }

    /** Reads the instruction, tools, and history now, so the next turn only reads its message. */
    private fun handlePrepareTurn(arguments: Any?, result: MethodChannel.Result) {
        val turn = parseTurn(arguments, result) ?: return
        workerScope.launch {
            if (engine == null || isEngineClosed.get()) {
                mainHandler.post { result.error(ERR_MODEL_NOT_LOADED, "No model loaded. Call loadModel first.", null) }
                return@launch
            }
            if (isGenerating) {
                mainHandler.post { result.error(ERR_ALREADY_RUNNING, "Generation in progress. Call cancel first.", null) }
                return@launch
            }
            try {
                val startedAt = SystemClock.elapsedRealtime()
                openTurnConversation(turn)
                openTurnId = turn.id
                Log.i(TAG, "event=native.turn.prepare.complete durationMs=${SystemClock.elapsedRealtime() - startedAt}")
                mainHandler.post { result.success(null) }
            } catch (e: Throwable) {
                Log.e(TAG, "Failed to prepare a turn: ${e.message}", e)
                recreateConversationSafe()
                mainHandler.post { result.error(ERR_GENERATE_FAILED, e.message ?: "Preparation failed", null) }
            }
        }
    }

    private fun parseTurn(arguments: Any?, result: MethodChannel.Result): StructuredTurn? = try {
        StructuredTurnMapper.parse(arguments)
    } catch (e: RuntimeException) {
        result.error(ERR_GENERATE_FAILED, "Invalid structured turn: ${e.message}", null)
        null
    }

    /**
     * Continues the open conversation when it already holds this turn's history. Otherwise replaces
     * it, because the engine holds one at a time.
     */
    @OptIn(ExperimentalApi::class)
    private fun openTurnConversation(turn: StructuredTurn): Conversation {
        val activeEngine = checkNotNull(engine) { "No model loaded." }
        val current = conversation
        val reused = current != null && turn.continues != null && turn.continues == openTurnId
        Log.i(TAG, "event=native.turn.open reused=$reused")
        openTurnId = null
        if (reused && current != null) return current
        current?.close()
        conversation = null
        // Global flag, read only while a conversation is created.
        ExperimentalFlags.enableConversationConstrainedDecoding = turn.hasTools
        return try {
            activeEngine.createConversation(turn.config).also { conversation = it }
        } finally {
            ExperimentalFlags.enableConversationConstrainedDecoding = false
        }
    }

    /** Real size of the conversation that [turnId] left open, or null when it was not kept. */
    private fun heldTokens(turnId: Int): Int? {
        if (openTurnId != turnId) return null
        return try {
            conversation?.getTokenCount()?.also { Log.i(TAG, "event=native.turn.size tokens=$it") }
        } catch (e: RuntimeException) {
            // Only an estimate is used then.
            Log.w(TAG, "Counting tokens failed: ${e.message}")
            null
        }
    }

    private fun textOf(message: Message): String =
        message.contents.contents.filterIsInstance<Content.Text>().joinToString("") { it.text }

    private fun emit(event: Any) {
        mainHandler.post { eventSink?.success(event) }
    }

    private fun startGeneration(
        result: MethodChannel.Result,
        turnId: Int? = null,
        open: () -> Flow<Message>,
        onMessage: (Message) -> Unit,
        onEnd: () -> Unit
    ) {
        workerScope.launch {
            if (conversation == null || isEngineClosed.get()) {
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
                var failed = false
                var ended = false
                try {
                    open()
                        .catch { error ->
                            failed = true
                            Log.e(TAG, "Error in message stream: ${error.message}", error)
                            mainHandler.post { eventSink?.error(ERR_GENERATE_FAILED, error.message ?: "Stream error", turnId) }
                        }
                        .onCompletion { cause ->
                            isGenerating = false
                            if (turnId != null && cause == null && !failed && !wasCancelled) {
                                // Kept open so the next turn can continue it.
                                openTurnId = turnId
                            } else if (!isEngineClosed.get() && !didResetConversation) {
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
                            ended = true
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
                    // After the end nobody listens for this turn. Flutter would keep the error and
                    // hand it to the next one, so a stopped turn made the next message fail.
                    if (!ended) {
                        mainHandler.post { eventSink?.error(ERR_GENERATE_FAILED, e.message ?: "Generation failed", turnId) }
                    }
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
        openTurnId = null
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
            openTurnId = null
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
