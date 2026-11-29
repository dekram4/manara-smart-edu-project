import '../l10n/student_strings.dart';
import '../models/student_profile.dart';
import 'open_edition_service.dart';
import 'saved_accounts.dart';
import 'student_auth_service.dart';

/// دخولُ «النسخة المفتوحة» بزرٍّ واحد، بلا اسمٍ يُكتب ولا كلمة مرور.
///
/// ── حسابٌ تلقائيّ لكل جهاز ──
/// أوّلَ مرّة يُنشئ الخادمُ حساباً في صفّ المعلم الوحيد باسمٍ تلقائيّ
/// ([autoName]: «بطل الروضة»)، ويُحفظ في المخزن المشفّر ([SavedAccounts]).
/// وكلَّ مرّةٍ بعدها يُستعاد الحسابُ نفسه. وحسابٌ محفوظٌ حذفه الخادمُ يُنسى
/// ويُنشأ غيرُه، فلا يبقى الطفلُ عالقاً.
///
/// تستعمله شاشةُ الدخول ([LoginScreen]) في النسخة المفتوحة بدل حقلَي الاسم
/// وكلمة المرور.
class OpenEntryFlow {
  OpenEntryFlow({required this.auth, required this.service, required this.saved});

  final StudentAuthService auth;
  final OpenEditionService service;
  final SavedAccounts saved;

  /// حساباتُ النسخة المفتوحة وحدها تبدأ بهذا (`lib/edition.ts` في الخادم).
  static const usernamePrefix = 'open_';

  /// الاسمُ التلقائيّ للطالب.
  static String get autoName => tr('open.autoName');

  /// حسابُ النسخة المفتوحة المحفوظُ على هذا الجهاز، إن كان.
  Future<SavedAccount?> savedAccount() async {
    try {
      for (final account in await saved.load()) {
        if (account.username.startsWith(usernamePrefix)) return account;
      }
    } catch (_) {
      // ‏المخزنُ المشفّر غيرُ متاح: يُنشأ حسابٌ جديد.
    }
    return null;
  }

  /// الحسابُ المحفوظ إن كان ودخل، وإلا حسابٌ تلقائيٌّ جديد يُحفظ.
  ///
  /// يرمي [OpenEditionException] أو [StudentAuthException] برسالةٍ تُعرض.
  Future<StudentProfile> signIn() async {
    final account = await savedAccount();
    if (account != null) {
      final password = await saved.passwordFor(account.username);
      if (password != null) {
        try {
          return await auth.signIn(username: account.username, password: password);
        } on StudentAuthException {
          // ‏حُذف الحسابُ من الخادم (أو تغيّر): يُنسى ويُنشأ غيرُه.
        }
      }
      try {
        await saved.remove(account.username);
      } catch (_) {}
    }

    final info = await service.info();
    final credentials = await service.join(
      name: autoName,
      grade: info.grades.isNotEmpty ? info.grades.first : null,
      fallbackError: tr('open.joinFailed'),
    );
    final profile = await auth.signIn(username: credentials.username, password: credentials.password);
    try {
      await saved.save(
        SavedAccount(username: credentials.username, displayName: profile.name, appearance: profile.appearance),
        credentials.password,
      );
    } catch (_) {
      // ‏لا مخزنَ مشفّراً: يدخل الآن، ويُنشأ له حسابٌ آخر في المرّة القادمة.
    }
    return profile;
  }
}
