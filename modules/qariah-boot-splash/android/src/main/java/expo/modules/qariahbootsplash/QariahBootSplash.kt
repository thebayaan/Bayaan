package expo.modules.qariahbootsplash

import android.app.Activity
import android.app.ActivityManager
import android.app.Application
import android.app.ApplicationExitInfo
import android.content.Context
import android.content.SharedPreferences
import android.graphics.Outline
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.util.Log
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.ViewOutlineProvider
import android.widget.FrameLayout
import android.widget.ImageView
import java.lang.ref.WeakReference

/**
 * Qariah (ANR WS-C, hypothesis H1): a non-blocking boot splash for Android.
 *
 * THE PROBLEM. expo-splash-screen holds the splash with an OnPreDrawListener
 * that returns `false` until JS calls hideAsync(). The app window cannot draw
 * its first frame during that hold. WindowManager shows a new window surface
 * only after its first draw, and InputDispatcher gives input focus only to a
 * visible window. So for the whole hold (12-25 s on itel/Infinix/Tecno
 * phones) the app is the focused application with no focused window. A BACK
 * or VOLUME key in that time waits 5 s and then ANRs "No focused window".
 *
 * THE TREATMENT. MainActivity calls SplashScreenManager.hide() at once, so the
 * window draws (and gets input focus) at the first traversal. This object adds
 * a full-window native view on top of the content that copies the splash look
 * (splash background colour + the 288 dp splash logo clipped to a 192 dp
 * circle, the same geometry as androidx core-splashscreen and the Android 12+
 * system splash). JS removes the view at the same points where it calls
 * SplashScreen.hideAsync() today (utils/bootSplash.ts). A native time limit
 * (OVERLAY_TIME_LIMIT_MS) removes it if JS never does.
 *
 * NOTE: in treatment the window draws early, so Android "Displayed" and the
 * Sentry app-start span move earlier. That is NOT a faster boot. The log line
 * "boot splash dismissed" is the "app ready" moment in both arms.
 *
 * THE FLAG. Fail-closed. The mode is read once in MainActivity.onCreate, before
 * JS runs, from SharedPreferences("qariah_boot"). JS writes the PostHog value
 * there for the NEXT launch. A missing value means today's behaviour.
 * A lab build (BuildConfig.QARIAH_LAB) also accepts the launch intent extras
 * `qariah_lab_nonblocking_splash` (boolean) and `qariah_lab_splash_variant`
 * ("c1b": the content view stays INVISIBLE until dismiss) for a same-build A/B.
 *
 * CRASH GUARD (field "treatment" only). While a treatment process is in the
 * foreground and not yet dismissed, a mark (pid + time) sits in the prefs. The
 * mark is cleared at onStop and at dismiss. At the next launch a mark that is
 * still there means that process died in the foreground before the app was
 * ready. On API 30+ ApplicationExitInfo decides: only REASON_CRASH,
 * REASON_CRASH_NATIVE and REASON_ANR count. With no exit record (or below API
 * 30) the mark counts. MAX_FOREGROUND_DEATHS consecutive counted deaths give
 * one launch in today's behaviour ("fallback"). That launch reaches JS, which
 * writes the current remote value, so a rolled-back flag always takes effect.
 *
 * iOS is not affected. This module is Android-only.
 */
object QariahBootSplash {
  const val PREFS_NAME = "qariah_boot"
  const val KEY_ENABLED = "nonblocking_splash"
  const val KEY_MARK_PID = "nonblocking_splash_fg_pid"
  const val KEY_MARK_TIME = "nonblocking_splash_fg_time"
  const val KEY_DEATHS = "nonblocking_splash_fg_deaths"
  const val LAB_EXTRA = "qariah_lab_nonblocking_splash"
  const val LAB_VARIANT_EXTRA = "qariah_lab_splash_variant"
  const val MAX_FOREGROUND_DEATHS = 3
  const val OVERLAY_TIME_LIMIT_MS = 30_000L
  private const val FADE_MS = 200L
  private const val TAG = "QariahBootSplash"
  private const val OVERLAY_A11Y_LABEL = "Loading"

  // Mode names. JS reads them for telemetry (a PostHog super property).
  const val MODE_CONTROL = "control"
  const val MODE_TREATMENT = "treatment"
  const val MODE_FALLBACK = "fallback"
  const val MODE_LAB_CONTROL = "lab-control"
  const val MODE_LAB_TREATMENT = "lab-treatment"
  const val MODE_LAB_TREATMENT_C1B = "lab-treatment-c1b"

  private val mainHandler = Handler(Looper.getMainLooper())

  // Process-wide state. Main thread only, except `mode` (read by JS).
  @Volatile
  private var mode: String = MODE_CONTROL
  private var modeResolved = false
  private var dismissed = false
  private var overlayGone = false // removed by dismiss or by the time limit
  private var timeLimitScheduled = false
  private var lifecycleCallbacks: Application.ActivityLifecycleCallbacks? = null
  private var mainActivityClass: String? = null
  private var appContext: Context? = null
  private var overlayRef: WeakReference<View>? = null
  private var contentRef: WeakReference<View>? = null
  private var contentA11yBefore = View.IMPORTANT_FOR_ACCESSIBILITY_AUTO

  /** The mode this process uses. "control" until MainActivity resolves it. */
  fun getMode(): String = mode

  private fun isTreatment() =
    mode == MODE_TREATMENT || mode == MODE_LAB_TREATMENT || mode == MODE_LAB_TREATMENT_C1B

  /**
   * Call from MainActivity.onCreate, AFTER super.onCreate(). Returns true when
   * the caller must call SplashScreenManager.hide() now (treatment). Never
   * throws: any failure returns false, which is today's behaviour.
   */
  fun onActivityCreated(activity: Activity, allowLabOverride: Boolean): Boolean {
    return try {
      appContext = activity.applicationContext
      if (!modeResolved) {
        mode = resolveMode(activity, allowLabOverride)
        modeResolved = true
        // One line per process. The lab A/B reads it to confirm the arm.
        Log.i(TAG, "boot splash mode=$mode")
      }
      if (!isTreatment()) return false
      // JS already revealed the app in this process (an Activity re-create
      // with a warm JS context), or the time limit removed the overlay.
      if (!dismissed && !overlayGone) {
        mainActivityClass = activity.javaClass.name
        registerLifecycle(activity)
        setForegroundMark(activity, true)
        addOverlay(activity)
        scheduleTimeLimit()
      }
      true
    } catch (t: Throwable) {
      Log.w(TAG, "boot splash setup failed; today's behaviour", t)
      false
    }
  }

  /** JS: the app is ready. Fades the overlay out. Safe from any thread. */
  fun dismiss(context: Context?) {
    mainHandler.post {
      try {
        if (!dismissed) {
          dismissed = true
          // One line per process: the app-ready moment in BOTH arms (JS calls
          // dismiss wherever it hides the splash). The lab A/B reads it.
          Log.i(TAG, "boot splash dismissed mode=$mode")
          val ctx = context ?: appContext
          if (mode == MODE_TREATMENT && ctx != null) {
            prefs(ctx).edit()
              .remove(KEY_MARK_PID)
              .remove(KEY_MARK_TIME)
              .putInt(KEY_DEATHS, 0)
              .apply()
          }
          unregisterLifecycle()
        }
        removeOverlay()
      } catch (_: Throwable) {
        // A dismiss must never throw into the app.
      }
    }
  }

  /**
   * JS: store the remote flag value for the NEXT launch. A changed value also
   * clears the crash-guard counter, so an owner who turns the flag off and on
   * again gets a fresh start.
   */
  fun setEnabledForNextLaunch(context: Context?, enabled: Boolean) {
    val ctx = context ?: appContext ?: return
    try {
      val p = prefs(ctx)
      if (p.contains(KEY_ENABLED) && p.getBoolean(KEY_ENABLED, false) == enabled) return
      p.edit()
        .putBoolean(KEY_ENABLED, enabled)
        .putInt(KEY_DEATHS, 0)
        .apply()
    } catch (_: Throwable) {
      // Fail closed: the stored value stays as it was.
    }
  }

  private fun resolveMode(activity: Activity, allowLabOverride: Boolean): String {
    val intent = activity.intent
    if (allowLabOverride && intent != null && intent.hasExtra(LAB_EXTRA)) {
      if (!intent.getBooleanExtra(LAB_EXTRA, false)) return MODE_LAB_CONTROL
      return if (intent.getStringExtra(LAB_VARIANT_EXTRA) == "c1b") {
        MODE_LAB_TREATMENT_C1B
      } else {
        MODE_LAB_TREATMENT
      }
    }
    val p = prefs(activity)
    val markPid = p.getInt(KEY_MARK_PID, 0)
    val markTime = p.getLong(KEY_MARK_TIME, 0L)
    var deaths = p.getInt(KEY_DEATHS, 0)
    if (markPid != 0 && diedBadly(activity, markPid, markTime)) deaths += 1
    val edit = p.edit().remove(KEY_MARK_PID).remove(KEY_MARK_TIME)
    if (!p.getBoolean(KEY_ENABLED, false)) {
      edit.putInt(KEY_DEATHS, 0).apply()
      return MODE_CONTROL
    }
    if (deaths >= MAX_FOREGROUND_DEATHS) {
      Log.w(TAG, "boot splash fallback after $deaths foreground deaths")
      edit.putInt(KEY_DEATHS, 0).apply()
      return MODE_FALLBACK
    }
    edit.putInt(KEY_DEATHS, deaths).apply()
    return MODE_TREATMENT
  }

  /**
   * True when the marked process died in a way the guard must count. On API
   * 30+ an exit record for that pid decides; a user or system kill does not
   * count. With no record the foreground mark itself counts.
   */
  private fun diedBadly(context: Context, pid: Int, markTime: Long): Boolean {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return true
    return try {
      val am = context.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
        ?: return true
      val record = am.getHistoricalProcessExitReasons(context.packageName, pid, 1)
        .firstOrNull { it.timestamp >= markTime }
        ?: return true
      when (record.reason) {
        ApplicationExitInfo.REASON_CRASH,
        ApplicationExitInfo.REASON_CRASH_NATIVE,
        ApplicationExitInfo.REASON_ANR -> true
        else -> false
      }
    } catch (_: Throwable) {
      true
    }
  }

  /** The crash-guard mark. Field "treatment" only; lab runs never touch it. */
  private fun setForegroundMark(context: Context, on: Boolean) {
    if (mode != MODE_TREATMENT || dismissed) return
    val edit = prefs(context).edit()
    if (on) {
      edit.putInt(KEY_MARK_PID, Process.myPid()).putLong(KEY_MARK_TIME, System.currentTimeMillis())
    } else {
      edit.remove(KEY_MARK_PID).remove(KEY_MARK_TIME)
    }
    // apply(): the write is queued. Android flushes queued work at onStop
    // (QueuedWork.waitToFinish) on the main thread; the file is a few bytes.
    edit.apply()
  }

  private fun registerLifecycle(activity: Activity) {
    if (lifecycleCallbacks != null) return
    val cb = object : Application.ActivityLifecycleCallbacks {
      override fun onActivityStarted(a: Activity) {
        if (a.javaClass.name == mainActivityClass) setForegroundMark(a, true)
      }
      override fun onActivityStopped(a: Activity) {
        // A stop before dismiss is a user or system move to the background,
        // not a crash: clear the mark.
        if (a.javaClass.name == mainActivityClass) setForegroundMark(a, false)
      }
      override fun onActivityCreated(a: Activity, b: Bundle?) {}
      override fun onActivityResumed(a: Activity) {}
      override fun onActivityPaused(a: Activity) {}
      override fun onActivitySaveInstanceState(a: Activity, b: Bundle) {}
      override fun onActivityDestroyed(a: Activity) {}
    }
    activity.application.registerActivityLifecycleCallbacks(cb)
    lifecycleCallbacks = cb
  }

  private fun unregisterLifecycle() {
    val cb = lifecycleCallbacks ?: return
    (appContext as? Application)?.unregisterActivityLifecycleCallbacks(cb)
    lifecycleCallbacks = null
  }

  private fun scheduleTimeLimit() {
    if (timeLimitScheduled) return
    timeLimitScheduled = true
    mainHandler.postDelayed({
      if (!dismissed && !overlayGone) {
        Log.w(TAG, "boot splash overlay time limit ${OVERLAY_TIME_LIMIT_MS} ms reached; removed")
        removeOverlay()
      }
    }, OVERLAY_TIME_LIMIT_MS)
  }

  private fun prefs(context: Context): SharedPreferences =
    context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

  /** Main thread. Fades out and removes the overlay; restores the content view. */
  private fun removeOverlay() {
    overlayGone = true
    contentRef?.get()?.let { content ->
      content.importantForAccessibility = contentA11yBefore
      if (content.visibility == View.INVISIBLE) content.visibility = View.VISIBLE
    }
    contentRef = null
    val view = overlayRef?.get() ?: return
    overlayRef = null
    view.isClickable = false
    view.importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
    view.animate()
      .alpha(0f)
      .setDuration(FADE_MS)
      .withEndAction { (view.parent as? ViewGroup)?.removeView(view) }
      .start()
  }

  private fun addOverlay(activity: Activity) {
    val decor = activity.window?.decorView as? ViewGroup ?: return
    overlayRef?.get()?.let { old -> (old.parent as? ViewGroup)?.removeView(old) }

    val res = activity.resources
    val pkg = activity.packageName
    val bgId = res.getIdentifier("splashscreen_background", "color", pkg)
    val logoId = res.getIdentifier("splashscreen_logo", "drawable", pkg)
    val density = res.displayMetrics.density

    val overlay = FrameLayout(activity).apply {
      if (bgId != 0) setBackgroundColor(activity.getColor(bgId))
      // Consume touches so nothing under the overlay reacts. Not focusable, so
      // key events still reach the Activity (BACK keeps today's behaviour).
      isClickable = true
      isFocusable = false
      contentDescription = OVERLAY_A11Y_LABEL
      importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_YES
    }

    if (logoId != 0) {
      val maskPx = (192 * density).toInt()
      val iconPx = (288 * density).toInt()
      val mask = FrameLayout(activity).apply {
        clipChildren = true
        clipToOutline = true
        importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        outlineProvider = object : ViewOutlineProvider() {
          override fun getOutline(view: View, outline: Outline) {
            outline.setOval(0, 0, view.width, view.height)
          }
        }
      }
      val icon = ImageView(activity).apply {
        setImageResource(logoId)
        scaleType = ImageView.ScaleType.FIT_XY
        importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
      }
      mask.addView(icon, FrameLayout.LayoutParams(iconPx, iconPx, Gravity.CENTER))
      overlay.addView(mask, FrameLayout.LayoutParams(maskPx, maskPx, Gravity.CENTER))
    }

    // Hide the app content from accessibility services while the overlay
    // shows, so TalkBack reads "Loading" and not a half-built screen. In the
    // lab C1b arm the content also does not draw until dismiss.
    activity.findViewById<View>(android.R.id.content)?.let { content ->
      contentA11yBefore = content.importantForAccessibility
      content.importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
      if (mode == MODE_LAB_TREATMENT_C1B) content.visibility = View.INVISIBLE
      contentRef = WeakReference(content)
    }

    decor.addView(
      overlay,
      FrameLayout.LayoutParams(
        ViewGroup.LayoutParams.MATCH_PARENT,
        ViewGroup.LayoutParams.MATCH_PARENT
      )
    )
    overlayRef = WeakReference(overlay)
  }
}
