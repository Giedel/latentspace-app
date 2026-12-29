package com.latentspace.app

import android.os.Process
import android.util.Log
import java.io.File
import java.io.IOException
import java.util.concurrent.TimeUnit

/** The fastest cores of a device that mixes fast and slow ones, as most phones do. */
object FastCores {
    private const val TAG = "FastCores"
    private const val FEWEST = 2
    private const val LONGEST_WAIT_MILLIS = 1_000L

    /**
     * Keeps this thread, and the threads that it starts later, on the fastest cores.
     *
     * Work that is shared by all cores waits for the slowest one. Without this, a natural voice
     * needed about 1.3 seconds for a second of speech on a phone with two fast cores, and 1.0 with
     * it. Android has no function for this, so its `taskset` command is used. If that fails, the
     * thread runs as before.
     */
    fun useForThisThread() {
        val fast = choose(speeds()) ?: return
        val mask = fast.fold(0L) { mask, core -> mask or (1L shl core) }.toString(16)
        try {
            val command = ProcessBuilder("taskset", "-p", mask, Process.myTid().toString())
                .redirectErrorStream(true)
                .start()
            val isDone = command.waitFor(LONGEST_WAIT_MILLIS, TimeUnit.MILLISECONDS)
            if (!isDone) command.destroy()
            if (!isDone || command.exitValue() != 0) Log.w(TAG, "The fast cores could not be chosen")
        } catch (error: IOException) {
            Log.w(TAG, "The fast cores could not be chosen", error)
        }
    }

    /** At least two cores, or null when the speeds are unknown or it would be all of them. */
    internal fun choose(speeds: List<Long?>): List<Int>? {
        if (speeds.any { it == null }) return null
        val fast = mutableListOf<Int>()
        for (speed in speeds.filterNotNull().distinct().sortedDescending()) {
            if (fast.size >= FEWEST) break
            speeds.forEachIndexed { core, own -> if (own == speed) fast += core }
        }
        return fast.takeIf { it.size in FEWEST until speeds.size }
    }

    private fun speeds(): List<Long?> = List(Runtime.getRuntime().availableProcessors()) { core ->
        try {
            File("/sys/devices/system/cpu/cpu$core/cpufreq/cpuinfo_max_freq").readText().trim().toLongOrNull()
        } catch (error: IOException) {
            null
        }
    }
}
