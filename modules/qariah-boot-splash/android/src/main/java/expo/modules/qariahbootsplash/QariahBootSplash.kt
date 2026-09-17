package expo.modules.qariahbootsplash

import android.app.Activity
import android.content.Context
import android.content.SharedPreferences
import android.graphics.Outline
import android.os.Handler
import android.os.Looper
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
 * SplashScreen.hideAsync() today (utils/bootSplash.ts).
 *
 * THE FLAG. Fail-closed. The mode is read once in MainActivity.onCreate, before
 * JS runs, from SharedPreferences("qariah_boot"). JS writes the PostHog value
 * there for the NEXT launch. A missing value means today's behaviour.
 * A lab build (BuildConfig.QARIAH_LAB) also accepts a launch intent extra
 * `qariah_lab_nonblocking_splash` (boolean) for a same-build A/B.
 *
 * BOOT-LOOP GUARD. Each treatment launch increments a counter. A dismiss
 * resets it. After MAX_PENDING_BOOTS treatment launches with no dismiss (a
 * crash or a kill before the app became ready), the next launch uses today's
 * behaviour ("fallback"). That launch reaches JS, which writes the current
 * remote value, so a rolled-back flag always takes effect.
 *
 * iOS is not affected. This module is Android-only.
 */
object QariahBootSplash {
  const val PREFS_NAME = "qariah_boot"
  const val KEY_ENABLED = "nonblocking_splash"
  const val KEY_PENDING_BOOTS = "nonblocking_splash_pending_boots"
  const val LAB_EXTRA = "qariah_lab_nonblocking_splash"
  const val MAX_PENDING_BOOTS = 3
  private const val FADE_MS = 200L
  private const val TAG = "QariahBootSplash"

  // Mode names. JS reads them for telemetry (a PostHog super property).
  const val MODE_CONTROL = "control"
  const val MODE_TREATMENT = "treatment"
  const val MODE_FALLBACK = "fallback"
  const val MODE_LAB_CONTROL = "lab-control"
  const val MODE_LAB_TREATMENT = "lab-treatment"

  private val mainHandler = Handler(Looper.getMainLooper())

  // Process-wide state. Main thread only, except `mode` (read by JS).
  @Volatile
  private var mode: String = MODE_CONTROL
  private var modeResolved = false
  private var dismissed = false
  private var overlayRef: WeakReference<View>? = null

  /** The mode this process uses. "control" until MainActivity resolves it. */
  fun getMode(): String = mode

  /**
   * Call from MainActivity.onCreate, AFTER super.onCreate(). Returns true when
   * the caller must call SplashScreenManager.hide() now (treatment). Never
   * throws: any failure returns false, which is today's behaviour.
   */
  fun onActivityCreated(activity: Activity, allowLabOverride: Boolean): Boolean {
    return try {
      if (!modeResolved) {
        mode = resolveMode(activity, allowLabOverride)
        modeResolved = true
        // One line per process. The lab A/B reads it to confirm the arm.
        Log.i(TAG, "boot splash mode=$mode")
      }
      val treatment = mode == MODE_TREATMENT || mode == MODE_LAB_TREATMENT
      if (!treatment) return false
      // JS already revealed the app in this process (an Activity re-create
      // with a warm JS context). The splash flag is already off; add nothing.
      if (!dismissed) addOverlay(activity)
      true
    } catch (_: Throwable) {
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
          if (mode == MODE_TREATMENT && context != null) {
            prefs(context).edit().putInt(KEY_PENDING_BOOTS, 0).apply()
          }
        }
        val view = overlayRef?.get() ?: return@post
        overlayRef = null
        view.isClickable = false
        view.animate()
          .alpha(0f)
          .setDuration(FADE_MS)
          .withEndAction { (view.parent as? ViewGroup)?.removeView(view) }
          .start()
      } catch (_: Throwable) {
        // A dismiss must never throw into the app.
      }
    }
  }

  /**
   * JS: store the remote flag value for the NEXT launch. A changed value also
   * clears the boot-loop counter, so an owner who turns the flag off and on
   * again gets a fresh start.
   */
  fun setEnabledForNextLaunch(context: Context?, enabled: Boolean) {
    if (context == null) return
    try {
      val p = prefs(context)
      if (p.contains(KEY_ENABLED) && p.getBoolean(KEY_ENABLED, false) == enabled) return
      p.edit()
        .putBoolean(KEY_ENABLED, enabled)
        .putInt(KEY_PENDING_BOOTS, 0)
        .apply()
    } catch (_: Throwable) {
      // Fail closed: the stored value stays as it was.
    }
  }

  private fun resolveMode(activity: Activity, allowLabOverride: Boolean): String {
    val intent = activity.intent
    if (allowLabOverride && intent != null && intent.hasExtra(LAB_EXTRA)) {
      return if (intent.getBooleanExtra(LAB_EXTRA, false)) MODE_LAB_TREATMENT else MODE_LAB_CONTROL
    }
    val p = prefs(activity)
    if (!p.getBoolean(KEY_ENABLED, false)) return MODE_CONTROL
    val pending = p.getInt(KEY_PENDING_BOOTS, 0)
    if (pending >= MAX_PENDING_BOOTS) {
      // Reset, so the launch after a good fallback launch tries again.
      p.edit().putInt(KEY_PENDING_BOOTS, 0).apply()
      return MODE_FALLBACK
    }
    p.edit().putInt(KEY_PENDING_BOOTS, pending + 1).apply()
    return MODE_TREATMENT
  }

  private fun prefs(context: Context): SharedPreferences =
    context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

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
      importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
    }

    if (logoId != 0) {
      val maskPx = (192 * density).toInt()
      val iconPx = (288 * density).toInt()
      val mask = FrameLayout(activity).apply {
        clipChildren = true
        clipToOutline = true
        outlineProvider = object : ViewOutlineProvider() {
          override fun getOutline(view: View, outline: Outline) {
            outline.setOval(0, 0, view.width, view.height)
          }
        }
      }
      val icon = ImageView(activity).apply {
        setImageResource(logoId)
        scaleType = ImageView.ScaleType.FIT_XY
      }
      mask.addView(icon, FrameLayout.LayoutParams(iconPx, iconPx, Gravity.CENTER))
      overlay.addView(mask, FrameLayout.LayoutParams(maskPx, maskPx, Gravity.CENTER))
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
