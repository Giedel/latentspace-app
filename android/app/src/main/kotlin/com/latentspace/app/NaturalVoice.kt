package com.latentspace.app

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.os.SystemClock
import android.util.Log
import androidx.annotation.RequiresApi
import com.google.mediapipe.tasks.audio.texttospeech.AudioChunk
import com.google.mediapipe.tasks.audio.texttospeech.SynthesisOptions
import com.google.mediapipe.tasks.audio.texttospeech.TextToSpeech
import com.google.mediapipe.tasks.audio.texttospeech.TextToSpeechOptions
import com.google.mediapipe.tasks.audio.texttospeech.TtsStream
import com.google.mediapipe.tasks.core.BaseOptions
import java.io.File
import java.util.concurrent.Executors

/**
 * Reads texts with a downloaded voice, made on the device.
 *
 * Sound is played while the rest is still being made. A slow phone gets a head start that is just
 * long enough to have no gaps. The voice is made on one background thread;
 * the public functions and the answers belong to the main thread. The model is released when it
 * was not used for a while, because the assistant's own model needs most of the memory.
 */
@RequiresApi(Build.VERSION_CODES.P)
class NaturalVoice(private val context: Context) {

    enum class Outcome {
        FINISHED,

        /** Nothing was heard, so another voice can still read the text. */
        NOT_STARTED,
        BROKE_OFF,
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor { work ->
        Thread {
            // The threads of the engine inherit this. A late sound is worse than a late frame.
            Process.setThreadPriority(Process.THREAD_PRIORITY_DISPLAY)
            FastCores.useForThisThread()
            work.run()
        }
    }
    private val releaseWhenIdle = Runnable { release() }

    private var current: Reading? = null

    // Only used by the worker.
    private var engine: TextToSpeech? = null
    private var engineFile: File? = null

    fun speak(file: File, voiceId: String, text: String, usage: Int, onEnd: (Outcome) -> Unit) {
        stop()
        mainHandler.removeCallbacks(releaseWhenIdle)
        val reading = Reading(usage)
        current = reading
        worker.execute {
            val outcome = try {
                reading.run(load(file), voiceId, text)
            } catch (error: Exception) {
                Log.w(TAG, "The voice failed", error)
                reading.outcomeOfFailure()
            } catch (error: LinkageError) {
                Log.w(TAG, "The voice cannot run on this device", error)
                Outcome.NOT_STARTED
            }
            mainHandler.post {
                if (current !== reading) return@post
                current = null
                mainHandler.postDelayed(releaseWhenIdle, IDLE_MILLIS)
                onEnd(outcome)
            }
        }
    }

    /**
     * How long one second of speech takes to make, in seconds. Null when the voice failed. Nothing
     * is played.
     */
    fun measure(file: File, voiceId: String, onEnd: (Float?) -> Unit) {
        mainHandler.removeCallbacks(releaseWhenIdle)
        worker.execute {
            val pace = try {
                val engine = load(file)
                // The first text also prepares the engine. Later, other work can only make it
                // look slower than it is.
                List(MEASUREMENTS) { measureOnce(engine, voiceId) }.min()
            } catch (error: Exception) {
                Log.w(TAG, "The voice could not be measured", error)
                null
            } catch (error: LinkageError) {
                Log.w(TAG, "The voice cannot run on this device", error)
                null
            }
            Log.i(TAG, "$voiceId: one second of speech takes $pace s")
            mainHandler.post {
                if (current == null) mainHandler.postDelayed(releaseWhenIdle, IDLE_MILLIS)
                onEnd(pace)
            }
        }
    }

    private fun measureOnce(engine: TextToSpeech, voiceId: String): Float {
        val started = SystemClock.elapsedRealtime()
        var millis = 0f
        engine.openStream(MEASURED_TEXT, SynthesisOptions(voiceId = voiceId), finishInput = true).use {
            while (true) {
                val chunk = it.readNext() ?: break
                if (chunk.samples.isNotEmpty()) millis += chunk.samples.size * 1000f / chunk.sampleRateHz
                if (chunk.isFinal) break
            }
        }
        check(millis > 0) { "The voice made no sound" }
        return (SystemClock.elapsedRealtime() - started) / millis
    }

    /** Silent at once. The answer of the stopped text is dropped. */
    fun stop() {
        current?.stop()
        current = null
    }

    fun release() {
        stop()
        mainHandler.removeCallbacks(releaseWhenIdle)
        worker.execute(::unload)
    }

    fun dispose() {
        release()
        worker.shutdown()
    }

    private fun load(file: File): TextToSpeech {
        engine?.let { if (engineFile == file) return it }
        unload()
        val started = SystemClock.elapsedRealtime()
        return TextToSpeech.create(
            TextToSpeechOptions(
                baseOptions = BaseOptions.builder().setModelAssetPath(file.absolutePath).build(),
                cacheDir = context.cacheDir.absolutePath,
            ),
        ).also {
            engine = it
            engineFile = file
            Log.i(TAG, "Loaded in ${SystemClock.elapsedRealtime() - started} ms")
        }
    }

    private fun unload() {
        engine?.close()
        engine = null
        engineFile = null
    }

    /** One text. [stop] comes from the main thread while [run] is at work. */
    private class Reading(private val usage: Int) {
        private val lock = Any()
        private var isStopped = false
        private var stream: TtsStream? = null
        private var track: AudioTrack? = null

        fun outcomeOfFailure(): Outcome =
            synchronized(lock) { if (track == null) Outcome.NOT_STARTED else Outcome.BROKE_OFF }

        fun run(engine: TextToSpeech, voiceId: String, text: String): Outcome {
            val started = SystemClock.elapsedRealtime()
            var firstSound = 0L
            var making = 0L
            // The first piece takes longer, so the speed is measured from the second one on.
            var firstMaking = 0L
            var firstFrames = 0
            var frames = 0
            var rate = 0
            try {
                val source = synchronized(lock) {
                    if (isStopped) return Outcome.FINISHED
                    // Without finishInput it would wait for more text.
                    engine.openStream(text, SynthesisOptions(voiceId = voiceId), finishInput = true)
                        .also { stream = it }
                }
                while (true) {
                    val asked = SystemClock.elapsedRealtime()
                    val chunk: AudioChunk = source.readNext() ?: break
                    making += SystemClock.elapsedRealtime() - asked
                    if (chunk.samples.isNotEmpty()) {
                        rate = chunk.sampleRateHz
                        val output = synchronized(lock) {
                            if (isStopped) return Outcome.FINISHED
                            track ?: open(rate).also {
                                track = it
                            }
                        }
                        // Fills the buffer without a sound until it is started.
                        frames += play(output, chunk.samples)
                        if (firstFrames == 0) {
                            firstMaking = making
                            firstFrames = frames
                        }
                        val isReady = firstSound == 0L && isEnough(
                            ready = frames * 1000L / rate,
                            expected = text.length * MILLIS_PER_CHARACTER,
                            pace = (making - firstMaking).toFloat() * rate /
                                ((frames - firstFrames).coerceAtLeast(1) * 1000L),
                        )
                        if (isReady) {
                            if (!start(frames)) return Outcome.FINISHED
                            firstSound = SystemClock.elapsedRealtime() - started
                        }
                    }
                    if (chunk.isFinal || synchronized(lock) { isStopped }) break
                }
                if (frames == 0) return Outcome.NOT_STARTED
                if (firstSound == 0L) {
                    if (!start(frames)) return Outcome.FINISHED
                    firstSound = SystemClock.elapsedRealtime() - started
                }
                // Shows whether a device keeps up, without the text. Read before the end, which
                // Android counts as a gap too.
                val gaps = synchronized(lock) { if (isStopped) 0 else track?.underrunCount ?: 0 }
                Log.i(
                    TAG,
                    "$voiceId: first sound after $firstSound ms, ${frames * 1000L / rate} ms made in " +
                        "$making ms, $gaps gaps",
                )
                waitUntilHeard(frames, rate)
                return Outcome.FINISHED
            } finally {
                synchronized(lock) {
                    stream?.close()
                    stream = null
                    track?.release()
                    // Kept as a mark that something was heard.
                    isStopped = true
                }
            }
        }

        fun stop() = synchronized(lock) {
            if (isStopped) return@synchronized
            isStopped = true
            stream?.cancel()
            track?.run {
                pause()
                flush()
            }
        }

        /**
         * Lets the [buffered] frames be heard. False when the text was stopped before.
         *
         * Android would otherwise stay silent until the whole buffer is full.
         */
        private fun start(buffered: Int): Boolean = synchronized(lock) {
            if (isStopped) return false
            track?.run {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    setStartThresholdInFrames(buffered.coerceIn(1, bufferSizeInFrames))
                } else {
                    setBufferSizeInFrames(buffered)
                }
                play()
            }
            true
        }

        /**
         * Whether the rest is made in time when the sound starts now.
         *
         * [ready] and [expected] are milliseconds of sound. [pace] is how long one second of this
         * text takes to make, because other work can slow the phone down at any time.
         */
        private fun isEnough(ready: Long, expected: Int, pace: Float): Boolean {
            if (ready < SMALLEST_HEAD_START_MILLIS) return false
            if (ready >= LARGEST_HEAD_START_MILLIS) return true
            return ready >= (expected - ready) * (pace * PACE_MARGIN - 1)
        }

        private fun open(rate: Int) = AudioTrack.Builder()
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(usage)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build(),
            )
            .setAudioFormat(
                AudioFormat.Builder()
                    .setEncoding(AudioFormat.ENCODING_PCM_FLOAT)
                    .setSampleRate(rate)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                    .build(),
            )
            .setBufferSizeInBytes(rate * Float.SIZE_BYTES * BUFFER_MILLIS / 1000)
            .setTransferMode(AudioTrack.MODE_STREAM)
            .build()

        /** Waits while the buffer is full. Ends early when stopped. */
        private fun play(output: AudioTrack, samples: FloatArray): Int {
            var written = 0
            while (written < samples.size) {
                val count = output.write(
                    samples,
                    written,
                    samples.size - written,
                    AudioTrack.WRITE_BLOCKING,
                )
                check(count >= 0) { "The sound could not be played: $count" }
                if (count == 0) break
                written += count
            }
            return written
        }

        private fun waitUntilHeard(frames: Int, rate: Int) {
            val output = synchronized(lock) { if (isStopped) null else track?.also { it.stop() } } ?: return
            val waiting = (frames - output.playbackHeadPosition) * 1000L / rate
            val end = SystemClock.elapsedRealtime() + waiting + LATENCY_MILLIS
            while (SystemClock.elapsedRealtime() < end) {
                if (synchronized(lock) { isStopped } || output.playbackHeadPosition >= frames) return
                Thread.sleep(POLL_MILLIS)
            }
        }
    }

    private companion object {
        const val TAG = "NaturalVoice"
        const val IDLE_MILLIS = 60_000L
        const val BUFFER_MILLIS = 10_000

        const val MEASUREMENTS = 2
        const val MEASURED_TEXT = "The light bends, and comes back to your eyes."

        /** Enough to measure the speed. */
        const val SMALLEST_HEAD_START_MILLIS = 700

        /** Well below the buffer, which would block when it is full. */
        const val LARGEST_HEAD_START_MILLIS = 5_000
        const val MILLIS_PER_CHARACTER = 75

        const val PACE_MARGIN = 1.1f
        const val LATENCY_MILLIS = 600
        const val POLL_MILLIS = 20L
    }
}
