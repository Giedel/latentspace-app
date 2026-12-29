package com.latentspace.app

import android.util.Log
import java.io.File
import java.io.IOException

/**
 * How long one second of speech takes to make with a voice file on this device, in seconds.
 *
 * Kept beside the voice and not in the database, so that a restored backup does not bring the
 * speed of another device.
 */
internal object VoicePace {
    private const val TAG = "VoicePace"

    /** Raise it when an update makes voices faster or slower, so that they are measured again. */
    private const val VERSION = 1

    /**
     * The assistant writes its answer at the same time, which doubled the time on a slow phone.
     * Above this value a conversation would pause before every sentence.
     */
    private const val SLOWEST = 0.6f

    /** Null until it was measured. */
    fun keepsUp(voice: File): Boolean? {
        val file = fileFor(voice)
        if (!file.isFile) return null
        return try {
            file.readText().toFloatOrNull()?.let(::isFastEnough)
        } catch (error: IOException) {
            Log.w(TAG, "The speed could not be read", error)
            null
        }
    }

    fun save(voice: File, pace: Float): Boolean {
        try {
            fileFor(voice).writeText(pace.toString())
        } catch (error: IOException) {
            // It is measured again next time.
            Log.w(TAG, "The speed could not be saved", error)
        }
        return isFastEnough(pace)
    }

    /** For a voice that is removed. */
    fun nameFor(voice: String) = "$voice.pace$VERSION"

    private fun fileFor(voice: File) = File(voice.parentFile, nameFor(voice.name))

    private fun isFastEnough(pace: Float) = pace <= SLOWEST
}
