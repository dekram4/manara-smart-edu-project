import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The user agent our Android WebViews (YouTube lessons, cinema, tutors)
/// present.
///
/// ── Why it must track the real WebView ──
/// YouTube's embed refuses a UA carrying the WebView " wv" token (error
/// 153), so we present a normal Chrome UA instead. That used to be a fixed
/// string (Chrome/126). But the page also sends client hints with the
/// *real* engine version, and once Android System WebView moved far ahead
/// (159 by Dec 2026) YouTube's stream protection began rejecting the
/// mismatch: playback stops ~40 s in, or right after a seek, with a black
/// frame (`ump.spsrejectfailure`). Matching the installed WebView's own
/// version — just minus the WebView markers — keeps the two in agreement
/// through every future WebView update.
class WebViewUserAgent {
  WebViewUserAgent._();

  static const MethodChannel _channel = MethodChannel('manara/webview');

  /// Used only until [prime] has run, or if the platform can't report one.
  static const String fallback =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/159.0.0.0 Mobile Safari/537.36';

  static String? _primed;

  /// The browser-like UA for Android WebViews.
  static String get android => _primed ?? fallback;

  /// Reads the installed WebView's default UA once at startup.
  static Future<void> prime() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      _primed = browserLike(
        await _channel.invokeMethod<String>('defaultUserAgent'),
      );
    } catch (_) {
      // Keep the fallback.
    }
  }

  /// Turns the WebView default UA into the matching Chrome UA: drops the
  /// " wv" token, the `Version/4.0` marker and the `Build/...` id, keeping
  /// the real Chrome version and device.
  @visibleForTesting
  static String? browserLike(String? ua) {
    if (ua == null || !RegExp(r'Chrome/\d').hasMatch(ua)) return null;
    return ua
        .replaceAll(RegExp(r';\s*wv\)'), ')')
        .replaceAll(RegExp(r'\s*Build/[^;)]*'), '')
        .replaceAll(RegExp(r'Version/[\d.]+\s+'), '')
        .replaceAll(RegExp(r'\s+;'), ';')
        .trim();
  }
}
