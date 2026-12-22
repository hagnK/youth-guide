/// Official 온통청년 conditions, used only to suggest policies worth checking.
///
/// Unlike PolicyEligibility, these never confirm that someone qualifies: the
/// source also has free-text conditions that the app cannot evaluate.
class PolicyConditions {
  const PolicyConditions({
    required this.hasNoIncomeLimit,
    required this.jobs,
    required this.hasOtherLimits,
  });

  /// Returns null for lists published before these values were added.
  static PolicyConditions? fromJson(Map<String, dynamic> json) {
    // Areas are read from Policy.regionCodes, which these lists also have.
    if (json['regionCodes'] is! String) return null;
    // Labels written by functions/src/codes.ts.
    const jobPrefix = '취업 상태: ';
    final job = json['jobCdNm']?.toString() ?? '';
    return PolicyConditions(
      hasNoIncomeLimit: json['earnCndSeNm'] == '소득 무관',
      jobs: job == '취업 상태 제한없음'
          ? const {}
          : job.startsWith(jobPrefix)
          ? job.substring(jobPrefix.length).split(', ').toSet()
          : null,
      hasOtherLimits: (json['otherConditions']?.toString() ?? '').isNotEmpty,
    );
  }

  final bool hasNoIncomeLimit;

  /// Accepted job labels. Empty means no limit; null means unknown.
  final Set<String>? jobs;

  /// Education, major, marriage or special requirements, which the profile
  /// does not include.
  final bool hasOtherLimits;
}
