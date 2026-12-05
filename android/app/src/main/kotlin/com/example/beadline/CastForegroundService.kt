package com.example.beadline

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.net.wifi.WifiManager
import android.os.IBinder
import android.os.PowerManager

/**
 * Keeps the cast producer alive while beadline is in the background.
 *
 * The local player is deliberately paused during a cast, and audio_service's
 * foreground service stops itself when playback pauses (its default
 * `androidStopForegroundOnPause`). Without a foreground service of its own,
 * the process that owns the Rust HLS producer, the HTTP server and the DLNA
 * poller becomes a cached process: Android may freeze it or reclaim it, and
 * the TV eventually loses the stream. This service is started only for the
 * lifetime of a cast session; it holds a partial wake lock and a high
 * performance Wi-Fi lock so background production continues at full rate.
 *
 * Phone-side only — the TV remains a black box and sees nothing but the HLS
 * URL it already plays.
 */
class CastForegroundService : Service() {

    companion object {
        const val EXTRA_DEVICE_NAME = "device_name"
        const val EXTRA_TITLE = "title"
        const val EXTRA_TEXT = "text"
        const val EXTRA_CHANNEL_NAME = "channel_name"
        const val EXTRA_CHANNEL_DESCRIPTION = "channel_description"
        private const val CHANNEL_ID = "beadline.cast"
        private const val NOTIFICATION_ID = 0x0CA57
        private const val WAKE_LOCK_TAG = "beadline:cast"
        private const val WIFI_LOCK_TAG = "beadline:cast"
    }

    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null

    /** Localized strings from the app; re-sent on every start. */
    private var channelName: String = "Casting"
    private var channelDescription: String = "Keeps the cast to the TV running in the background"

    override fun onCreate() {
        super.onCreate()

        val power = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, WAKE_LOCK_TAG).apply {
            setReferenceCounted(false)
        }

        val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        wifiLock = wifi.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, WIFI_LOCK_TAG).apply {
            setReferenceCounted(false)
        }
    }

    @SuppressLint("WakelockTimeout")
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val deviceName = intent?.getStringExtra(EXTRA_DEVICE_NAME)
            ?.takeIf { it.isNotBlank() }
            ?: "TV"
        val title = intent?.getStringExtra(EXTRA_TITLE)?.takeIf { it.isNotBlank() }
            ?: "Casting to $deviceName"
        val text = intent?.getStringExtra(EXTRA_TEXT)?.takeIf { it.isNotBlank() }
            ?: "beadline keeps the TV stream running in the background"
        intent?.getStringExtra(EXTRA_CHANNEL_NAME)?.takeIf { it.isNotBlank() }?.let {
            channelName = it
        }
        intent?.getStringExtra(EXTRA_CHANNEL_DESCRIPTION)?.takeIf { it.isNotBlank() }?.let {
            channelDescription = it
        }
        // The name/description are user-visible in Settings; a channel keeps
        // them from its first creation, so refresh them on every start to
        // follow a language change.
        createNotificationChannel()

        startForeground(NOTIFICATION_ID, buildNotification(title, text))

        wakeLock?.let { if (!it.isHeld) it.acquire() }
        wifiLock?.let { if (!it.isHeld) it.acquire() }

        return START_NOT_STICKY
    }

    override fun onDestroy() {
        wakeLock?.let { if (it.isHeld) it.release() }
        wifiLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
        wifiLock = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun createNotificationChannel() {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channel = NotificationChannel(
            CHANNEL_ID,
            channelName,
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = channelDescription
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    private fun buildNotification(title: String, text: String): Notification {
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
        val contentIntent = launchIntent?.let {
            PendingIntent.getActivity(
                this,
                0,
                it,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        return Notification.Builder(this, CHANNEL_ID)
            .setContentTitle(title)
            .setContentText(text)
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setCategory(Notification.CATEGORY_SERVICE)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setContentIntent(contentIntent)
            .build()
    }
}
