package com.latentspace.app

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Speech input that never leaves the device.
 *
 * Only Android's on-device recognizer is used. When the device has none, the feature is reported
 * as unavailable.
 *
 * "listen" answers when it is finished, so the caller needs no further events. The words heard so
 * far arrive through the "heard" call. Everything here runs on the main thread.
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

    private var recognizer: SpeechRecognizer? = null
    private var listening: MethodChannel.Result? = null

    private var language: SpeechLanguage? = null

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
            else -> result.notImplemented()
        }
    }

    fun onPermissionResult(grantResults: IntArray) {
        val isGranted = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
        if (listening == null) return
        if (isGranted) startRecognizer() else endListening { it.error(ERR_PERMISSION, null, null) }
    }

    /** The microphone may not keep running behind another app. */
    fun onStop() = endListening { it.error(ERR_CANCELLED, null, null) }

    fun dispose() {
        onStop()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) language?.dispose()
    }

    private fun canListen(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            SpeechRecognizer.isOnDeviceRecognitionAvailable(activity)

    private fun listen(result: MethodChannel.Result) {
        if (!canListen()) {
            result.error(ERR_UNAVAILABLE, null, null)
            return
        }
        endListening { it.error(ERR_CANCELLED, null, null) }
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
}

internal fun speechIntent(language: String): Intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
    .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
    .putExtra(RecognizerIntent.EXTRA_LANGUAGE, language)
    .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)

internal fun textOf(results: Bundle?): String =
    results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull().orEmpty()
