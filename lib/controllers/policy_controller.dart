import 'package:flutter/foundation.dart';

import '../models/policy.dart';
import '../models/policy_recommendation.dart';
import '../models/user_profile.dart';
import '../repositories/policy_repository.dart';

/// Which application periods the list shows: any, only those that end on
/// a set day, or only 상시 모집.
enum PeriodFilter { any, withDeadline, alwaysOpen }

class PolicyController extends ChangeNotifier {
  PolicyController({required this.repository}) {
    _load();
  }

  /// Each category matches a policy whose `keyword` contains any of its
  /// labels. The labels are 온통청년's own category names, which the server
  /// keeps in `keyword`. The broad source keyword '교육지원' is left out on
  /// purpose: about a third of all policies carry it.
  static const categoryLabels = <String, List<String>>{
    '주거': ['주거', '공공임대주택'],
    '취업': ['취업'],
    '금융': ['금융'],
    '창업': ['창업'],
    '교육': ['미래역량강화', '교육비지원', '온라인교육', '오프라인교육', '청년국제교류'],
    '문화·생활': ['문화활동', '예술인지원'],
    '참여·권리': ['청년참여', '정책인프라구축', '권익보호', '청년공간'],
    '건강·가족': ['건강', '출산', '육아'],
  };
  static final List<String> _categories = List.unmodifiable([
    '전체',
    ...categoryLabels.keys,
  ]);

  static bool matchesCategory(Policy policy, String category) =>
      category == '전체' ||
      (categoryLabels[category] ?? const <String>[]).any(
        policy.keyword.contains,
      );
  static const _maxRecommendations = 3;

  /// The list under the recommendations shows this many policies at first,
  /// and this many more each time 더보기 is pressed.
  static const pageSize = 20;

  /// Official job labels that clearly match an activity status. Any other
  /// status only matches policies without a job limit.
  static const _jobsByActivity = <ActivityStatus, Set<String>>{
    ActivityStatus.jobSeeking: {'미취업자'},
    ActivityStatus.employed: {'재직자'},
    ActivityStatus.selfEmployed: {'자영업자', '프리랜서'},
  };

  /// Region choices for browsing: the saved district, every region, or one
  /// province by its official code.
  static const savedRegion = '전체';
  static const everyRegion = '전국';

  final PolicyRepository repository;
  List<Policy> _policies = const [];
  String _searchText = '';
  String _selectedCategory = '전체';
  String _selectedRegion = savedRegion;
  int? _profileAge;
  String? _profileDistrictCode;
  UserProfile? _userProfile;
  // Closed policies stay out of the list until the user asks for them.
  bool _recruitingOnly = true;
  PeriodFilter _period = PeriodFilter.any;
  bool _isLoading = true;
  String? _error;
  bool _disposed = false;
  int _shownCount = pageSize;

  List<Policy> get policies => _policies;

  /// How many of [regularPolicies] the list shows. A new search, filter,
  /// profile or reload starts again from the first [pageSize].
  int get shownCount => _shownCount;
  List<String> get categories => _categories;
  String get searchText => _searchText;
  String get selectedCategory => _selectedCategory;
  String get selectedRegion => _selectedRegion;
  bool get recruitingOnly => _recruitingOnly;
  PeriodFilter get period => _period;
  bool get isLoading => _isLoading;
  String? get error => _error;

  /// Something narrows the list, the default 모집 중 included.
  bool get hasActiveFilters =>
      _searchText.isNotEmpty ||
      _selectedCategory != '전체' ||
      _selectedRegion != savedRegion ||
      _recruitingOnly ||
      _period != PeriodFilter.any;

  /// The list differs from how it starts, so 초기화 has something to undo.
  bool get hasChangedFilters =>
      _searchText.isNotEmpty ||
      _selectedCategory != '전체' ||
      _selectedRegion != savedRegion ||
      !_recruitingOnly ||
      _period != PeriodFilter.any;

  List<Policy> get filteredPolicies {
    final query = _searchText.trim().toLowerCase();
    final selected = _selectedRegion;
    final district = _profileDistrictCode;
    return List<Policy>.unmodifiable(
      _policies.where((policy) {
        final matchesCategory = PolicyController.matchesCategory(
          policy,
          _selectedCategory,
        );
        final matchesSearch =
            query.isEmpty ||
            policy.name.toLowerCase().contains(query) ||
            policy.description.toLowerCase().contains(query) ||
            policy.keyword.toLowerCase().contains(query) ||
            policy.supportContent.toLowerCase().contains(query);
        final age = _profileAge;
        final matchesAge =
            age == null ||
            ((policy.minAge == null || age >= policy.minAge!) &&
                (policy.maxAge == null || age <= policy.maxAge!));
        // Nationwide, whole-province and own-district policies, plus unknown
        // areas, which remain visible for the user to check.
        final matchesRegion = switch (selected) {
          everyRegion => true,
          savedRegion =>
            district == null ||
                policy.regionMatch(district) != RegionMatch.none,
          final provinceCode => policy.touchesProvince(provinceCode),
        };
        final matchesPeriod = switch (_period) {
          PeriodFilter.any => true,
          PeriodFilter.withDeadline => policy.hasDeadline,
          PeriodFilter.alwaysOpen => policy.isAlwaysOpen,
        };
        return matchesCategory &&
            matchesSearch &&
            matchesAge &&
            matchesRegion &&
            (!_recruitingOnly || policy.isRecruiting) &&
            matchesPeriod;
      }),
    );
  }

  /// Confirmed matches require complete, source-verified rules. Other real
  /// policies can only be suggested, with [PolicyRecommendation.isConfirmed]
  /// false, when every basic official condition clearly matches. Explicit local
  /// demos retain condition matching but do not claim official availability.
  /// Candidates still obey the same search/category/region/recruitment filters
  /// as the ordinary list. More specifically matched conditions rank first;
  /// ties preserve repository order instead of introducing arbitrary scores.
  List<PolicyRecommendation> get recommendations {
    final profile = _userProfile;
    if (profile == null ||
        _isLoading ||
        _error != null ||
        !profile.hasValidAgeOn(DateTime.now()) ||
        !profile.hasValidAnnualIncome ||
        !profile.hasRegion) {
      return const [];
    }
    final ranked = <({int order, PolicyRecommendation recommendation})>[];
    final candidates = filteredPolicies;
    for (var index = 0; index < candidates.length; index++) {
      final policy = candidates[index];
      final confirmed = _matchingReasons(policy, profile);
      final reasons = confirmed ?? _suggestionReasons(policy, profile);
      if (reasons == null || reasons.isEmpty) continue;
      ranked.add((
        order: index,
        recommendation: PolicyRecommendation(
          policy: policy,
          reasons: reasons,
          isConfirmed: confirmed != null,
        ),
      ));
    }
    ranked.sort((a, b) {
      if (a.recommendation.isConfirmed != b.recommendation.isConfirmed) {
        return a.recommendation.isConfirmed ? -1 : 1;
      }
      final specificity = b.recommendation.matchedCriteriaCount.compareTo(
        a.recommendation.matchedCriteriaCount,
      );
      if (specificity != 0) return specificity;
      // Prefer policies with fewer conditions left for the user to check.
      final aHasMore = a.recommendation.policy.additionalConditions.isNotEmpty;
      final bHasMore = b.recommendation.policy.additionalConditions.isNotEmpty;
      if (aHasMore != bHasMore) return aHasMore ? 1 : -1;
      return a.order.compareTo(b.order);
    });
    final ids = <String>{};
    final selected = <PolicyRecommendation>[];
    for (final candidate in ranked) {
      if (!ids.add(candidate.recommendation.policy.id)) continue;
      selected.add(candidate.recommendation);
      if (selected.length == _maxRecommendations) break;
    }
    return List.unmodifiable(selected);
  }

  /// The filtered policies without the recommended ones, which are shown
  /// once, above this list.
  List<Policy> get regularPolicies {
    final filtered = filteredPolicies;
    final recommendedIds = recommendations
        .map((item) => item.policy.id)
        .toSet();
    if (recommendedIds.isEmpty) return filtered;
    return List.unmodifiable(
      filtered.where((policy) => !recommendedIds.contains(policy.id)),
    );
  }

  /// Shows the next [pageSize] policies of [regularPolicies], if any remain.
  void showMore() {
    if (regularPolicies.length <= _shownCount) return;
    _shownCount += pageSize;
    notifyListeners();
  }

  /// Unknown conditions never count as a match. Areas are compared by
  /// official code, so 동구 never matches 남동구 and 서울 중구 never matches
  /// 부산 중구.
  List<String>? _suggestionReasons(Policy policy, UserProfile profile) {
    final conditions = policy.conditions;
    if (conditions == null ||
        policy.isDemo ||
        policy.isExample ||
        !policy.isRecruiting ||
        policy.id.trim().isEmpty ||
        !conditions.hasNoIncomeLimit ||
        conditions.hasOtherLimits) {
      return null;
    }

    final minAge = policy.minAge;
    final maxAge = policy.maxAge;
    final age = profile.age;
    if ((minAge == null && maxAge == null) ||
        (minAge != null && age < minAge) ||
        (maxAge != null && age > maxAge)) {
      return null;
    }
    final reasons = ['연령 조건 일치 · ${policy.ageLabel}'];

    switch (policy.regionMatch(profile.districtCode!)) {
      case RegionMatch.nationwide:
        break;
      case RegionMatch.province:
        reasons.add(
          '거주 지역 일치 · ${provinceByCode(profile.provinceCode)!.shortName}',
        );
      case RegionMatch.district:
        reasons.add('시·군·구 일치 · ${profile.district}');
      case RegionMatch.unknown || RegionMatch.none:
        return null;
    }

    final jobs = conditions.jobs;
    if (jobs == null) return null;
    if (jobs.isNotEmpty) {
      final matched = jobs.intersection(
        _jobsByActivity[profile.activityStatus] ?? const {},
      );
      if (matched.isEmpty) return null;
      reasons.add('취업 상태 일치 · ${matched.join(', ')}');
    }
    reasons.add('소득 무관');
    return reasons;
  }

  List<String>? _matchingReasons(Policy policy, UserProfile profile) {
    final eligibility = policy.eligibility;
    if (eligibility == null ||
        !eligibility.isComplete ||
        eligibility.unresolvedRequirements.isNotEmpty ||
        policy.id.trim().isEmpty) {
      return null;
    }
    if (!policy.isDemo) {
      if (!eligibility.isVerified || !policy.isRecruiting) return null;
      final source = Uri.tryParse(
        eligibility.sourceUrl.trim().isEmpty
            ? policy.sourceUrl.trim()
            : eligibility.sourceUrl.trim(),
      );
      if (source == null ||
          source.scheme != 'https' ||
          source.host.isEmpty ||
          source.userInfo.isNotEmpty) {
        return null;
      }
    }
    final reasons = <String>[];
    final minAge = policy.minAge;
    final maxAge = policy.maxAge;
    if ((minAge != null && minAge < 0) ||
        (maxAge != null && maxAge < 0) ||
        (minAge != null && maxAge != null && minAge > maxAge)) {
      return null;
    }
    if (minAge != null || maxAge != null) {
      final age = profile.age;
      if ((minAge != null && age < minAge) ||
          (maxAge != null && age > maxAge)) {
        return null;
      }
      reasons.add('연령 조건 일치 · ${policy.ageLabel}');
    }

    // Hand-written demos name one province by its short name, or 전국.
    if (!profile.hasRegion) return null;
    final rawRegion = policy.region.trim();
    final province = provinceByCode(profile.provinceCode)!.shortName;
    if (rawRegion != '전국') {
      if (rawRegion != province) return null;
      reasons.add('거주 지역 일치 · $province');
    }
    final districts = eligibility.districts;
    if (districts != null) {
      // The same district name may occur in several provinces. A nationwide
      // label cannot safely qualify a district-scoped rule.
      if (rawRegion == '전국' ||
          districts.isEmpty ||
          districts.any((name) => name.trim().isEmpty) ||
          !districts.any((name) => name.trim() == profile.district.trim())) {
        return null;
      }
      reasons.add('시·군·구 일치 · ${profile.district.trim()}');
    }

    final activities = eligibility.activityStatuses;
    if (activities != null) {
      final activity = profile.activityStatus;
      if (activities.isEmpty ||
          activity == null ||
          !activities.contains(activity)) {
        return null;
      }
      reasons.add('활동 상태 일치 · ${activity.label}');
    }

    final minIncome = eligibility.minAnnualIncomeManwon;
    final maxIncome = eligibility.maxAnnualIncomeManwon;
    if ((minIncome != null &&
            (minIncome < 0 || minIncome > UserProfile.maxAnnualIncomeManwon)) ||
        (maxIncome != null &&
            (maxIncome < 0 || maxIncome > UserProfile.maxAnnualIncomeManwon)) ||
        (minIncome != null && maxIncome != null && minIncome > maxIncome)) {
      return null;
    }
    if (minIncome != null || maxIncome != null) {
      final income = profile.annualIncomeManwon;
      if (income == null ||
          (minIncome != null && income < minIncome) ||
          (maxIncome != null && income > maxIncome)) {
        return null;
      }
      reasons.add('연간 소득 조건 일치 · 본인 세전 ${profile.formattedAnnualIncome}');
    }
    return reasons;
  }

  Future<void> _load({bool refresh = false}) async {
    try {
      final policies = await repository.getPolicies(refresh: refresh);
      _policies = List<Policy>.unmodifiable(policies);
      _error = null;
    } catch (_) {
      _error = '정책을 불러오지 못했어요. 연결 상태를 확인하고 다시 시도해 주세요.';
    }
    _isLoading = false;
    if (!_disposed) notifyListeners();
  }

  Future<void> reload() async {
    if (_isLoading || _disposed) return;
    _isLoading = true;
    _error = null;
    _shownCount = pageSize;
    notifyListeners();
    await _load(refresh: true);
  }

  Future<void> retry() => reload();

  /// A profile whose region must be selected again is filtered by age only.
  void setUserProfile(UserProfile? profile) {
    final age = profile?.age;
    final district = profile?.hasRegion == true ? profile!.districtCode : null;
    final old = _userProfile;
    final unchanged =
        _profileAge == age &&
        _profileDistrictCode == district &&
        old?.birthDate == profile?.birthDate &&
        old?.province == profile?.province &&
        old?.provinceCode == profile?.provinceCode &&
        old?.district == profile?.district &&
        old?.activityStatus == profile?.activityStatus &&
        old?.annualIncomeManwon == profile?.annualIncomeManwon &&
        (old == null) == (profile == null);
    _userProfile = profile;
    _profileAge = age;
    _profileDistrictCode = district;
    if (unchanged) return;
    _shownCount = pageSize;
    notifyListeners();
  }

  void setSearchText(String value) {
    if (_searchText == value) return;
    _searchText = value;
    _shownCount = pageSize;
    notifyListeners();
  }

  void selectCategory(String category) {
    if (_selectedCategory == category || !_categories.contains(category)) {
      return;
    }
    _selectedCategory = category;
    _shownCount = pageSize;
    notifyListeners();
  }

  void selectRegion(String region) {
    if (_selectedRegion == region) return;
    _selectedRegion = region;
    _shownCount = pageSize;
    notifyListeners();
  }

  void setRecruitingOnly(bool value) {
    if (_recruitingOnly == value) return;
    _recruitingOnly = value;
    _shownCount = pageSize;
    notifyListeners();
  }

  void setPeriod(PeriodFilter value) {
    if (_period == value) return;
    _period = value;
    _shownCount = pageSize;
    notifyListeners();
  }

  /// Back to how the list starts: 모집 중 only, nothing else.
  void resetFilters() {
    _searchText = '';
    _selectedCategory = '전체';
    _selectedRegion = savedRegion;
    _recruitingOnly = true;
    _period = PeriodFilter.any;
    _shownCount = pageSize;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
