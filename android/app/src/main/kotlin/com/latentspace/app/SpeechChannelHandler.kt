package com.latentspace.app

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.util.Log
import androidx.annotation.ChecksSdkIntAtLeast
import androidx.annotation.RequiresApi
import io.flutter.FlutterInjector
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException

/**
 * Speech input and output that never leave the device.
 *
 * Listening uses only Android's on-device recognizer, and speaking only voices that need no
 * network: one that the user downloaded, or else Android's. When the device has neither, the
 * feature is reported as unavailable.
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
        const val ERR_LANGUAGE_DOWNLOAD = "LANGUAGE_DOWNLOAD"
        const val ERR_UNAVAILABLE = "UNAVAILABLE"
        const val ERR_FAILED = "FAILED"
        const val ERR_CANCELLED = "CANCELLED"
    }

    private val mainHandler = Handler(Looper.getMainLooper())

    private var recognizer: SpeechRecognizer? = null
    private var listening: MethodChannel.Result? = null

    private var language: SpeechLanguage? = null

    private var conversation: ConversationAudio? = null
    private var conversationRequest: MethodChannel.Result? = null
    private var hasChosenVoice = false

    private var speech: TextToSpeech? = null
    private var isSpeechReady = false
    private val waitingForSpeech = mutableListOf<(Boolean) -> Unit>()
    private var speaking: MethodChannel.Result? = null

    private var naturalVoice: NaturalVoice? = null
    private var sample: MediaPlayer? = null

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
            "downloadLanguage" -> downloadLanguage(result)
            "startConversation" -> startConversation(chosenVoice(call) != null, result)
            "stopConversation" -> {
                stopConversation()
                result.success(null)
            }
            "canSpeak" -> if (chosenVoice(call) != null) result.success(true) else withSpeech(result::success)
            "speak" -> speak(
                call.argument<String>("text").orEmpty(),
                chosenVoice(call),
                call.argument<Boolean>("evenIfSlow") ?: false,
                result,
            )
            "keepsUp" -> keepsUp(chosenVoice(call), result)
            "canUseNaturalVoices" -> result.success(canUseNaturalVoices())
            "playSample" -> playSample(call.argument<String>("asset").orEmpty(), result)
            "stopSpeaking" -> {
                stopSpeaking()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    fun onPermissionResult(grantResults: IntArray) {
        val isGranted = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
        if (listening != null) {
            if (isGranted) startRecognizer() else endListening { it.error(ERR_PERMISSION, null, null) }
        }
        conversationRequest?.let {
            conversationRequest = null
            if (isGranted) openConversation(it) else it.error(ERR_PERMISSION, null, null)
        }
    }

    /** Neither the microphone nor a voice may keep running behind another app. */
    fun onStop() {
        if (conversation != null) onConversationEnded(ERR_CANCELLED) else stopConversation()
        endListening { it.error(ERR_CANCELLED, null, null) }
        stopSpeaking()
        if (canUseNaturalVoices()) naturalVoice?.release()
    }

    fun dispose() {
        onStop()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) language?.dispose()
        if (canUseNaturalVoices()) naturalVoice?.dispose()
        naturalVoice = null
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
        stopConversation()
        stopSpeaking()
        listening = result
        if (mayRecord()) startRecognizer() else askToRecord()
    }

    private fun mayRecord(): Boolean =
        activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
            PackageManager.PERMISSION_GRANTED

    private fun askToRecord() = activity.requestPermissions(
        arrayOf(Manifest.permission.RECORD_AUDIO),
        PERMISSION_REQUEST,
    )

    private fun startRecognizer() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        val request = listening
        findLanguage({ code -> if (listening === request) endListening { it.error(code, null, null) } }) { tag ->
            // Cancelled in the meantime.
            if (listening == null || listening !== request) return@findLanguage
            recognizer = SpeechRecognizer.createOnDeviceSpeechRecognizer(activity).apply {
                setRecognitionListener(Listener(this))
                startListening(speechIntent(tag))
            }
        }
    }

    @RequiresApi(Build.VERSION_CODES.S)
    private fun languages(): SpeechLanguage =
        language ?: SpeechLanguage(activity).also { language = it }

    @RequiresApi(Build.VERSION_CODES.S)
    private fun findLanguage(fail: (code: String) -> Unit, use: (tag: String) -> Unit) =
        languages().find {
            when (it) {
                is SpeechLanguage.Choice.Installed -> use(it.tag)
                is SpeechLanguage.Choice.Downloadable -> fail(ERR_LANGUAGE_DOWNLOAD)
                SpeechLanguage.Choice.Unsupported -> fail(ERR_LANGUAGE)
            }
        }

    private fun downloadLanguage(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            result.error(ERR_UNAVAILABLE, null, null)
            return
        }
        languages().find {
            when (it) {
                is SpeechLanguage.Choice.Downloadable -> {
                    languages().download(it.tag)
                    result.success(null)
                }
                is SpeechLanguage.Choice.Installed -> result.success(null)
                SpeechLanguage.Choice.Unsupported -> result.error(ERR_LANGUAGE, null, null)
            }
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

    // Conversation

    /** Answers whether the user can be heard while a text is being read. */
    private fun startConversation(hasVoice: Boolean, result: MethodChannel.Result) {
        if (!canListen()) {
            result.error(ERR_UNAVAILABLE, null, null)
            return
        }
        endListening { it.error(ERR_CANCELLED, null, null) }
        stopConversation()
        hasChosenVoice = hasVoice
        if (mayRecord()) {
            openConversation(result)
        } else {
            conversationRequest = result
            askToRecord()
        }
    }

    private fun openConversation(result: MethodChannel.Result) {
        conversationRequest = result
        withSpeech { canSpeak ->
            // Null when the app was left in the meantime.
            if (conversationRequest !== result) return@withSpeech
            val hasVoice = canSpeak || hasChosenVoice
            if (!hasVoice || Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
                conversationRequest = null
                result.error(ERR_UNAVAILABLE, null, null)
                return@withSpeech
            }
            findLanguage({ code ->
                if (conversationRequest === result) {
                    conversationRequest = null
                    result.error(code, null, null)
                }
            }) { tag ->
                if (conversationRequest === result) {
                    conversationRequest = null
                    openConversation(result, tag)
                }
            }
        }
    }

    @RequiresApi(Build.VERSION_CODES.S)
    private fun openConversation(result: MethodChannel.Result, language: String) {
        val audio = ConversationAudio(
            activity,
            language,
            onHeard = { text, isFinal ->
                channel.invokeMethod("conversationHeard", mapOf("text" to text, "isFinal" to isFinal))
            },
            onInterruptible = { channel.invokeMethod("conversationInterruptible", it) },
            onEnded = ::onConversationEnded,
        )
        conversation = audio
        // The echo canceller only knows about sound that is played as part of a call.
        speech?.setAudioAttributes(voiceOf(AudioAttributes.USAGE_VOICE_COMMUNICATION))
        result.success(audio.start())
    }

    private fun onConversationEnded(code: String) {
        stopConversation()
        channel.invokeMethod("conversationEnded", code)
    }

    private fun stopConversation() {
        conversationRequest?.error(ERR_CANCELLED, null, null)
        conversationRequest = null
        val audio = conversation ?: return
        conversation = null
        audio.stop()
        speech?.setAudioAttributes(voiceOf(AudioAttributes.USAGE_MEDIA))
    }

    private fun voiceOf(usage: Int) = AudioAttributes.Builder()
        .setUsage(usage)
        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
        .build()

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

    private class ChosenVoice(val file: File, val id: String)

    @ChecksSdkIntAtLeast(api = Build.VERSION_CODES.P)
    private fun canUseNaturalVoices() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.P

    /** Null when Android's voice is to be used. */
    private fun chosenVoice(call: MethodCall): ChosenVoice? {
        if (!canUseNaturalVoices()) return null
        val file = VoiceFiles.installed(activity, call.argument<String>("voiceFile")) ?: return null
        return ChosenVoice(file, call.argument<String>("voiceId") ?: return null)
    }

    /** Measured once for each voice file, which takes a few seconds on a slow phone. */
    private fun keepsUp(voice: ChosenVoice?, result: MethodChannel.Result) {
        if (voice == null || !canUseNaturalVoices()) {
            result.error(ERR_UNAVAILABLE, null, null)
            return
        }
        VoicePace.keepsUp(voice.file)?.let {
            result.success(it)
            return
        }
        naturalVoice().measure(voice.file, voice.id) { pace ->
            if (pace == null) {
                result.error(ERR_FAILED, null, null)
            } else {
                result.success(VoicePace.save(voice.file, pace))
            }
        }
    }

    /** A slow [voice] is used only when the user wants that, or when Android has none. */
    private fun speak(text: String, voice: ChosenVoice?, evenIfSlow: Boolean, result: MethodChannel.Result) {
        if (voice == null || !canUseNaturalVoices()) {
            speakWithAndroid(text, result)
        } else if (evenIfSlow || VoicePace.keepsUp(voice.file) != false) {
            speakNaturally(text, voice, result)
        } else {
            withSpeech { canSpeak ->
                if (canSpeak) speakWithAndroid(text, result) else speakNaturally(text, voice, result)
            }
        }
    }

    @RequiresApi(Build.VERSION_CODES.P)
    private fun naturalVoice() =
        naturalVoice ?: NaturalVoice(activity.applicationContext).also { naturalVoice = it }

    @RequiresApi(Build.VERSION_CODES.P)
    private fun speakNaturally(text: String, voice: ChosenVoice, result: MethodChannel.Result) {
        stopSpeaking()
        if (text.isBlank()) {
            result.success(null)
            return
        }
        speaking = result
        conversation?.setSpeaking(true)
        val usage = if (conversation == null) {
            AudioAttributes.USAGE_MEDIA
        } else {
            AudioAttributes.USAGE_VOICE_COMMUNICATION
        }
        naturalVoice().speak(voice.file, voice.id, text, usage) { outcome ->
            if (speaking !== result) return@speak
            when (outcome) {
                NaturalVoice.Outcome.FINISHED -> endSpeaking { it.success(null) }
                NaturalVoice.Outcome.BROKE_OFF -> endSpeaking { it.error(ERR_FAILED, null, null) }
                NaturalVoice.Outcome.NOT_STARTED -> {
                    speaking = null
                    conversation?.setSpeaking(false)
                    speakWithAndroid(text, result)
                }
            }
        }
    }

    /** Plays a short recording that comes with the app, so a voice can be heard before a download. */
    private fun playSample(asset: String, result: MethodChannel.Result) {
        stopSpeaking()
        val player = MediaPlayer()
        speaking = result
        sample = player
        val finish = { answer: (MethodChannel.Result) -> Unit ->
            if (sample === player) {
                sample = null
                player.release()
                endSpeaking(answer)
            }
        }
        try {
            val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset(asset)
            activity.assets.openFd(key).use { player.setDataSource(it) }
            player.setAudioAttributes(voiceOf(AudioAttributes.USAGE_MEDIA))
            player.setOnPreparedListener { it.start() }
            player.setOnCompletionListener { finish { it.success(null) } }
            player.setOnErrorListener { _, _, _ ->
                finish { it.error(ERR_FAILED, null, null) }
                true
            }
            player.prepareAsync()
        } catch (error: IOException) {
            Log.w("SpeechChannelHandler", "The sample could not be played", error)
            finish { it.error(ERR_FAILED, null, null) }
        }
    }

    private fun speakWithAndroid(text: String, result: MethodChannel.Result) = withSpeech { canSpeak ->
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
        conversation?.setSpeaking(true)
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
        if (!wasSpeaking) return
        speech?.stop()
        if (canUseNaturalVoices()) naturalVoice?.stop()
        sample?.release()
        sample = null
    }

    private fun endSpeaking(answer: (MethodChannel.Result) -> Unit) {
        speaking?.let {
            speaking = null
            conversation?.setSpeaking(false)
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

internal fun speechIntent(language: String): Intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
    .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
    .putExtra(RecognizerIntent.EXTRA_LANGUAGE, language)
    .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)

internal fun textOf(results: Bundle?): String =
    results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull().orEmpty()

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
