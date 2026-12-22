import 'policy.dart';

class PolicyRecommendation {
  PolicyRecommendation({
    required this.policy,
    required List<String> reasons,
    this.isConfirmed = true,
  }) : reasons = List.unmodifiable(reasons);

  final Policy policy;
  final List<String> reasons;

  /// False when only the official basic conditions matched, so the user still
  /// has to check the notice for conditions the app cannot evaluate.
  final bool isConfirmed;

  /// Specific conditions that matched; this is not a probability or a score
  /// estimating the chance of receiving support.
  int get matchedCriteriaCount => reasons.length;
}
