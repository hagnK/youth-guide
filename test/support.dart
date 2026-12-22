import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youth_guide/models/policy.dart';
import 'package:youth_guide/models/user_profile.dart';
import 'package:youth_guide/repositories/ai_repository.dart';
import 'package:youth_guide/repositories/app_storage.dart';
import 'package:youth_guide/repositories/policy_repository.dart';

class FakePolicies implements PolicyRepository {
  FakePolicies(this.policies);

  List<Policy> policies;
  bool fail = false;
  final refreshes = <bool>[];

  @override
  Future<List<Policy>> getPolicies({bool refresh = false}) async {
    refreshes.add(refresh);
    if (fail) throw StateError('offline');
    return policies;
  }
}

class FakeAi implements AiRepository {
  FakeAi(this.reply);

  final AiAnswer Function() reply;
  final filters = <PolicyFilter?>[];
  final histories = <List<AiExchange>>[];

  @override
  bool get isExample => false;

  @override
  Future<AiAnswer> answer({
    required String question,
    PolicyFilter? filter,
    String? subject,
    List<AiExchange> history = const [],
  }) async {
    filters.add(filter);
    histories.add(history);
    return reply();
  }
}

/// Counts writes, and can fail the next ones.
class CountingStorage extends MemoryAppStorage {
  CountingStorage([super.initialValue]);

  int writes = 0;
  int failuresLeft = 0;

  @override
  Future<void> write(Map<String, dynamic> value) async {
    writes++;
    if (failuresLeft > 0) {
      failuresLeft--;
      throw StateError('disk full');
    }
    await super.write(value);
  }
}

Future<void> ask(WidgetTester tester, String question) async {
  await tester.enterText(
    find.byKey(const ValueKey('aiInput')).hitTestable(),
    question,
  );
  await tester.pump();
  await tester.tap(find.byKey(const ValueKey('aiSend')).hitTestable());
  await tester.pumpAndSettle();
}

/// Opens the AI 챗봇 tab and one of its two assistants.
Future<void> openAi(WidgetTester tester, String assistant) async {
  await tester.tap(find.widgetWithText(NavigationDestination, 'AI 챗봇'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(assistant).hitTestable());
  await tester.pumpAndSettle();
}

void useTallView(WidgetTester tester, [Size size = const Size(1200, 3200)]) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
}
