package com.latentspace.app

import android.content.pm.ApplicationInfo
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * Entry point for the Flutter Android host activity.
 *
 * Registers:
 *  - LiteRT-LM inference platform channels (MethodChannel + EventChannel)
 *  - Persistent background model download channels (MethodChannel + EventChannel)
 *  - On-device speech input and output (MethodChannel)
 */
class MainActivity : FlutterActivity() {

    private var inferenceHandler: InferenceChannelHandler? = null
    private var modelDownloadHandler: ModelDownloadChannelHandler? = null
    private var speechHandler: SpeechChannelHandler? = null
    private var voiceDownloadHandler: VoiceDownloadChannelHandler? = null

    override fun onStart() {
        super.onStart()
        ModelDownloadNotification.setAppVisible(applicationContext, true)
        modelDownloadHandler?.setAppVisible(true)
    }

    override fun onStop() {
        speechHandler?.onStop()
        modelDownloadHandler?.setAppVisible(false)
            ?: ModelDownloadNotification.setAppVisible(applicationContext, false)
        super.onStop()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val messenger = flutterEngine.dartExecutor.binaryMessenger

        // 1. LiteRT-LM Inference engine channels
        val infHandler = InferenceChannelHandler(applicationContext)
        inferenceHandler = infHandler
        MethodChannel(messenger, InferenceChannelHandler.METHOD_CHANNEL).setMethodCallHandler(infHandler)
        EventChannel(messenger, InferenceChannelHandler.EVENT_CHANNEL).setStreamHandler(infHandler)

        // 2. Durable app-private model download channels
        val downloadHandler = ModelDownloadChannelHandler(applicationContext)
        modelDownloadHandler = downloadHandler
        MethodChannel(messenger, ModelDownloadChannelHandler.METHOD_CHANNEL).setMethodCallHandler(downloadHandler)
        EventChannel(messenger, ModelDownloadChannelHandler.EVENT_CHANNEL).setStreamHandler(downloadHandler)

        // 3. On-device speech
        val speechChannel = MethodChannel(messenger, SpeechChannelHandler.METHOD_CHANNEL)
        val spHandler = SpeechChannelHandler(this, speechChannel)
        speechHandler = spHandler
        speechChannel.setMethodCallHandler(spHandler)

        // 4. Downloaded voices
        val voiceHandler = VoiceDownloadChannelHandler(applicationContext)
        voiceDownloadHandler = voiceHandler
        MethodChannel(messenger, VoiceDownloadChannelHandler.METHOD_CHANNEL).setMethodCallHandler(voiceHandler)
        EventChannel(messenger, VoiceDownloadChannelHandler.EVENT_CHANNEL).setStreamHandler(voiceHandler)

        // 5. Lets tool/device_evaluation keep the screen on. Debug builds only.
        if (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0) {
            MethodChannel(messenger, "com.latentspace.app/keep_screen_on").setMethodCallHandler { call, result ->
                val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                if (call.arguments == true) window.addFlags(flag) else window.clearFlags(flag)
                result.success(null)
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == SpeechChannelHandler.PERMISSION_REQUEST) {
            speechHandler?.onPermissionResult(grantResults)
        }
    }

    override fun onDestroy() {
        inferenceHandler?.dispose()
        inferenceHandler = null
        modelDownloadHandler?.dispose()
        modelDownloadHandler = null
        speechHandler?.dispose()
        speechHandler = null
        voiceDownloadHandler?.dispose()
        voiceDownloadHandler = null
        super.onDestroy()
    }
}
