package com.latentspace.app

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
 */
class MainActivity : FlutterActivity() {

    private var inferenceHandler: InferenceChannelHandler? = null
    private var modelDownloadHandler: ModelDownloadChannelHandler? = null

    override fun onStart() {
        super.onStart()
        ModelDownloadNotification.setAppVisible(applicationContext, true)
        modelDownloadHandler?.setAppVisible(true)
    }

    override fun onStop() {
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
    }

    override fun onDestroy() {
        inferenceHandler?.dispose()
        inferenceHandler = null
        modelDownloadHandler?.dispose()
        modelDownloadHandler = null
        super.onDestroy()
    }
}
