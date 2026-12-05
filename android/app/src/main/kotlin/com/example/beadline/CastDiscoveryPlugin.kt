package com.example.beadline

import android.content.Context
import android.net.wifi.WifiManager
import android.util.Log
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Holds the Wi-Fi multicast lock only while the cast device picker is open.
 *
 * Discovery is picker-scoped: the Dart sheet calls `acquire` before browsing
 * and `release` after the Rust SSDP/mDNS listeners have been stopped. Keeping
 * the lock out of the activity lifecycle means beadline does not filter
 * multicast while merely playing locally or while a cast is running (the
 * cast itself is unicast HTTP, not discovery).
 *
 * The methods are idempotent: a fast open/close can deliver `release` before
 * `acquire`, and a double close must not release a lock twice.
 */
class CastDiscoveryPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {

    private var context: Context? = null
    private var channel: MethodChannel? = null
    private var multicastLock: WifiManager.MulticastLock? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "beadline/cast_discovery").apply {
            setMethodCallHandler(this@CastDiscoveryPlugin)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        releaseLock()
        channel?.setMethodCallHandler(null)
        channel = null
        context = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "acquire" -> {
                acquireLock()
                result.success(null)
            }
            "release" -> {
                releaseLock()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun acquireLock() {
        if (multicastLock != null) return
        val wifiManager = context?.applicationContext
            ?.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            ?: return
        multicastLock = wifiManager.createMulticastLock("beadline_cast_picker").apply {
            setReferenceCounted(false)
            acquire()
        }
        Log.d(TAG, "multicast lock acquired")
    }

    private fun releaseLock() {
        if (multicastLock == null) return
        multicastLock?.release()
        multicastLock = null
        Log.d(TAG, "multicast lock released")
    }

    private companion object {
        const val TAG = "CastDiscovery"
    }
}
