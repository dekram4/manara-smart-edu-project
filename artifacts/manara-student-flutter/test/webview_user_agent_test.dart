import 'package:flutter_test/flutter_test.dart';
import 'package:manara_student/src/services/webview_user_agent.dart';

void main() {
  test('strips WebView markers and keeps the real Chrome version', () {
    const webView =
        'Mozilla/5.0 (Linux; Android 14; SM-A546E Build/UP1A.231005.007; wv) '
        'AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 '
        'Chrome/159.0.8154.107 Mobile Safari/537.36';
    expect(
      WebViewUserAgent.browserLike(webView),
      'Mozilla/5.0 (Linux; Android 14; SM-A546E) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/159.0.8154.107 Mobile Safari/537.36',
    );
  });

  test('rejects missing or non-Chrome values', () {
    expect(WebViewUserAgent.browserLike(null), isNull);
    expect(WebViewUserAgent.browserLike('Dalvik/2.1.0'), isNull);
  });

  test('falls back to a current Chrome version before priming', () {
    expect(WebViewUserAgent.android, contains('Chrome/'));
    expect(WebViewUserAgent.android, isNot(contains('wv')));
    expect(WebViewUserAgent.android, isNot(contains('Chrome/126')));
  });
}
