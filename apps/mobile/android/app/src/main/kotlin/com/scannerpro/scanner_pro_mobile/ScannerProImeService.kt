package com.scannerpro.scanner_pro_mobile

import android.Manifest
import android.animation.ValueAnimator
import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.LayerDrawable
import android.graphics.drawable.StateListDrawable
import android.inputmethodservice.InputMethodService
import android.media.AudioManager
import android.os.Handler
import android.os.Looper
import android.util.TypedValue
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.animation.LinearInterpolator
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.LinearLayout
import android.widget.PopupWindow
import android.widget.TextView
import androidx.camera.core.Camera
import androidx.camera.core.CameraSelector
import androidx.camera.core.FocusMeteringAction
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry
import com.google.mlkit.vision.barcode.BarcodeScanner
import com.google.mlkit.vision.barcode.BarcodeScannerOptions
import com.google.mlkit.vision.barcode.BarcodeScanning
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.common.InputImage
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * Scanner Pro Android Keyboard Wedge (IME) with Built-in Inline Barcode/QR Camera Scanner.
 *
 * Features:
 * - Full-height ergonomic QWERTY / Symbols keyboard (52dp keys, 21sp labels, rounded shadow keys)
 * - Long-press Q..P for 1..0 digits, Shift / Caps Lock (double-tap), ?123 & extra symbols, repeat backspace
 * - Multi-sensory typing feedback: pressed highlight, floating key-preview popup, haptic tap, optional click/beep
 * - Built-in inline CameraX + ML Kit barcode scanner right inside the keyboard pane (no app switching!):
 *   Single scan / Batch scan toggle, torch toggle, tap-to-focus, corner viewfinder + laser beam, instant text commit
 */
class ScannerProImeService : InputMethodService(), LifecycleOwner {

    private enum class ShiftState { OFF, ONCE, CAPS }
    private enum class KeyboardLayer { LETTERS, SYMBOLS, SYMBOLS_MORE }

    private val lifecycleRegistry = LifecycleRegistry(this)
    override val lifecycle: Lifecycle get() = lifecycleRegistry

    private var autoAction: String = "enter"
    private var beepEnabled: Boolean = true
    private var vibrateEnabled: Boolean = true
    private var isPro: Boolean = false
    private var dailyUsed: Int = 0
    private var dailyLimit: Int = 50
    private var quotaDateKey: String = ""
    private var shiftState: ShiftState = ShiftState.ONCE
    private var currentLayer: KeyboardLayer = KeyboardLayer.LETTERS
    private var historyExpanded: Boolean = false
    private var lastShiftTapMs: Long = 0L

    // Views
    private var rootFrame: FrameLayout? = null
    private var keyboardPane: LinearLayout? = null
    private var scannerPane: FrameLayout? = null
    private var keysContainer: LinearLayout? = null
    private var historyDrawer: HorizontalScrollView? = null
    private var recentStrip: LinearLayout? = null
    private var toolbarStatusText: TextView? = null
    private var actionPill: TextView? = null
    private var enterKeyView: TextView? = null

    // Inline Scanner State
    private var scannerActive: Boolean = false
    private var batchScanMode: Boolean = false
    private var torchEnabled: Boolean = false
    private var previewView: PreviewView? = null
    private var overlayView: InlineScannerOverlayView? = null
    private var scanModePill: TextView? = null
    private var torchPill: TextView? = null
    private var scanStatusPill: TextView? = null
    private var permissionOverlay: LinearLayout? = null
    private var cameraProvider: ProcessCameraProvider? = null
    private var boundCamera: Camera? = null
    private var barcodeScanner: BarcodeScanner? = null
    private var cameraExecutor: ExecutorService? = null
    private var lastScannedCode: String = ""
    private var lastScannedAtMs: Long = 0L
    private var singleScanLocked: Boolean = false

    private val mainHandler = Handler(Looper.getMainLooper())
    private var previewPopup: PopupWindow? = null
    private var previewTextView: TextView? = null
    private var audioManager: AudioManager? = null

    private var currentImeAction: Int = EditorInfo.IME_ACTION_UNSPECIFIED

    // Palette matching Scanner Pro dark cyan/blue brand
    private val colorBg = Color.parseColor("#0D1219")
    private val colorTopBar = Color.parseColor("#111822")
    private val colorKeyNormal = Color.parseColor("#232C3A")
    private val colorKeyPressed = Color.parseColor("#3B4B63")
    private val colorKeyShadow = Color.parseColor("#070A0F")
    private val colorSpecialNormal = Color.parseColor("#18202C")
    private val colorSpecialPressed = Color.parseColor("#2E3B4E")
    private val colorAccent = Color.parseColor("#0EA5E9")
    private val colorAccentPressed = Color.parseColor("#38BDF8")
    private val colorAccentDark = Color.parseColor("#0369A1")
    private val colorTextPrimary = Color.parseColor("#F8FAFC")
    private val colorTextMuted = Color.parseColor("#94A3B8")
    private val colorChipBg = Color.parseColor("#162836")
    private val colorChipPressed = Color.parseColor("#1E3A50")
    private val colorChipText = Color.parseColor("#7DD3FC")

    private fun dp(value: Float): Int =
        TypedValue.applyDimension(
            TypedValue.COMPLEX_UNIT_DIP,
            value,
            resources.displayMetrics
        ).toInt()

    private fun todayDateKey(): String =
        SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())

    private fun remainingScansToday(): Int {
        if (isPro) return 999999
        return (dailyLimit - dailyUsed).coerceAtLeast(0)
    }

    private fun loadPrefs() {
        val prefs = getSharedPreferences(MainActivity.PREFS_NAME, Context.MODE_PRIVATE)
        autoAction = prefs.getString(MainActivity.KEY_POST_ACTION, "enter") ?: "enter"
        beepEnabled = prefs.getBoolean(MainActivity.KEY_BEEP_ENABLED, true)
        vibrateEnabled = prefs.getBoolean(MainActivity.KEY_VIBRATE_ENABLED, true)
        isPro = prefs.getBoolean(MainActivity.KEY_IS_PRO, false)
        dailyLimit = prefs.getInt(MainActivity.KEY_DAILY_LIMIT, 50)
        val today = todayDateKey()
        val storedDate = prefs.getString(MainActivity.KEY_QUOTA_DATE, "") ?: ""
        if (storedDate != today) {
            quotaDateKey = today
            dailyUsed = 0
            prefs.edit()
                .putString(MainActivity.KEY_QUOTA_DATE, today)
                .putInt(MainActivity.KEY_DAILY_USED, 0)
                .apply()
        } else {
            quotaDateKey = storedDate
            dailyUsed = prefs.getInt(MainActivity.KEY_DAILY_USED, 0)
        }
    }

    private fun consumeImeScanQuota() {
        if (isPro) return
        val today = todayDateKey()
        if (quotaDateKey != today) {
            quotaDateKey = today
            dailyUsed = 0
        }
        dailyUsed++
        getSharedPreferences(MainActivity.PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString(MainActivity.KEY_QUOTA_DATE, quotaDateKey)
            .putInt(MainActivity.KEY_DAILY_USED, dailyUsed)
            .apply()
    }

    private fun defaultScanPrompt(): String {
        return if (isPro) {
            "Scanner Pro · Unlimited"
        } else {
            val rem = remainingScansToday()
            if (rem > 0) "$rem free scans left today" else "Daily limit reached · Tap to unlock Pro"
        }
    }

    override fun onCreate() {
        super.onCreate()
        lifecycleRegistry.handleLifecycleEvent(Lifecycle.Event.ON_CREATE)
        audioManager = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
        cameraExecutor = Executors.newSingleThreadExecutor()
        val options = BarcodeScannerOptions.Builder()
            .setBarcodeFormats(Barcode.FORMAT_ALL_FORMATS)
            .build()
        barcodeScanner = BarcodeScanning.getClient(options)
    }

    override fun onDestroy() {
        stopInlineScanner(switchToKeyboard = false)
        dismissPreview()
        barcodeScanner?.close()
        barcodeScanner = null
        cameraExecutor?.shutdown()
        cameraExecutor = null
        lifecycleRegistry.handleLifecycleEvent(Lifecycle.Event.ON_DESTROY)
        super.onDestroy()
    }

    override fun onCreateInputView(): View {
        loadPrefs()

        val frame = FrameLayout(this).apply {
            setBackgroundColor(colorBg)
            layoutParams = ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            )
        }
        rootFrame = frame

        // 1. Keyboard Pane
        val kbPane = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(colorBg)
            setPadding(dp(4f), 0, dp(4f), dp(10f))
        }
        keyboardPane = kbPane

        kbPane.addView(
            View(this).apply { setBackgroundColor(Color.parseColor("#1E293B")) },
            LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(1f))
        )
        kbPane.addView(buildTopToolbar())

        val scroll = HorizontalScrollView(this).apply {
            isHorizontalScrollBarEnabled = false
            visibility = if (historyExpanded) View.VISIBLE else View.GONE
            setPadding(dp(2f), dp(4f), dp(2f), dp(4f))
        }
        recentStrip = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        scroll.addView(recentStrip)
        historyDrawer = scroll
        kbPane.addView(
            scroll,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            )
        )

        val keys = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(0, dp(4f), 0, 0)
        }
        keysContainer = keys
        kbPane.addView(
            keys,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            )
        )

        frame.addView(
            kbPane,
            FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            )
        )

        // 2. Built-in Inline Camera Scanner Pane (initially GONE, matches keyboard height)
        val scPane = buildInlineScannerPane()
        scannerPane = scPane
        frame.addView(
            scPane,
            FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                dp(302f)
            )
        )

        refreshRecentStrip()
        rebuildKeyRows()

        return frame
    }

    override fun onStartInputView(info: EditorInfo?, restarting: Boolean) {
        super.onStartInputView(info, restarting)
        loadPrefs()
        currentImeAction = (info?.imeOptions ?: 0) and EditorInfo.IME_MASK_ACTION
        updateActionPillLabel()
        refreshRecentStrip()
        updateEnterKeyLabel()
        if (scannerActive) {
            startInlineScanner()
        }
    }

    override fun onFinishInputView(finishingInput: Boolean) {
        dismissPreview()
        stopInlineScanner(switchToKeyboard = true)
        super.onFinishInputView(finishingInput)
    }

    // -------------------------------------------------------------------------
    // Built-in Inline Camera Barcode Scanner (inside IME pane)
    // -------------------------------------------------------------------------

    @SuppressLint("ClickableViewAccessibility")
    private fun buildInlineScannerPane(): FrameLayout {
        val pane = FrameLayout(this).apply {
            setBackgroundColor(Color.BLACK)
            visibility = View.GONE
        }

        // CameraX PreviewView in COMPATIBLE (TextureView) mode for reliable IME window rendering
        val pv = PreviewView(this).apply {
            implementationMode = PreviewView.ImplementationMode.COMPATIBLE
            scaleType = PreviewView.ScaleType.FILL_CENTER
            setOnTouchListener { v, event ->
                if (event.actionMasked == MotionEvent.ACTION_UP) {
                    val factory = meteringPointFactory
                    val point = factory.createPoint(event.x, event.y)
                    val action = FocusMeteringAction.Builder(point).build()
                    boundCamera?.cameraControl?.startFocusAndMetering(action)
                    performKeyFeedback(v)
                }
                true
            }
        }
        previewView = pv
        pane.addView(
            pv,
            FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
            )
        )

        // Corner brackets + animated scan laser overlay
        val overlay = InlineScannerOverlayView(this)
        overlayView = overlay
        pane.addView(
            overlay,
            FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
            )
        )

        // Top floating controls row: [⌨ Keyboard]   [Single / Batch] [⚡ Torch]
        val topControls = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(12f), dp(10f), dp(12f), dp(6f))
        }

        val backToKbBtn = makeGlassPill("⌨", textSizeSp = 19f, horizontalPadDp = 13f) {
            stopInlineScanner(switchToKeyboard = true)
        }
        topControls.addView(
            backToKbBtn,
            LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, dp(38f))
        )

        topControls.addView(View(this), LinearLayout.LayoutParams(0, 1, 1f))

        val modeBtn = makeGlassPill("⇄  Single scan", textSizeSp = 13f, horizontalPadDp = 14f) {
            if (!batchScanMode && !isPro) {
                scanStatusPill?.text = "Batch scan is a Pro feature · Tap to upgrade"
                return@makeGlassPill
            }
            batchScanMode = !batchScanMode
            updateScanModeLabel()
        }
        scanModePill = modeBtn
        topControls.addView(
            modeBtn,
            LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, dp(38f)).apply {
                setMargins(0, 0, dp(8f), 0)
            }
        )

        val torchBtn = makeGlassPill("⚡", textSizeSp = 17f, horizontalPadDp = 13f) {
            toggleTorch()
        }
        torchPill = torchBtn
        topControls.addView(
            torchBtn,
            LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, dp(38f))
        )

        pane.addView(
            topControls,
            FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.TOP
            )
        )

        // Bottom status pill (shows scanned barcode confirmation or live prompt)
        val statusPill = TextView(this).apply {
            text = defaultScanPrompt()
            setTextColor(Color.WHITE)
            textSize = 13f
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
            gravity = Gravity.CENTER
            background = makePillDrawable(Color.parseColor("#B30B1120"), Color.parseColor("#CC0B1120"), 18f)
            setPadding(dp(16f), dp(7f), dp(16f), dp(7f))
            isClickable = true
            isFocusable = true
            setOnClickListener {
                if (!isPro) {
                    performKeyFeedback(it)
                    stopInlineScanner(switchToKeyboard = true)
                    openScannerApp()
                }
            }
        }
        scanStatusPill = statusPill
        pane.addView(
            statusPill,
            FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL
            ).apply {
                bottomMargin = dp(16f)
            }
        )

        // Camera permission fallback panel (shown only if CAMERA permission isn't granted yet)
        val permBox = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setBackgroundColor(Color.parseColor("#EE0D1219"))
            setPadding(dp(24f), dp(24f), dp(24f), dp(24f))
            visibility = View.GONE
        }
        permBox.addView(
            TextView(this).apply {
                text = "Camera permission needed for inline scanner"
                setTextColor(colorTextPrimary)
                textSize = 15f
                typeface = Typeface.create("sans-serif-medium", Typeface.BOLD)
                gravity = Gravity.CENTER
            }
        )
        permBox.addView(
            TextView(this).apply {
                text = "Open Scanner Pro once to allow camera access, then return here."
                setTextColor(colorTextMuted)
                textSize = 13f
                gravity = Gravity.CENTER
                setPadding(0, dp(6f), 0, dp(16f))
            }
        )
        val grantRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
        }
        val grantBtn = TextView(this).apply {
            text = "Open Scanner Pro"
            setTextColor(Color.WHITE)
            textSize = 14f
            typeface = Typeface.create("sans-serif-medium", Typeface.BOLD)
            background = makePillDrawable(colorAccent, colorAccentPressed, 20f)
            setPadding(dp(18f), dp(10f), dp(18f), dp(10f))
            setOnClickListener {
                performKeyFeedback(it, isMajor = true)
                stopInlineScanner(switchToKeyboard = true)
                openScannerApp()
            }
        }
        val cancelBtn = TextView(this).apply {
            text = "Back"
            setTextColor(colorTextPrimary)
            textSize = 14f
            background = makePillDrawable(colorSpecialNormal, colorSpecialPressed, 20f)
            setPadding(dp(16f), dp(10f), dp(16f), dp(10f))
            setOnClickListener {
                performKeyFeedback(it)
                stopInlineScanner(switchToKeyboard = true)
            }
        }
        grantRow.addView(
            cancelBtn,
            LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                setMargins(0, 0, dp(10f), 0)
            }
        )
        grantRow.addView(grantBtn)
        permBox.addView(grantRow)
        permissionOverlay = permBox
        pane.addView(
            permBox,
            FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
            )
        )

        return pane
    }

    private fun makeGlassPill(
        label: String,
        textSizeSp: Float,
        horizontalPadDp: Float,
        onClick: () -> Unit
    ): TextView {
        return TextView(this).apply {
            text = label
            setTextColor(Color.WHITE)
            textSize = textSizeSp
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
            gravity = Gravity.CENTER
            background = makePillDrawable(Color.parseColor("#B3111827"), Color.parseColor("#E61E293B"), 19f)
            setPadding(dp(horizontalPadDp), dp(6f), dp(horizontalPadDp), dp(6f))
            isClickable = true
            isFocusable = true
            setOnClickListener {
                performKeyFeedback(it)
                onClick()
            }
        }
    }

    private fun startInlineScanner() {
        loadPrefs()
        dismissPreview()
        scannerActive = true
        singleScanLocked = false
        torchEnabled = false
        updateScanModeLabel()
        updateTorchStyle()
        scanStatusPill?.text = defaultScanPrompt()

        // Match scanner height to keyboard height if measured
        val kbHeight = keyboardPane?.height ?: 0
        if (kbHeight > dp(220f)) {
            scannerPane?.layoutParams?.height = kbHeight
        }
        keyboardPane?.visibility = View.GONE
        scannerPane?.visibility = View.VISIBLE

        val hasCamera = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.CAMERA
        ) == PackageManager.PERMISSION_GRANTED

        if (!hasCamera) {
            permissionOverlay?.visibility = View.VISIBLE
            overlayView?.stopAnimation()
            return
        }

        permissionOverlay?.visibility = View.GONE
        overlayView?.startAnimation()

        // Advance IME LifecycleOwner to RESUMED so CameraX streams frames
        if (lifecycleRegistry.currentState == Lifecycle.State.CREATED) {
            lifecycleRegistry.handleLifecycleEvent(Lifecycle.Event.ON_START)
            lifecycleRegistry.handleLifecycleEvent(Lifecycle.Event.ON_RESUME)
        } else if (lifecycleRegistry.currentState == Lifecycle.State.STARTED) {
            lifecycleRegistry.handleLifecycleEvent(Lifecycle.Event.ON_RESUME)
        }

        val future = ProcessCameraProvider.getInstance(this)
        future.addListener({
            if (!scannerActive) return@addListener
            try {
                val provider = future.get()
                cameraProvider = provider
                provider.unbindAll()

                val preview = Preview.Builder().build().also { p ->
                    previewView?.surfaceProvider?.let { sp -> p.setSurfaceProvider(sp) }
                }

                val analysis = ImageAnalysis.Builder()
                    .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                    .build()
                val executor = cameraExecutor ?: return@addListener
                analysis.setAnalyzer(executor) { imageProxy ->
                    analyzeCameraFrame(imageProxy)
                }

                boundCamera = provider.bindToLifecycle(
                    this,
                    CameraSelector.DEFAULT_BACK_CAMERA,
                    preview,
                    analysis
                )
            } catch (e: Throwable) {
                scanStatusPill?.text = "Camera unavailable: ${e.message ?: "error"}"
            }
        }, ContextCompat.getMainExecutor(this))
    }

    private fun stopInlineScanner(switchToKeyboard: Boolean) {
        scannerActive = false
        torchEnabled = false
        overlayView?.stopAnimation()
        try {
            boundCamera?.cameraControl?.enableTorch(false)
            cameraProvider?.unbindAll()
        } catch (_: Throwable) {
        }
        boundCamera = null

        if (lifecycleRegistry.currentState.isAtLeast(Lifecycle.State.STARTED)) {
            lifecycleRegistry.handleLifecycleEvent(Lifecycle.Event.ON_PAUSE)
            lifecycleRegistry.handleLifecycleEvent(Lifecycle.Event.ON_STOP)
        }

        if (switchToKeyboard) {
            scannerPane?.visibility = View.GONE
            keyboardPane?.visibility = View.VISIBLE
            refreshRecentStrip()
        }
    }

    @androidx.annotation.OptIn(androidx.camera.core.ExperimentalGetImage::class)
    private fun analyzeCameraFrame(imageProxy: ImageProxy) {
        if (!scannerActive || singleScanLocked) {
            imageProxy.close()
            return
        }
        val mediaImage = imageProxy.image
        val scanner = barcodeScanner
        if (mediaImage == null || scanner == null) {
            imageProxy.close()
            return
        }

        val inputImage = InputImage.fromMediaImage(mediaImage, imageProxy.imageInfo.rotationDegrees)
        scanner.process(inputImage)
            .addOnSuccessListener { barcodes ->
                if (!scannerActive || singleScanLocked || barcodes.isEmpty()) return@addOnSuccessListener
                val valid = barcodes.firstOrNull { !it.rawValue.isNullOrBlank() } ?: return@addOnSuccessListener
                val code = valid.rawValue?.trim() ?: return@addOnSuccessListener
                if (code.isEmpty()) return@addOnSuccessListener

                val now = System.currentTimeMillis()
                // Cooldown / duplicate guard in batch mode
                val cooldownMs = if (code == lastScannedCode) 1600L else 650L
                if (now - lastScannedAtMs < cooldownMs) return@addOnSuccessListener

                lastScannedCode = code
                lastScannedAtMs = now
                if (!batchScanMode) {
                    singleScanLocked = true
                }

                mainHandler.post {
                    if (!scannerActive) return@post
                    handleInlineScannedCode(code)
                }
            }
            .addOnCompleteListener {
                imageProxy.close()
            }
    }

    private fun handleInlineScannedCode(code: String) {
        if (!isPro && remainingScansToday() <= 0) {
            scanStatusPill?.text = "50/50 free scans used · Tap here to upgrade Pro"
            singleScanLocked = false
            return
        }
        consumeImeScanQuota()
        injectBarcode(code)
        saveScannedCodeToPrefs(code)
        if (vibrateEnabled) {
            scannerPane?.performHapticFeedback(
                HapticFeedbackConstants.LONG_PRESS,
                HapticFeedbackConstants.FLAG_IGNORE_GLOBAL_SETTING
            )
        }
        overlayView?.flashSuccess()
        scanStatusPill?.text = if (isPro) {
            "✓ Typed: $code"
        } else {
            "✓ Typed: $code · ${remainingScansToday()} left"
        }

        if (!batchScanMode) {
            mainHandler.postDelayed({
                if (scannerActive) {
                    stopInlineScanner(switchToKeyboard = true)
                }
            }, 240L)
        } else {
            mainHandler.postDelayed({
                if (scannerActive) {
                    scanStatusPill?.text = defaultScanPrompt()
                }
            }, 1200L)
        }
    }

    private fun saveScannedCodeToPrefs(code: String) {
        val prefs = getSharedPreferences(MainActivity.PREFS_NAME, Context.MODE_PRIVATE)
        val existingRaw = prefs.getString(MainActivity.KEY_RECENT_SCANS, "") ?: ""
        val existing = existingRaw.split("\u001F").filter { it.isNotBlank() }
        val updated = (listOf(code) + existing).distinct().take(10)
        prefs.edit()
            .putString(MainActivity.KEY_LAST_SCAN, code)
            .putString(MainActivity.KEY_RECENT_SCANS, updated.joinToString("\u001F"))
            .apply()
    }

    private fun updateScanModeLabel() {
        scanModePill?.text = if (batchScanMode) "⇄  Batch scan" else "⇄  Single scan"
        scanModePill?.background = if (batchScanMode) {
            makePillDrawable(colorAccentDark, colorAccent, 19f)
        } else {
            makePillDrawable(Color.parseColor("#B3111827"), Color.parseColor("#E61E293B"), 19f)
        }
    }

    private fun toggleTorch() {
        val cam = boundCamera ?: return
        if (!cam.cameraInfo.hasFlashUnit()) return
        torchEnabled = !torchEnabled
        cam.cameraControl.enableTorch(torchEnabled)
        updateTorchStyle()
    }

    private fun updateTorchStyle() {
        torchPill?.background = if (torchEnabled) {
            makePillDrawable(colorAccent, colorAccentPressed, 19f)
        } else {
            makePillDrawable(Color.parseColor("#B3111827"), Color.parseColor("#E61E293B"), 19f)
        }
    }

    // -------------------------------------------------------------------------
    // Top Toolbar & Keyboard Layout
    // -------------------------------------------------------------------------

    private fun buildTopToolbar(): View {
        val bar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(colorTopBar)
            setPadding(dp(6f), dp(7f), dp(6f), dp(7f))
        }

        // Primary vibrant Scan Pill — opens built-in inline camera scanner right inside keyboard!
        val scanPill = TextView(this).apply {
            text = "⌖  Scan"
            setTextColor(Color.WHITE)
            textSize = 15f
            typeface = Typeface.create("sans-serif-medium", Typeface.BOLD)
            gravity = Gravity.CENTER
            background = makePillDrawable(colorAccent, colorAccentPressed, radiusDp = 22f)
            setPadding(dp(16f), dp(8f), dp(16f), dp(8f))
            isClickable = true
            isFocusable = true
            setOnClickListener {
                performKeyFeedback(it, isMajor = true)
                startInlineScanner()
            }
        }
        bar.addView(
            scanPill,
            LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, dp(38f)).apply {
                setMargins(0, 0, dp(10f), 0)
            }
        )

        // Center hint / tap-to-inject latest scan
        val centerText = TextView(this).apply {
            text = "Barcode → text, right here"
            setTextColor(colorTextMuted)
            textSize = 13f
            maxLines = 1
            ellipsize = android.text.TextUtils.TruncateAt.END
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(4f), dp(6f), dp(4f), dp(6f))
            isClickable = true
            isFocusable = true
            setOnClickListener {
                val latest = getSharedPreferences(MainActivity.PREFS_NAME, Context.MODE_PRIVATE)
                    .getString(MainActivity.KEY_LAST_SCAN, "") ?: ""
                if (latest.isNotEmpty()) {
                    performKeyFeedback(it, isMajor = true)
                    injectBarcode(latest)
                } else {
                    performKeyFeedback(it)
                    startInlineScanner()
                }
            }
        }
        toolbarStatusText = centerText
        bar.addView(
            centerText,
            LinearLayout.LayoutParams(0, dp(38f), 1f)
        )

        // Post-scan action compact pill (↵ / ⇥ / ⇥↵ / No ↵)
        val actBtn = TextView(this).apply {
            setTextColor(colorChipText)
            textSize = 12f
            typeface = Typeface.create("sans-serif-medium", Typeface.BOLD)
            gravity = Gravity.CENTER
            background = makePillDrawable(colorSpecialNormal, colorSpecialPressed, radiusDp = 16f)
            setPadding(dp(10f), dp(6f), dp(10f), dp(6f))
            isClickable = true
            isFocusable = true
            setOnClickListener {
                performKeyFeedback(it)
                autoAction = when (autoAction) {
                    "enter" -> "tab"
                    "tab" -> "tabThenEnter"
                    "tabThenEnter" -> "none"
                    else -> "enter"
                }
                getSharedPreferences(MainActivity.PREFS_NAME, Context.MODE_PRIVATE)
                    .edit()
                    .putString(MainActivity.KEY_POST_ACTION, autoAction)
                    .apply()
                updateActionPillLabel()
            }
        }
        actionPill = actBtn
        updateActionPillLabel()
        bar.addView(
            actBtn,
            LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, dp(34f)).apply {
                setMargins(dp(4f), 0, dp(4f), 0)
            }
        )

        // History drawer toggle icon (↺)
        val histBtn = makeToolbarIconButton("↺") {
            historyExpanded = !historyExpanded
            historyDrawer?.visibility = if (historyExpanded) View.VISIBLE else View.GONE
            if (historyExpanded) refreshRecentStrip()
        }
        bar.addView(
            histBtn,
            LinearLayout.LayoutParams(dp(38f), dp(38f)).apply {
                setMargins(dp(2f), 0, dp(2f), 0)
            }
        )

        // Settings gear icon (⚙) — opens Scanner Pro app
        val settingsBtn = makeToolbarIconButton("⚙") {
            openScannerApp()
        }
        bar.addView(
            settingsBtn,
            LinearLayout.LayoutParams(dp(38f), dp(38f)).apply {
                setMargins(dp(2f), 0, 0, 0)
            }
        )

        return bar
    }

    private fun makeToolbarIconButton(symbol: String, onClick: () -> Unit): TextView {
        return TextView(this).apply {
            text = symbol
            setTextColor(colorTextMuted)
            textSize = 19f
            gravity = Gravity.CENTER
            background = makePillDrawable(Color.TRANSPARENT, colorSpecialPressed, radiusDp = 19f)
            isClickable = true
            isFocusable = true
            setOnClickListener {
                performKeyFeedback(it)
                onClick()
            }
        }
    }

    private fun updateActionPillLabel() {
        actionPill?.text = when (autoAction) {
            "enter" -> "↵"
            "tab" -> "⇥"
            "tabThenEnter" -> "⇥↵"
            else -> "No ↵"
        }
    }

    private fun rebuildKeyRows() {
        val container = keysContainer ?: return
        container.removeAllViews()

        val rowHeight = dp(52f)
        val rowMarginV = dp(4f)

        when (currentLayer) {
            KeyboardLayer.LETTERS -> {
                val topLetters = listOf("q", "w", "e", "r", "t", "y", "u", "i", "o", "p")
                val topHints = listOf("1", "2", "3", "4", "5", "6", "7", "8", "9", "0")
                val midLetters = listOf("a", "s", "d", "f", "g", "h", "j", "k", "l")
                val botLetters = listOf("z", "x", "c", "v", "b", "n", "m")

                val r1 = makeRow()
                for (i in topLetters.indices) {
                    val ch = applyShift(topLetters[i])
                    r1.addView(
                        makeCharKey(label = ch, hint = topHints[i], longPressValue = topHints[i]),
                        keyParams(1f, rowHeight, rowMarginV)
                    )
                }
                container.addView(r1)

                val r2 = makeRow()
                r2.addView(View(this), LinearLayout.LayoutParams(0, 1, 0.45f))
                for (ch in midLetters) {
                    r2.addView(
                        makeCharKey(label = applyShift(ch)),
                        keyParams(1f, rowHeight, rowMarginV)
                    )
                }
                r2.addView(View(this), LinearLayout.LayoutParams(0, 1, 0.45f))
                container.addView(r2)

                val r3 = makeRow()
                val shiftActive = shiftState != ShiftState.OFF
                val shiftSymbol = when (shiftState) {
                    ShiftState.OFF -> "⇧"
                    ShiftState.ONCE -> "⬆"
                    ShiftState.CAPS -> "⇪"
                }
                val shiftBtn = makeSpecialKey(
                    label = shiftSymbol,
                    bgColor = if (shiftActive) colorAccent else colorSpecialNormal,
                    pressedColor = if (shiftActive) colorAccentPressed else colorSpecialPressed,
                    textColor = Color.WHITE,
                    textSizeSp = 20f
                ) {
                    handleShiftTap()
                }
                r3.addView(shiftBtn, keyParams(1.48f, rowHeight, rowMarginV))

                for (ch in botLetters) {
                    r3.addView(
                        makeCharKey(label = applyShift(ch)),
                        keyParams(1f, rowHeight, rowMarginV)
                    )
                }

                r3.addView(makeBackspaceKey(), keyParams(1.48f, rowHeight, rowMarginV))
                container.addView(r3)
            }

            KeyboardLayer.SYMBOLS -> {
                val r1Keys = listOf("1", "2", "3", "4", "5", "6", "7", "8", "9", "0")
                val r2Keys = listOf("@", "#", "\$", "_", "&", "-", "+", "(", ")", "/")
                val r3Keys = listOf("*", "\"", "'", ":", ";", "!", "?")

                container.addView(buildSimpleSymbolRow(r1Keys, rowHeight, rowMarginV))
                container.addView(buildSimpleSymbolRow(r2Keys, rowHeight, rowMarginV))

                val r3 = makeRow()
                r3.addView(
                    makeSpecialKey("=\\<", colorSpecialNormal, colorSpecialPressed, colorTextPrimary, 14f) {
                        currentLayer = KeyboardLayer.SYMBOLS_MORE
                        rebuildKeyRows()
                    },
                    keyParams(1.48f, rowHeight, rowMarginV)
                )
                for (ch in r3Keys) {
                    r3.addView(makeCharKey(label = ch), keyParams(1f, rowHeight, rowMarginV))
                }
                r3.addView(makeBackspaceKey(), keyParams(1.48f, rowHeight, rowMarginV))
                container.addView(r3)
            }

            KeyboardLayer.SYMBOLS_MORE -> {
                val r1Keys = listOf("~", "`", "|", "•", "√", "π", "÷", "×", "§", "Δ")
                val r2Keys = listOf("£", "¢", "€", "¥", "^", "°", "=", "{", "}", "\\")
                val r3Keys = listOf("%", "©", "®", "™", "✓", "[", "]")

                container.addView(buildSimpleSymbolRow(r1Keys, rowHeight, rowMarginV))
                container.addView(buildSimpleSymbolRow(r2Keys, rowHeight, rowMarginV))

                val r3 = makeRow()
                r3.addView(
                    makeSpecialKey("?123", colorSpecialNormal, colorSpecialPressed, colorTextPrimary, 14f) {
                        currentLayer = KeyboardLayer.SYMBOLS
                        rebuildKeyRows()
                    },
                    keyParams(1.48f, rowHeight, rowMarginV)
                )
                for (ch in r3Keys) {
                    r3.addView(makeCharKey(label = ch), keyParams(1f, rowHeight, rowMarginV))
                }
                r3.addView(makeBackspaceKey(), keyParams(1.48f, rowHeight, rowMarginV))
                container.addView(r3)
            }
        }

        // Row 4: Bottom bar [?123/ABC] [🌐] [⌖ Inline Scan] [,] [Scanner Pro] [.] [↵]
        val bottomHeight = dp(50f)
        val r4 = makeRow()

        val modeLabel = if (currentLayer == KeyboardLayer.LETTERS) "?123" else "ABC"
        r4.addView(
            makeSpecialKey(modeLabel, colorSpecialNormal, colorSpecialPressed, colorTextPrimary, 14f) {
                currentLayer = if (currentLayer == KeyboardLayer.LETTERS) {
                    KeyboardLayer.SYMBOLS
                } else {
                    KeyboardLayer.LETTERS
                }
                rebuildKeyRows()
            },
            keyParams(1.35f, bottomHeight, rowMarginV)
        )

        r4.addView(
            makeSpecialKey("🌐", colorSpecialNormal, colorSpecialPressed, colorTextPrimary, 18f) {
                val imm = getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager
                imm.showInputMethodPicker()
            },
            keyParams(1.05f, bottomHeight, rowMarginV)
        )

        r4.addView(
            makeSpecialKey("⌖", colorSpecialNormal, colorSpecialPressed, colorAccentPressed, 20f) {
                startInlineScanner()
            },
            keyParams(1.05f, bottomHeight, rowMarginV)
        )

        r4.addView(makeCharKey(label = ","), keyParams(0.85f, bottomHeight, rowMarginV))

        val spaceBar = makeSpecialKey(
            label = "Scanner Pro",
            bgColor = colorKeyNormal,
            pressedColor = colorKeyPressed,
            textColor = colorTextMuted,
            textSizeSp = 13f
        ) {
            currentInputConnection?.commitText(" ", 1)
        }
        r4.addView(spaceBar, keyParams(3.55f, bottomHeight, rowMarginV))

        r4.addView(makeCharKey(label = "."), keyParams(0.85f, bottomHeight, rowMarginV))

        val enterBtn = makeSpecialKey(
            label = enterSymbol(),
            bgColor = colorAccent,
            pressedColor = colorAccentPressed,
            textColor = Color.WHITE,
            textSizeSp = 21f
        ) {
            handleEnterAction()
        }
        enterKeyView = enterBtn
        r4.addView(enterBtn, keyParams(1.55f, bottomHeight, rowMarginV))

        container.addView(r4)
    }

    private fun buildSimpleSymbolRow(
        keys: List<String>,
        rowHeight: Int,
        rowMarginV: Int
    ): LinearLayout {
        val row = makeRow()
        for (ch in keys) {
            row.addView(makeCharKey(label = ch), keyParams(1f, rowHeight, rowMarginV))
        }
        return row
    }

    private fun makeRow(): LinearLayout {
        return LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            )
        }
    }

    private fun keyParams(weight: Float, heightPx: Int, marginV: Int): LinearLayout.LayoutParams {
        val marginH = dp(2.8f)
        return LinearLayout.LayoutParams(0, heightPx, weight).apply {
            setMargins(marginH, marginV, marginH, marginV)
        }
    }

    @SuppressLint("ClickableViewAccessibility")
    private fun makeCharKey(
        label: String,
        hint: String? = null,
        longPressValue: String? = null
    ): View {
        val keyFrame = FrameLayout(this).apply {
            background = makeKeyDrawable(colorKeyNormal, colorKeyPressed)
            isClickable = true
            isFocusable = true
        }

        val mainText = TextView(this).apply {
            text = label
            setTextColor(colorTextPrimary)
            textSize = 21f
            typeface = Typeface.create("sans-serif", Typeface.NORMAL)
            gravity = Gravity.CENTER
        }
        keyFrame.addView(
            mainText,
            FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
            )
        )

        if (hint != null) {
            val hintText = TextView(this).apply {
                text = hint
                setTextColor(colorTextMuted)
                textSize = 10f
                setPadding(0, dp(2f), dp(4f), 0)
            }
            keyFrame.addView(
                hintText,
                FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                    Gravity.TOP or Gravity.END
                )
            )
        }

        var longPressed = false
        val longPressRunnable = Runnable {
            if (longPressValue != null) {
                longPressed = true
                performKeyFeedback(keyFrame, isMajor = true)
                showPreview(keyFrame, longPressValue)
            }
        }

        keyFrame.setOnTouchListener { v, event ->
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    longPressed = false
                    v.isPressed = true
                    performKeyFeedback(v)
                    showPreview(v, label)
                    if (longPressValue != null) {
                        mainHandler.postDelayed(longPressRunnable, 320L)
                    }
                    true
                }
                MotionEvent.ACTION_UP -> {
                    mainHandler.removeCallbacks(longPressRunnable)
                    v.isPressed = false
                    dismissPreview()
                    val output = if (longPressed && longPressValue != null) longPressValue else label
                    commitTypedChar(output)
                    true
                }
                MotionEvent.ACTION_CANCEL -> {
                    mainHandler.removeCallbacks(longPressRunnable)
                    v.isPressed = false
                    dismissPreview()
                    true
                }
                else -> false
            }
        }

        return keyFrame
    }

    @SuppressLint("ClickableViewAccessibility")
    private fun makeBackspaceKey(): View {
        val btn = TextView(this).apply {
            text = "⌫"
            setTextColor(colorTextPrimary)
            textSize = 20f
            gravity = Gravity.CENTER
            background = makeKeyDrawable(colorSpecialNormal, colorSpecialPressed)
            isClickable = true
            isFocusable = true
        }

        val repeatRunnable = object : Runnable {
            override fun run() {
                deleteOneChar()
                performKeyFeedback(btn)
                mainHandler.postDelayed(this, 55L)
            }
        }

        btn.setOnTouchListener { v, event ->
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    v.isPressed = true
                    performKeyFeedback(v)
                    deleteOneChar()
                    mainHandler.postDelayed(repeatRunnable, 380L)
                    true
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    v.isPressed = false
                    mainHandler.removeCallbacks(repeatRunnable)
                    true
                }
                else -> false
            }
        }

        return btn
    }

    @SuppressLint("ClickableViewAccessibility")
    private fun makeSpecialKey(
        label: String,
        bgColor: Int,
        pressedColor: Int,
        textColor: Int,
        textSizeSp: Float,
        onClick: () -> Unit
    ): TextView {
        return TextView(this).apply {
            text = label
            setTextColor(textColor)
            textSize = textSizeSp
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
            gravity = Gravity.CENTER
            background = makeKeyDrawable(bgColor, pressedColor)
            isClickable = true
            isFocusable = true
            setOnTouchListener { v, event ->
                when (event.actionMasked) {
                    MotionEvent.ACTION_DOWN -> {
                        v.isPressed = true
                        performKeyFeedback(v)
                        true
                    }
                    MotionEvent.ACTION_UP -> {
                        v.isPressed = false
                        onClick()
                        true
                    }
                    MotionEvent.ACTION_CANCEL -> {
                        v.isPressed = false
                        true
                    }
                    else -> false
                }
            }
        }
    }

    private fun makeKeyDrawable(normalColor: Int, pressedColor: Int): StateListDrawable {
        val radius = dp(8f).toFloat()
        val shadowOffset = dp(1.5f)

        fun buildLayer(faceColor: Int): LayerDrawable {
            val shadow = GradientDrawable().apply {
                setColor(colorKeyShadow)
                cornerRadius = radius
            }
            val face = GradientDrawable().apply {
                setColor(faceColor)
                cornerRadius = radius
            }
            return LayerDrawable(arrayOf(shadow, face)).apply {
                setLayerInset(1, 0, 0, 0, shadowOffset)
            }
        }

        return StateListDrawable().apply {
            addState(intArrayOf(android.R.attr.state_pressed), buildLayer(pressedColor))
            addState(intArrayOf(), buildLayer(normalColor))
        }
    }

    private fun makePillDrawable(normalColor: Int, pressedColor: Int, radiusDp: Float): StateListDrawable {
        val radius = dp(radiusDp).toFloat()
        val normal = GradientDrawable().apply {
            setColor(normalColor)
            cornerRadius = radius
        }
        val pressed = GradientDrawable().apply {
            setColor(pressedColor)
            cornerRadius = radius
        }
        return StateListDrawable().apply {
            addState(intArrayOf(android.R.attr.state_pressed), pressed)
            addState(intArrayOf(), normal)
        }
    }

    private fun showPreview(anchor: View, text: String) {
        val root = rootFrame ?: return
        if (previewPopup == null) {
            val tv = TextView(this).apply {
                setTextColor(Color.WHITE)
                textSize = 28f
                typeface = Typeface.create("sans-serif-medium", Typeface.BOLD)
                gravity = Gravity.CENTER
                background = GradientDrawable().apply {
                    setColor(colorAccentDark)
                    cornerRadius = dp(12f).toFloat()
                    setStroke(dp(1f), colorAccentPressed)
                }
                elevation = dp(6f).toFloat()
            }
            previewTextView = tv
            previewPopup = PopupWindow(tv, dp(56f), dp(62f), false).apply {
                isTouchable = false
                isClippingEnabled = false
            }
        }
        previewTextView?.text = text
        val loc = IntArray(2)
        anchor.getLocationInWindow(loc)
        val popupW = dp(56f)
        val popupH = dp(62f)
        val x = loc[0] + (anchor.width - popupW) / 2
        val y = loc[1] - popupH - dp(8f)

        val popup = previewPopup ?: return
        if (popup.isShowing) {
            popup.update(x, y, popupW, popupH)
        } else {
            try {
                popup.showAtLocation(root, Gravity.NO_GRAVITY, x, y)
            } catch (_: Throwable) {
            }
        }
    }

    private fun dismissPreview() {
        try {
            previewPopup?.dismiss()
        } catch (_: Throwable) {
        }
    }

    private fun applyShift(letter: String): String {
        return if (shiftState == ShiftState.OFF) letter.lowercase() else letter.uppercase()
    }

    private fun handleShiftTap() {
        val now = System.currentTimeMillis()
        shiftState = when (shiftState) {
            ShiftState.OFF -> ShiftState.ONCE
            ShiftState.ONCE -> if (now - lastShiftTapMs < 350L) ShiftState.CAPS else ShiftState.OFF
            ShiftState.CAPS -> ShiftState.OFF
        }
        lastShiftTapMs = now
        rebuildKeyRows()
    }

    private fun commitTypedChar(value: String) {
        currentInputConnection?.commitText(value, 1)
        if (shiftState == ShiftState.ONCE && currentLayer == KeyboardLayer.LETTERS) {
            shiftState = ShiftState.OFF
            rebuildKeyRows()
        }
    }

    private fun deleteOneChar() {
        val ic = currentInputConnection ?: return
        val selected = ic.getSelectedText(0)
        if (!selected.isNullOrEmpty()) {
            ic.commitText("", 1)
        } else {
            ic.deleteSurroundingText(1, 0)
        }
    }

    private fun enterSymbol(): String {
        return when (currentImeAction) {
            EditorInfo.IME_ACTION_SEARCH -> "⌕"
            EditorInfo.IME_ACTION_SEND -> "➤"
            EditorInfo.IME_ACTION_NEXT -> "⇥"
            EditorInfo.IME_ACTION_DONE -> "✓"
            else -> "↵"
        }
    }

    private fun updateEnterKeyLabel() {
        enterKeyView?.text = enterSymbol()
    }

    private fun handleEnterAction() {
        val ic = currentInputConnection ?: return
        when (currentImeAction) {
            EditorInfo.IME_ACTION_SEARCH,
            EditorInfo.IME_ACTION_SEND,
            EditorInfo.IME_ACTION_GO,
            EditorInfo.IME_ACTION_NEXT,
            EditorInfo.IME_ACTION_DONE -> ic.performEditorAction(currentImeAction)
            else -> sendDownUpKeyEvents(KeyEvent.KEYCODE_ENTER)
        }
    }

    private fun performKeyFeedback(view: View, isMajor: Boolean = false) {
        if (vibrateEnabled) {
            val flag = if (isMajor) {
                HapticFeedbackConstants.LONG_PRESS
            } else {
                HapticFeedbackConstants.KEYBOARD_TAP
            }
            view.performHapticFeedback(
                flag,
                HapticFeedbackConstants.FLAG_IGNORE_GLOBAL_SETTING
            )
        }
        if (beepEnabled) {
            audioManager?.playSoundEffect(AudioManager.FX_KEY_CLICK, 0.45f)
        }
    }

    private fun playScanBeep() {
        if (!beepEnabled) return
        ScanBeepPlayer.play()
    }

    private fun openScannerApp() {
        val launch = Intent(this, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        }
        startActivity(launch)
    }

    private fun refreshRecentStrip() {
        val prefs = getSharedPreferences(MainActivity.PREFS_NAME, Context.MODE_PRIVATE)
        val latest = prefs.getString(MainActivity.KEY_LAST_SCAN, "") ?: ""
        toolbarStatusText?.text = if (latest.isNotEmpty()) {
            "Tap to type: $latest"
        } else {
            "Barcode → text, right here"
        }
        toolbarStatusText?.setTextColor(if (latest.isNotEmpty()) colorChipText else colorTextMuted)

        val strip = recentStrip ?: return
        strip.removeAllViews()
        val raw = prefs.getString(MainActivity.KEY_RECENT_SCANS, "") ?: ""
        val items = raw.split("\u001F").filter { it.isNotBlank() }.distinct().take(10)

        if (items.isEmpty()) {
            strip.addView(
                TextView(this).apply {
                    text = "No recent scans yet — tap Scan to capture"
                    setTextColor(colorTextMuted)
                    textSize = 12f
                    setPadding(dp(10f), dp(6f), dp(10f), dp(6f))
                }
            )
            return
        }

        for (code in items) {
            val chip = TextView(this).apply {
                text = code
                setTextColor(colorChipText)
                textSize = 13f
                typeface = Typeface.MONOSPACE
                background = makePillDrawable(colorChipBg, colorChipPressed, radiusDp = 16f)
                setPadding(dp(12f), dp(7f), dp(12f), dp(7f))
                isClickable = true
                isFocusable = true
                setOnClickListener {
                    performKeyFeedback(it, isMajor = true)
                    injectBarcode(code)
                }
            }
            strip.addView(
                chip,
                LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT
                ).apply { setMargins(dp(4f), dp(2f), dp(4f), dp(2f)) }
            )
        }
    }

    private fun injectBarcode(code: String) {
        val ic = currentInputConnection ?: return
        ic.commitText(code, 1)
        playScanBeep()
        when (autoAction) {
            "enter" -> sendDownUpKeyEvents(KeyEvent.KEYCODE_ENTER)
            "tab" -> sendDownUpKeyEvents(KeyEvent.KEYCODE_TAB)
            "tabThenEnter" -> {
                sendDownUpKeyEvents(KeyEvent.KEYCODE_TAB)
                sendDownUpKeyEvents(KeyEvent.KEYCODE_ENTER)
            }
        }
    }

    /**
     * Draws viewfinder corner brackets, subtle outer scrim, animated laser scan beam,
     * and brief green flash when a barcode is captured.
     */
    private class InlineScannerOverlayView(context: Context) : View(context) {
        private val density = context.resources.displayMetrics.density
        private fun fdp(v: Float) = v * density

        private val scrimPaint = Paint().apply {
            color = Color.parseColor("#66000000")
            style = Paint.Style.FILL
        }
        private val bracketPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            style = Paint.Style.STROKE
            strokeWidth = fdp(3.5f)
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }
        private val laserPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#38BDF8")
            style = Paint.Style.STROKE
            strokeWidth = fdp(2.5f)
            strokeCap = Paint.Cap.ROUND
        }
        private val laserGlowPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#5538BDF8")
            style = Paint.Style.STROKE
            strokeWidth = fdp(8f)
            strokeCap = Paint.Cap.ROUND
        }

        private var laserProgress = 0.5f
        private var successFlash = false
        private var animator: ValueAnimator? = null

        fun startAnimation() {
            stopAnimation()
            animator = ValueAnimator.ofFloat(0.12f, 0.88f).apply {
                duration = 1400L
                repeatCount = ValueAnimator.INFINITE
                repeatMode = ValueAnimator.REVERSE
                interpolator = LinearInterpolator()
                addUpdateListener {
                    laserProgress = it.animatedValue as Float
                    invalidate()
                }
                start()
            }
        }

        fun stopAnimation() {
            animator?.cancel()
            animator = null
        }

        fun flashSuccess() {
            successFlash = true
            invalidate()
            postDelayed({
                successFlash = false
                invalidate()
            }, 260L)
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            val w = width.toFloat()
            val h = height.toFloat()
            if (w <= 0f || h <= 0f) return

            val boxW = w * 0.82f
            val boxH = (h * 0.54f).coerceAtLeast(fdp(110f))
            val left = (w - boxW) / 2f
            val top = (h - boxH) / 2f + fdp(4f)
            val right = left + boxW
            val bottom = top + boxH
            val box = RectF(left, top, right, bottom)

            // Subtle outer scrim around viewfinder
            canvas.drawRect(0f, 0f, w, box.top, scrimPaint)
            canvas.drawRect(0f, box.bottom, w, h, scrimPaint)
            canvas.drawRect(0f, box.top, box.left, box.bottom, scrimPaint)
            canvas.drawRect(box.right, box.top, w, box.bottom, scrimPaint)

            // Corner brackets
            bracketPaint.color = if (successFlash) Color.parseColor("#22C55E") else Color.WHITE
            val cLen = fdp(24f)
            val path = Path().apply {
                // Top-left
                moveTo(box.left, box.top + cLen); lineTo(box.left, box.top); lineTo(box.left + cLen, box.top)
                // Top-right
                moveTo(box.right - cLen, box.top); lineTo(box.right, box.top); lineTo(box.right, box.top + cLen)
                // Bottom-left
                moveTo(box.left, box.bottom - cLen); lineTo(box.left, box.bottom); lineTo(box.left + cLen, box.bottom)
                // Bottom-right
                moveTo(box.right - cLen, box.bottom); lineTo(box.right, box.bottom); lineTo(box.right, box.bottom - cLen)
            }
            canvas.drawPath(path, bracketPaint)

            // Animated horizontal scan laser beam
            val laserY = box.top + box.height() * laserProgress
            val inset = fdp(10f)
            laserPaint.color = if (successFlash) Color.parseColor("#22C55E") else Color.parseColor("#38BDF8")
            laserGlowPaint.color = if (successFlash) Color.parseColor("#5522C55E") else Color.parseColor("#5538BDF8")
            canvas.drawLine(box.left + inset, laserY, box.right - inset, laserY, laserGlowPaint)
            canvas.drawLine(box.left + inset, laserY, box.right - inset, laserY, laserPaint)
        }
    }
}
