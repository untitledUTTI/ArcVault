package com.arcvault.app

import android.os.Build
import android.os.Bundle
import android.view.HapticFeedbackConstants
import android.view.RoundedCorner
import android.view.WindowInsets
import android.webkit.JavascriptInterface
import android.webkit.WebView
import androidx.activity.OnBackPressedCallback
import androidx.activity.enableEdgeToEdge
import androidx.core.view.ViewCompat
import java.util.Locale

class MainActivity : TauriActivity() {
  private var activeWebView: WebView? = null

  private fun injectDisplayCorners(webView: WebView, insets: WindowInsets?) {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || insets == null) return
    val density = resources.displayMetrics.density.toDouble().coerceAtLeast(1.0)
    val tl = (insets.getRoundedCorner(RoundedCorner.POSITION_TOP_LEFT)?.radius ?: 0) / density
    val tr = (insets.getRoundedCorner(RoundedCorner.POSITION_TOP_RIGHT)?.radius ?: 0) / density
    val bl = (insets.getRoundedCorner(RoundedCorner.POSITION_BOTTOM_LEFT)?.radius ?: 0) / density
    val br = (insets.getRoundedCorner(RoundedCorner.POSITION_BOTTOM_RIGHT)?.radius ?: 0) / density
    val js = String.format(
      Locale.US,
      "(function(){var c={topLeft:%.2f,topRight:%.2f,bottomLeft:%.2f,bottomRight:%.2f};window.__ARC_NATIVE_DISPLAY_CORNERS__=c;window.dispatchEvent(new CustomEvent('arc-display-corners',{detail:c}));})();",
      tl, tr, bl, br,
    )
    webView.post { webView.evaluateJavascript(js, null) }
  }

  private val backCallback = object : OnBackPressedCallback(true) {
    override fun handleOnBackPressed() {
      val webView = activeWebView
      if (webView == null) {
        finish()
        return
      }
      webView.evaluateJavascript(
        "(function(){try{return typeof window.__ARC_HANDLE_BACK__==='function'?String(window.__ARC_HANDLE_BACK__()):'unhandled';}catch(e){return 'unhandled';}})()",
      ) { raw ->
        val result = raw?.trim()?.trim('"') ?: "unhandled"
        if (result == "exit" || result == "unhandled") {
          finish()
        }
      }
    }
  }

  override fun onCreate(savedInstanceState: Bundle?) {
    enableEdgeToEdge()
    super.onCreate(savedInstanceState)
    onBackPressedDispatcher.addCallback(this, backCallback)
  }

  override fun onWebViewCreate(webView: WebView) {
    super.onWebViewCreate(webView)
    activeWebView = webView
    webView.isHapticFeedbackEnabled = true
    webView.addJavascriptInterface(ArcNativeHaptics(webView), "__ARC_ANDROID_HAPTICS__")
    webView.addJavascriptInterface(ArcAndroidBackBridge(this), "__ARC_ANDROID_BACK__")
    ViewCompat.setOnApplyWindowInsetsListener(webView) { view, compatInsets ->
      injectDisplayCorners(webView, compatInsets.toWindowInsets())
      ViewCompat.onApplyWindowInsets(view, compatInsets)
    }
    webView.post {
      injectDisplayCorners(webView, webView.rootWindowInsets)
    }
  }
}

private class ArcAndroidBackBridge(private val activity: MainActivity) {
  @JavascriptInterface
  fun exitApp(): Boolean {
    activity.runOnUiThread {
      activity.finish()
    }
    return true
  }
}

private class ArcNativeHaptics(private val webView: WebView) {
  @JavascriptInterface
  fun trigger(pattern: String, intensity: String): Boolean {
    if (intensity == "off") return false
    val gentle = intensity == "gentle"
    val feedbackConstant = when (pattern) {
      "selection" -> HapticFeedbackConstants.CLOCK_TICK
      "light" -> HapticFeedbackConstants.KEYBOARD_TAP
      "medium" -> if (gentle) {
        HapticFeedbackConstants.KEYBOARD_TAP
      } else {
        HapticFeedbackConstants.CONTEXT_CLICK
      }
      "heavy" -> if (gentle) {
        HapticFeedbackConstants.CONTEXT_CLICK
      } else {
        HapticFeedbackConstants.LONG_PRESS
      }
      "success" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
        HapticFeedbackConstants.CONFIRM
      } else {
        HapticFeedbackConstants.CONTEXT_CLICK
      }
      "warning" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
        HapticFeedbackConstants.REJECT
      } else {
        HapticFeedbackConstants.VIRTUAL_KEY
      }
      "error" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
        HapticFeedbackConstants.REJECT
      } else {
        HapticFeedbackConstants.LONG_PRESS
      }
      else -> HapticFeedbackConstants.KEYBOARD_TAP
    }

    webView.post {
      @Suppress("DEPRECATION")
      webView.performHapticFeedback(
        feedbackConstant,
        HapticFeedbackConstants.FLAG_IGNORE_VIEW_SETTING,
      )
    }
    return true
  }
}
