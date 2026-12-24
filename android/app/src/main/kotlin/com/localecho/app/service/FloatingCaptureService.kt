package com.localecho.app.service

import android.Manifest
import android.animation.ValueAnimator
import android.annotation.SuppressLint
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.content.res.Configuration
import android.database.ContentObserver
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Rect
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.hardware.display.DisplayManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.MediaStore
import android.provider.Settings
import android.util.Log
import android.util.TypedValue
import android.view.Display
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.view.animation.DecelerateInterpolator
import android.view.animation.PathInterpolator
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import androidx.core.content.ContextCompat
import com.localecho.app.MainActivity
import com.localecho.app.R
import com.localecho.app.notification.NotificationHelper
import com.localecho.app.worker.WorkScheduler
import java.util.function.Consumer
import kotlin.math.abs
import kotlin.math.roundToInt

/**
 * Minimalist side-mounted capture handle with a buttery-smooth spring morph into
 * a compact recording pill, plus automatic hiding during screen recording and screenshots.
 *
 * - Never sets FLAG_SECURE so screenshots and screen recordings are never blocked.
 * - Auto-hides smoothly while screen recording is active:
 *     - Android 15+ (API 35): native WindowManager.addScreenRecordingCallback
 *     - Android 8–14: DisplayManager.DisplayListener virtual/recording display detection
 *   and briefly fades out when a new screenshot is detected via MediaStore.
 * - IDLE: Pure slim dim-grey vertical pill bar (`4dp × 62dp`) floating `5dp` from
 *   the screen edge with a generous invisible touch zone (`34dp × 88dp`).
 * - TAP OR SWIPE INWARD: Live elastic tension feedback on swipe with haptic detent;
 *   smoothly morphs inward into a compact obsidian recording pill (`112dp × 36dp`)
 *   showing a live 4-bar waveform, tabular timer, and Stop icon.
 * - STOP RECORDING: Immediately collapses cleanly back into the slim edge handle;
 *   transcription progress is shown solely via notification (zero screen clutter).
 * - VERTICAL DRAG: Reposition smoothly along the edge (or drag across screen to
 *   switch sides); position persists across reboots.
 * - LONG-PRESS (idle): Opens Sada directly.
 */
class FloatingCaptureService : Service() {

    private var windowManager: WindowManager? = null
    private var displayManager: DisplayManager? = null

    private var rootWrapper: FrameLayout? = null
    private var morphCard: FrameLayout? = null
    private var activeRow: LinearLayout? = null
    private val waveBars = mutableListOf<View>()
    private var statusText: TextView? = null
    private var stopIcon: ImageView? = null
    private var windowParams: WindowManager.LayoutParams? = null
    private val cardBackground = GradientDrawable()

    private val handler = Handler(Looper.getMainLooper())
    private var timerRunnable: Runnable? = null
    private var dimRunnable: Runnable? = null
    private var screenshotRestoreRunnable: Runnable? = null
    private var morphAnimator: ValueAnimator? = null
    private var stretchAnimator: ValueAnimator? = null
    private var snapAnimator: ValueAnimator? = null

    private var recordingStartMs: Long = 0L
    private var isRightEdge: Boolean = true
    private var isRecordingMode: Boolean = false
    private var morphFraction: Float = 0f
    private var currentPullPx: Float = 0f
    private var lastAmplitude: Float = 0f

    private var hiddenForScreenRecord: Boolean = false
    private var hiddenForScreenshot: Boolean = false
    private var screenRecordCallbackRegistered: Boolean = false
    private var screenRecordCallback: Consumer<Int>? = null
    private var displayListener: DisplayManager.DisplayListener? = null
    private var screenshotObserver: ContentObserver? = null

    // Crisp spring-like decelerating curve for fluid open/close morphing
    private val morphInterpolator = PathInterpolator(0.18f, 0.96f, 0.30f, 1.0f)

    @Volatile
    private var explicitlyStopped: Boolean = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        isRunning = true
        instance = this
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_HIDE -> {
                explicitlyStopped = true
                setBubblePreference(this, false)
                com.localecho.app.worker.HandleWatchdogWorker.cancelIfUnused(this)
                removeOverlay()
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_SYNC_STATE -> {
                syncVisualStateFromGlobals()
                return START_STICKY
            }
        }

        explicitlyStopped = false
        if (!Settings.canDrawOverlays(this)) {
            Log.w(TAG, "Overlay permission not granted; stopping FloatingCaptureService.")
            explicitlyStopped = true
            setBubblePreference(this, false)
            stopSelf()
            return START_NOT_STICKY
        }

        if (!startForegroundSafe()) {
            scheduleSelfRestart(delayMs = 2500L)
            stopSelf()
            return START_NOT_STICKY
        }
        com.localecho.app.worker.HandleWatchdogWorker.schedule(this)
        if (rootWrapper == null) {
            createEdgeHandleOverlay()
            registerScreenCaptureMonitors()
        }
        syncVisualStateFromGlobals()
        return START_STICKY
    }

    private fun startForegroundSafe(): Boolean {
        val notification = NotificationHelper.buildOverlayServiceNotification(this)
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                startForeground(
                    NotificationHelper.NOTIFICATION_ID_OVERLAY,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
                )
            } else {
                startForeground(NotificationHelper.NOTIFICATION_ID_OVERLAY, notification)
            }
            true
        } catch (e: Exception) {
            Log.w(TAG, "Unable to promote FloatingCaptureService to foreground", e)
            false
        }
    }

    @SuppressLint("ClickableViewAccessibility")
    private fun createEdgeHandleOverlay() {
        val wm = getSystemService(Context.WINDOW_SERVICE) as WindowManager
        windowManager = wm

        val metrics = resources.displayMetrics
        val prefs = getSharedPreferences(WorkScheduler.PREFS_NAME, Context.MODE_PRIVATE)
        val savedY = prefs.getInt(PREF_HANDLE_Y, (metrics.heightPixels * 0.46f).toInt())
        isRightEdge = prefs.getBoolean(PREF_HANDLE_RIGHT_EDGE, true)

        val overlayType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }

        // NO FLAG_SECURE: screenshots and screen videos are never blocked.
        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            overlayType,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = edgeGravity(isRightEdge)
            x = 0
            y = clampY(savedY, metrics.heightPixels, dp(TOUCH_HEIGHT_DP))
        }
        windowParams = params

        // Generous invisible touch target around the slim side-mounted bar
        val wrapper = FrameLayout(this).apply {
            clipChildren = false
            clipToPadding = false
            isHapticFeedbackEnabled = true
            contentDescription = "Sadaa edge handle. Tap or swipe inward to record."
            minimumWidth = dp(TOUCH_WIDTH_DP)
            minimumHeight = dp(TOUCH_HEIGHT_DP)
        }

        // Single morphing capsule: slim dim-grey bar (0f) <-> compact recording pill (1f)
        val card = FrameLayout(this).apply {
            clipChildren = true
            clipToPadding = true
            background = cardBackground
            elevation = 0f
            alpha = 1f
        }

        // Compact recording row: live 4-bar waveform + tabular timer + stop square
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            alpha = 0f
            visibility = View.INVISIBLE
            setPadding(dp(11), 0, dp(10), 0)
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
        }

        val waveRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                dp(16)
            )
        }
        waveBars.clear()
        val initialHeights = listOf(5, 10, 7, 4)
        for (i in initialHeights.indices) {
            val bar = View(this).apply {
                background = GradientDrawable().apply {
                    shape = GradientDrawable.RECTANGLE
                    cornerRadius = dp(999).toFloat()
                    setColor(Color.WHITE)
                }
                layoutParams = LinearLayout.LayoutParams(
                    dpf(2.5f).roundToInt().coerceAtLeast(2),
                    dp(initialHeights[i])
                ).apply {
                    if (i > 0) marginStart = dp(2)
                }
            }
            waveBars.add(bar)
            waveRow.addView(bar)
        }

        val label = TextView(this).apply {
            text = "00:00"
            maxLines = 1
            includeFontPadding = false
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
            fontFeatureSettings = "tnum"
            setTextColor(Color.WHITE)
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply {
                marginStart = dp(8)
                marginEnd = dp(9)
            }
        }

        val stop = ImageView(this).apply {
            layoutParams = LinearLayout.LayoutParams(dp(15), dp(15))
            setImageResource(R.drawable.ic_stop_notification)
            setColorFilter(Color.WHITE)
        }

        row.addView(waveRow)
        row.addView(label)
        row.addView(stop)
        card.addView(row)

        val cardLp = FrameLayout.LayoutParams(
            dp(HANDLE_WIDTH_DP),
            dp(HANDLE_HEIGHT_DP),
            cardAnchorGravity(isRightEdge)
        )
        wrapper.addView(card, cardLp)

        rootWrapper = wrapper
        morphCard = card
        activeRow = row
        statusText = label
        stopIcon = stop

        applyMorphFrame(0f, pullPx = 0f)
        attachTouchInteractions(wrapper)

        try {
            wm.addView(wrapper, params)
            wrapper.post { updateGestureExclusion(wrapper) }
            scheduleIdleDim()
        } catch (e: Exception) {
            Log.e(TAG, "Failed to attach edge capture handle", e)
            stopSelf()
        }
    }

    @SuppressLint("ClickableViewAccessibility")
    private fun attachTouchInteractions(wrapper: FrameLayout) {
        val touchSlopPx = dp(8).toFloat()
        val swipeTriggerPx = dp(SWIPE_TRIGGER_DP).toFloat()
        val sideSwitchPx = (resources.displayMetrics.widthPixels * 0.36f)
            .coerceAtLeast(dp(130).toFloat())

        var downRawX = 0f
        var downRawY = 0f
        var startWinY = 0
        var startDragWinX = 0
        var mode = TouchGesture.NONE
        var swipeDetentFired = false
        var longPressTriggered = false

        val longPressRunnable = Runnable {
            if (mode == TouchGesture.NONE && !isRecordingMode) {
                longPressTriggered = true
                wrapper.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                openMainApp()
            }
        }

        wrapper.setOnTouchListener { _, event ->
            val p = windowParams ?: return@setOnTouchListener false
            when (event.action) {
                MotionEvent.ACTION_DOWN -> {
                    snapAnimator?.cancel()
                    stretchAnimator?.cancel()
                    cancelIdleDim()
                    downRawX = event.rawX
                    downRawY = event.rawY
                    startWinY = p.y
                    val m = resources.displayMetrics
                    val w = wrapper.width.coerceAtLeast(dp(TOUCH_WIDTH_DP))
                    startDragWinX = if (isRightEdge) m.widthPixels - w else 0
                    mode = TouchGesture.NONE
                    swipeDetentFired = false
                    longPressTriggered = false
                    morphCard?.animate()?.alpha(1f)?.setDuration(80L)?.start()
                    if (!isRecordingMode) {
                        handler.postDelayed(longPressRunnable, 520L)
                    }
                    true
                }

                MotionEvent.ACTION_MOVE -> {
                    val dx = event.rawX - downRawX
                    val dy = event.rawY - downRawY
                    val inwardDx = if (isRightEdge) -dx else dx

                    if (mode == TouchGesture.NONE && (abs(dx) > touchSlopPx || abs(dy) > touchSlopPx)) {
                        handler.removeCallbacks(longPressRunnable)
                        mode = when {
                            !isRecordingMode &&
                                inwardDx > touchSlopPx &&
                                inwardDx >= abs(dy) * 0.78f -> TouchGesture.SWIPE_INWARD
                            isRecordingMode -> TouchGesture.FREE_DRAG
                            else -> TouchGesture.VERTICAL_DRAG
                        }
                        if (mode == TouchGesture.FREE_DRAG) {
                            p.gravity = Gravity.TOP or Gravity.START
                            p.x = startDragWinX
                            safeUpdateLayout(wrapper, p)
                        }
                    }

                    when (mode) {
                        TouchGesture.SWIPE_INWARD -> {
                            val clampedInward = inwardDx.coerceAtLeast(0f)
                            if (clampedInward >= sideSwitchPx) {
                                mode = TouchGesture.FREE_DRAG
                                animatePullBack()
                                p.gravity = Gravity.TOP or Gravity.START
                                p.x = (startDragWinX + dx.toInt()).coerceIn(
                                    0,
                                    (resources.displayMetrics.widthPixels - wrapper.width)
                                        .coerceAtLeast(0)
                                )
                                p.y = clampY(
                                    startWinY + dy.toInt(),
                                    resources.displayMetrics.heightPixels,
                                    wrapper.height
                                )
                                safeUpdateLayout(wrapper, p)
                            } else {
                                val pull = elasticStretch(clampedInward, dp(30).toFloat())
                                currentPullPx = pull
                                applyMorphFrame(morphFraction, pullPx = pull)
                                if (clampedInward >= swipeTriggerPx && !swipeDetentFired) {
                                    swipeDetentFired = true
                                    wrapper.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                                } else if (clampedInward < swipeTriggerPx * 0.65f && swipeDetentFired) {
                                    swipeDetentFired = false
                                }
                            }
                        }

                        TouchGesture.VERTICAL_DRAG -> {
                            val m = resources.displayMetrics
                            val h = wrapper.height.coerceAtLeast(dp(TOUCH_HEIGHT_DP))
                            p.y = clampY(startWinY + dy.toInt(), m.heightPixels, h)
                            safeUpdateLayout(wrapper, p)
                            if (abs(dx) > sideSwitchPx) {
                                mode = TouchGesture.FREE_DRAG
                                p.gravity = Gravity.TOP or Gravity.START
                                p.x = (startDragWinX + dx.toInt()).coerceIn(
                                    0,
                                    (m.widthPixels - wrapper.width).coerceAtLeast(0)
                                )
                                safeUpdateLayout(wrapper, p)
                            }
                        }

                        TouchGesture.FREE_DRAG -> {
                            val m = resources.displayMetrics
                            val w = wrapper.width.coerceAtLeast(dp(TOUCH_WIDTH_DP))
                            val h = wrapper.height.coerceAtLeast(dp(TOUCH_HEIGHT_DP))
                            p.x = (startDragWinX + dx.toInt())
                                .coerceIn(0, (m.widthPixels - w).coerceAtLeast(0))
                            p.y = clampY(startWinY + dy.toInt(), m.heightPixels, h)
                            safeUpdateLayout(wrapper, p)
                        }

                        TouchGesture.NONE -> Unit
                    }
                    true
                }

                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    handler.removeCallbacks(longPressRunnable)
                    val dx = event.rawX - downRawX
                    val inwardDx = if (isRightEdge) -dx else dx
                    val isUp = event.action == MotionEvent.ACTION_UP

                    when (mode) {
                        TouchGesture.SWIPE_INWARD -> {
                            if (isUp && inwardDx >= swipeTriggerPx) {
                                hapticConfirm(wrapper)
                                onTriggerActivated()
                            } else {
                                animatePullBack()
                                scheduleIdleDim()
                            }
                        }

                        TouchGesture.VERTICAL_DRAG -> {
                            savePosition(p.y, isRightEdge)
                            wrapper.post { updateGestureExclusion(wrapper) }
                            scheduleIdleDim()
                        }

                        TouchGesture.FREE_DRAG -> {
                            snapWrapperToNearestEdge(wrapper, p)
                        }

                        TouchGesture.NONE -> {
                            if (isUp && !longPressTriggered) {
                                hapticConfirm(wrapper)
                                onTriggerActivated()
                            } else {
                                scheduleIdleDim()
                            }
                        }
                    }
                    mode = TouchGesture.NONE
                    true
                }

                else -> false
            }
        }
    }

    private enum class TouchGesture { NONE, SWIPE_INWARD, VERTICAL_DRAG, FREE_DRAG }

    private fun elasticStretch(rawPull: Float, maxPx: Float): Float {
        if (rawPull <= 0f) return 0f
        return maxPx * (rawPull / (rawPull + maxPx * 1.1f))
    }

    private fun animatePullBack() {
        stretchAnimator?.cancel()
        val start = currentPullPx
        if (start <= 0.1f) {
            currentPullPx = 0f
            return
        }
        stretchAnimator = ValueAnimator.ofFloat(start, 0f).apply {
            duration = 200L
            interpolator = DecelerateInterpolator()
            addUpdateListener { anim ->
                currentPullPx = anim.animatedValue as Float
                applyMorphFrame(morphFraction, pullPx = currentPullPx)
            }
            start()
        }
    }

    private fun hapticConfirm(view: View) {
        view.performHapticFeedback(
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                HapticFeedbackConstants.CONFIRM
            } else {
                HapticFeedbackConstants.VIRTUAL_KEY
            }
        )
    }

    private fun onTriggerActivated() {
        if (!isRecordingMode) {
            val hasMic = ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.RECORD_AUDIO
            ) == PackageManager.PERMISSION_GRANTED
            if (!hasMic) {
                animatePullBack()
                Toast.makeText(
                    this,
                    "Allow microphone permission in Sadaa first.",
                    Toast.LENGTH_SHORT
                ).show()
                openMainApp()
                return
            }
            recordingStartMs = System.currentTimeMillis()
            transitionToRecording(true)
            try {
                VoiceCaptureService.startCapture(applicationContext)
            } catch (e: Exception) {
                Log.w(TAG, "Direct start failed from edge handle; launching trampoline", e)
                QuickCaptureTrampolineActivity.launch(
                    applicationContext,
                    VoiceCaptureService.ACTION_START
                )
            }
        } else {
            // Immediately morph cleanly back to the slim edge handle; notification shows transcription status.
            transitionToRecording(false)
            try {
                VoiceCaptureService.stopCapture(applicationContext)
            } catch (e: Exception) {
                Log.e(TAG, "Failed stopping capture from edge handle", e)
            }
        }
    }

    private fun snapWrapperToNearestEdge(wrapper: FrameLayout, params: WindowManager.LayoutParams) {
        val m = resources.displayMetrics
        val w = wrapper.width.coerceAtLeast(dp(TOUCH_WIDTH_DP))
        val h = wrapper.height.coerceAtLeast(dp(TOUCH_HEIGHT_DP))
        val centerX = params.x + w / 2f
        val newRightEdge = centerX >= m.widthPixels / 2f
        val targetStartX = if (newRightEdge) (m.widthPixels - w).coerceAtLeast(0) else 0
        val clampedY = clampY(params.y, m.heightPixels, h)
        params.y = clampedY

        isRightEdge = newRightEdge
        savePosition(clampedY, isRightEdge)

        snapAnimator?.cancel()
        val startX = params.x
        snapAnimator = ValueAnimator.ofInt(startX, targetStartX).apply {
            duration = 230L
            interpolator = morphInterpolator
            addUpdateListener { anim ->
                params.x = anim.animatedValue as Int
                safeUpdateLayout(wrapper, params)
            }
            addListener(object : android.animation.AnimatorListenerAdapter() {
                override fun onAnimationEnd(animation: android.animation.Animator) {
                    params.gravity = edgeGravity(isRightEdge)
                    params.x = 0
                    safeUpdateLayout(wrapper, params)
                    reanchorCardGravity()
                    applyMorphFrame(morphFraction, pullPx = 0f)
                    wrapper.post { updateGestureExclusion(wrapper) }
                    scheduleIdleDim()
                }
            })
            start()
        }
    }

    private fun reanchorCardGravity() {
        val card = morphCard ?: return
        val lp = card.layoutParams as? FrameLayout.LayoutParams ?: return
        lp.gravity = cardAnchorGravity(isRightEdge)
        card.layoutParams = lp
    }

    private fun savePosition(y: Int, rightEdge: Boolean) {
        getSharedPreferences(WorkScheduler.PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putInt(PREF_HANDLE_Y, y)
            .putBoolean(PREF_HANDLE_RIGHT_EDGE, rightEdge)
            .apply()
    }

    private fun openMainApp() {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        startActivity(launchIntent)
    }

    private fun syncVisualStateFromGlobals() {
        handler.post {
            if (VoiceCaptureService.isCapturing) {
                recordingStartMs = VoiceCaptureService.captureStartTimeMs.takeIf { it > 0L }
                    ?: System.currentTimeMillis()
                transitionToRecording(true)
            } else {
                // Intentionally stay collapsed while transcribing — notification conveys progress.
                transitionToRecording(false)
            }
        }
    }

    private fun transitionToRecording(recording: Boolean) {
        if (isRecordingMode == recording) {
            return
        }
        isRecordingMode = recording
        val card = morphCard ?: return
        val label = statusText ?: return

        if (recording) {
            cancelIdleDim()
            label.text = formatDuration(System.currentTimeMillis() - recordingStartMs)
            card.alpha = 1f
            animateMorphTo(1f, durationMs = 310L)
            startTimer()
        } else {
            stopTimer()
            lastAmplitude = 0f
            animateMorphTo(0f, durationMs = 260L)
            scheduleIdleDim()
        }
    }

    private fun animateMorphTo(target: Float, durationMs: Long) {
        morphAnimator?.cancel()
        stretchAnimator?.cancel()
        val start = morphFraction
        val startPull = currentPullPx
        if (abs(start - target) < 0.005f && startPull < 0.5f) {
            morphFraction = target
            currentPullPx = 0f
            applyMorphFrame(target, pullPx = 0f)
            return
        }

        morphAnimator = ValueAnimator.ofFloat(0f, 1f).apply {
            duration = durationMs
            interpolator = morphInterpolator
            addUpdateListener { anim ->
                val f = anim.animatedValue as Float
                morphFraction = start + (target - start) * f
                currentPullPx = startPull * (1f - f)
                applyMorphFrame(morphFraction, pullPx = currentPullPx)
            }
            addListener(object : android.animation.AnimatorListenerAdapter() {
                override fun onAnimationEnd(animation: android.animation.Animator) {
                    morphFraction = target
                    currentPullPx = 0f
                    applyMorphFrame(target, pullPx = 0f)
                    rootWrapper?.let { w -> w.post { updateGestureExclusion(w) } }
                }
            })
            start()
        }
    }

    /**
     * Smoothly morphs the single rounded capsule between:
     *   - t = 0f: slim dim-grey bar (`4dp × 62dp`) floating `5dp` from screen edge
     *   - t = 1f: compact obsidian recording pill (`112dp × 36dp`) floating `10dp` from edge
     */
    private fun applyMorphFrame(tRaw: Float, pullPx: Float) {
        val t = tRaw.coerceIn(0f, 1f)
        val card = morphCard ?: return
        val row = activeRow ?: return
        val lp = card.layoutParams as? FrameLayout.LayoutParams ?: return

        val pullNorm = (pullPx / dp(30).toFloat()).coerceIn(0f, 1f) * (1f - t)
        val widthPx = (
            lerp(dp(HANDLE_WIDTH_DP).toFloat(), dp(RECORDING_WIDTH_DP).toFloat(), t) +
                pullPx * 0.42f * (1f - t)
            ).roundToInt().coerceAtLeast(dp(HANDLE_WIDTH_DP))
        val heightPx = (
            lerp(dp(HANDLE_HEIGHT_DP).toFloat(), dp(CAPSULE_HEIGHT_DP).toFloat(), t) -
                pullNorm * dp(10).toFloat()
            ).roundToInt().coerceAtLeast(dp(CAPSULE_HEIGHT_DP))
        val edgeGapPx = (
            lerp(dp(HANDLE_EDGE_GAP_DP).toFloat(), dp(CAPSULE_EDGE_GAP_DP).toFloat(), t) +
                pullPx * 0.48f * (1f - t)
            ).roundToInt()

        lp.width = widthPx
        lp.height = heightPx
        lp.gravity = cardAnchorGravity(isRightEdge)
        if (isRightEdge) {
            lp.rightMargin = edgeGapPx
            lp.leftMargin = 0
        } else {
            lp.leftMargin = edgeGapPx
            lp.rightMargin = 0
        }
        card.layoutParams = lp

        // Blend seamlessly from subtle dim-grey handle -> deep obsidian recording pill
        val colorT = (t + pullNorm * 0.35f).coerceIn(0f, 1f)
        val bgColor = lerpArgb(IDLE_HANDLE_COLOR, RECORDING_PILL_COLOR, colorT)
        val strokeAlpha = (t * 70f).roundToInt().coerceIn(0, 255)

        cardBackground.shape = GradientDrawable.RECTANGLE
        cardBackground.cornerRadius = dp(999).toFloat()
        cardBackground.setColor(bgColor)
        if (strokeAlpha > 2) {
            cardBackground.setStroke(dp(1), Color.argb(strokeAlpha, 255, 255, 255))
        } else {
            cardBackground.setStroke(0, Color.TRANSPARENT)
        }
        card.elevation = lerp(0f, dp(10).toFloat(), t)

        // Compact waveform + timer + stop row glides in cleanly over the second half of morph
        val contentAlpha = ((t - 0.36f) / 0.64f).coerceIn(0f, 1f)
        row.alpha = contentAlpha
        val slideOffset = (1f - contentAlpha) * dp(8).toFloat() * (if (isRightEdge) 1f else -1f)
        row.translationX = slideOffset
        row.visibility = if (contentAlpha > 0.01f) View.VISIBLE else View.INVISIBLE
    }

    private fun applyLiveAmplitude(amp: Float) {
        if (!isRecordingMode) return
        lastAmplitude = maxOf(amp, lastAmplitude * 0.64f).coerceIn(0f, 1f)
        val multipliers = floatArrayOf(0.54f, 1.0f, 0.80f, 0.46f)
        for (i in waveBars.indices) {
            val bar = waveBars[i]
            val lp = bar.layoutParams as? LinearLayout.LayoutParams ?: continue
            val targetDp = (3.5f + 10.5f * lastAmplitude * multipliers[i])
                .roundToInt()
                .coerceIn(4, 14)
            lp.height = dp(targetDp)
            bar.layoutParams = lp
        }
    }

    private fun startTimer() {
        stopTimer()
        val r = object : Runnable {
            override fun run() {
                if (!isRecordingMode) return
                statusText?.text = formatDuration(System.currentTimeMillis() - recordingStartMs)
                handler.postDelayed(this, 500L)
            }
        }
        timerRunnable = r
        handler.post(r)
    }

    private fun stopTimer() {
        timerRunnable?.let { handler.removeCallbacks(it) }
        timerRunnable = null
    }

    private fun scheduleIdleDim() {
        cancelIdleDim()
        val r = Runnable {
            if (!isRecordingMode) {
                morphCard?.animate()?.alpha(0.76f)?.setDuration(420L)?.start()
            }
        }
        dimRunnable = r
        handler.postDelayed(r, 2400L)
    }

    private fun cancelIdleDim() {
        dimRunnable?.let { handler.removeCallbacks(it) }
        dimRunnable = null
    }

    private fun updateGestureExclusion(wrapper: View) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return
        val w = wrapper.width.coerceAtLeast(dp(TOUCH_WIDTH_DP))
        val h = wrapper.height.coerceAtLeast(dp(TOUCH_HEIGHT_DP))
        val rect = Rect(0, 0, w, h)
        try {
            wrapper.systemGestureExclusionRects = listOf(rect)
        } catch (_: Exception) {
        }
    }

    // --- Screen Recording & Screenshot Auto-Hide ---

    private fun registerScreenCaptureMonitors() {
        // Layer 1: Native Android 15+ screen recording state callback
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM) {
            try {
                val cb = Consumer<Int> { state ->
                    val recording = state == WindowManager.SCREEN_RECORDING_STATE_VISIBLE
                    handler.post {
                        hiddenForScreenRecord = recording
                        updateAutoHideVisibility()
                    }
                }
                val initialState = windowManager?.addScreenRecordingCallback(mainExecutor, cb)
                screenRecordCallback = cb
                screenRecordCallbackRegistered = true
                if (initialState == WindowManager.SCREEN_RECORDING_STATE_VISIBLE) {
                    hiddenForScreenRecord = true
                }
            } catch (e: Exception) {
                Log.w(TAG, "addScreenRecordingCallback unavailable for overlay context", e)
            }
        }

        // Layer 2: DisplayManager listener for virtual / screen-recorder displays (Android 8–16)
        try {
            val dm = getSystemService(Context.DISPLAY_SERVICE) as DisplayManager
            displayManager = dm
            val listener = object : DisplayManager.DisplayListener {
                override fun onDisplayAdded(displayId: Int) = checkVirtualDisplays()
                override fun onDisplayRemoved(displayId: Int) = checkVirtualDisplays()
                override fun onDisplayChanged(displayId: Int) = checkVirtualDisplays()
            }
            displayListener = listener
            dm.registerDisplayListener(listener, handler)
            checkVirtualDisplays()
        } catch (e: Exception) {
            Log.w(TAG, "DisplayListener registration failed", e)
        }

        // Layer 3: MediaStore screenshot observer — briefly hides handle after a screenshot event
        try {
            val observer = object : ContentObserver(handler) {
                override fun onChange(selfChange: Boolean, uri: Uri?) {
                    super.onChange(selfChange, uri)
                    if (uri == null) return
                    val path = uri.toString().lowercase()
                    if (path.contains("screenshot") || isLatestMediaScreenshot(uri)) {
                        temporarilyHideForScreenshot()
                    }
                }
            }
            screenshotObserver = observer
            contentResolver.registerContentObserver(
                MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                true,
                observer
            )
        } catch (e: Exception) {
            Log.w(TAG, "Screenshot ContentObserver unavailable", e)
        }

        updateAutoHideVisibility()
    }

    private fun checkVirtualDisplays() {
        if (screenRecordCallbackRegistered) {
            return
        }
        val dm = displayManager ?: return
        val recorderActive = try {
            dm.displays.any { display ->
                if (display.displayId == Display.DEFAULT_DISPLAY) return@any false
                if (display.state == Display.STATE_OFF) return@any false
                val name = (display.name ?: "").lowercase()
                if (name.contains("built-in") || name.contains("builtin")) return@any false
                RECORD_DISPLAY_KEYWORDS.any { kw -> name.contains(kw) }
            }
        } catch (_: Exception) {
            false
        }
        if (hiddenForScreenRecord != recorderActive) {
            hiddenForScreenRecord = recorderActive
            updateAutoHideVisibility()
        }
    }

    private fun isLatestMediaScreenshot(uri: Uri): Boolean {
        return try {
            val projection = arrayOf(
                MediaStore.Images.Media.DISPLAY_NAME,
                MediaStore.Images.Media.RELATIVE_PATH,
                MediaStore.Images.Media.DATE_ADDED
            )
            contentResolver.query(uri, projection, null, null, null)?.use { cursor ->
                if (!cursor.moveToFirst()) return false
                val name = cursor.getString(0)?.lowercase() ?: ""
                val rel = cursor.getString(1)?.lowercase() ?: ""
                val addedSec = cursor.getLong(2)
                val nowSec = System.currentTimeMillis() / 1000L
                val recent = abs(nowSec - addedSec) <= 4L
                recent && (name.contains("screenshot") || rel.contains("screenshot"))
            } ?: false
        } catch (_: Exception) {
            false
        }
    }

    private fun temporarilyHideForScreenshot() {
        screenshotRestoreRunnable?.let { handler.removeCallbacks(it) }
        hiddenForScreenshot = true
        updateAutoHideVisibility()
        val restore = Runnable {
            hiddenForScreenshot = false
            updateAutoHideVisibility()
        }
        screenshotRestoreRunnable = restore
        handler.postDelayed(restore, 950L)
    }

    private fun updateAutoHideVisibility() {
        val wrapper = rootWrapper ?: return
        val shouldHide = hiddenForScreenRecord || hiddenForScreenshot
        if (shouldHide) {
            wrapper.animate()
                .alpha(0f)
                .setDuration(120L)
                .withEndAction {
                    if (hiddenForScreenRecord || hiddenForScreenshot) {
                        wrapper.visibility = View.GONE
                    }
                }
                .start()
        } else {
            wrapper.visibility = View.VISIBLE
            wrapper.animate()
                .alpha(1f)
                .setDuration(180L)
                .start()
        }
    }

    private fun unregisterScreenCaptureMonitors() {
        screenshotRestoreRunnable?.let { handler.removeCallbacks(it) }
        screenshotRestoreRunnable = null

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM &&
            screenRecordCallbackRegistered
        ) {
            try {
                screenRecordCallback?.let { cb ->
                    windowManager?.removeScreenRecordingCallback(cb)
                }
            } catch (_: Exception) {
            }
            screenRecordCallbackRegistered = false
            screenRecordCallback = null
        }

        displayListener?.let { listener ->
            try {
                displayManager?.unregisterDisplayListener(listener)
            } catch (_: Exception) {
            }
        }
        displayListener = null

        screenshotObserver?.let { obs ->
            try {
                contentResolver.unregisterContentObserver(obs)
            } catch (_: Exception) {
            }
        }
        screenshotObserver = null
    }

    // --- Helpers ---

    private fun edgeGravity(rightEdge: Boolean): Int =
        Gravity.TOP or (if (rightEdge) Gravity.END else Gravity.START)

    private fun cardAnchorGravity(rightEdge: Boolean): Int =
        Gravity.CENTER_VERTICAL or (if (rightEdge) Gravity.END else Gravity.START)

    private fun clampY(y: Int, screenHeight: Int, viewHeight: Int): Int {
        val minY = dp(64)
        val maxY = (screenHeight - viewHeight - dp(64)).coerceAtLeast(minY)
        return y.coerceIn(minY, maxY)
    }

    private fun safeUpdateLayout(view: View, params: WindowManager.LayoutParams) {
        try {
            windowManager?.updateViewLayout(view, params)
        } catch (_: Exception) {
        }
    }

    private fun lerp(a: Float, b: Float, t: Float): Float = a + (b - a) * t

    private fun lerpArgb(from: Int, to: Int, t: Float): Int {
        val a = (Color.alpha(from) + (Color.alpha(to) - Color.alpha(from)) * t).roundToInt()
        val r = (Color.red(from) + (Color.red(to) - Color.red(from)) * t).roundToInt()
        val g = (Color.green(from) + (Color.green(to) - Color.green(from)) * t).roundToInt()
        val b = (Color.blue(from) + (Color.blue(to) - Color.blue(from)) * t).roundToInt()
        return Color.argb(a, r, g, b)
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        val wrapper = rootWrapper ?: return
        val params = windowParams ?: return
        val m = resources.displayMetrics
        params.gravity = edgeGravity(isRightEdge)
        params.x = 0
        params.y = clampY(
            params.y,
            m.heightPixels,
            wrapper.height.coerceAtLeast(dp(TOUCH_HEIGHT_DP))
        )
        safeUpdateLayout(wrapper, params)
        reanchorCardGravity()
        applyMorphFrame(morphFraction, pullPx = 0f)
        wrapper.post { updateGestureExclusion(wrapper) }
    }

    private fun removeOverlay() {
        unregisterScreenCaptureMonitors()
        stopTimer()
        morphAnimator?.cancel()
        stretchAnimator?.cancel()
        snapAnimator?.cancel()
        cancelIdleDim()
        rootWrapper?.let {
            try {
                windowManager?.removeView(it)
            } catch (_: Exception) {
            }
        }
        rootWrapper = null
        morphCard = null
        activeRow = null
        waveBars.clear()
        statusText = null
        stopIcon = null
    }

    private fun scheduleSelfRestart(delayMs: Long = 1500L) {
        try {
            val prefs = getSharedPreferences(WorkScheduler.PREFS_NAME, Context.MODE_PRIVATE)
            if (!prefs.getBoolean(WorkScheduler.PREF_FLOATING_BUBBLE, false) ||
                !Settings.canDrawOverlays(this)
            ) {
                return
            }
            val restartIntent = Intent(this, com.localecho.app.worker.QueueRecoveryReceiver::class.java).apply {
                action = com.localecho.app.worker.QueueRecoveryReceiver.ACTION_RESTART_HANDLE
            }
            val pi = android.app.PendingIntent.getBroadcast(
                this,
                7701,
                restartIntent,
                android.app.PendingIntent.FLAG_UPDATE_CURRENT or android.app.PendingIntent.FLAG_IMMUTABLE
            )
            val am = getSystemService(Context.ALARM_SERVICE) as android.app.AlarmManager
            val triggerAt = android.os.SystemClock.elapsedRealtime() + delayMs
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                am.setAndAllowWhileIdle(android.app.AlarmManager.ELAPSED_REALTIME_WAKEUP, triggerAt, pi)
            } else {
                am.set(android.app.AlarmManager.ELAPSED_REALTIME_WAKEUP, triggerAt, pi)
            }
        } catch (e: Exception) {
            Log.w(TAG, "Unable to schedule handle restart: ${e.message}")
        }
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        if (!explicitlyStopped) {
            scheduleSelfRestart(delayMs = 1500L)
        }
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        val shouldRestart = !explicitlyStopped
        removeOverlay()
        isRunning = false
        instance = null
        if (shouldRestart) {
            scheduleSelfRestart(delayMs = 2000L)
        }
        super.onDestroy()
    }

    private fun dp(value: Int): Int = dpf(value.toFloat()).roundToInt()

    private fun dpf(value: Float): Float =
        TypedValue.applyDimension(
            TypedValue.COMPLEX_UNIT_DIP,
            value,
            resources.displayMetrics
        )

    private fun formatDuration(ms: Long): String {
        val totalSeconds = (ms / 1000L).coerceAtLeast(0L)
        val mins = totalSeconds / 60L
        val secs = totalSeconds % 60L
        return "%02d:%02d".format(mins, secs)
    }

    companion object {
        private const val TAG = "SadaaEdgeHandle"
        const val ACTION_SHOW = "com.localecho.app.ACTION_SHOW_BUBBLE"
        const val ACTION_HIDE = "com.localecho.app.ACTION_HIDE_BUBBLE"
        const val ACTION_SYNC_STATE = "com.localecho.app.ACTION_SYNC_BUBBLE"
        private const val PREF_HANDLE_Y = "edge_handle_y"
        private const val PREF_HANDLE_RIGHT_EDGE = "edge_handle_right"

        // Target minimalist dim-grey pill bar with gentle breathing room from edge
        private const val HANDLE_WIDTH_DP = 4
        private const val HANDLE_HEIGHT_DP = 62
        private const val HANDLE_EDGE_GAP_DP = 5

        // Generous invisible touch target so tap & swipe inward are effortless
        private const val TOUCH_WIDTH_DP = 34
        private const val TOUCH_HEIGHT_DP = 88

        // Compact balanced recording pill (no wasted gap between timer and stop)
        private const val CAPSULE_HEIGHT_DP = 36
        private const val RECORDING_WIDTH_DP = 112
        private const val CAPSULE_EDGE_GAP_DP = 10

        private const val SWIPE_TRIGGER_DP = 20

        private val IDLE_HANDLE_COLOR = Color.argb(148, 128, 128, 132)
        private val RECORDING_PILL_COLOR = Color.argb(242, 16, 16, 16)

        private val RECORD_DISPLAY_KEYWORDS = listOf(
            "screenrecord",
            "screen record",
            "screen_record",
            "screencapture",
            "screen capture",
            "mediaprojection",
            "scrcpy",
            "xrecorder",
            "mobizen",
            "vidma",
            "azrecorder",
            "du_recorder",
            "mirror",
            "cast",
            "projection"
        )

        @Volatile
        var isRunning: Boolean = false
            private set

        @Volatile
        var isTranscribingGlobal: Boolean = false
            private set

        @Volatile
        private var instance: FloatingCaptureService? = null

        fun start(context: Context) {
            if (!Settings.canDrawOverlays(context)) return
            setBubblePreference(context, true)
            val intent = Intent(context, FloatingCaptureService::class.java).apply {
                action = ACTION_SHOW
            }
            ContextCompat.startForegroundService(context, intent)
        }

        fun stop(context: Context) {
            setBubblePreference(context, false)
            val intent = Intent(context, FloatingCaptureService::class.java).apply {
                action = ACTION_HIDE
            }
            try {
                context.startService(intent)
            } catch (_: Exception) {
                context.stopService(Intent(context, FloatingCaptureService::class.java))
            }
        }

        fun notifyStateChanged(context: Context, transcribing: Boolean? = null) {
            if (transcribing != null) {
                isTranscribingGlobal = transcribing
            }
            instance?.syncVisualStateFromGlobals()
        }

        fun updateAmplitude(amplitude: Float) {
            val svc = instance ?: return
            svc.handler.post { svc.applyLiveAmplitude(amplitude) }
        }

        private fun setBubblePreference(context: Context, enabled: Boolean) {
            context.getSharedPreferences(WorkScheduler.PREFS_NAME, Context.MODE_PRIVATE)
                .edit()
                .putBoolean(WorkScheduler.PREF_FLOATING_BUBBLE, enabled)
                .apply()
        }
    }
}
