package com.example.beadline

import android.net.wifi.WifiManager
import com.ryanheise.audioservice.AudioServiceActivity

class MainActivity : AudioServiceActivity() {
    private var multicastLock: WifiManager.MulticastLock? = null

    override fun onStart() {
        super.onStart()
        // Acquire multicast lock so UDP broadcast discovery works
        // even when the screen is off or the app is in the background.
        val wifiManager = applicationContext.getSystemService(WIFI_SERVICE) as? WifiManager
        multicastLock = wifiManager?.createMulticastLock("beadline_discovery")?.apply {
            setReferenceCounted(true)
            acquire()
        }
    }

    override fun onStop() {
        multicastLock?.release()
        multicastLock = null
        super.onStop()
    }
}
