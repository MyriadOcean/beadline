package com.example.beadline

import android.content.Context
import android.content.Intent
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result

/**
 * Starts/stops [CastForegroundService] for the Dart cast view model.
 *
 * The service is intentionally independent of the activity: navigating away
 * or backgrounding beadline must not stop an active cast. The Dart layer owns
 * the session lifetime and calls `start`/`stop`; this plugin only translates
 * those calls into an Android service intent.
 */
class CastForegroundPlugin : FlutterPlugin, MethodCallHandler {

    private var context: Context? = null
    private var channel: MethodChannel? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "beadline/cast_foreground").apply {
            setMethodCallHandler(this@CastForegroundPlugin)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        context = null
    }

    override fun onMethodCall(call: MethodCall, result: Result) {
        val ctx = context
        if (ctx == null) {
            result.error("NO_CONTEXT", "Cast foreground plugin is not attached", null)
            return
        }

        when (call.method) {
            "start" -> {
                val deviceName = call.argument<String>("deviceName") ?: "TV"
                val intent = Intent(ctx, CastForegroundService::class.java).apply {
                    putExtra(CastForegroundService.EXTRA_DEVICE_NAME, deviceName)
                    // Localized by the app (Dart) so the notification follows
                    // the selected language and there is one source of truth
                    // for the strings. The service falls back to English if
                    // an older Dart ever omits them.
                    putExtra(CastForegroundService.EXTRA_TITLE, call.argument<String>("title"))
                    putExtra(CastForegroundService.EXTRA_TEXT, call.argument<String>("text"))
                    putExtra(
                        CastForegroundService.EXTRA_CHANNEL_NAME,
                        call.argument<String>("channelName"),
                    )
                    putExtra(
                        CastForegroundService.EXTRA_CHANNEL_DESCRIPTION,
                        call.argument<String>("channelDescription"),
                    )
                }
                try {
                    ctx.startForegroundService(intent)
                    result.success(null)
                } catch (e: Exception) {
                    result.error("CAST_FOREGROUND_START_FAILED", e.message, null)
                }
            }
            "stop" -> {
                try {
                    ctx.stopService(Intent(ctx, CastForegroundService::class.java))
                    result.success(null)
                } catch (e: Exception) {
                    result.error("CAST_FOREGROUND_STOP_FAILED", e.message, null)
                }
            }
            else -> result.notImplemented()
        }
    }
}
