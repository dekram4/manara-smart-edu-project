import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/edition.dart';
import '../l10n/student_strings.dart';

/// شعارُ المعلم وصورُ بطاقاته كما ضبطها المشرف — انظر في الخادم
/// `lib/teacherBranding.ts`.
///
/// ── ما لم يُغيَّر يبقى كما هو ──
/// كلُّ خانةٍ فارغةٍ تعني صورةَ التطبيق نفسها، وكذلك كلُّ تعذّرٍ في التحميل:
/// صورةٌ لا تصل تُرسم مكانها الأصلية، فلا يرى الطالبُ فراغاً ولا خطأً.
///
/// ── والنسخةُ المفتوحة لا تقرؤه أصلاً ──
/// [TeacherBranding.load] و[TeacherBranding.apply] لا يفعلان شيئاً فيها.
@immutable
class TeacherBranding {
  const TeacherBranding({
    this.logo,
    this.cards = const {},
    this.names = const {},
  });

  /// رابطُ الشعار، أو null للشعار الأصليّ.
  final String? logo;

  /// معرّفُ البطاقة (ما بعد `portal.`) ← رابطُ صورتها.
  final Map<String, String> cards;

  /// معرّفُ البطاقة ← اسمُها كما كتبه المشرف، نفسُه في العربية والإنجليزية.
  final Map<String, String> names;

  /// أطولُ اسمٍ يُقبل، كما في الخادم.
  static const nameMax = 40;

  static const none = TeacherBranding();

  bool get isEmpty => logo == null && cards.isEmpty && names.isEmpty;

  /// ما يعرضه التطبيق الآن. يُستمع إليه فيتبدّل الشعارُ والصورُ فور وصولها.
  static final ValueNotifier<TeacherBranding> current =
      ValueNotifier<TeacherBranding>(none);

  static const _cacheKey = 'branding.teacher.v1';

  /// من ردّ الخادم: `{logo, cards, names}`. وما ليس رابطَ https يسقط، وكذلك
  /// الاسمُ الفارغ.
  factory TeacherBranding.fromJson(Object? json) {
    if (json is! Map) return none;
    String? url(Object? value) {
      if (value is! String) return null;
      final text = value.trim();
      final uri = Uri.tryParse(text);
      return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty
          ? text
          : null;
    }

    final cards = <String, String>{};
    final rawCards = json['cards'];
    if (rawCards is Map) {
      for (final entry in rawCards.entries) {
        final link = url(entry.value);
        if (entry.key is String && link != null) cards[entry.key as String] = link;
      }
    }
    final names = <String, String>{};
    final rawNames = json['names'];
    if (rawNames is Map) {
      for (final entry in rawNames.entries) {
        final key = entry.key;
        final value = entry.value;
        if (key is! String || key == 'logo' || value is! String) continue;
        final name = value.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (name.isEmpty) continue;
        final chars = name.runes.toList();
        names[key] = chars.length > nameMax
            ? String.fromCharCodes(chars.take(nameMax)).trim()
            : name;
      }
    }
    return TeacherBranding(
      logo: url(json['logo']),
      cards: Map.unmodifiable(cards),
      names: Map.unmodifiable(names),
    );
  }

  Map<String, Object?> toJson() => {'logo': logo, 'cards': cards, 'names': names};

  /// آخرُ ما وصل على هذا الجهاز: يُرسم به شعارُ شاشة الدخول والبداية قبل أن
  /// يُعرف الطالب.
  static Future<void> load() async {
    if (openEditionActive) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey);
      if (raw == null || raw.isEmpty) return;
      current.value = TeacherBranding.fromJson(jsonDecode(raw));
    } catch (_) {
      // ‏نسخةٌ محفوظةٌ تالفة: يبقى الأصليّ.
    }
  }

  /// يعرض ما وصل من الخادم ويحفظه للمرّة القادمة.
  static Future<void> apply(TeacherBranding branding) async {
    if (openEditionActive) return;
    current.value = branding;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (branding.isEmpty) {
        await prefs.remove(_cacheKey);
      } else {
        await prefs.setString(_cacheKey, jsonEncode(branding.toJson()));
      }
    } catch (_) {}
  }

  @override
  bool operator ==(Object other) =>
      other is TeacherBranding &&
      other.logo == logo &&
      mapEquals(other.cards, cards) &&
      mapEquals(other.names, names);

  @override
  int get hashCode => Object.hash(
        logo,
        Object.hashAllUnordered(cards.entries.map((e) => '${e.key}=${e.value}')),
        Object.hashAllUnordered(names.entries.map((e) => '${e.key}=${e.value}')),
      );
}

/// اسمُ بطاقة الرئيسية [id] (ما بعد `portal.`): ما كتبه المشرف لمعلم الطالب —
/// نفسُه في العربية والإنجليزية — وإلا ترجمتُها المعتادة.
String brandedCardTitle(String id) =>
    TeacherBranding.current.value.names[id] ?? tr('portal.$id');

/// صورةٌ من رابط المشرف إن وُجد، وإلا [fallback] — وهو أيضاً ما يُرسم إن لم
/// تصل الصورة.
class BrandedImage extends StatelessWidget {
  const BrandedImage({
    required this.url,
    required this.fallback,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
    super.key,
  });

  final String? url;
  final Widget fallback;
  final double? width;
  final double? height;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final link = url;
    if (link == null) return fallback;
    return Image.network(
      link,
      width: width,
      height: height,
      fit: fit,
      filterQuality: FilterQuality.medium,
      // ‏أثناء التحميل وعند الفشل: الصورةُ الأصلية، لا فراغٌ ولا دوّارة.
      loadingBuilder: (context, child, progress) =>
          progress == null ? child : fallback,
      errorBuilder: (_, __, ___) => fallback,
    );
  }
}

/// شعارُ المنصّة أو شعارُ المعلم: [asset] يبقى الأصلَ والبديل.
class BrandedLogo extends StatelessWidget {
  const BrandedLogo({
    required this.fallback,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
    super.key,
  });

  final Widget fallback;
  final double? width;
  final double? height;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TeacherBranding>(
      valueListenable: TeacherBranding.current,
      builder: (context, branding, _) => BrandedImage(
        url: branding.logo,
        fallback: fallback,
        width: width,
        height: height,
        fit: fit,
      ),
    );
  }
}
