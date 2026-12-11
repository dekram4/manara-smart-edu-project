/// قيودُ وضع الزائر من الخادم (`/api/demo-rules`)، يضبطها المشرف من لوحته
/// («صلاحيات الزائر») فتُطبَّق بلا إصدارٍ جديد للتطبيق.
///
/// ‏الزائرُ لا يرى خطأً ولا ينتظر طويلاً: آخرُ نسخةٍ وصلت محفوظةٌ على الجهاز
/// وتُطبَّق فوراً وتتجدّد في الخلفية، وإن لم تصل نسخةٌ قطّ انتُظر الخادمُ
/// ثوانيَ قليلة ثم بقيت أرقامُ [DemoMode] الافتراضية.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'demo_mode.dart';

abstract final class DemoRules {
  static const cacheKey = 'demo.rules.v1';
  static const _timeout = Duration(seconds: 4);

  /// يطبّق القيود قبل دخول الزائر. لا يرمي خطأً أبداً.
  static Future<void> load(String apiBaseUrl, {http.Client? client}) async {
    final cached = await _cached();
    if (cached != null) {
      DemoMode.applyRules(cached);
      unawaited(_refresh(apiBaseUrl, client).then<void>((_) {}, onError: (Object _) {}));
      return;
    }
    DemoMode.resetRules();
    try {
      await _refresh(apiBaseUrl, client);
    } catch (_) {
      // ‏تبقى الأرقامُ الافتراضية.
    }
  }

  static Future<Map<String, dynamic>?> _cached() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(cacheKey);
      if (raw == null) return null;
      final decoded = jsonDecode(raw);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _refresh(String apiBaseUrl, http.Client? client) async {
    final base = apiBaseUrl.trim().replaceFirst(RegExp(r'/+$'), '');
    if (base.isEmpty) return;
    final uri = Uri.parse('$base/api/demo-rules');
    final response = await (client?.get(uri) ?? http.get(uri)).timeout(_timeout);
    if (response.statusCode < 200 || response.statusCode >= 300) return;
    final decoded = jsonDecode(response.body);
    final rules = decoded is Map ? decoded['rules'] : null;
    if (rules is! Map) return;
    final map = Map<String, dynamic>.from(rules);
    // ‏يُطبَّق ما دام الزائرُ لم يدخل بعد أو ما زال في وضعه.
    DemoMode.applyRules(map);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(cacheKey, jsonEncode(map));
  }
}
