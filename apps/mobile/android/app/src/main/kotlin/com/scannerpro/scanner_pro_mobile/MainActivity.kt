package com.scannerpro.scanner_pro_mobile

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Bundle
import android.provider.Settings
import android.view.inputmethod.InputMethodManager
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        const val CHANNEL = "com.scannerpro/android_ime"
        const val PREFS_NAME = "scanner_pro_ime_prefs"
        const val KEY_LAST_SCAN = "last_scan"
        const val KEY_POST_ACTION = "post_action"
        const val KEY_RECENT_SCANS = "recent_scans"
        const val KEY_BEEP_ENABLED = "beep_enabled"
        const val KEY_VIBRATE_ENABLED = "vibrate_enabled"
        const val KEY_IS_PRO = "is_pro"
        const val KEY_DAILY_USED = "daily_used"
        const val KEY_DAILY_LIMIT = "daily_limit"
        const val KEY_QUOTA_DATE = "quota_date"
    }

    private var methodChannel: MethodChannel? = null
    private var keepAliveActive: Boolean = false

    private val disconnectReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == ScannerConnectionService.BROADCAST_DISCONNECT) {
                keepAliveActive = false
                methodChannel?.invokeMethod("onNotificationDisconnect", null)
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val filter = IntentFilter(ScannerConnectionService.BROADCAST_DISCONNECT)
        ContextCompat.registerReceiver(
            this,
            disconnectReceiver,
            filter,
            ContextCompat.RECEIVER_NOT_EXPORTED
        )
    }

    override fun onDestroy() {
        try {
            unregisterReceiver(disconnectReceiver)
        } catch (_: Throwable) {
        }
        super.onDestroy()
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        // When paired to a PC, pressing Back minimizes Scanner Pro instead of
        // finishing MainActivity and tearing down the live WebSocket engine.
        if (keepAliveActive || ScannerConnectionService.isRunning) {
            moveTaskToBack(true)
        } else {
            @Suppress("DEPRECATION")
            super.onBackPressed()
        }
    }

    private fun playBeepTone() {
        ScanBeepPlayer.play()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        methodChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "startConnectionKeepAlive" -> {
                    val desktopName = call.argument<String>("desktopName") ?: "Scanner Pro PC"
                    val isReconnecting = call.argument<Boolean>("isReconnecting") ?: false
                    keepAliveActive = true
                    ScannerConnectionService.start(this, desktopName, isReconnecting)
                    result.success(true)
                }
                "stopConnectionKeepAlive" -> {
                    keepAliveActive = false
                    ScannerConnectionService.stop(this)
                    result.success(true)
                }
                "openImeSettings" -> {
                    val intent = Intent(Settings.ACTION_INPUT_METHOD_SETTINGS).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    startActivity(intent)
                    result.success(true)
                }
                "showImePicker" -> {
                    val imm = getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager
                    imm.showInputMethodPicker()
                    result.success(true)
                }
                "playScanBeep" -> {
                    playBeepTone()
                    result.success(true)
                }
                "syncLastScan" -> {
                    val value = call.argument<String>("value") ?: ""
                    val postAction = call.argument<String>("postAction") ?: "enter"
                    val recent = call.argument<List<String>>("recent") ?: emptyList()
                    val deduped = recent.filter { it.isNotBlank() }.distinct().take(10)
                    val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    prefs.edit()
                        .putString(KEY_LAST_SCAN, value)
                        .putString(KEY_POST_ACTION, postAction)
                        .putString(KEY_RECENT_SCANS, deduped.joinToString("\u001F"))
                        .apply()
                    result.success(true)
                }
                "syncFeedbackSettings" -> {
                    val beep = call.argument<Boolean>("beepEnabled") ?: true
                    val vibrate = call.argument<Boolean>("vibrateEnabled") ?: true
                    val postAction = call.argument<String>("postAction")
                    val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    val editor = prefs.edit()
                        .putBoolean(KEY_BEEP_ENABLED, beep)
                        .putBoolean(KEY_VIBRATE_ENABLED, vibrate)
                    if (postAction != null) {
                        editor.putString(KEY_POST_ACTION, postAction)
                    }
                    editor.apply()
                    result.success(true)
                }
                "syncEntitlement" -> {
                    val isPro = call.argument<Boolean>("isPro") ?: false
                    val usedToday = call.argument<Int>("usedToday") ?: 0
                    val dailyLimit = call.argument<Int>("dailyLimit") ?: 50
                    val dateKey = call.argument<String>("dateKey") ?: ""
                    val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    prefs.edit()
                        .putBoolean(KEY_IS_PRO, isPro)
                        .putInt(KEY_DAILY_USED, usedToday)
                        .putInt(KEY_DAILY_LIMIT, dailyLimit)
                        .putString(KEY_QUOTA_DATE, dateKey)
                        .apply()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }
}
