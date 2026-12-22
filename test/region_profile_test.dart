import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youth_guide/controllers/app_controller.dart';
import 'package:youth_guide/main.dart';
import 'package:youth_guide/models/policy.dart';
import 'package:youth_guide/repositories/ai_repository.dart';
import 'package:youth_guide/views/profile_screen.dart';

import 'support.dart';

Map<String, dynamic> _saved(Map<String, dynamic> region) => {
  'birthDate': '2000-01-01',
  'activityStatus': 'student',
  'annualIncomeManwon': 100,
  ...region,
};

/// Always open, so the tests do not depend on today's date.
Policy _openPolicy(String id, String regionCodes) => Policy.fromJson({
  'plcyNo': id,
  'plcyNm': '정책 $id',
  'keyword': '주거',
  'aplyPrdSeCd': '0057002',
  'sprtTrgtMinAge': '19',
  'sprtTrgtMaxAge': '39',
  'regionCodes': regionCodes,
  'earnCndSeNm': '소득 무관',
  'jobCdNm': '취업 상태: 미취업자',
});

Finder _menuItem(String text) => find.descendant(
  of: find.byKey(const ValueKey('appDropdownMenuScroll')),
  matching: find.text(text),
);

Future<void> _choose(WidgetTester tester, String field, String item) async {
  await tester.tap(find.text(field).hitTestable());
  await tester.pumpAndSettle();
  await tester.tap(_menuItem(item));
  await tester.pumpAndSettle();
}

void main() {
  group('saved regions', () {
    UserProfile load(Map<String, dynamic> region) =>
        UserProfile.fromJson(_saved(region));

    test('typed regions convert only on one exact match', () {
      final gangnam = load({'province': '서울', 'district': '강남구'});
      expect(gangnam.hasRegion, isTrue);
      expect(gangnam.provinceCode, '11');
      expect(gangnam.districtCode, '11680');
      expect(gangnam.province, '서울특별시');
      expect(gangnam.summary, startsWith('서울 강남구 · 만 '));
      expect(gangnam.policyFilter?.districtCode, '11680');

      expect(load({'province': '광주', 'district': '광산구'}).districtCode, '12330');
      expect(
        load({'province': '경기도', 'district': '고양시덕양구'}).districtCode,
        '41281',
      );
      expect(
        load({'province': '세종', 'district': '세종특별자치시'}).summary,
        startsWith('세종특별자치시 · '),
      );

      for (final unclear in [
        // No district is named just 수원시; it has four 구.
        {'province': '경기', 'district': '수원시'},
        // 동구 in the merged province was 광주's, not 전남's.
        {'province': '전남', 'district': '동구'},
        {'province': '부산', 'district': '강남구'},
        {'province': '서울', 'district': ''},
        {'province': 'Mars', 'district': '강남구'},
        <String, dynamic>{},
      ]) {
        final profile = load(unclear);
        expect(profile.hasRegion, isFalse, reason: '$unclear');
        expect(profile.policyFilter, isNull);
        expect(profile.summary, startsWith('거주지역 다시 선택 필요 · 만 '));
        // Everything else is kept.
        expect(profile.birthDate, DateTime(2000, 1, 1));
        expect(profile.activityStatus, ActivityStatus.student);
        expect(profile.annualIncomeManwon, 100);
      }
      // The province is kept when only the district is unclear.
      expect(load({'province': '경기', 'district': '수원시'}).provinceCode, '41');
    });

    test('names and codes are saved together', () {
      final profile = UserProfile.inDistrict(
        districtByCode('11680')!,
        birthDate: DateTime(2000, 1, 1),
      );
      expect(profile.toJson(), {
        'birthDate': '2000-01-01',
        'province': '서울특별시',
        'provinceCode': '11',
        'district': '강남구',
        'districtCode': '11680',
      });
      expect(UserProfile.fromJson(profile.toJson()).districtCode, '11680');

      // A code a later list no longer has keeps its province.
      final stale = load({
        'province': '서울특별시',
        'provinceCode': '11',
        'district': '없는구',
        'districtCode': '11999',
      });
      expect(stale.hasRegion, isFalse);
      expect(stale.provinceCode, '11');
    });
  });

  testWidgets('the region form lists only the chosen province\'s districts', (
    tester,
  ) async {
    useTallView(tester);
    final app = AppController(storage: CountingStorage());
    addTearDown(app.dispose);
    await tester.pumpWidget(
      YouthGuideApp(policyRepository: FakePolicies([]), appController: app),
    );
    await tester.pumpAndSettle();

    // Before a province is chosen the district field is disabled.
    expect(find.text('시·도를 먼저 선택해 주세요'), findsOneWidget);
    await tester.tap(find.text('시·도를 먼저 선택해 주세요'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('appDropdownMenuScroll')), findsNothing);

    await _choose(tester, '시·도 선택', '서울특별시');
    expect(find.text('시·도를 먼저 선택해 주세요'), findsNothing);
    await tester.tap(find.text('시·군·구 선택'));
    await tester.pumpAndSettle();
    expect(_menuItem('강남구'), findsOneWidget);
    expect(_menuItem('강서구'), findsOneWidget);
    expect(_menuItem('기장군'), findsNothing);
    await tester.tap(_menuItem('강남구'));
    await tester.pumpAndSettle();

    // Only the name is shown, below its label.
    final value = find.text('강남구');
    expect(value, findsOneWidget);
    expect(
      tester.getRect(find.text('시·군·구')).bottom,
      lessThan(tester.getRect(value).top),
    );
    expect(
      tester.getRect(find.text('시·도')).bottom,
      lessThan(tester.getRect(find.text('서울특별시')).top),
    );

    // A new province clears the district at once.
    await _choose(tester, '서울특별시', '부산광역시');
    expect(find.text('강남구'), findsNothing);
    expect(find.text('시·군·구 선택'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('profileBirthDate')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    final save = find.byKey(const ValueKey('saveProfile'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('시·군·구를 선택해 주세요.'), findsOneWidget);
    expect(app.profile, isNull);

    await _choose(tester, '시·군·구 선택', '기장군');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    final profile = app.profile!;
    expect(profile.provinceCode, '26');
    expect(profile.districtCode, '26710');
    expect(profile.province, '부산광역시');
    expect(profile.district, '기장군');
    expect(find.text('맞춤 정책'), findsOneWidget);
  });

  testWidgets('editing selects the saved region again', (tester) async {
    useTallView(tester);
    final app = AppController(
      storage: CountingStorage({
        'profile': _saved({
          'province': '서울특별시',
          'provinceCode': '11',
          'district': '강남구',
          'districtCode': '11680',
        }),
      }),
    );
    addTearDown(app.dispose);
    await app.load();
    await tester.pumpWidget(
      MaterialApp(home: EditProfileScreen(appController: app)),
    );
    await tester.pumpAndSettle();
    expect(find.text('서울특별시'), findsOneWidget);
    expect(find.text('강남구'), findsOneWidget);
    expect(find.byKey(const ValueKey('regionReselectNotice')), findsNothing);

    await tester.tap(find.text('강남구'));
    await tester.pumpAndSettle();
    expect(_menuItem('강동구'), findsOneWidget);
  });

  testWidgets('an unclear old region is chosen again, keeping the rest', (
    tester,
  ) async {
    useTallView(tester);
    final app = AppController(
      storage: CountingStorage({
        'profile': _saved({'province': '경기', 'district': '수원시'}),
      }),
    );
    addTearDown(app.dispose);
    await tester.pumpWidget(
      YouthGuideApp(
        policyRepository: FakePolicies([
          _openPolicy('gapyeong', '41820'),
          _openPolicy('busan', '26'),
        ]),
        appController: app,
      ),
    );
    await tester.pumpAndSettle();

    // Asked on the list, which uses only the age until then.
    expect(find.byKey(const ValueKey('regionReselectBanner')), findsOneWidget);
    expect(find.byKey(const ValueKey('policy-busan')), findsOneWidget);
    await tester.tap(find.text('지역 선택'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('regionReselectNotice')), findsOneWidget);
    expect(find.textContaining('"경기 수원시"'), findsOneWidget);
    // The province was clear, so it stays chosen.
    expect(find.text('경기도'), findsOneWidget);
    await _choose(tester, '시·군·구 선택', '가평군');
    final save = find.byKey(const ValueKey('saveProfile'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    final profile = app.profile!;
    expect(profile.districtCode, '41820');
    expect(profile.activityStatus, ActivityStatus.student);
    expect(profile.annualIncomeManwon, 100);
    expect(find.byKey(const ValueKey('regionReselectBanner')), findsNothing);
    expect(find.byKey(const ValueKey('policy-busan')), findsNothing);
    expect(find.byKey(const ValueKey('policy-gapyeong')), findsOneWidget);
  });

  group('마스터 프로필로 시작', () {
    Future<({AppController app, CountingStorage storage, FakeAi ai})> start(
      WidgetTester tester, {
      int failures = 0,
    }) async {
      useTallView(tester);
      final storage = CountingStorage()..failuresLeft = failures;
      final app = AppController(storage: storage);
      addTearDown(app.dispose);
      final ai = FakeAi(() => const AiAnswer('추천 답변'));
      await tester.pumpWidget(
        YouthGuideApp(
          policyRepository: FakePolicies([
            _openPolicy('gangnam', '11680'),
            _openPolicy('busan', '26'),
          ]),
          policyAi: ai,
          appController: app,
        ),
      );
      await tester.pumpAndSettle();
      return (app: app, storage: storage, ai: ai);
    }

    final button = find.byTooltip('마스터 프로필로 시작');

    testWidgets('saves once and opens 맞춤 정책 with it', (tester) async {
      final (:app, :storage, :ai) = await start(tester);
      final semantics = tester.ensureSemantics();
      expect(find.bySemanticsLabel('마스터 프로필로 시작'), findsOneWidget);
      semantics.dispose();
      // On the title's line, at its far end.
      final icon = tester.getRect(find.byIcon(Icons.person_pin_outlined));
      final title = tester.getRect(find.text('청년 맞춤 정책 가이드'));
      expect((icon.center.dy - title.center.dy).abs(), lessThan(2));
      expect(icon.left, greaterThan(title.right));

      // A second tap while saving is ignored.
      await tester.tap(button);
      await tester.tap(button, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(storage.writes, 1);

      final profile = app.profile!;
      expect(profile.birthDate, DateTime(2000, 1, 1));
      expect(profile.province, '서울특별시');
      expect(profile.provinceCode, '11');
      expect(profile.district, '강남구');
      expect(profile.districtCode, '11680');
      expect(profile.activityStatus, ActivityStatus.jobSeeking);
      expect(profile.annualIncomeManwon, 600);

      // 맞춤 정책 right away, recommending by the new profile.
      expect(find.text('맞춤 정책'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, '주거'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('recommended-policy-gangnam')),
        findsOneWidget,
      );
      expect(find.text('취업 상태 일치 · 미취업자'), findsOneWidget);
      expect(find.byKey(const ValueKey('policy-busan')), findsNothing);

      // The next AI question uses it too.
      await openAi(tester, '정책 추천');
      await ask(tester, '월세 지원을 찾아줘');
      expect(ai.filters.single, (age: profile.age, districtCode: '11680'));
    });

    testWidgets('stays on the form after a failed save', (tester) async {
      final (:app, :storage, ai: _) = await start(tester, failures: 1);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(app.profile, isNull);
      expect(find.text('나에게 맞는 정책을 찾아보세요'), findsOneWidget);
      expect(find.textContaining('저장하지 못했어요'), findsWidgets);

      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(storage.writes, 2);
      expect(app.profile?.districtCode, '11680');
      expect(find.text('맞춤 정책'), findsOneWidget);
    });
  });
}
