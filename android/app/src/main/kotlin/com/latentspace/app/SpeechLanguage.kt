package com.latentspace.app

import android.content.Context
import android.os.Build
import android.speech.RecognitionSupport
import android.speech.RecognitionSupportCallback
import android.speech.SpeechRecognizer
import android.util.Log
import androidx.annotation.RequiresApi
import java.util.Locale

/**
 * Finds the language to listen in.
 *
 * Android offers offline recognition for few regions, for example English for the United States
 * but not for the Philippines. Another region of the same language is much better than nothing.
 */
@RequiresApi(Build.VERSION_CODES.S)
class SpeechLanguage(private val context: Context) {

    sealed interface Choice {
        /** Ready to use. */
        data class Installed(val tag: String) : Choice

        /** Android can download it. */
        data class Downloadable(val tag: String) : Choice

        data object Unsupported : Choice
    }

    private var installed: String? = null

    /** Kept, because releasing it could end the download it asked for. */
    private var downloader: SpeechRecognizer? = null

    fun find(use: (Choice) -> Unit) {
        val wanted = Locale.getDefault().toLanguageTag()
        installed?.let { return use(Choice.Installed(it)) }
        // Android 12 cannot tell, so the recognizer has to find out.
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return use(Choice.Installed(wanted))
        val recognizer = SpeechRecognizer.createOnDeviceSpeechRecognizer(context)
        recognizer.checkRecognitionSupport(
            speechIntent(wanted),
            context.mainExecutor,
            object : RecognitionSupportCallback {
                override fun onSupportResult(support: RecognitionSupport) {
                    recognizer.destroy()
                    val ready = closestLanguage(wanted, support.installedOnDeviceLanguages)
                    val possible = closestLanguage(
                        wanted,
                        support.supportedOnDeviceLanguages + support.pendingOnDeviceLanguages,
                    )
                    installed = ready
                    use(
                        when {
                            ready != null -> Choice.Installed(ready)
                            possible != null -> Choice.Downloadable(possible)
                            else -> Choice.Unsupported
                        },
                    )
                }

                override fun onError(error: Int) {
                    recognizer.destroy()
                    Log.w("SpeechLanguage", "The languages could not be checked: error=$error")
                    use(Choice.Installed(wanted))
                }
            },
        )
    }

    /** Asks Android to download the language. Android shows the progress itself. */
    fun download(tag: String) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        val recognizer = downloader
            ?: SpeechRecognizer.createOnDeviceSpeechRecognizer(context).also { downloader = it }
        recognizer.triggerModelDownload(speechIntent(tag))
    }

    fun dispose() {
        downloader?.destroy()
        downloader = null
    }
}

/** The wanted language, or else another region of it. The United States come first for English. */
internal fun closestLanguage(wanted: String, available: List<String>): String? {
    available.firstOrNull { it.equals(wanted, ignoreCase = true) }?.let { return it }
    val language = Locale.forLanguageTag(wanted).language
    val same = available.filter { Locale.forLanguageTag(it).language == language }
    return same.firstOrNull { it.equals("en-US", ignoreCase = true) } ?: same.firstOrNull()
}
