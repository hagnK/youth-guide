import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youth_guide/controllers/app_controller.dart';
import 'package:youth_guide/controllers/policy_controller.dart';
import 'package:youth_guide/main.dart';
import 'package:youth_guide/models/policy.dart';
import 'package:youth_guide/models/policy_recommendation.dart';
import 'package:youth_guide/repositories/ai_repository.dart';
import 'package:youth_guide/repositories/app_storage.dart';

import 'support.dart';

final _now = DateTime.utc(2026, 11, 30, 3);

Policy _policy(Map<String, dynamic> json) =>
    Policy.fromJson({'plcyNo': 'A1', 'plcyNm': '서울 청년 월세', ...json}, now: _now);

/// A 상시 모집 policy, so the list's default 모집 중 filter keeps it.
Policy _open(Map<String, dynamic> json) =>
    _policy({'aplyPrdSeCd': '0057002', ...json});

void main() {
  group('Policy.fromJson', () {
    test('follows the official period codes and explicit dates', () {
      Policy period(String value, [String code = '0057001']) =>
          _policy({'aplyYmd': value, 'aplyPrdSeCd': code});

      final open = period('20261101 ~ 20261130');
      expect(open.isRecruiting, isTrue);
      expect(open.deadline, '2026.11.01 ~ 2026.11.30');
      expect(period('20261201 ~ 20261231').recruitmentStatus, '모집 예정');
      expect(period('20260101 ~ 20260131').recruitmentStatus, '모집 마감');
      for (final unknown in [
        period(''),
        period('20261101 ~ 20261231', '0057009'),
      ]) {
        expect(unknown.isRecruiting, isFalse);
        expect(unknown.recruitmentStatus, '모집 상태 확인 필요');
      }
    });

    test('shows always-open, closed and decoded conditions', () {
      final always = _policy({
        'aplyPrdSeCd': '0057002',
        'earnCndSeNm': '소득 무관',
        'jobCdNm': '취업 상태: 미취업자',
        'otherConditions': '학력: 대학 재학',
      });
      expect(always.isRecruiting, isTrue);
      expect(always.recruitmentStatus, '상시 모집');
      expect(always.deadline, '상시 신청');
      expect(always.requirements, ['소득 무관', '취업 상태: 미취업자']);
      expect(always.additionalConditions, '학력: 대학 재학');
      // Decoded labels are for display and never enable rule-based matching.
      expect(always.eligibility, isNull);

      final ended = _policy({
        'aplyPrdSeCd': '0057002',
        'aplyYmd': '20260101 ~ 20260131',
      });
      expect(ended.recruitmentStatus, '모집 마감');
      final closed = _policy({
        'aplyPrdSeCd': '0057003',
        'aplyYmd': '20261101 ~ 20261231',
      });
      expect(closed.isRecruiting, isFalse);
      expect(closed.recruitmentStatus, '모집 마감');
    });

    test('never invents limits, text or recommendation rules', () {
      final policy = _policy({
        'sprtTrgtMinAge': '0',
        'sprtTrgtMaxAge': '0',
        'plcyAplyMthdCn': '',
        'isDemo': true,
        'ptcpPrpTrgtCn': '기존 수혜자',
      });
      expect(policy.ageLabel, '연령 확인 필요');
      expect(policy.applicationMethod, contains('공식 공고'));
      expect(policy.additionalConditions, '참여 제한: 기존 수혜자');
      expect(policy.isDemo, isFalse);
      expect(policy.eligibility, isNull);
    });

    test('lists use one line, from the description first', () {
      expect(
        _policy({
          'plcyExplnCn': '\n  도내 창작자를 지원합니다.  \r\n둘째 줄',
          'plcySprtCn': '지원 내용',
        }).summaryLine,
        '도내 창작자를 지원합니다.',
      );
      expect(
        _policy({'plcyExplnCn': ' \n', 'plcySprtCn': '\n지원 내용 첫 줄\n- 둘째'})
            .summaryLine,
        '지원 내용 첫 줄',
      );
      expect(_policy({}).summaryLine, isEmpty);
    });
  });

  test('PolicyController reports a failed load and recovers', () async {
    final repository = FakePolicies([
      _open({
        'keyword': '주거 · 보조금',
        'region': '서울·경기',
        'regionCodes': '11,41111',
      }),
    ])..fail = true;
    final controller = PolicyController(repository: repository);
    addTearDown(controller.dispose);
    expect(controller.isLoading, isTrue);
    await pumpEventQueue();
    expect(controller.isLoading, isFalse);
    expect(controller.error, isNotNull);

    repository.fail = false;
    await controller.retry();
    expect(repository.refreshes, [false, true]);
    expect(controller.error, isNull);

    // Browsing a province by its official code: 경기 is 41 and 부산 is 26.
    controller.selectCategory('주거');
    controller.selectRegion('41');
    expect(controller.filteredPolicies, hasLength(1));
    controller.selectRegion('26');
    expect(controller.filteredPolicies, isEmpty);
  });

  test('category chips match 온통청년 labels, not the broad 교육지원', () {
    Policy tagged(String id, String keyword) =>
        _policy({'plcyNo': id, 'keyword': keyword, 'regionCodes': 'all'});
    final policies = [
      tagged('edu', '미래역량강화 · 교육지원'),
      tagged('broad', '취업 · 교육지원'),
      tagged('culture', '문화활동 및 생활지원 · 바우처'),
      tagged('voice', '청년참여,정책인프라구축'),
      tagged('family', '건강 · 출산 · 육아'),
      tagged('home', '주거 · 공공임대주택'),
    ];
    List<String> ids(String category) => [
      for (final policy in policies)
        if (PolicyController.matchesCategory(policy, category)) policy.id,
    ];

    expect(ids('교육'), ['edu']);
    expect(ids('취업'), ['broad']);
    expect(ids('문화·생활'), ['culture']);
    expect(ids('참여·권리'), ['voice']);
    expect(ids('건강·가족'), ['family']);
    expect(ids('주거'), ['home']);
    expect(ids('전체'), hasLength(policies.length));
    expect(ids('없는 분야'), isEmpty);
  });

  test(
    'the saved district shows its own, province and nationwide policies',
    () async {
      Policy area(String id, String codes) =>
          _open({'plcyNo': id, 'regionCodes': codes});
      final controller = PolicyController(
        repository: FakePolicies([
          area('nationwide', 'all'),
          area('seoul', '11'),
          area('gangnam', '11680'),
          area('seocho', '11650'),
          area('seoul-jung', '11140'),
          area('busan-jung', '26110'),
          area('unknown', ''),
          area('maybe seoul', '11?'),
          // Read from the label: lists published before regionCodes.
          _open({'plcyNo': 'old seoul', 'region': '서울'}),
          _open({'plcyNo': 'old busan', 'region': '부산'}),
        ]),
      );
      addTearDown(controller.dispose);
      await pumpEventQueue();
      List<String> ids() => [for (final p in controller.filteredPolicies) p.id];

      controller.setUserProfile(
        UserProfile.inDistrict(districtByCode('11680')!, age: 25),
      );
      expect(ids(), [
        'nationwide',
        'seoul',
        'gangnam',
        'unknown',
        'maybe seoul',
        'old seoul',
      ]);

      // A new region applies to the next list at once. 부산 중구 is not 서울 중구.
      controller.setUserProfile(
        UserProfile.inDistrict(districtByCode('26110')!, age: 25),
      );
      expect(ids(), ['nationwide', 'busan-jung', 'unknown', 'old busan']);

      // Browsing a province shows any part of it.
      controller.selectRegion('11');
      expect(ids(), [
        'nationwide',
        'seoul',
        'gangnam',
        'seocho',
        'seoul-jung',
        'unknown',
        'maybe seoul',
        'old seoul',
      ]);
      controller.selectRegion(PolicyController.everyRegion);
      expect(ids(), hasLength(10));
    },
  );

  group('automatic recommendations', () {
    // Always-open policies keep these tests independent of today's date.
    Policy open(String id, [Map<String, dynamic> extra = const {}]) =>
        Policy.fromJson({
          'plcyNo': id,
          'plcyNm': id,
          'aplyPrdSeCd': '0057002',
          'sprtTrgtMinAge': '19',
          'sprtTrgtMaxAge': '39',
          'region': '경북',
          'regionCodes': '47',
          'earnCndSeNm': '소득 무관',
          'jobCdNm': '취업 상태 제한없음',
          'otherConditions': '',
          ...extra,
        });

    // 47190 is 경북 구미시.
    Future<List<PolicyRecommendation>> recommend(
      List<Policy> policies, {
      ActivityStatus? activity = ActivityStatus.student,
      String district = '47190',
    }) async {
      final controller = PolicyController(repository: FakePolicies(policies));
      addTearDown(controller.dispose);
      await pumpEventQueue();
      controller.setUserProfile(
        UserProfile.inDistrict(
          districtByCode(district)!,
          age: 25,
          activityStatus: activity,
          annualIncomeManwon: 0,
        ),
      );
      return controller.recommendations;
    }

    test(
      'suggests up to three clear matches without confirming eligibility',
      () async {
        final policies = [
          open('nationwide', {'region': '전국', 'regionCodes': 'all'}),
          open('more to check', {'addAplyQlfcCndCn': '추가 조건'}),
          open('province'),
          open('district', {'region': '경북 구미시', 'regionCodes': '47190'}),
        ];
        // Only the best three are shown.
        final top = await recommend(policies);
        expect(top.map((item) => item.policy.id), [
          'province',
          'district',
          'more to check',
        ]);
        expect(top.every((item) => !item.isConfirmed), isTrue);
        expect(top[0].reasons, contains('거주 지역 일치 · 경북'));
        expect(top[1].reasons, contains('시·군·구 일치 · 구미시'));

        // The fourth comes in once a better one is gone.
        final rest = await recommend([
          for (final policy in policies)
            if (policy.id != 'province') policy,
        ]);
        expect(rest.map((item) => item.policy.id), [
          'district',
          'more to check',
          'nationwide',
        ]);
      },
    );

    test('never suggests unclear or mismatched policies', () async {
      final mismatches = <String, Map<String, dynamic>>{
        '포항시만': {'regionCodes': '47111,47113'},
        '경북 일부일 수 있음': {'regionCodes': '47?'},
        '다른 지역': {'region': '부산', 'regionCodes': '26'},
        '지역 모름': {'region': '', 'regionCodes': ''},
        '나이 모름': {'sprtTrgtMinAge': '0', 'sprtTrgtMaxAge': '0'},
        '나이 초과': {'sprtTrgtMaxAge': '24'},
        '소득 조건': {'earnCndSeNm': '연소득 조건 확인 필요'},
        '소득 모름': {'earnCndSeNm': ''},
        '취업 조건': {'jobCdNm': '취업 상태: 재직자'},
        '취업 모름': {'jobCdNm': ''},
        '학력 조건': {'otherConditions': '학력: 고교 재학'},
        '마감': {'aplyPrdSeCd': '0057003'},
        '이전 데이터': {'regionCodes': null},
      };
      for (final MapEntry(:key, :value) in mismatches.entries) {
        expect(await recommend([open(key, value)]), isEmpty, reason: key);
      }
    });

    test('matches districts by code and clear job labels', () async {
      // 중구 is in 서울 (11140), 부산 (26110) and 대구 (27110).
      final seoulJung = open('서울 중구', {'regionCodes': '11140'});
      for (final other in ['26110', '27110']) {
        expect(await recommend([seoulJung], district: other), isEmpty);
      }
      expect(
        (await recommend([seoulJung], district: '11140')).single.reasons,
        contains('시·군·구 일치 · 중구'),
      );
      // 대구 동구 is not 인천 남동구.
      final namdong = open('남동구', {'regionCodes': '28200'});
      expect(await recommend([namdong], district: '27140'), isEmpty);
      expect(await recommend([namdong], district: '28200'), hasLength(1));

      final job = open('job', {'jobCdNm': '취업 상태: 미취업자, 프리랜서'});
      final seeking = await recommend([
        job,
      ], activity: ActivityStatus.jobSeeking);
      expect(seeking.single.reasons, contains('취업 상태 일치 · 미취업자'));
      for (final activity in [ActivityStatus.other, null]) {
        expect(await recommend([job], activity: activity), isEmpty);
      }
    });
  });

  testWidgets('up to three recommendations are always shown', (tester) async {
    useTallView(tester);

    // Saved before the official region list; 서울 강남구 converts exactly.
    // The box once hidden with the old switch is shown again.
    final storage = MemoryAppStorage({
      'profile': {
        'birthDate': '2000-01-01',
        'province': '서울',
        'district': '강남구',
      },
      'showRecommendations': false,
    });
    final app = AppController(storage: storage);
    addTearDown(app.dispose);
    await tester.pumpWidget(
      YouthGuideApp(
        policyRepository: FakePolicies([
          for (final id in ['P0', 'P1', 'P2', 'P3'])
            _policy({
              'plcyNo': id,
              'plcyExplnCn': '$id 설명\n둘째 줄',
              'plcySprtCn': '$id 혜택',
              'keyword': '주거',
              'aplyPrdSeCd': '0057002',
              'sprtTrgtMinAge': '19',
              'region': '서울',
              'regionCodes': '11',
              'earnCndSeNm': '소득 무관',
              'jobCdNm': '취업 상태 제한없음',
            }),
        ]),
        appController: app,
      ),
    );
    await tester.pumpAndSettle();
    // The AI shortcut is gone from the list; the AI 챗봇 tab replaces it.
    expect(find.byTooltip('AI 정책 도우미'), findsNothing);
    expect(
      find.ancestor(
        of: find.byIcon(Icons.auto_awesome_outlined),
        matching: find.byType(IconButton),
      ),
      findsNothing,
    );
    expect(find.textContaining('서울 강남구 · 만'), findsOneWidget);
    expect(find.text('나에게 추천하는 정책'), findsOneWidget);
    expect(find.byType(Switch), findsNothing);
    Finder recommended(String id) =>
        find.byKey(ValueKey('recommended-policy-$id'));
    Finder listed(String id) => find.byKey(ValueKey('policy-$id'));

    // Each policy is shown once: the best three above, the rest below.
    void expectEachOnce(String heading) {
      for (final id in ['P0', 'P1', 'P2']) {
        expect(recommended(id), findsOneWidget, reason: id);
        expect(listed(id), findsNothing, reason: id);
      }
      expect(recommended('P3'), findsNothing);
      expect(listed('P3'), findsOneWidget);
      expect(find.text(heading), findsOneWidget);
      // The count is every matching policy, the recommended ones included.
      expect(find.text('정책 4개'), findsOneWidget);
    }

    expectEachOnce('다른 정책');
    // Cards and rows show one line of the description, not the 혜택.
    for (final id in ['P0', 'P3']) {
      expect(tester.widget<Text>(find.text('$id 설명')).maxLines, 1);
      expect(find.textContaining('$id 혜택'), findsNothing);
    }

    await tester.tap(find.widgetWithText(ChoiceChip, '주거'));
    await tester.pumpAndSettle();
    expectEachOnce('주거의 다른 정책');
  });

  testWidgets('lists show one line of the description, details all of it', (
    tester,
  ) async {
    useTallView(tester);
    final app = AppController(
      storage: MemoryAppStorage({
        'profile': {
          'birthDate': '2000-01-01',
          'province': '서울',
          'district': '강남구',
        },
        'savedPolicyIds': ['P0'],
      }),
    );
    addTearDown(app.dispose);
    await tester.pumpWidget(
      YouthGuideApp(
        policyRepository: FakePolicies([
          _open({
            'plcyNo': 'P0',
            'plcyNm': '콘텐츠 랩',
            'plcyExplnCn': '도내 창작자를 지원합니다.\n둘째 줄',
            'plcySprtCn': '제작 지원\n- 교육 프로그램',
          }),
          _open({
            'plcyNo': 'P1',
            'plcyNm': '설명 없는 정책',
            'plcySprtCn': '\n지원 내용 첫 줄\n- 둘째 혜택',
          }),
        ]),
        appController: app,
      ),
    );
    await tester.pumpAndSettle();

    void expectOneLine(String text) {
      final line = tester.widget<Text>(find.text(text));
      expect(line.maxLines, 1, reason: text);
      expect(line.overflow, TextOverflow.ellipsis, reason: text);
    }

    // 맞춤 정책: the description's first line, else the 혜택's.
    expectOneLine('도내 창작자를 지원합니다.');
    expectOneLine('지원 내용 첫 줄');
    expect(find.textContaining('둘째'), findsNothing);
    expect(find.textContaining('제작 지원'), findsNothing);

    // 저장한 정책 shows the same line.
    await tester.tap(find.widgetWithText(NavigationDestination, '내 정보'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('저장한 정책'));
    await tester.pumpAndSettle();
    expectOneLine('도내 창작자를 지원합니다.');

    // The detail still shows the description and 혜택 in full.
    await tester.tap(find.text('콘텐츠 랩'));
    await tester.pumpAndSettle();
    expect(find.text('도내 창작자를 지원합니다.\n둘째 줄'), findsOneWidget);
    expect(find.text('제작 지원\n- 교육 프로그램'), findsOneWidget);
  });

  test('PolicyController lists 20 policies at a time', () async {
    final controller = PolicyController(
      repository: FakePolicies([
        for (var i = 0; i < 45; i++)
          _policy({
            'plcyNo': 'P$i',
            'aplyPrdSeCd': '0057002',
            'keyword': i.isEven ? '주거' : '취업',
          }),
      ]),
    );
    addTearDown(controller.dispose);
    await pumpEventQueue();
    expect(controller.regularPolicies, hasLength(45));
    expect(controller.shownCount, PolicyController.pageSize);
    controller.showMore();
    expect(controller.shownCount, 40);
    controller.showMore();
    expect(controller.shownCount, 60);
    // All 45 are shown, so there is nothing more.
    controller.showMore();
    expect(controller.shownCount, 60);

    // Any change to what is listed starts again from the first 20.
    final profile = UserProfile.inDistrict(districtByCode('11680')!, age: 25);
    final changes = <String, Future<void> Function()>{
      'search': () async => controller.setSearchText('월세'),
      'category': () async => controller.selectCategory('주거'),
      'region': () async =>
          controller.selectRegion(PolicyController.everyRegion),
      'recruiting': () async => controller.setRecruitingOnly(false),
      'period': () async => controller.setPeriod(PeriodFilter.alwaysOpen),
      'reset': () async => controller.resetFilters(),
      'profile': () async => controller.setUserProfile(profile),
      'reload': controller.retry,
    };
    for (final MapEntry(:key, :value) in changes.entries) {
      controller.showMore();
      expect(controller.shownCount, greaterThan(20), reason: key);
      await value();
      expect(controller.shownCount, 20, reason: key);
    }

    // The same profile again, as after saving a policy, keeps the place.
    controller.showMore();
    controller.setUserProfile(profile);
    expect(controller.shownCount, 40);
  });

  testWidgets('더보기 shows the next 20 policies', (tester) async {
    useTallView(tester);
    final app = AppController(
      storage: MemoryAppStorage({
        'profile': {
          'birthDate': '2000-01-01',
          'province': '서울',
          'district': '강남구',
        },
      }),
    );
    addTearDown(app.dispose);
    await tester.pumpWidget(
      YouthGuideApp(
        policyRepository: FakePolicies([
          for (var i = 0; i < 45; i++)
            _open({'plcyNo': 'P$i', 'plcyNm': '정책 P$i'}),
        ]),
        appController: app,
      ),
    );
    await tester.pumpAndSettle();
    // The count is every matching policy, not only those shown.
    expect(find.text('정책 45개'), findsOneWidget);

    final list = find
        .descendant(
          of: find.byKey(const PageStorageKey<String>('policyListScroll')),
          matching: find.byType(Scrollable),
        )
        .first;
    final more = find.byKey(const ValueKey('policyListMore'));
    Finder item(int index) => find.byKey(ValueKey('policy-P$index'));
    Future<void> scrollTo(Finder finder, [double delta = 500]) =>
        tester.scrollUntilVisible(finder, delta, scrollable: list);

    // The button follows the 20th policy.
    await scrollTo(more);
    expect(find.text('더보기'), findsOneWidget);
    expect(item(19), findsOneWidget);
    expect(item(20), findsNothing);
    await tester.tap(more);
    await tester.pumpAndSettle();

    await scrollTo(more);
    expect(item(39), findsOneWidget);
    expect(item(40), findsNothing);
    await tester.tap(more);
    await tester.pumpAndSettle();

    // All 45 are shown, and the button is gone.
    await scrollTo(item(44));
    await scrollTo(find.textContaining('연령·지역은 탐색 기준이에요'));
    expect(more, findsNothing);

    // A new search starts again from the first 20.
    await scrollTo(find.byKey(const ValueKey('policySearch')), -500);
    await tester.enterText(find.byKey(const ValueKey('policySearch')), '정책');
    await tester.pumpAndSettle();
    await scrollTo(more);
    expect(item(19), findsOneWidget);
    expect(item(20), findsNothing);
  });

  testWidgets('a long answer starts at its question, with a few policies', (
    tester,
  ) async {
    useTallView(tester, const Size(800, 1600));

    final ids = [for (var i = 0; i < 5; i++) 'P$i'];
    final app = AppController(
      storage: MemoryAppStorage({
        'profile': {
          'birthDate': '2000-01-01',
          'province': '서울',
          'district': '강남구',
        },
      }),
    );
    addTearDown(app.dispose);
    await tester.pumpWidget(
      YouthGuideApp(
        policyRepository: FakePolicies([
          for (final id in ids) _policy({'plcyNo': id, 'plcyNm': '정책 $id'}),
        ]),
        policyAi: FakeAi(
          () =>
              AiAnswer(List.filled(60, '긴 답변이에요.').join('\n'), policyIds: ids),
        ),
        appController: app,
      ),
    );
    await tester.pumpAndSettle();
    await openAi(tester, '정책 추천');

    Finder card(String id) => find.byKey(ValueKey('aiPolicy-$id'));
    void expectStartsAtQuestion(String question) {
      final top = tester.getTopLeft(find.text(question)).dy;
      final area = tester.getRect(find.byKey(const ValueKey('aiConversation')));
      expect(top, inInclusiveRange(area.top, area.top + 60));
      expect(card('P0').hitTestable(), findsNothing);
    }

    await ask(tester, '첫 번째 질문');
    expectStartsAtQuestion('첫 번째 질문');

    // Asked while reading the top of the first answer.
    await ask(tester, '두 번째 질문');
    expectStartsAtQuestion('두 번째 질문');

    expect(find.text('답변에 나온 정책 5개'), findsNWidgets(2));
    expect(card('P2'), findsNWidgets(2));
    expect(card('P3'), findsNothing);
    final more = find.text('2개 더 보기').last;
    await tester.ensureVisible(more);
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pumpAndSettle();
    // Only the second answer expands.
    expect(card('P4'), findsOneWidget);
    expect(find.text('접기'), findsOneWidget);
    expect(find.text('2개 더 보기'), findsOneWidget);
  });

  testWidgets('the two assistants share one tab and keep their own talks', (
    tester,
  ) async {
    useTallView(tester, const Size(1200, 2400));

    final app = AppController(
      storage: MemoryAppStorage({
        'profile': {
          'birthDate': '2000-01-01',
          'province': '서울특별시',
          'provinceCode': '11',
          'district': '강남구',
          'districtCode': '11680',
          'annualIncomeManwon': 3000,
        },
      }),
    );
    addTearDown(app.dispose);
    final guide = FakeAi(() => const AiAnswer('가이드 답변'));
    final policy = FakeAi(() => const AiAnswer('추천 답변', policyIds: ['A1']));
    await tester.pumpWidget(
      YouthGuideApp(
        policyRepository: FakePolicies([_policy({})]),
        guideAi: guide,
        policyAi: policy,
        appController: app,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.widgetWithText(NavigationDestination, 'AI 챗봇'), findsOneWidget);

    // The tab opens on 정책 추천, which comes before 자립 가이드.
    await tester.tap(find.widgetWithText(NavigationDestination, 'AI 챗봇'));
    await tester.pumpAndSettle();
    final switcher = tester.widget<SegmentedButton<AiMode>>(
      find.byKey(const ValueKey('aiModeSwitcher')).first,
    );
    expect(switcher.selected, {AiMode.policy});
    expect(
      tester.getCenter(find.text('정책 추천').hitTestable()).dx,
      lessThan(tester.getCenter(find.text('자립 가이드').hitTestable()).dx),
    );

    // 정책 추천: sends the profile and shows a card that opens the policy.
    await openAi(tester, '정책 추천');
    await ask(tester, '월세 지원을 찾아줘');
    // Only age and district code: no birthday, activity or income.
    expect(policy.filters.single, (
      age: app.profile!.age,
      districtCode: '11680',
    ));
    expect(find.textContaining('Google AI로 전송돼요'), findsOneWidget);
    expect(find.text('추천 답변'), findsOneWidget);
    await ask(tester, '다른 것도 있어?');
    expect(policy.histories.last.single.answer, '추천 답변');
    await tester.tap(find.byKey(const ValueKey('aiPolicy-A1')).last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('policyDetail-A1')), findsOneWidget);

    // 자립 가이드: the other assistant, which never gets the profile.
    await openAi(tester, '자립 가이드');
    expect(find.text('상담 참고 정보').hitTestable(), findsNothing);
    // The separate guide list was removed; only the chat remains.
    expect(find.byTooltip('가이드 목록'), findsNothing);
    expect(find.text('추천 답변'), findsNothing);
    await ask(tester, '자취 준비를 알려줘');
    expect(guide.filters, [null]);
    expect(policy.filters, hasLength(2));
    expect(find.text('가이드 답변'), findsOneWidget);

    // Back to 정책 추천: its conversation is still there.
    await tester.tap(find.text('정책 추천').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('추천 답변'), findsNWidgets(2));
    expect(find.text('가이드 답변'), findsNothing);
  });

  testWidgets('a daily limit message reaches the user', (tester) async {
    final app = AppController(storage: MemoryAppStorage());
    addTearDown(app.dispose);
    await tester.pumpWidget(
      YouthGuideApp(
        policyRepository: FakePolicies([]),
        guideAi: FakeAi(() => throw const AiException('오늘 질문을 모두 썼어요.')),
        appController: app,
      ),
    );
    await tester.pumpAndSettle();
    await openAi(tester, '자립 가이드');
    await ask(tester, '질문');
    expect(find.text('오늘 질문을 모두 썼어요.'), findsOneWidget);
  });

  test(
    'the list starts with open policies, split by period on request',
    () async {
      final controller = PolicyController(
        repository: FakePolicies([
          _policy({
            'plcyNo': 'dated',
            'aplyPrdSeCd': '0057001',
            'aplyYmd': '20261101 ~ 20261231',
          }),
          _policy({'plcyNo': 'always', 'aplyPrdSeCd': '0057002'}),
          _policy({
            'plcyNo': 'ahead',
            'aplyPrdSeCd': '0057001',
            'aplyYmd': '20261201 ~ 20261231',
          }),
          _policy({
            'plcyNo': 'ended',
            'aplyPrdSeCd': '0057001',
            'aplyYmd': '20260101 ~ 20260131',
          }),
          _policy({'plcyNo': 'closed', 'aplyPrdSeCd': '0057003'}),
          _policy({'plcyNo': 'unknown'}),
        ]),
      );
      addTearDown(controller.dispose);
      await pumpEventQueue();
      List<String> ids() => [for (final p in controller.filteredPolicies) p.id];

      // Closed ones stay out from the start, and that is nothing to undo.
      expect(controller.recruitingOnly, isTrue);
      expect(controller.hasChangedFilters, isFalse);
      expect(ids(), ['dated', 'always']);

      controller.setPeriod(PeriodFilter.withDeadline);
      expect(ids(), ['dated']);
      controller.setPeriod(PeriodFilter.alwaysOpen);
      expect(ids(), ['always']);

      // Without 모집 중, a deadline means any dates, past or ahead.
      controller.setRecruitingOnly(false);
      controller.setPeriod(PeriodFilter.withDeadline);
      expect(ids(), ['dated', 'ahead', 'ended']);
      controller.setPeriod(PeriodFilter.any);
      expect(ids(), hasLength(6));
      expect(controller.hasChangedFilters, isTrue);

      controller.resetFilters();
      expect(controller.recruitingOnly, isTrue);
      expect(controller.period, PeriodFilter.any);
      expect(ids(), ['dated', 'always']);
    },
  );

  testWidgets('the filter sheet starts with 모집 중 and offers closed ones', (
    tester,
  ) async {
    useTallView(tester);
    final app = AppController(
      storage: MemoryAppStorage({
        'profile': {
          'birthDate': '2000-01-01',
          'province': '서울',
          'district': '강남구',
        },
      }),
    );
    addTearDown(app.dispose);
    await tester.pumpWidget(
      YouthGuideApp(
        policyRepository: FakePolicies([
          _policy({
            'plcyNo': 'dated',
            'plcyNm': '기한 정책',
            'aplyPrdSeCd': '0057001',
            'aplyYmd': '20261101 ~ 20271231',
          }),
          _policy({
            'plcyNo': 'always',
            'plcyNm': '상시 정책',
            'aplyPrdSeCd': '0057002',
          }),
          _policy({
            'plcyNo': 'ended',
            'plcyNm': '지난 정책',
            'aplyPrdSeCd': '0057001',
            'aplyYmd': '20260101 ~ 20260131',
          }),
        ]),
        appController: app,
      ),
    );
    await tester.pumpAndSettle();
    CheckboxListTile box(Finder finder) =>
        tester.widget<CheckboxListTile>(finder);

    expect(find.text('정책 2개'), findsOneWidget);
    expect(find.text('지난 정책'), findsNothing);
    // 모집 중 shows as applied, but with nothing yet to reset.
    expect(find.widgetWithText(InputChip, '모집 중'), findsOneWidget);
    expect(find.widgetWithText(TextButton, '초기화'), findsNothing);

    await tester.tap(find.text('필터'));
    await tester.pumpAndSettle();
    expect(
      box(find.widgetWithText(CheckboxListTile, '모집 중인 정책만')).value,
      isTrue,
    );
    await tester.tap(find.byKey(const ValueKey('alwaysOpenOnly')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('withDeadlineOnly')));
    await tester.pump();
    // One period at a time: 마감일 took the place of 상시.
    expect(box(find.byKey(const ValueKey('alwaysOpenOnly'))).value, isFalse);
    expect(box(find.byKey(const ValueKey('withDeadlineOnly'))).value, isTrue);
    await tester.tap(find.text('필터 적용'));
    await tester.pumpAndSettle();

    expect(find.text('정책 1개'), findsOneWidget);
    expect(find.text('기한 정책'), findsOneWidget);
    expect(find.widgetWithText(InputChip, '마감일 있음'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, '초기화'));
    await tester.pumpAndSettle();
    expect(find.text('정책 2개'), findsOneWidget);
    expect(find.widgetWithText(InputChip, '모집 중'), findsOneWidget);

    // A search that finds only a closed policy offers to show it.
    await tester.enterText(find.byKey(const ValueKey('policySearch')), '지난');
    await tester.pumpAndSettle();
    expect(find.text('모집 중인 정책 중에는 없어요. 마감된 정책까지 찾아볼 수 있어요.'), findsOneWidget);
    await tester.tap(find.text('마감된 정책도 보기'));
    await tester.pumpAndSettle();
    expect(find.text('지난 정책'), findsOneWidget);
  });
}
