package com.manara.student

import android.webkit.WebSettings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "manara/webview")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // The installed WebView's own UA, so ours can match its
                    // real version (see lib/src/services/webview_user_agent.dart).
                    "defaultUserAgent" -> try {
                        result.success(WebSettings.getDefaultUserAgent(this))
                    } catch (e: Exception) {
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
