import 'user_profile.dart';

/// Recommendation rules checked against the source for real policies.
/// Explicit demo policies may instead carry complete fictional rules, without
/// claiming [isVerified] or providing an invented official source.
///
/// [isComplete] means every eligibility rule can be evaluated with the profile
/// fields below and Policy's age/region fields. A household-income, asset,
/// housing, enrolment, or other unmodelled rule must remain in
/// [unresolvedRequirements], and makes the policy ineligible for recommendation.
/// Null optional constraints mean unrestricted only for complete, verified
/// metadata; their absence in ordinary API/display data is never sufficient.
class PolicyEligibility {
  const PolicyEligibility({
    this.isVerified = false,
    this.isComplete = false,
    this.sourceUrl = '',
    this.unresolvedRequirements = const [],
    this.activityStatuses,
    this.minAnnualIncomeManwon,
    this.maxAnnualIncomeManwon,
    this.districts,
  });

  final bool isVerified;
  final bool isComplete;

  /// The checked official source; falls back to Policy.sourceUrl when empty.
  final String sourceUrl;
  final List<String> unresolvedRequirements;
  final Set<ActivityStatus>? activityStatuses;

  /// Personal annual income before tax, in whole units of 10,000 KRW.
  /// Never store household, monthly, median-income, or asset limits here.
  final int? minAnnualIncomeManwon;
  final int? maxAnnualIncomeManwon;

  /// Exact district names within Policy.region's single known province.
  /// Null is unrestricted. An empty set is invalid, not nationwide coverage.
  final Set<String>? districts;
}
