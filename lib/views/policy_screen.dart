import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';

import '../controllers/app_controller.dart';
import '../controllers/policy_controller.dart';
import '../models/policy.dart';
import '../repositories/policy_repository.dart';
import '../widgets/app_widgets.dart';
import '../widgets/app_dropdown.dart';
import '../widgets/app_snackbar.dart';
import '../widgets/navigation_scroll_boundary.dart';
import '../widgets/policy_list_item.dart';
import '../widgets/profile_form.dart';
import '../widgets/recommended_policies.dart';
import 'policy_detail_screen.dart';
import 'profile_screen.dart';

class PolicyScreen extends StatefulWidget {
  const PolicyScreen({
    super.key,
    required this.repository,
    this.appController,
    this.onViewSavedPolicies,
    this.scrollToTop,
    this.onFilterInteractionChanged,
  });
  final PolicyRepository repository;
  final AppController? appController;
  final VoidCallback? onViewSavedPolicies;
  final ValueListenable<int>? scrollToTop;
  final ValueChanged<bool>? onFilterInteractionChanged;

  @override
  State<PolicyScreen> createState() => _PolicyScreenState();
}

class _PolicyScreenState extends State<PolicyScreen> {
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();
  late PolicyController _controller;
  bool _browseAll = false;
  bool _savingMasterProfile = false;
  Timer? _profileSavedNoticeTimer;
  bool _profileSavedNoticeVisible = false;

  /// A ready-made profile for trying the app without typing: born 2000-01-01,
  /// 서울특별시 강남구 (온통청년 code 11680), 취업 준비 중, 600만 원 a year.
  static UserProfile _masterProfile() => UserProfile.inDistrict(
    districtByCode('11680')!,
    birthDate: DateTime(2000, 1, 1),
    activityStatus: ActivityStatus.jobSeeking,
    annualIncomeManwon: 600,
  );

  @override
  void initState() {
    super.initState();
    _controller = PolicyController(repository: widget.repository);
    widget.appController?.addListener(_profileChanged);
    widget.scrollToTop?.addListener(_scrollToTop);
    _syncProfile();
  }

  void _scrollToTop() {
    if (!_scrollController.hasClients || _scrollController.offset <= 0) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _scrollController.jumpTo(0);
      return;
    }
    _scrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  void _syncProfile() {
    _controller.setUserProfile(widget.appController?.profile);
  }

  void _profileChanged() {
    _syncProfile();
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant PolicyScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.repository, widget.repository)) {
      final old = _controller;
      _controller = PolicyController(repository: widget.repository)
        ..setSearchText(_searchController.text)
        ..selectCategory(old.selectedCategory)
        ..selectRegion(old.selectedRegion)
        ..setRecruitingOnly(old.recruitingOnly)
        ..setPeriod(old.period);
      old.dispose();
      _syncProfile();
    }
    if (oldWidget.appController != widget.appController) {
      oldWidget.appController?.removeListener(_profileChanged);
      widget.appController?.addListener(_profileChanged);
      _syncProfile();
    }
    if (oldWidget.scrollToTop != widget.scrollToTop) {
      oldWidget.scrollToTop?.removeListener(_scrollToTop);
      widget.scrollToTop?.addListener(_scrollToTop);
    }
  }

  @override
  void dispose() {
    widget.appController?.removeListener(_profileChanged);
    widget.scrollToTop?.removeListener(_scrollToTop);
    _profileSavedNoticeTimer?.cancel();
    _controller.dispose();
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _showProfileSavedNotice() {
    _profileSavedNoticeTimer?.cancel();
    setState(() => _profileSavedNoticeVisible = true);
    _profileSavedNoticeTimer = Timer(appTopFloatingNoticeDuration, () {
      if (mounted) setState(() => _profileSavedNoticeVisible = false);
    });
  }

  /// Saves like the form's save button and opens 맞춤 정책 at once. A failure
  /// keeps the form open so it can be tried again.
  Future<void> _startWithMasterProfile() async {
    final app = widget.appController;
    // Only for starting: a tap that arrives after the save has nothing to do.
    if (app == null ||
        _savingMasterProfile ||
        app.isSaving ||
        app.profile != null) {
      return;
    }
    setState(() => _savingMasterProfile = true);
    final saved = await app.saveProfile(_masterProfile());
    if (!mounted) return;
    setState(() => _savingMasterProfile = false);
    if (saved) {
      _showProfileSavedNotice();
    } else {
      showAppSnackBar(
        context,
        message: app.storageError ?? '마스터 프로필을 저장하지 못했어요. 다시 시도해 주세요.',
        type: AppSnackBarType.error,
      );
    }
  }

  void _editProfile() {
    final app = widget.appController;
    if (app == null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => EditProfileScreen(appController: app),
      ),
    );
  }

  void _resetFilters() {
    _searchController.clear();
    _controller.resetFilters();
  }

  void _openPolicy(Policy policy) {
    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => PolicyDetailScreen(
          policy: policy,
          appController: widget.appController,
          onViewSavedPolicies: widget.onViewSavedPolicies,
        ),
      ),
    );
  }

  Future<void> _showFilters() async {
    var region = _controller.selectedRegion;
    var recruiting = _controller.recruitingOnly;
    var period = _controller.period;
    bool? apply;
    widget.onFilterInteractionChanged?.call(true);
    try {
      apply = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.white,
        builder: (sheetContext) => NavigationScrollBoundary(
          child: StatefulBuilder(
            builder: (context, update) {
              return SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  24,
                  24,
                  24,
                  24 + MediaQuery.viewInsetsOf(context).bottom,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            '탐색 필터',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(sheetContext),
                          tooltip: '닫기',
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      '이 목록에만 적용돼요. 내 정보의 개인 조건은 바뀌지 않아요.',
                      style: TextStyle(height: 1.5),
                    ),
                    const SizedBox(height: 24),
                    AppDropdownField<String>(
                      initialValue: region,
                      labelText: '탐색 지역',
                      adaptiveMenuPosition: true,
                      items: [
                        DropdownMenuItem(
                          value: PolicyController.savedRegion,
                          child: Text(
                            widget.appController?.profile?.hasRegion == true
                                ? '기본 · 저장한 지역'
                                : '기본 · 모든 지역',
                          ),
                        ),
                        const DropdownMenuItem(
                          value: PolicyController.everyRegion,
                          child: Text('모든 지역'),
                        ),
                        for (final province in provinces)
                          DropdownMenuItem(
                            value: province.code,
                            child: Text(province.name),
                          ),
                      ],
                      onChanged: (value) => update(
                        () => region = value ?? PolicyController.savedRegion,
                      ),
                    ),
                    const SizedBox(height: 12),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: recruiting,
                      onChanged: (value) =>
                          update(() => recruiting = value ?? false),
                      title: const Text('모집 중인 정책만'),
                      subtitle: const Text(
                        '모집 마감·모집 예정이거나 모집 여부를 알 수 없는 정책은 빼요.',
                      ),
                      controlAffinity: ListTileControlAffinity.leading,
                    ),
                    // A policy has dates or is 상시, never both, so checking
                    // one of these two unchecks the other.
                    CheckboxListTile(
                      key: const ValueKey('withDeadlineOnly'),
                      contentPadding: EdgeInsets.zero,
                      value: period == PeriodFilter.withDeadline,
                      onChanged: (value) => update(
                        () => period = value == true
                            ? PeriodFilter.withDeadline
                            : PeriodFilter.any,
                      ),
                      title: const Text('마감일이 있는 정책만'),
                      subtitle: const Text('신청 기간이 정해진 정책만 보여요.'),
                      controlAffinity: ListTileControlAffinity.leading,
                    ),
                    CheckboxListTile(
                      key: const ValueKey('alwaysOpenOnly'),
                      contentPadding: EdgeInsets.zero,
                      value: period == PeriodFilter.alwaysOpen,
                      onChanged: (value) => update(
                        () => period = value == true
                            ? PeriodFilter.alwaysOpen
                            : PeriodFilter.any,
                      ),
                      title: const Text('상시 모집 정책만'),
                      subtitle: const Text('기간 없이 언제든 신청할 수 있는 정책만 보여요.'),
                      controlAffinity: ListTileControlAffinity.leading,
                    ),
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: () => Navigator.pop(sheetContext, true),
                      child: const Text('필터 적용'),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      );
    } finally {
      widget.onFilterInteractionChanged?.call(false);
    }
    if (apply == true && mounted) {
      _controller.selectRegion(region);
      _controller.setRecruitingOnly(recruiting);
      _controller.setPeriod(period);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.appController;
    final profile = app?.profile;
    if (app != null && profile == null && !_browseAll) {
      return Scaffold(
        body: SafeArea(
          child: AppBody(
            child: SingleChildScrollView(
              key: const PageStorageKey('onboardingScroll'),
              controller: _scrollController,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          '청년 맞춤 정책 가이드',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      // The label names the button for screen readers; the
                      // tooltip is left out of semantics so it is read once.
                      Tooltip(
                        message: '마스터 프로필로 시작',
                        excludeFromSemantics: true,
                        child: IconButton(
                          key: const ValueKey('masterProfile'),
                          onPressed: _savingMasterProfile || app.isSaving
                              ? null
                              : _startWithMasterProfile,
                          icon: Icon(
                            Icons.person_pin_outlined,
                            color: Theme.of(context).colorScheme.primary,
                            semanticLabel: '마스터 프로필로 시작',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 36),
                  const Text(
                    '나에게 맞는 정책을 찾아보세요',
                    style: TextStyle(
                      fontSize: 32,
                      height: 1.3,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -1,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '생년월일과 거주 지역으로 시작해요. 활동 상태와 소득도 함께 알려주실 수 있어요.',
                    style: TextStyle(
                      fontSize: 16,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 36),
                  ProfileForm(
                    appController: app,
                    onSaved: _showProfileSavedNotice,
                    onBrowseAll: () => setState(() => _browseAll = true),
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    '입력하지 않아도 전체 정책과 AI 챗봇을 이용할 수 있어요.',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.6,
                      color: Color(0xFF606875),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return Scaffold(
      body: Stack(
        children: [
          SafeArea(
            child: AppBody(
              child: ListenableBuilder(
                listenable: _controller,
                builder: (context, _) {
                  final policies = _controller.filteredPolicies;
                  final recommendations = _controller.recommendations;
                  final regularPolicies = _controller.regularPolicies;
                  final shownCount = _controller.shownCount;
                  return ListView(
                    key: const PageStorageKey('policyListScroll'),
                    controller: _scrollController,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
                    children: [
                      Text(
                        profile == null ? '전체 정책' : '맞춤 정책',
                        style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -.7,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        profile == null
                            ? '전체 정책 · 개인 조건 없이 둘러보기'
                            : '${profile.summary} 기준',
                        style: TextStyle(
                          fontSize: 13,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      if (profile != null && !profile.hasRegion) ...[
                        const SizedBox(height: 12),
                        Container(
                          key: const ValueKey('regionReselectBanner'),
                          padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.errorContainer
                                .withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  '거주지역을 다시 선택해 주세요. 공식 지역 목록으로 바뀌어 이전에 입력한 지역을 확인하지 못했어요. 지금은 나이 조건만 적용돼요.',
                                  style: TextStyle(fontSize: 13, height: 1.5),
                                ),
                              ),
                              TextButton(
                                onPressed: _editProfile,
                                child: const Text('지역 선택'),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 24),
                      TextField(
                        key: const ValueKey('policySearch'),
                        controller: _searchController,
                        onChanged: _controller.setSearchText,
                        decoration: InputDecoration(
                          hintText: '정책명 또는 키워드 검색',
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: _searchController.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: '검색어 지우기',
                                  icon: const Icon(Icons.close),
                                  onPressed: () {
                                    _searchController.clear();
                                    _controller.setSearchText('');
                                  },
                                ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          OutlinedButton.icon(
                            onPressed: _showFilters,
                            icon: const Icon(Icons.tune, size: 18),
                            label: const Text('필터'),
                          ),
                          const SizedBox(width: 8),
                          // Eight fields plus 전체 do not fit one line on a
                          // phone, so they scroll sideways. Mouse dragging is
                          // allowed too, for the web build on a desktop.
                          Expanded(
                            child: ScrollConfiguration(
                              behavior: ScrollConfiguration.of(context)
                                  .copyWith(
                                    dragDevices: PointerDeviceKind.values
                                        .toSet(),
                                  ),
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  children: [
                                    for (final category
                                        in _controller.categories)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          right: 8,
                                        ),
                                        child: ChoiceChip(
                                          label: Text(category),
                                          selected:
                                              category ==
                                              _controller.selectedCategory,
                                          onSelected: (_) => _controller
                                              .selectCategory(category),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (_controller.hasActiveFilters) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            const Text('적용 중', style: TextStyle(fontSize: 12)),
                            if (_controller.selectedCategory != '전체')
                              InputChip(
                                label: Text(_controller.selectedCategory),
                                onDeleted: () =>
                                    _controller.selectCategory('전체'),
                              ),
                            if (_controller.selectedRegion !=
                                PolicyController.savedRegion)
                              InputChip(
                                label: Text(
                                  _controller.selectedRegion ==
                                          PolicyController.everyRegion
                                      ? '모든 지역'
                                      : provinceByCode(
                                              _controller.selectedRegion,
                                            )?.shortName ??
                                            _controller.selectedRegion,
                                ),
                                onDeleted: () => _controller.selectRegion(
                                  PolicyController.savedRegion,
                                ),
                              ),
                            if (_controller.recruitingOnly)
                              InputChip(
                                label: const Text('모집 중'),
                                onDeleted: () =>
                                    _controller.setRecruitingOnly(false),
                              ),
                            if (_controller.period != PeriodFilter.any)
                              InputChip(
                                label: Text(
                                  _controller.period ==
                                          PeriodFilter.withDeadline
                                      ? '마감일 있음'
                                      : '상시 모집',
                                ),
                                onDeleted: () =>
                                    _controller.setPeriod(PeriodFilter.any),
                              ),
                            if (_controller.searchText.isNotEmpty)
                              InputChip(
                                label: const Text('검색어'),
                                onDeleted: () {
                                  _searchController.clear();
                                  _controller.setSearchText('');
                                },
                              ),
                            if (_controller.hasChangedFilters)
                              TextButton(
                                onPressed: _resetFilters,
                                child: const Text('초기화'),
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 24),
                      Text(
                        _controller.isLoading
                            ? '정책 불러오는 중'
                            : '정책 ${policies.length}개',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (_controller.policies.any(
                        (policy) => policy.isExample,
                      )) ...[
                        const SizedBox(height: 8),
                        const ExampleNotice(text: '예시 정책 · 실시간 정책 API 미연결'),
                      ],
                      const SizedBox(height: 8),
                      if (recommendations.isNotEmpty) ...[
                        RecommendedPolicies(
                          key: const ValueKey('policyRecommendations'),
                          recommendations: recommendations,
                          onSelected: _openPolicy,
                        ),
                        const SizedBox(height: 24),
                        if (regularPolicies.isNotEmpty) ...[
                          Text(
                            _controller.selectedCategory == '전체'
                                ? '다른 정책'
                                : '${_controller.selectedCategory}의 다른 정책',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                      ],
                      if (_controller.isLoading)
                        const Padding(
                          padding: EdgeInsets.all(40),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (_controller.error != null)
                        EmptyState(
                          title: '정책을 불러오지 못했어요',
                          message: _controller.error!,
                          actionLabel: '다시 시도',
                          onAction: _controller.retry,
                        )
                      else if (policies.isEmpty)
                        EmptyState(
                          title: '검색 결과가 없어요',
                          // Closed policies are left out by default, so
                          // offer them before anything else.
                          message: _controller.recruitingOnly
                              ? '모집 중인 정책 중에는 없어요. 마감된 정책까지 찾아볼 수 있어요.'
                              : _controller.hasActiveFilters
                              ? '검색어나 필터를 바꿔 다시 찾아보세요.'
                              : '현재 조건에 맞는 정책이 없어요. 새로운 공고를 다시 확인해 주세요.',
                          actionLabel: _controller.recruitingOnly
                              ? '마감된 정책도 보기'
                              : _controller.hasActiveFilters
                              ? '검색·필터 초기화'
                              : '다시 불러오기',
                          onAction: _controller.recruitingOnly
                              ? () => _controller.setRecruitingOnly(false)
                              : _controller.hasActiveFilters
                              ? _resetFilters
                              : _controller.retry,
                        )
                      else ...[
                        ...regularPolicies
                            .take(shownCount)
                            .map(
                              (policy) => PolicyListItem(
                                key: ValueKey('policy-${policy.id}'),
                                policy: policy,
                                onTap: () => _openPolicy(policy),
                              ),
                            ),
                        if (regularPolicies.length > shownCount) ...[
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            key: const ValueKey('policyListMore'),
                            onPressed: _controller.showMore,
                            icon: const Icon(Icons.expand_more),
                            label: const Text('더보기'),
                          ),
                        ],
                      ],
                      const SizedBox(height: 24),
                      const Text(
                        '연령·지역은 탐색 기준이에요. 소득 등 세부 지원 요건과 실제 모집 여부는 공식 공고에서 확인해 주세요.',
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.7,
                          color: Color(0xFF606875),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
          AppTopFloatingNotice(
            visible: _profileSavedNoticeVisible,
            message: '개인정보를 저장했어요.',
            noticeKey: const ValueKey('profileSavedNotice'),
            hiddenKey: const ValueKey('profileSavedNoticeHidden'),
          ),
        ],
      ),
    );
  }
}
