package com.latentspace.app

import android.annotation.SuppressLint
import android.app.Activity
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFocusRequest
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.MediaRecorder
import android.media.audiofx.AcousticEchoCanceler
import android.media.audiofx.NoiseSuppressor
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.util.Log
import android.view.WindowManager
import androidx.annotation.RequiresApi
import java.io.IOException
import kotlin.concurrent.thread

/**
 * Listens for as long as a voice conversation lasts, on the device only.
 *
 * From Android 13 the app records the microphone itself, with the echo of its own voice removed,
 * and hands the sound to the recognizer. The user can then be heard while a text is being read.
 * Where that does not work, listening pauses while a text is being read.
 *
 * Everything but the recording thread runs on the main thread. No sound is stored.
 */
@RequiresApi(Build.VERSION_CODES.S)
class ConversationAudio(
    private val activity: Activity,
    private val language: String,
    private val onHeard: (text: String, isFinal: Boolean) -> Unit,
    private val onInterruptible: (Boolean) -> Unit,
    private val onEnded: (code: String) -> Unit,
) {
    private companion object {
        const val TAG = "ConversationAudio"
        const val SAMPLE_RATE = 16_000

        /** Shorter sessions that hear nothing are a sign that the recognizer cannot work. */
        const val SHORTEST_SESSION_MS = 1_000L
        const val FAILURES_BEFORE_PAUSING = 2
        const val FAILURES_BEFORE_ENDING = 6
        const val RESTART_DELAY_MS = 150L
    }

    private val handler = Handler(Looper.getMainLooper())
    private val audio = activity.getSystemService(AudioManager::class.java)
    private val focus = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
        .setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                .build(),
        )
        // For example a phone call.
        .setOnAudioFocusChangeListener(
            { if (it == AudioManager.AUDIOFOCUS_LOSS || it == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT) end(SpeechChannelHandler.ERR_CANCELLED) },
            handler,
        )
        .build()

    private var isRunning = false
    private var isSpeaking = false
    private var failures = 0
    private var recognizer: SpeechRecognizer? = null
    private var openedAt = 0L

    @Volatile private var microphone: AudioRecord? = null
    private var readEnd: ParcelFileDescriptor? = null

    @Volatile private var toRecognizer: ParcelFileDescriptor.AutoCloseOutputStream? = null

    private val open = Runnable { openRecognizer() }

    /** Returns whether the user can be heard while a text is being read. */
    fun start(): Boolean {
        isRunning = true
        activity.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        audio.requestAudioFocus(focus)
        audio.mode = AudioManager.MODE_IN_COMMUNICATION
        useLoudspeaker()
        val hears = Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && openMicrophone()
        openRecognizer()
        return hears
    }

    fun stop() {
        if (!isRunning) return
        isRunning = false
        handler.removeCallbacks(open)
        closeRecognizer()
        closeMicrophone()
        audio.clearCommunicationDevice()
        audio.mode = AudioManager.MODE_NORMAL
        audio.abandonAudioFocusRequest(focus)
        activity.window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }

    /** Without echo cancelling the recognizer would hear the app's own voice. */
    fun setSpeaking(value: Boolean) {
        isSpeaking = value
        if (!isRunning || microphone != null) return
        handler.removeCallbacks(open)
        if (value) closeRecognizer() else handler.postDelayed(open, RESTART_DELAY_MS)
    }

    /** In call mode the sound would come out of the earpiece. A headset is left alone. */
    private fun useLoudspeaker() {
        val devices = audio.availableCommunicationDevices
        val hasHeadset = devices.any {
            it.type != AudioDeviceInfo.TYPE_BUILTIN_SPEAKER &&
                it.type != AudioDeviceInfo.TYPE_BUILTIN_EARPIECE &&
                it.type != AudioDeviceInfo.TYPE_TELEPHONY
        }
        if (hasHeadset) return
        devices.firstOrNull { it.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER }
            ?.let(audio::setCommunicationDevice)
    }

    // The microphone

    @SuppressLint("MissingPermission") // SpeechChannelHandler asks before it starts this.
    private fun openMicrophone(): Boolean {
        if (!AcousticEchoCanceler.isAvailable()) return false
        val smallest = AudioRecord.getMinBufferSize(
            SAMPLE_RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT,
        )
        if (smallest <= 0) return false
        val record = try {
            AudioRecord(
                MediaRecorder.AudioSource.VOICE_COMMUNICATION,
                SAMPLE_RATE,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
                smallest * 4,
            )
        } catch (error: RuntimeException) {
            Log.w(TAG, "The microphone could not be opened", error)
            return false
        }
        val canceller =
            if (record.state == AudioRecord.STATE_INITIALIZED) AcousticEchoCanceler.create(record.audioSessionId) else null
        if (canceller == null) {
            record.release()
            return false
        }
        canceller.enabled = true
        val suppressor =
            if (NoiseSuppressor.isAvailable()) NoiseSuppressor.create(record.audioSessionId) else null
        suppressor?.enabled = true
        record.startRecording()
        microphone = record
        thread(name = "conversation-microphone", isDaemon = true) {
            // A tenth of a second at a time.
            val sound = ByteArray(SAMPLE_RATE / 10 * 2)
            while (microphone === record) {
                val count = record.read(sound, 0, sound.size)
                if (count < 0) break
                val target = toRecognizer ?: continue
                try {
                    target.write(sound, 0, count)
                } catch (_: IOException) {
                    // This session is over. The next one brings a new pipe.
                    if (toRecognizer === target) toRecognizer = null
                }
            }
            canceller.release()
            suppressor?.release()
            record.release()
        }
        return true
    }

    private fun closeMicrophone() {
        val record = microphone ?: return
        // The recording thread sees this, ends and releases everything.
        microphone = null
        runCatching { record.stop() }
    }

    // The recognizer

    private fun openRecognizer() {
        closeRecognizer()
        if (!isRunning || (isSpeaking && microphone == null)) return
        val intent = speechIntent(language)
        if (microphone != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val (read, write) = ParcelFileDescriptor.createPipe()
            readEnd = read
            toRecognizer = ParcelFileDescriptor.AutoCloseOutputStream(write)
            intent.putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE, read)
                .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_CHANNEL_COUNT, 1)
                .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_ENCODING, AudioFormat.ENCODING_PCM_16BIT)
                .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_SAMPLING_RATE, SAMPLE_RATE)
                // One session for many utterances, so that nothing is missed between them.
                .putExtra(RecognizerIntent.EXTRA_SEGMENTED_SESSION, RecognizerIntent.EXTRA_AUDIO_SOURCE)
        }
        openedAt = SystemClock.elapsedRealtime()
        recognizer = SpeechRecognizer.createOnDeviceSpeechRecognizer(activity).apply {
            setRecognitionListener(Listener(this))
            startListening(intent)
        }
    }

    private fun closeRecognizer() {
        recognizer?.destroy()
        recognizer = null
        // The read end first: it wakes a recording thread that waits for room in the pipe.
        runCatching { readEnd?.close() }
        readEnd = null
        val target = toRecognizer
        toRecognizer = null
        runCatching { target?.close() }
    }

    private fun reopen() {
        closeRecognizer()
        handler.removeCallbacks(open)
        handler.postDelayed(open, RESTART_DELAY_MS)
    }

    private fun failed(error: Int) {
        failures++
        Log.w(TAG, "Listening failed: error=$error count=$failures ownMicrophone=${microphone != null}")
        if (failures >= FAILURES_BEFORE_ENDING) {
            end(SpeechChannelHandler.ERR_FAILED)
            return
        }
        if (failures == FAILURES_BEFORE_PAUSING && microphone != null) {
            // This recognizer does not take sound from the app. Let it record by itself.
            closeMicrophone()
            onInterruptible(false)
        }
        reopen()
    }

    private fun end(code: String) {
        if (isRunning) onEnded(code)
    }

    /** Events of a recognizer that was replaced or released are ignored. */
    private inner class Listener(private val source: SpeechRecognizer) : RecognitionListener {
        private fun heard(results: Bundle?, isFinal: Boolean) {
            val text = textOf(results)
            if (text.isBlank()) return
            failures = 0
            onHeard(text, isFinal)
        }

        override fun onPartialResults(partialResults: Bundle?) {
            if (source === recognizer) heard(partialResults, false)
        }

        override fun onSegmentResults(segmentResults: Bundle) {
            if (source === recognizer) heard(segmentResults, true)
        }

        override fun onEndOfSegmentedSession() {
            if (source === recognizer) reopen()
        }

        override fun onResults(results: Bundle?) {
            if (source !== recognizer) return
            heard(results, true)
            // Hearing something can end the conversation.
            if (source === recognizer) reopen()
        }

        override fun onError(error: Int) {
            if (source !== recognizer) return
            when (error) {
                SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> end(SpeechChannelHandler.ERR_PERMISSION)
                SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED,
                SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE -> end(SpeechChannelHandler.ERR_LANGUAGE)
                SpeechRecognizer.ERROR_NO_MATCH,
                SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> {
                    // Silence is normal in a conversation.
                    val lasted = SystemClock.elapsedRealtime() - openedAt
                    if (lasted < SHORTEST_SESSION_MS) failed(error) else reopen()
                }
                else -> failed(error)
            }
        }

        override fun onReadyForSpeech(params: Bundle?) = Unit
        override fun onBeginningOfSpeech() = Unit
        override fun onRmsChanged(rmsdB: Float) = Unit
        override fun onBufferReceived(buffer: ByteArray?) = Unit
        override fun onEndOfSpeech() = Unit
        override fun onEvent(eventType: Int, params: Bundle?) = Unit
    }
}
