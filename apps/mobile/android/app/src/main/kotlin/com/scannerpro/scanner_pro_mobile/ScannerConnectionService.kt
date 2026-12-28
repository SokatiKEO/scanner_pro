package com.scannerpro.scanner_pro_mobile

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat

/**
 * Lightweight Android Foreground Service that keeps Scanner Pro's encrypted
 * LAN WebSocket connection alive while the user switches apps, locks the
 * screen, or uses the Scanner Pro Keyboard IME.
 */
class ScannerConnectionService : Service() {

    companion object {
        const val CHANNEL_ID = "scanner_pro_lan_connection"
        const val NOTIFICATION_ID = 45890
        const val ACTION_START = "com.scannerpro.action.START_KEEP_ALIVE"
        const val ACTION_STOP = "com.scannerpro.action.STOP_KEEP_ALIVE"
        const val ACTION_USER_DISCONNECT = "com.scannerpro.action.USER_DISCONNECT"
        const val EXTRA_DESKTOP_NAME = "desktop_name"
        const val EXTRA_RECONNECTING = "is_reconnecting"
        const val BROADCAST_DISCONNECT = "com.scannerpro.broadcast.DISCONNECT"

        @Volatile
        var isRunning: Boolean = false
            private set

        fun start(context: Context, desktopName: String, isReconnecting: Boolean) {
            val intent = Intent(context, ScannerConnectionService::class.java).apply {
                action = ACTION_START
                putExtra(EXTRA_DESKTOP_NAME, desktopName)
                putExtra(EXTRA_RECONNECTING, isReconnecting)
            }
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
            } catch (_: Throwable) {
                // Best effort; foreground start may be restricted on some OEM states
            }
        }

        fun stop(context: Context) {
            isRunning = false
            try {
                context.stopService(Intent(context, ScannerConnectionService::class.java))
            } catch (_: Throwable) {
            }
        }
    }

    private var wifiLock: WifiManager.WifiLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopKeepAlive()
                return START_NOT_STICKY
            }
            ACTION_USER_DISCONNECT -> {
                sendBroadcast(
                    Intent(BROADCAST_DISCONNECT).setPackage(packageName)
                )
                stopKeepAlive()
                return START_NOT_STICKY
            }
            else -> {
                val desktopName = intent?.getStringExtra(EXTRA_DESKTOP_NAME)
                    ?.takeIf { it.isNotBlank() } ?: "Scanner Pro PC"
                val reconnecting = intent?.getBooleanExtra(EXTRA_RECONNECTING, false) ?: false
                startForegroundWithLock(desktopName, reconnecting)
                return START_STICKY
            }
        }
    }

    private fun startForegroundWithLock(desktopName: String, isReconnecting: Boolean) {
        val notification = buildNotification(desktopName, isReconnecting)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                ServiceCompat.startForeground(
                    this,
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            isRunning = true
            acquireWifiLock()
        } catch (_: Throwable) {
            // Fallback to normal foreground call if OEM/API restricts type
            try {
                startForeground(NOTIFICATION_ID, notification)
                isRunning = true
                acquireWifiLock()
            } catch (_: Throwable) {
                isRunning = false
            }
        }
    }

    private fun acquireWifiLock() {
        if (wifiLock?.isHeld == true) return
        try {
            val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            @Suppress("DEPRECATION")
            val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                WifiManager.WIFI_MODE_FULL_LOW_LATENCY
            } else {
                WifiManager.WIFI_MODE_FULL_HIGH_PERF
            }
            wifiLock = wm?.createWifiLock(mode, "ScannerPro:LanBridge")?.apply {
                setReferenceCounted(false)
                acquire()
            }
        } catch (_: Throwable) {
        }
    }

    private fun releaseWifiLock() {
        try {
            if (wifiLock?.isHeld == true) {
                wifiLock?.release()
            }
        } catch (_: Throwable) {
        }
        wifiLock = null
    }

    private fun stopKeepAlive() {
        isRunning = false
        releaseWifiLock()
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        // User explicitly swiped the app away from Recents: clean up notification
        // so it doesn't linger; app will auto-reconnect immediately on next open.
        stopKeepAlive()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        isRunning = false
        releaseWifiLock()
        super.onDestroy()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "PC Pairing Connection",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Keeps encrypted Wi-Fi pairing active while Scanner Pro is in the background."
                setShowBadge(false)
            }
            val nm = getSystemService(NotificationManager::class.java)
            nm?.createNotificationChannel(channel)
        }
    }

    private fun buildNotification(desktopName: String, isReconnecting: Boolean): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val openPending = PendingIntent.getActivity(
            this,
            0,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val disconnectIntent = Intent(this, ScannerConnectionService::class.java).apply {
            action = ACTION_USER_DISCONNECT
        }
        val disconnectPending = PendingIntent.getService(
            this,
            1,
            disconnectIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val title = if (isReconnecting) {
            "Reconnecting to $desktopName..."
        } else {
            "Paired with $desktopName"
        }
        val body = if (isReconnecting) {
            "Waiting for local Wi-Fi companion"
        } else {
            "Encrypted Wi-Fi scanner link active in background"
        }

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(body)
            .setOngoing(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setContentIntent(openPending)
            .addAction(0, "Disconnect", disconnectPending)
            .build()
    }
}
