import 'package:flutter/widgets.dart';

import 'controllers/alarm_controller.dart';
import 'repositories/ai_repository.dart';
import 'repositories/policy_repository.dart';
import 'repositories/review_repository.dart';

/// Services shared by every screen. It sits above all Navigators, so a screen
/// opened from any tab uses the same repositories.
class AppServices extends InheritedWidget {
  const AppServices({
    super.key,
    required this.policyRepository,
    required this.guideAi,
    required this.policyAi,
    this.reviewRepository = const UnavailableReviewRepository(),
    required this.alarms,
    required super.child,
  });

  final PolicyRepository policyRepository;

  /// General chat without access to policy data.
  final AiRepository guideAi;

  /// Recommendations that search the policy database on the server.
  final AiRepository policyAi;

  /// Public reviews, shared by everyone who uses the app.
  final ReviewRepository reviewRepository;

  /// Schedule alarms; one controller for the whole app.
  final AlarmController alarms;

  /// Reads without subscribing: the services do not change while running.
  static AppServices of(BuildContext context) {
    final services = context.getInheritedWidgetOfExactType<AppServices>();
    if (services == null) throw StateError('AppServices를 찾을 수 없습니다.');
    return services;
  }

  AiRepository aiFor(AiMode mode) => switch (mode) {
    AiMode.guide => guideAi,
    AiMode.policy => policyAi,
  };

  @override
  bool updateShouldNotify(AppServices oldWidget) => false;
}
