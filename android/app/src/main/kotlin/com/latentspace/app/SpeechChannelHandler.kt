package com.latentspace.app

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

/**
 * Speech input and output that never leave the device.
 *
 * Listening uses only Android's on-device recognizer, and speaking only voices that need no
 * network. When the device has neither, the feature is reported as unavailable.
 *
 * "listen" and "speak" answer when they are finished, so the caller needs no further events. The
 * words heard so far arrive through the "heard" call. Everything here runs on the main thread.
 */
class SpeechChannelHandler(
    private val activity: Activity,
    private val channel: MethodChannel,
) : MethodChannel.MethodCallHandler {

    companion object {
        const val METHOD_CHANNEL = "com.latentspace/speech"
        const val PERMISSION_REQUEST = 4207
        const val ERR_PERMISSION = "PERMISSION"
        const val ERR_NOTHING_HEARD = "NOTHING_HEARD"
        const val ERR_LANGUAGE = "LANGUAGE"
        const val ERR_UNAVAILABLE = "UNAVAILABLE"
        const val ERR_FAILED = "FAILED"
        const val ERR_CANCELLED = "CANCELLED"
    }

    private val mainHandler = Handler(Looper.getMainLooper())

    private var recognizer: SpeechRecognizer? = null
    private var listening: MethodChannel.Result? = null

    private var speech: TextToSpeech? = null
    private var isSpeechReady = false
    private val waitingForSpeech = mutableListOf<(Boolean) -> Unit>()
    private var speaking: MethodChannel.Result? = null

    /** Id of the last part of the current text, so that events of an earlier text are ignored. */
    private var lastPart = ""
    private var textCount = 0

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "canListen" -> result.success(canListen())
            "listen" -> listen(result)
            "finishListening" -> {
                recognizer?.stopListening()
                result.success(null)
            }
            "cancelListening" -> {
                endListening { it.error(ERR_CANCELLED, null, null) }
                result.success(null)
            }
            "canSpeak" -> withSpeech { result.success(it) }
            "speak" -> speak(call.argument<String>("text").orEmpty(), result)
            "stopSpeaking" -> {
                stopSpeaking()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    fun onPermissionResult(grantResults: IntArray) {
        if (listening == null) return
        if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
            startRecognizer()
        } else {
            endListening { it.error(ERR_PERMISSION, null, null) }
        }
    }

    /** Neither the microphone nor a voice may keep running behind another app. */
    fun onStop() {
        endListening { it.error(ERR_CANCELLED, null, null) }
        stopSpeaking()
    }

    fun dispose() {
        onStop()
        speech?.shutdown()
        speech = null
    }

    // Listening

    private fun canListen(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            SpeechRecognizer.isOnDeviceRecognitionAvailable(activity)

    private fun listen(result: MethodChannel.Result) {
        if (!canListen()) {
            result.error(ERR_UNAVAILABLE, null, null)
            return
        }
        endListening { it.error(ERR_CANCELLED, null, null) }
        stopSpeaking()
        listening = result
        if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            startRecognizer()
        } else {
            activity.requestPermissions(
                arrayOf(Manifest.permission.RECORD_AUDIO),
                PERMISSION_REQUEST,
            )
        }
    }

    private fun startRecognizer() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
            .putExtra(
                RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                RecognizerIntent.LANGUAGE_MODEL_FREE_FORM,
            )
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE, Locale.getDefault().toLanguageTag())
            .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
        recognizer = SpeechRecognizer.createOnDeviceSpeechRecognizer(activity).apply {
            setRecognitionListener(Listener(this))
            startListening(intent)
        }
    }

    /** Also releases the microphone. Does nothing when no request is open. */
    private fun endListening(answer: (MethodChannel.Result) -> Unit) {
        recognizer?.destroy()
        recognizer = null
        listening?.let {
            listening = null
            answer(it)
        }
    }

    private fun textOf(results: Bundle?): String =
        results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull().orEmpty()

    /** Events of a recognizer that was replaced or released are ignored. */
    private inner class Listener(private val source: SpeechRecognizer) : RecognitionListener {
        override fun onPartialResults(partialResults: Bundle?) {
            if (source !== recognizer) return
            val text = textOf(partialResults)
            if (text.isNotBlank()) channel.invokeMethod("heard", text)
        }

        override fun onResults(results: Bundle?) {
            if (source !== recognizer) return
            val text = textOf(results)
            endListening {
                if (text.isBlank()) it.error(ERR_NOTHING_HEARD, null, null) else it.success(text)
            }
        }

        override fun onError(error: Int) {
            if (source !== recognizer) return
            val code = when (error) {
                SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> ERR_PERMISSION
                SpeechRecognizer.ERROR_NO_MATCH,
                SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> ERR_NOTHING_HEARD
                SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED,
                SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE -> ERR_LANGUAGE
                else -> ERR_FAILED
            }
            endListening { it.error(code, null, error) }
        }

        override fun onReadyForSpeech(params: Bundle?) = Unit
        override fun onBeginningOfSpeech() = Unit
        override fun onRmsChanged(rmsdB: Float) = Unit
        override fun onBufferReceived(buffer: ByteArray?) = Unit
        override fun onEndOfSpeech() = Unit
        override fun onEvent(eventType: Int, params: Bundle?) = Unit
    }

    // Speaking

    /** Starts the speech engine on first use and reports whether it can speak offline. */
    private fun withSpeech(use: (Boolean) -> Unit) {
        if (isSpeechReady) {
            use(hasOfflineVoice())
            return
        }
        waitingForSpeech += use
        if (speech != null) return
        speech = TextToSpeech(activity) { status ->
            mainHandler.post {
                isSpeechReady = status == TextToSpeech.SUCCESS && speech != null
                if (isSpeechReady) speech?.setOnUtteranceProgressListener(Progress())
                val canSpeak = isSpeechReady && hasOfflineVoice()
                if (!isSpeechReady) {
                    speech?.shutdown()
                    speech = null
                }
                val waiting = waitingForSpeech.toList()
                waitingForSpeech.clear()
                waiting.forEach { it(canSpeak) }
            }
        }
    }

    /** Switches to an offline voice in the same language if the current one needs a network. */
    private fun hasOfflineVoice(): Boolean {
        val engine = speech ?: return false
        val current = engine.voice ?: return false
        if (!current.isNetworkConnectionRequired) return true
        val offline = engine.voices.orEmpty().firstOrNull {
            !it.isNetworkConnectionRequired &&
                it.locale.language == current.locale.language &&
                TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED !in it.features
        } ?: return false
        return engine.setVoice(offline) == TextToSpeech.SUCCESS
    }

    private fun speak(text: String, result: MethodChannel.Result) = withSpeech { canSpeak ->
        val engine = speech
        if (!canSpeak || engine == null) {
            result.error(ERR_UNAVAILABLE, null, null)
            return@withSpeech
        }
        stopSpeaking()
        val parts = splitForSpeech(text, TextToSpeech.getMaxSpeechInputLength())
        if (parts.isEmpty()) {
            result.success(null)
            return@withSpeech
        }
        speaking = result
        val prefix = "text${++textCount}"
        lastPart = "$prefix-${parts.lastIndex}"
        parts.forEachIndexed { index, part ->
            val queued = engine.speak(
                part,
                if (index == 0) TextToSpeech.QUEUE_FLUSH else TextToSpeech.QUEUE_ADD,
                null,
                "$prefix-$index",
            )
            if (queued != TextToSpeech.SUCCESS) {
                endSpeaking { it.error(ERR_FAILED, null, null) }
                engine.stop()
                return@withSpeech
            }
        }
    }

    private fun stopSpeaking() {
        // Answered first, so that a late event of this text finds no open request.
        val wasSpeaking = speaking != null
        endSpeaking { it.success(null) }
        if (wasSpeaking) speech?.stop()
    }

    private fun endSpeaking(answer: (MethodChannel.Result) -> Unit) {
        speaking?.let {
            speaking = null
            answer(it)
        }
    }

    /** Called on a thread of the speech engine. */
    private inner class Progress : UtteranceProgressListener() {
        override fun onStart(utteranceId: String?) = Unit

        override fun onDone(utteranceId: String?) {
            mainHandler.post {
                if (utteranceId == lastPart) endSpeaking { it.success(null) }
            }
        }

        /** Something else took over the voice. */
        override fun onStop(utteranceId: String?, interrupted: Boolean) = end(utteranceId) {
            it.success(null)
        }

        @Deprecated("Replaced by the overload with an error code", ReplaceWith(""))
        override fun onError(utteranceId: String?) = fail(utteranceId)

        override fun onError(utteranceId: String?, errorCode: Int) = fail(utteranceId)

        private fun fail(utteranceId: String?) = end(utteranceId) {
            it.error(ERR_FAILED, null, null)
        }

        /** Ends the current text when [utteranceId] is any part of it. */
        private fun end(utteranceId: String?, answer: (MethodChannel.Result) -> Unit) {
            mainHandler.post {
                if (utteranceId?.substringBefore('-') != lastPart.substringBefore('-')) return@post
                if (speaking == null) return@post
                endSpeaking(answer)
                speech?.stop()
            }
        }
    }
}

/** Splits at sentence ends where possible, because the engine refuses long texts. */
internal fun splitForSpeech(text: String, maxLength: Int): List<String> {
    val parts = mutableListOf<String>()
    var rest = text.trim()
    while (rest.length > maxLength) {
        val window = rest.substring(0, maxLength)
        val sentence = window.indexOfLast { it in ".!?\n" }
        val space = window.lastIndexOf(' ')
        val end = when {
            sentence > maxLength / 2 -> sentence + 1
            space > 0 -> space
            window.last().isHighSurrogate() -> maxLength - 1
            else -> maxLength
        }
        parts += rest.substring(0, end).trim()
        rest = rest.substring(end).trim()
    }
    if (rest.isNotEmpty()) parts += rest
    return parts
}
