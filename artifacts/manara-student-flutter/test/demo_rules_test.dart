import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:manara_student/src/services/demo_mode.dart';
import 'package:manara_student/src/services/demo_rules.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  tearDown(DemoMode.resetRules);

  test('الأرقام الافتراضية كما كانت قبل التعديل', () {
    DemoMode.resetRules();
    expect(DemoMode.tracingItems, 4);
    expect(DemoMode.cinemaVideos, 1);
    expect(DemoMode.quizQuestions, 2);
    expect(DemoMode.duelQuestions, 3);
    expect(DemoMode.studyGames, {'slingshot'});
    expect(DemoMode.teaserCards, {'meeting', 'tutor'});
    expect(DemoMode.allSurahs, isFalse);
    expect(DemoMode.hiddenCards, isEmpty);
  });

  test('البطاقات المخفية تُخفى عن الزائر وحده', () {
    DemoMode.applyRules({'hiddenCards': ['chat', 'kgworld']});
    expect(DemoMode.hiddenCards, {'chat', 'kgworld'});
    DemoMode.exit();
    expect(DemoMode.hidesCard('chat'), isFalse, reason: 'الحساب الرسمي لا يتأثر');
  });

  test('قيود المشرف تُطبَّق، والفاسد يأخذ الافتراضي', () {
    DemoMode.applyRules({
      'cinemaVideos': 5,
      'quizQuestions': '7',
      'chatTexts': -4,
      'avatars': 'abc',
      'duelQuestions': 0,
      'studyGames': ['fishing', 'train'],
      'teaserCards': <String>[],
      'allSurahs': true,
    });
    expect(DemoMode.cinemaVideos, 5);
    expect(DemoMode.quizQuestions, 7);
    expect(DemoMode.chatTexts, 0);
    expect(DemoMode.avatars, 2);
    expect(DemoMode.duelQuestions, 1, reason: 'مباراة بلا أسئلة لا تُلعب');
    expect(DemoMode.studyGames, {'fishing', 'train'});
    expect(DemoMode.fallbackStudyGame, 'fishing');
    expect(DemoMode.teaserCards, isEmpty);
    expect(DemoMode.allSurahs, isTrue);
  });

  test('قائمة ألعاب فارغة تُبقي المقلاع', () {
    DemoMode.applyRules({'studyGames': <String>[]});
    expect(DemoMode.studyGames, {'slingshot'});
  });

  test('التحميل من الخادم يطبّق ويحفظ، وتعذّر الخادم يُبقي الافتراضي', () async {
    SharedPreferences.setMockInitialValues({});
    final ok = MockClient((request) async {
      expect(request.url.path, '/api/demo-rules');
      return http.Response(jsonEncode({'rules': {'cinemaVideos': 3}}), 200);
    });
    await DemoRules.load('https://example.test/', client: ok);
    expect(DemoMode.cinemaVideos, 3);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(DemoRules.cacheKey), contains('cinemaVideos'));

    SharedPreferences.setMockInitialValues({});
    final down = MockClient((_) async => http.Response('oops', 500));
    await DemoRules.load('https://example.test', client: down);
    expect(DemoMode.cinemaVideos, 1);
  });
}
