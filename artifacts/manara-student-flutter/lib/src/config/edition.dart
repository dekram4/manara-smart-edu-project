/// «النسخة المفتوحة» من تطبيق الطالب: تُبنى بـ
///
/// ```
/// flutter build apk --dart-define=MANARA_EDITION=open \
///   --dart-define=SUPABASE_URL=<manara-open-app> \
///   --dart-define=SUPABASE_ANON_KEY=<مفتاحها العام> \
///   --dart-define=API_BASE_URL=<خادم النسخة المفتوحة>
/// ```
///
/// وفيها يدخل الطالبُ باسمه وحده: يُنشئ له الخادمُ حساباً في صفّ المعلم الوحيد
/// ويحفظه التطبيقُ في مخزنه المشفّر، فيعود إليه كلَّ مرّةٍ بلا كلمة مرور.
///
/// ── والتطبيقُ الحالي كما هو ──
/// بلا هذا التعريف (كلُّ بناءٍ حاليّ) [isOpenEdition] خطأٌ ثابتٌ عند البناء،
/// فلا يُبنى سطرٌ من مسار النسخة المفتوحة في التطبيق الحالي أصلاً.
library;

import 'package:flutter/painting.dart';

const String manaraEdition = String.fromEnvironment('MANARA_EDITION');

const bool isOpenEdition = manaraEdition == 'open';

/// النسخةُ المفتوحة فعلاً: [isOpenEdition]، أو ما يضبطه اختبارٌ بـ
/// [debugOverrideOpenEdition].
bool get openEditionActive => _openEditionOverride ?? isOpenEdition;

bool? _openEditionOverride;

/// للاختبار وحده: يشغّل سلوكَ النسخة المفتوحة (أو يطفئه) بلا إعادة بناء،
/// و`null` يعيده إلى [isOpenEdition].
void debugOverrideOpenEdition(bool? value) => _openEditionOverride = value;

/// بطاقاتُ واجهة الطالب المخفيّة في النسخة المفتوحة (بمعرّفها: ما بعد `portal.`):
/// حلُّ المسائل، والدردشة، والمعلم الافتراضي، واللقاء المباشر، وتحدَّ زملاءك،
/// وعالمُ الترفيه.
///
/// تُخفى من العرض وحده: شاشاتُها ومنطقُها ومساراتُها في الكود كما هي، وفي
/// النسخة العادية تظهر وتعمل كما كانت.
const Set<String> openEditionHiddenCards = {'solver', 'chat', 'tutor', 'meeting', 'challenge', 'games'};

/// هل تُخفى البطاقة [cardId] في هذه النسخة؟
bool cardHiddenByEdition(String cardId, {bool? openEdition}) =>
    (openEdition ?? openEditionActive) && openEditionHiddenCards.contains(cardId);

/// هويّةُ النسخة المفتوحة اللونية: زمرّديٌّ وذهبيّ، تُعرف من النظرة الأولى
/// بجانب التطبيق الحالي (بنفسجيٌّ ونيليّ). ومعها أيقونتُها الزمرّدية بشريط
/// «OPEN» (android/app/build.gradle). ولا تُستعمل إلا حين [openEditionActive].
abstract final class OpenEditionPalette {
  static const emeraldDeep = Color(0xFF064E3B);
  static const emerald = Color(0xFF059669);
  static const emeraldLight = Color(0xFF10B981);
  static const gold = Color(0xFFF59E0B);
  static const goldLight = Color(0xFFFBBF24);

  /// خلفيّةُ بابها.
  static const entryGradient = [emeraldDeep, emerald, gold];

  /// خلفيّةُ الواجهة الرئيسية وشاشةِ البدء، نهاراً وليلاً.
  static const groundDay = [Color(0xFFECFDF5), Color(0xFFF0FDF4), Color(0xFFFEF7E0)];
  static const groundNight = [Color(0xFF03241B), Color(0xFF052C21), Color(0xFF0A1F18)];
}
