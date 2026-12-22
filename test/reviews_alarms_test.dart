import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youth_guide/controllers/app_controller.dart';
import 'package:youth_guide/main.dart';
import 'package:youth_guide/models/policy.dart';
import 'package:youth_guide/repositories/alarm_repository.dart';
import 'package:youth_guide/repositories/app_storage.dart';
import 'package:youth_guide/repositories/review_repository.dart';
import 'package:youth_guide/widgets/app_widgets.dart';

import 'support.dart';

final _now = DateTime(2026, 12, 10, 12);

Policy _policy(Map<String, dynamic> json) => Policy.fromJson({
  'plcyNo': 'P0',
  'plcyNm': '서울 청년 월세',
  'aplyPrdSeCd': '0057001',
  'aplyYmd': '20261201 ~ 20261231',
  ...json,
}, now: _now);

PublicReview _review(String id, String body, {int minutesAgo = 60}) =>
    PublicReview(
      id: id,
      policyId: 'P0',
      body: body,
      createdAt: _now.subtract(Duration(minutes: minutesAgo)),
      version: 1,
    );

/// The server's rules, kept in memory: a PIN per review, versions, pages.
class FakeReviews implements ReviewRepository {
  FakeReviews([List<PublicReview> seed = const [], Map<String, String>? pins])
    : reviews = [...seed],
      pins = {...?pins};

  final List<PublicReview> reviews;
  final Map<String, String> pins;
  final _wrong = <String, int>{};

  @override
  bool get isAvailable => true;

  @override
  Future<PublicReviewPage> list(String policyId, {String? after}) async {
    final all = reviews.where((review) => review.policyId == policyId).toList();
    final start = after == null
        ? 0
        : all.indexWhere((review) => review.id == after) + 1;
    final page = all.skip(start).take(20).toList();
    return PublicReviewPage(
      page,
      nextCursor: start + 20 < all.length ? page.last.id : null,
    );
  }

  @override
  Future<PublicReview> create({
    required String id,
    required String policyId,
    required String body,
    required String pin,
  }) async {
    final review = PublicReview(
      id: id,
      policyId: policyId,
      body: body,
      createdAt: _now.subtract(const Duration(hours: 3)),
      version: 1,
    );
    reviews.insert(0, review);
    pins[id] = pin;
    return review;
  }

  int _check(PublicReview review, String pin) {
    final index = reviews.indexWhere((item) => item.id == review.id);
    if (index < 0) {
      throw const ReviewException(ReviewFailure.gone, '이미 삭제된 후기예요.');
    }
    if (reviews[index].version != review.version) {
      throw const ReviewException(ReviewFailure.changed, '후기가 그사이 바뀌었어요.');
    }
    if (pins[review.id] != pin) {
      final wrong = (_wrong[review.id] ?? 0) + 1;
      _wrong[review.id] = wrong;
      throw ReviewException(
        ReviewFailure.wrongPin,
        '비밀번호가 일치하지 않아요. ${5 - wrong}번 더 틀리면 5분 동안 잠겨요.',
      );
    }
    return index;
  }

  @override
  Future<PublicReview> update(
    PublicReview review, {
    required String body,
    required String pin,
  }) async {
    final index = _check(review, pin);
    final updated = PublicReview(
      id: review.id,
      policyId: review.policyId,
      body: body,
      createdAt: review.createdAt,
      updatedAt: _now,
      version: review.version + 1,
    );
    reviews[index] = updated;
    return updated;
  }

  @override
  Future<void> delete(PublicReview review, {required String pin}) async {
    reviews.removeAt(_check(review, pin));
  }
}

class FakeAlarms implements AlarmRepository {
  FakeAlarms({
    this.current = AlarmPermission.undecided,
    this.answer = AlarmPermission.granted,
    Set<String>? policyIds,
    List<AlarmInboxItem>? inbox,
  }) : policyIds = {...?policyIds},
       inbox = [...?inbox];

  AlarmPermission current;
  AlarmPermission answer;
  final Set<String> policyIds;
  final List<AlarmInboxItem> inbox;
  final calls = <String>[];
  final arriving = StreamController<AlarmNotice>.broadcast();

  /// Thrown by [clear], as when the server cannot be reached.
  AlarmException? clearError;

  @override
  Stream<AlarmNotice> get notices => arriving.stream;

  @override
  bool get hasServer => true;

  @override
  Future<bool> isSupported() async => current != AlarmPermission.unsupported;

  @override
  Future<AlarmPermission> permission() async => current;

  @override
  Future<AlarmPermission> requestPermission() async {
    calls.add('ask');
    return current = answer;
  }

  @override
  Future<AlarmStatus> load() async {
    calls.add('load');
    return AlarmStatus(policyIds: {...policyIds}, inbox: [...inbox]);
  }

  @override
  Future<Set<String>> setPolicy(
    String policyId, {
    required bool enabled,
  }) async {
    calls.add('set $policyId $enabled');
    enabled ? policyIds.add(policyId) : policyIds.remove(policyId);
    return {...policyIds};
  }

  @override
  Future<void> clear() async {
    calls.add('clear');
    if (clearError case final error?) throw error;
    policyIds.clear();
    inbox.clear();
  }
}

/// Stored data that no longer reads, as after a broken write.
class UnreadableStorage implements AppStorage {
  Map<String, dynamic>? written;

  @override
  Future<Map<String, dynamic>?> read() async =>
      throw const FormatException('broken');

  @override
  Future<void> write(Map<String, dynamic> value) async => written = value;
}

Future<AppController> _openApp(
  WidgetTester tester, {
  required List<Policy> policies,
  ReviewRepository reviews = const UnavailableReviewRepository(),
  AlarmRepository alarms = const UnsupportedAlarmRepository(),
  AppStorage? storage,
}) async {
  useTallView(tester, const Size(1200, 5200));
  final app = AppController(
    storage:
        storage ??
        MemoryAppStorage({
          'profile': {
            'birthDate': '2000-01-01',
            'province': '서울',
            'district': '강남구',
          },
        }),
    now: () => _now,
  );
  addTearDown(app.dispose);
  await tester.pumpWidget(
    YouthGuideApp(
      policyRepository: FakePolicies(policies),
      reviewRepository: reviews,
      alarmRepository: alarms,
      appController: app,
    ),
  );
  await tester.pumpAndSettle();
  return app;
}

Future<void> _openPolicy(
  WidgetTester tester, [
  String name = '서울 청년 월세',
]) async {
  await tester.tap(find.text(name).first);
  await tester.pumpAndSettle();
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  final finder = find.byKey(ValueKey(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// The app runs in Korean, so the back button is not found by 'Back'.
Future<void> _goBack(WidgetTester tester) async {
  await tester.tap(find.byType(BackButton).hitTestable().first);
  await tester.pumpAndSettle();
}

Future<void> _openProfileMenu(WidgetTester tester, String title) async {
  await tester.tap(find.widgetWithText(NavigationDestination, '내 정보'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(title));
  await tester.pumpAndSettle();
}

/// A review result shows at the top like the policy save notice, not in a
/// snack bar at the bottom.
void _expectTopNotice(String message) {
  expect(
    find.descendant(
      of: find.byKey(const ValueKey('reviewResultNotice')),
      matching: find.text(message),
    ),
    findsOneWidget,
  );
  expect(find.byType(SnackBar), findsNothing);
}

void main() {
  group('public reviews', () {
    testWidgets('are posted with a PIN and kept in 내 후기', (tester) async {
      final reviews = FakeReviews([_review('other-review-0001', '서류가 간단했어요')]);
      final app = await _openApp(
        tester,
        policies: [_policy({})],
        reviews: reviews,
      );
      await _openPolicy(tester);
      expect(find.text('서류가 간단했어요'), findsOneWidget);

      await _tapKey(tester, 'writeReview');
      expect(
        find.text('모든 이용자에게 공개돼요. 이름·연락처 같은 개인정보는 적지 마세요.'),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const ValueKey('reviewBody')),
        '주민센터에서 바로 접수했어요',
      );
      await tester.enterText(find.byKey(const ValueKey('reviewPin')), '1234');
      await tester.enterText(
        find.byKey(const ValueKey('reviewPinAgain')),
        '1235',
      );
      await _tapKey(tester, 'saveReview');
      expect(find.text('비밀번호가 서로 달라요.'), findsOneWidget);
      expect(reviews.reviews, hasLength(1));

      await tester.enterText(
        find.byKey(const ValueKey('reviewPinAgain')),
        '1234',
      );
      await _tapKey(tester, 'saveReview');
      _expectTopNotice('공개 후기를 등록했어요.');
      // It goes away by itself, as the policy save notice does.
      await tester.pump(appTopFloatingNoticeDuration);
      await tester.pumpAndSettle();
      expect(find.text('공개 후기를 등록했어요.'), findsNothing);
      expect(reviews.reviews.first.body, '주민센터에서 바로 접수했어요');
      expect(reviews.pins[reviews.reviews.first.id], '1234');
      expect(find.textContaining('내가 쓴 후기'), findsOneWidget);
      expect(app.publicReviews.single.isPublic, isTrue);
      expect(app.reviews, isEmpty);

      await _goBack(tester);
      await tester.tap(find.widgetWithText(NavigationDestination, '내 정보'));
      await tester.pumpAndSettle();
      expect(find.text('공개 후기 1개 · 나만 보는 메모 0개'), findsOneWidget);
      await tester.tap(find.text('내 후기'));
      await tester.pumpAndSettle();
      expect(find.text('공개 후기 · 3시간 전'), findsOneWidget);
      expect(find.text('주민센터에서 바로 접수했어요'), findsOneWidget);
    });

    testWidgets('need the right PIN to be edited or deleted', (tester) async {
      final reviews = FakeReviews(
        [
          _review('first-review-0001', '처음 쓴 후기'),
          _review('second-review-001', '지울 후기'),
        ],
        {'first-review-0001': '4821', 'second-review-001': '1111'},
      );
      await _openApp(tester, policies: [_policy({})], reviews: reviews);
      await _openPolicy(tester);

      await _tapKey(tester, 'publicReviewMenu-second-review-001');
      await tester.tap(find.text('삭제').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('deleteReviewPin')),
        '0000',
      );
      await _tapKey(tester, 'confirmDeleteReview');
      expect(find.text('비밀번호가 일치하지 않아요. 4번 더 틀리면 5분 동안 잠겨요.'), findsOneWidget);
      expect(reviews.reviews, hasLength(2));
      await tester.enterText(
        find.byKey(const ValueKey('deleteReviewPin')),
        '1111',
      );
      await _tapKey(tester, 'confirmDeleteReview');
      _expectTopNotice('후기를 삭제했어요.');
      expect(find.text('지울 후기'), findsNothing);
      expect(reviews.reviews.map((review) => review.id), ['first-review-0001']);

      await _tapKey(tester, 'publicReviewMenu-first-review-0001');
      await tester.tap(find.text('수정').last);
      await tester.pumpAndSettle();
      expect(find.text('공개 후기 수정'), findsOneWidget);
      expect(find.byKey(const ValueKey('reviewPinAgain')), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('reviewBody')),
        '고쳐 쓴 후기예요',
      );
      await tester.enterText(find.byKey(const ValueKey('reviewPin')), '9999');
      await _tapKey(tester, 'saveReview');
      expect(find.text('비밀번호가 일치하지 않아요. 4번 더 틀리면 5분 동안 잠겨요.'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('reviewPin')), '4821');
      await _tapKey(tester, 'saveReview');
      _expectTopNotice('후기를 수정했어요.');
      expect(find.text('고쳐 쓴 후기예요'), findsOneWidget);
      expect(find.textContaining('(수정됨)'), findsOneWidget);
    });

    testWidgets('sit beside private memos, which never leave the device', (
      tester,
    ) async {
      final reviews = FakeReviews();
      final app = await _openApp(
        tester,
        policies: [_policy({})],
        reviews: reviews,
      );
      await _openPolicy(tester);
      expect(find.text('아직 공개 후기가 없어요. 첫 후기를 남겨 주세요.'), findsOneWidget);

      await _tapKey(tester, 'writeReview');
      await tester.tap(find.text('나만 보기'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('reviewPin')), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('reviewBody')),
        '서류 목록을 메모해 둠',
      );
      await _tapKey(tester, 'saveReview');

      expect(reviews.reviews, isEmpty);
      expect(app.reviews.single.body, '서류 목록을 메모해 둠');
      expect(find.textContaining('나만 보기 · '), findsOneWidget);
    });

    testWidgets('load 20 at a time', (tester) async {
      final reviews = FakeReviews([
        for (var i = 0; i < 25; i++)
          _review(
            'paged-review-${'$i'.padLeft(4, '0')}',
            '후기 $i번',
            minutesAgo: i + 1,
          ),
      ]);
      await _openApp(tester, policies: [_policy({})], reviews: reviews);
      await _openPolicy(tester);
      final cards = find.byWidgetPredicate(
        (widget) =>
            widget.key is ValueKey<String> &&
            (widget.key! as ValueKey<String>).value.startsWith('publicReview-'),
      );
      expect(cards, findsNWidgets(20));
      await _tapKey(tester, 'morePublicReviews');
      expect(cards, findsNWidgets(25));
      expect(find.byKey(const ValueKey('morePublicReviews')), findsNothing);
    });

    test('copies of public reviews are kept with the private memos', () async {
      final storage = MemoryAppStorage();
      final app = AppController(storage: storage, now: () => _now);
      await app.load();
      await app.addReview(policyId: 'P0', policyName: '서울 청년 월세', body: '메모');
      await app.rememberPublicReview(
        _review('kept-review-00001', '공개 후기'),
        policyName: '서울 청년 월세',
      );
      await app.rememberPublicReview(
        PublicReview(
          id: 'kept-review-00001',
          policyId: 'P0',
          body: '고친 공개 후기',
          createdAt: _now,
          updatedAt: _now,
          version: 2,
        ),
        policyName: '서울 청년 월세',
      );

      final again = AppController(storage: storage, now: () => _now);
      await again.load();
      expect(again.reviews.single.isPublic, isFalse);
      final copy = again.publicReviews.single;
      expect(
        (copy.body, copy.publicVersion, copy.isEdited),
        ('고친 공개 후기', 2, true),
      );
      await again.forgetPublicReview('kept-review-00001');
      expect(again.publicReviews, isEmpty);
    });
  });

  group('schedule alarms', () {
    test('only dated policies that are open or ahead can have one', () {
      expect(_policy({}).alarmable, isTrue);
      expect(_policy({'aplyYmd': '20270101 ~ 20270131'}).alarmable, isTrue);
      expect(_policy({'aplyYmd': '20261101 ~ 20261130'}).alarmable, isFalse);
      expect(
        _policy({'aplyPrdSeCd': '0057002', 'aplyYmd': ''}).alarmable,
        isFalse,
      );
      expect(_policy({'aplyPrdSeCd': '0057003'}).alarmable, isFalse);
    });

    testWidgets('are explained, allowed and then turned on and off', (
      tester,
    ) async {
      final alarms = FakeAlarms();
      await _openApp(
        tester,
        policies: [
          _policy({}),
          _policy({
            'plcyNo': 'P1',
            'plcyNm': '상시 상담',
            'aplyPrdSeCd': '0057002',
            'aplyYmd': '',
          }),
        ],
        alarms: alarms,
      );
      await _openPolicy(tester);
      await _tapKey(tester, 'policyAlarm');
      expect(find.text('일정 알림을 받을까요?'), findsOneWidget);
      expect(alarms.calls, isEmpty);

      await _tapKey(tester, 'allowAlarms');
      expect(alarms.calls, containsAllInOrder(['ask', 'set P0 true']));
      expect(find.text('일정 알림 받는 중'), findsOneWidget);
      expect(find.text('일정 알림을 켰어요. 받은 알림은 알림함에도 모여요.'), findsOneWidget);

      await _tapKey(tester, 'policyAlarm');
      expect(alarms.calls.last, 'set P0 false');
      expect(find.text('일정 알림 받기'), findsOneWidget);

      await _goBack(tester);
      await _openPolicy(tester, '상시 상담');
      expect(find.byKey(const ValueKey('policyAlarm')), findsNothing);
    });

    testWidgets('a blocked or missing permission is explained', (tester) async {
      final alarms = FakeAlarms(answer: AlarmPermission.denied);
      await _openApp(tester, policies: [_policy({})], alarms: alarms);
      await _openPolicy(tester);
      await _tapKey(tester, 'policyAlarm');
      await _tapKey(tester, 'allowAlarms');
      expect(find.text('알림이 허용되지 않아 일정 알림을 켜지 못했어요.'), findsOneWidget);

      // Once denied the browser does not ask again, so neither does the app.
      await _tapKey(tester, 'policyAlarm');
      expect(find.text('일정 알림을 받을까요?'), findsNothing);
      expect(
        find.text('알림이 꺼져 있어요. 휴대폰 설정에서 이 앱의 알림을 허용해 주세요.'),
        findsOneWidget,
      );
      expect(alarms.calls.where((call) => call.startsWith('set')), isEmpty);
    });

    testWidgets('a browser without push says so', (tester) async {
      await _openApp(
        tester,
        policies: [_policy({})],
        alarms: FakeAlarms(current: AlarmPermission.unsupported),
      );
      await _openPolicy(tester);
      expect(find.byKey(const ValueKey('policyAlarm')), findsNothing);
      expect(find.textContaining('이 브라우저에서는 일정 알림을 받을 수 없어요.'), findsOneWidget);
    });

    testWidgets('알림함 lists sent alarms and 알림 설정 turns them off', (
      tester,
    ) async {
      final alarms = FakeAlarms(
        current: AlarmPermission.granted,
        policyIds: {'P0'},
        inbox: [
          AlarmInboxItem(
            id: '20261210_P0',
            policyId: 'P0',
            policyName: '서울 청년 월세',
            title: '마감 3일 전이에요',
            body: '서울 청년 월세 · 12월 13일에 신청이 마감돼요.',
            sentAt: _now.subtract(const Duration(hours: 3)),
          ),
        ],
      );
      await _openApp(tester, policies: [_policy({})], alarms: alarms);

      await _openProfileMenu(tester, '알림함');
      expect(find.text('마감 3일 전이에요'), findsOneWidget);
      expect(find.textContaining('3시간 전'), findsOneWidget);
      await tester.tap(find.text('마감 3일 전이에요'));
      await tester.pumpAndSettle();
      expect(find.text('일정 알림 받는 중'), findsOneWidget);
      await _goBack(tester);
      await _goBack(tester);

      await tester.tap(find.text('알림 설정'));
      await tester.pumpAndSettle();
      expect(find.text('알림 허용됨'), findsOneWidget);
      expect(find.text('알림을 켠 정책 1개'), findsOneWidget);
      expect(find.byKey(const ValueKey('alarmPolicy-P0')), findsOneWidget);
      await _tapKey(tester, 'clearAlarms');
      await _tapKey(tester, 'confirmClearAlarms');
      expect(alarms.calls.last, 'clear');
      expect(find.text('알림을 켠 정책 0개'), findsOneWidget);
      expect(find.text('모든 일정 알림을 껐어요.'), findsOneWidget);
    });

    testWidgets('an alarm that arrives while the app is open is shown', (
      tester,
    ) async {
      final alarms = FakeAlarms(current: AlarmPermission.granted);
      addTearDown(alarms.arriving.close);
      await _openApp(tester, policies: [_policy({})], alarms: alarms);
      final loads = alarms.calls.where((call) => call == 'load').length;

      alarms.arriving.add(
        const AlarmNotice(
          title: '오늘 신청이 마감돼요',
          body: '서울 청년 월세 · 오늘까지 신청할 수 있어요.',
          policyId: 'P0',
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(
        find.text('오늘 신청이 마감돼요 · 서울 청년 월세 · 오늘까지 신청할 수 있어요.'),
        findsOneWidget,
      );
      expect(alarms.calls.where((call) => call == 'load').length, loads + 1);
      await tester.pumpAndSettle();
    });
  });

  group('log out', () {
    testWidgets('clears this device and its alarms, then starts afresh', (
      tester,
    ) async {
      final storage = MemoryAppStorage({
        'profile': {
          'birthDate': '2000-01-01',
          'province': '서울',
          'district': '강남구',
        },
      });
      final reviews = FakeReviews(
        [_review('mine-review-00001', '서류가 간단했어요')],
        {'mine-review-00001': '1234'},
      );
      final alarms = FakeAlarms(
        current: AlarmPermission.granted,
        policyIds: {'P0'},
      );
      final app = await _openApp(
        tester,
        policies: [_policy({})],
        reviews: reviews,
        alarms: alarms,
        storage: storage,
      );
      await app.toggleSavedPolicy('P0');
      await app.addReview(policyId: 'P0', policyName: '서울 청년 월세', body: '메모');
      await app.rememberPublicReview(
        reviews.reviews.single,
        policyName: '서울 청년 월세',
      );
      await tester.tap(find.widgetWithText(NavigationDestination, '내 정보'));
      await tester.pumpAndSettle();

      await _tapKey(tester, 'logOut');
      expect(find.text('로그아웃할까요?'), findsOneWidget);
      expect(alarms.calls, isNot(contains('clear')));
      await _tapKey(tester, 'confirmLogOut');

      expect(alarms.calls.last, 'clear');
      expect(app.profile, isNull);
      expect(app.savedPolicyIds, isEmpty);
      expect(app.reviews, isEmpty);
      expect(app.publicReviews, isEmpty);
      final stored = await storage.read();
      expect(stored?['profile'], isNull);
      expect(stored?['savedPolicyIds'], isEmpty);
      expect(stored?['reviews'], isEmpty);
      expect(stored?['publicReviews'], isEmpty);
      // The public review itself stays for everyone, editable with its PIN.
      expect(reviews.reviews, hasLength(1));
      expect(find.text('로그아웃했어요.'), findsOneWidget);
      expect(find.text('나에게 맞는 정책을 찾아보세요'), findsOneWidget);
    });

    testWidgets('keeps everything when the alarms cannot be turned off', (
      tester,
    ) async {
      final alarms = FakeAlarms(
        current: AlarmPermission.granted,
        policyIds: {'P0'},
      )..clearError = const AlarmException('인터넷 연결을 확인해 주세요.');
      final app = await _openApp(
        tester,
        policies: [_policy({})],
        alarms: alarms,
      );
      await tester.tap(find.widgetWithText(NavigationDestination, '내 정보'));
      await tester.pumpAndSettle();

      await _tapKey(tester, 'logOut');
      await _tapKey(tester, 'confirmLogOut');

      expect(find.text('로그아웃하지 못했어요. 인터넷 연결을 확인해 주세요.'), findsOneWidget);
      expect(app.profile, isNotNull);
      expect(find.byKey(const ValueKey('logOut')), findsOneWidget);
    });

    testWidgets('needs no server when alarms were never allowed', (
      tester,
    ) async {
      final alarms = FakeAlarms();
      final app = await _openApp(
        tester,
        policies: [_policy({})],
        alarms: alarms,
      );
      await tester.tap(find.widgetWithText(NavigationDestination, '내 정보'));
      await tester.pumpAndSettle();

      await _tapKey(tester, 'logOut');
      await _tapKey(tester, 'confirmLogOut');

      expect(alarms.calls, isNot(contains('clear')));
      expect(app.profile, isNull);
      expect(find.text('로그아웃했어요.'), findsOneWidget);
    });

    test('also works when what was stored cannot be read', () async {
      final storage = UnreadableStorage();
      final app = AppController(storage: storage, now: () => _now);
      addTearDown(app.dispose);
      await app.load();
      expect(app.loadError, isNotNull);
      expect(await app.toggleSavedPolicy('P0'), isFalse);

      expect(await app.logOut(), isTrue);
      expect(app.loadError, isNull);
      expect(storage.written?['profile'], isNull);
      expect(await app.toggleSavedPolicy('P0'), isTrue);
    });
  });
}
