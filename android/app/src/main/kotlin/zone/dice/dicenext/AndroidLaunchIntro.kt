package zone.dice.dicenext

import android.app.Activity
import android.content.res.Configuration
import android.view.ViewGroup
import android.webkit.JavascriptInterface
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import androidx.core.view.WindowInsetsControllerCompat

/** Plays the same bundled intro as the WebView app until Flutter's first frame. */
internal class AndroidLaunchIntro(private val activity: Activity) {
    private var view: WebView? = null
    private var flutterReady = false
    private var animationDone = false
    private var fading = false
    private val finishAnimation = Runnable { markIntroDone() }

    fun show() {
        val theme = activity.getSharedPreferences("FlutterSharedPreferences", Activity.MODE_PRIVATE)
            .getString("flutter.dicenext_theme_mode", null)
        val dark = when (theme) {
            "dark" -> true
            "light" -> false
            else -> activity.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK ==
                Configuration.UI_MODE_NIGHT_YES
        }
        val html = activity.resources.openRawResource(R.raw.dn_splash).bufferedReader().use { it.readText() }
            .replace("<html lang=\"zh-CN\">", "<html lang=\"zh-CN\" class=\"${if (dark) "dark" else "light"}\">")
        val splash = try { WebView(activity) } catch (_: RuntimeException) { return }
        view = splash
        WindowInsetsControllerCompat(activity.window, activity.window.decorView).apply {
            isAppearanceLightStatusBars = !dark
            isAppearanceLightNavigationBars = !dark
        }
        splash.setBackgroundColor(if (dark) 0xFF0A0E1C.toInt() else 0xFFF8FAFC.toInt())
        splash.isClickable = true
        splash.isFocusable = false
        splash.isVerticalScrollBarEnabled = false
        splash.isHorizontalScrollBarEnabled = false
        splash.settings.apply {
            javaScriptEnabled = true
            allowFileAccess = false
            allowContentAccess = false
            blockNetworkLoads = true
        }
        splash.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest) = true
        }
        splash.addJavascriptInterface(Bridge(), "Splash")
        activity.addContentView(splash, FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT,
        ))
        splash.loadDataWithBaseURL(null, html, "text/html", "utf-8", null)
        splash.postDelayed(finishAnimation, 2800)
    }

    fun onFlutterReady() {
        flutterReady = true
        revealWhenReady()
    }

    private fun markIntroDone() {
        animationDone = true
        revealWhenReady()
    }

    private fun revealWhenReady() {
        val splash = view ?: return
        if (!flutterReady || !animationDone || fading) return
        fading = true
        splash.animate().alpha(0f).setDuration(480).withEndAction { dispose() }.start()
    }

    fun dispose() {
        val splash = view ?: return
        view = null
        splash.removeCallbacks(finishAnimation)
        splash.animate().cancel()
        splash.removeJavascriptInterface("Splash")
        (splash.parent as? ViewGroup)?.removeView(splash)
        splash.destroy()
    }

    inner class Bridge {
        @JavascriptInterface
        fun onIntroDone() = activity.runOnUiThread { markIntroDone() }
    }
}
