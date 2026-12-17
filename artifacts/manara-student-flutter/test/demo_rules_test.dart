import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:manara_student/src/services/demo_mode.dart';
import 'package:manara_student/src/services/demo_rules.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  tearDown(DemoMode.resetRules);

  test('لا قفلَ على الزائر: كلُّ شيءٍ مفتوح افتراضياً', () {
    DemoMode.resetRules();
    expect(DemoMode.tracingItems, DemoMode.unlimited);
    expect(DemoMode.cinemaVideos, DemoMode.unlimited);
    expect(DemoMode.quizQuestions, DemoMode.unlimited);
    expect(DemoMode.duelQuestions, 3);
    expect(DemoMode.allowsStudyGame('fishing'), isTrue);
    expect(DemoMode.teaserCards, isEmpty);
    expect(DemoMode.allowsSurah('سورة البقرة'), isTrue);
    expect(DemoMode.allowsSegment(10), isTrue);
    expect(DemoMode.hiddenCards, isEmpty);
  });

  test('البطاقات المخفية تُخفى عن الزائر وحده', () {
    DemoMode.applyRules({'hiddenCards': ['chat', 'kgworld']});
    expect(DemoMode.hiddenCards, {'chat', 'kgworld'});
    DemoMode.exit();
    expect(DemoMode.hidesCard('chat'), isFalse, reason: 'الحساب الرسمي لا يتأثر');
  });

  test('حدودُ الخادم القديمة لا تُقفل شيئاً — والمباراة سؤالٌ واحدٌ على الأقل', () {
    DemoMode.applyRules({
      'cinemaVideos': 1,
      'quizQuestions': '2',
      'chatTexts': 0,
      'duelQuestions': 0,
      'studyGames': ['fishing'],
      'teaserCards': ['meeting', 'tutor'],
      'allSurahs': false,
    });
    expect(DemoMode.cinemaVideos, DemoMode.unlimited);
    expect(DemoMode.quizQuestions, DemoMode.unlimited);
    expect(DemoMode.chatTexts, DemoMode.unlimited);
    expect(DemoMode.duelQuestions, 1, reason: 'مباراة بلا أسئلة لا تُلعب');
    expect(DemoMode.allowsStudyGame('train'), isTrue);
    expect(DemoMode.teaserCards, isEmpty);
    expect(DemoMode.allowsSurah('سورة البقرة'), isTrue);
  });

  test('التحميل من الخادم يطبّق ويحفظ، وتعذّر الخادم يُبقي الافتراضي', () async {
    SharedPreferences.setMockInitialValues({});
    final ok = MockClient((request) async {
      expect(request.url.path, '/api/demo-rules');
      return http.Response(jsonEncode({'rules': {'hiddenCards': ['chat']}}), 200);
    });
    await DemoRules.load('https://example.test/', client: ok);
    expect(DemoMode.hiddenCards, {'chat'});
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(DemoRules.cacheKey), contains('hiddenCards'));

    SharedPreferences.setMockInitialValues({});
    final down = MockClient((_) async => http.Response('oops', 500));
    await DemoRules.load('https://example.test', client: down);
    expect(DemoMode.hiddenCards, isEmpty);
  });
}
