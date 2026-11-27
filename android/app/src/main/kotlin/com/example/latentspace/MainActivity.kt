package com.example.latentspace

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * Entry point for the Flutter Android host activity.
 *
 * Registers:
 *  - LiteRT-LM inference platform channels (MethodChannel + EventChannel)
 *  - Storage Access Framework model import channels (MethodChannel + EventChannel)
 */
class MainActivity : FlutterActivity() {

    private var inferenceHandler: InferenceChannelHandler? = null
    private var modelImportHandler: ModelImportChannelHandler? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val messenger = flutterEngine.dartExecutor.binaryMessenger

        // 1. LiteRT-LM Inference engine channels
        val infHandler = InferenceChannelHandler(applicationContext)
        inferenceHandler = infHandler
        MethodChannel(messenger, InferenceChannelHandler.METHOD_CHANNEL).setMethodCallHandler(infHandler)
        EventChannel(messenger, InferenceChannelHandler.EVENT_CHANNEL).setStreamHandler(infHandler)

        // 2. Storage Access Framework model import channels
        val impHandler = ModelImportChannelHandler(this)
        modelImportHandler = impHandler
        MethodChannel(messenger, ModelImportChannelHandler.METHOD_CHANNEL).setMethodCallHandler(impHandler)
        EventChannel(messenger, ModelImportChannelHandler.EVENT_CHANNEL).setStreamHandler(impHandler)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        modelImportHandler?.onActivityResult(requestCode, resultCode, data)
    }

    override fun onDestroy() {
        inferenceHandler?.dispose()
        inferenceHandler = null
        modelImportHandler = null
        super.onDestroy()
    }
}
