import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable, kIsWeb;
import 'package:flutter/material.dart';

import '../app_services.dart';
import '../controllers/alarm_controller.dart';
import '../controllers/app_controller.dart';
import '../models/policy.dart';
import '../repositories/policy_repository.dart';
import '../widgets/app_snackbar.dart';
import '../widgets/app_widgets.dart';
import '../widgets/profile_form.dart';
import 'policy_detail_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.appController,
    required this.policyRepository,
    this.onViewSavedPolicies,
    this.scrollToTop,
    this.onLoggedOut,
  });

  final AppController appController;
  final PolicyRepository policyRepository;
  final VoidCallback? onViewSavedPolicies;
  final ValueListenable<int>? scrollToTop;

  /// Called once 로그아웃 has cleared this device, to start the app afresh.
  final VoidCallback? onLoggedOut;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _scrollController = ScrollController();
  Timer? _profileSavedNoticeTimer;
  bool _profileSavedNoticeVisible = false;
  bool _loggingOut = false;

  @override
  void initState() {
    super.initState();
    widget.scrollToTop?.addListener(_scrollToTop);
  }

  @override
  void didUpdateWidget(covariant ProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrollToTop != widget.scrollToTop) {
      oldWidget.scrollToTop?.removeListener(_scrollToTop);
      widget.scrollToTop?.addListener(_scrollToTop);
    }
  }

  @override
  void dispose() {
    widget.scrollToTop?.removeListener(_scrollToTop);
    _profileSavedNoticeTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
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

  void _open(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  Future<void> _openProfileEditor(BuildContext context) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => EditProfileScreen(appController: widget.appController),
      ),
    );
    if (!mounted || saved != true) return;
    _profileSavedNoticeTimer?.cancel();
    setState(() => _profileSavedNoticeVisible = true);
    _profileSavedNoticeTimer = Timer(appTopFloatingNoticeDuration, () {
      if (mounted) setState(() => _profileSavedNoticeVisible = false);
    });
  }

  Future<void> _logOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('로그아웃할까요?'),
        content: const Text(
          '이 기기에 저장된 개인 조건, 저장한 정책, 나만 보는 메모를 지우고 '
          '켜 둔 일정 알림도 모두 꺼요.\n\n'
          '공개 후기는 지워지지 않아요. 작성할 때 정한 비밀번호로 계속 수정·삭제할 수 있어요.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('취소'),
          ),
          TextButton(
            key: const ValueKey('confirmLogOut'),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('로그아웃'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final alarms = AppServices.of(context).alarms;
    setState(() => _loggingOut = true);
    final failure = await _forgetThisDevice(alarms);
    if (!mounted) return;
    setState(() => _loggingOut = false);
    if (failure != null) {
      showAppSnackBar(context, message: failure, type: AppSnackBarType.error);
      return;
    }
    widget.onLoggedOut?.call();
  }

  /// Null once everything is gone, otherwise a message for the user.
  Future<String?> _forgetThisDevice(AlarmController alarms) async {
    // Alarms go first, so nothing is lost while the server is out of reach.
    // Without permission this device never registered any.
    final knownEmpty =
        !alarms.isLoading &&
        alarms.loadError == null &&
        alarms.policyIds.isEmpty &&
        alarms.inbox.isEmpty;
    if (alarms.permission == AlarmPermission.granted && !knownEmpty) {
      try {
        await alarms.clearAll();
      } on AlarmException catch (error) {
        return '로그아웃하지 못했어요. ${error.message}';
      } catch (_) {
        return '로그아웃하지 못했어요. 잠시 후 다시 시도해 주세요.';
      }
    }
    if (!await widget.appController.logOut()) {
      return '이 기기의 정보를 지우지 못했어요. 다시 시도해 주세요.';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('내 정보'), automaticallyImplyLeading: false),
    body: Stack(
      children: [
        ListenableBuilder(
          listenable: widget.appController,
          builder: (context, _) => _PageList(
            key: const ValueKey('profileListScroll'),
            controller: _scrollController,
            children: [
              Text(
                widget.appController.profile?.summary ?? '아직 등록된 개인 조건이 없어요',
                style: const TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                  height: 1.4,
                ),
              ),
              if (widget.appController.profile case final profile?) ...[
                const SizedBox(height: 8),
                Text(
                  profile.activityAndIncomeSummary,
                  style: const TextStyle(
                    fontSize: 14,
                    color: Color(0xFF687386),
                    height: 1.5,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              const Text(
                '내 조건과 저장한 정보를 한곳에서 관리해요.',
                style: TextStyle(color: Color(0xFF687386), height: 1.5),
              ),
              const SizedBox(height: 28),
              _MenuRow(
                icon: Icons.tune_outlined,
                title: '개인 조건 조회·수정',
                subtitle: widget.appController.profile == null
                    ? '생년월일·거주 지역·활동과 소득 등록'
                    : '맞춤 정책과 AI에 함께 반영돼요',
                onTap: () => _openProfileEditor(context),
              ),
              _MenuRow(
                icon: Icons.bookmark_outline,
                title: '저장한 정책',
                subtitle:
                    '${widget.appController.savedPolicyIds.length}개 · 이 기기에 저장',
                onTap: () => _open(
                  context,
                  SavedPoliciesScreen(
                    appController: widget.appController,
                    repository: widget.policyRepository,
                    onViewSavedPolicies: widget.onViewSavedPolicies,
                  ),
                ),
              ),
              _MenuRow(
                icon: Icons.rate_review_outlined,
                title: '내 후기',
                subtitle:
                    '공개 후기 ${widget.appController.publicReviews.length}개 · 나만 보는 메모 ${widget.appController.reviews.length}개',
                onTap: () => _open(
                  context,
                  _MyReviewsScreen(
                    appController: widget.appController,
                    policyRepository: widget.policyRepository,
                    onViewSavedPolicies: widget.onViewSavedPolicies,
                  ),
                ),
              ),
              _MenuRow(
                icon: Icons.notifications_none,
                title: '알림함',
                subtitle: '최근 30일 동안 받은 일정 알림',
                onTap: () => _open(
                  context,
                  _NotificationInboxScreen(
                    appController: widget.appController,
                    policyRepository: widget.policyRepository,
                    onViewSavedPolicies: widget.onViewSavedPolicies,
                  ),
                ),
              ),
              _MenuRow(
                icon: Icons.notifications_active_outlined,
                title: '알림 설정',
                subtitle: '정책별 일정 알림 관리',
                onTap: () => _open(
                  context,
                  _NotificationSettingsScreen(
                    appController: widget.appController,
                    policyRepository: widget.policyRepository,
                    onViewSavedPolicies: widget.onViewSavedPolicies,
                  ),
                ),
              ),
              _MenuRow(
                key: const ValueKey('logOut'),
                icon: Icons.logout,
                title: '로그아웃',
                subtitle: _loggingOut
                    ? '로그아웃하는 중이에요…'
                    : '이 기기에 저장된 내 정보를 지우고 처음 화면으로 돌아가요',
                onTap: _loggingOut ? null : _logOut,
              ),
              const SizedBox(height: 24),
              const Text(
                kIsWeb
                    ? '개인 조건·저장한 정책·나만 보는 메모는 이 기기에만 보관돼요. 공개 후기는 우리 서버에 저장되어 모든 이용자에게 보이고, 일정 알림을 켜면 이 브라우저의 알림용 ID와 정책 번호만 서버에 저장돼요. 정책 추천 AI에 질문할 때만 나이와 시·군·구를 우리 서버로 보내고, Google AI에는 보내지 않아요.'
                    : '개인 조건·저장한 정책·나만 보는 메모는 이 기기에만 보관돼요. 공개 후기는 우리 서버에 저장되어 모든 이용자에게 보이고, 일정 알림을 켜면 이 기기의 알림용 ID와 정책 번호만 서버에 저장돼요. 정책 추천 AI에 질문할 때만 나이와 시·군·구를 우리 서버로 보내고, Google AI에는 보내지 않아요.',
                style: TextStyle(
                  fontSize: 13,
                  color: Color(0xFF687386),
                  height: 1.6,
                ),
              ),
            ],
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

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.oneLineSubtitle = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  /// Null for a row that only shows something.
  final VoidCallback? onTap;

  /// Cuts the subtitle to one line, ending in … when it is longer.
  final bool oneLineSubtitle;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ListTile(
        contentPadding: const EdgeInsets.symmetric(vertical: 10),
        leading: Icon(icon),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: subtitle.isEmpty
            ? null
            : Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Text(
                  subtitle,
                  maxLines: oneLineSubtitle ? 1 : null,
                  overflow: oneLineSubtitle ? TextOverflow.ellipsis : null,
                ),
              ),
        trailing: onTap == null
            ? null
            : const Icon(Icons.chevron_right, size: 20),
        onTap: onTap,
      ),
      const Divider(height: 1),
    ],
  );
}

class EditProfileScreen extends StatelessWidget {
  const EditProfileScreen({super.key, required this.appController});
  final AppController appController;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('개인 조건')),
    body: _PageList(
      children: [
        const Text(
          '정책을 찾는 기준을 알려주세요',
          style: TextStyle(fontSize: 23, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        const Text(
          '저장하면 맞춤 정책과 AI에서 사용하는 개인 조건도 함께 바뀌어요.',
          style: TextStyle(height: 1.6),
        ),
        const SizedBox(height: 28),
        ProfileForm(
          appController: appController,
          isEditing: true,
          onSaved: () {
            Navigator.of(context).pop(true);
          },
        ),
      ],
    ),
  );
}

class SavedPoliciesScreen extends StatefulWidget {
  const SavedPoliciesScreen({
    super.key,
    required this.appController,
    required this.repository,
    this.onViewSavedPolicies,
  });
  final AppController appController;
  final PolicyRepository repository;
  final VoidCallback? onViewSavedPolicies;

  @override
  State<SavedPoliciesScreen> createState() => _SavedPoliciesScreenState();
}

class _SavedPoliciesScreenState extends State<SavedPoliciesScreen> {
  List<Policy>? _policies;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final policies = await widget.repository.getPolicies();
      if (!mounted) return;
      setState(() => _policies = policies);
    } catch (_) {
      if (!mounted) return;
      setState(() => _failed = true);
    }
  }

  void _retry() {
    setState(() => _failed = false);
    _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('저장한 정책')),
    body: ListenableBuilder(
      listenable: widget.appController,
      builder: (context, _) {
        if (_failed) {
          return _PageList(
            children: [
              const Text('정책 정보를 불러오지 못했어요.'),
              TextButton(onPressed: _retry, child: const Text('다시 시도')),
            ],
          );
        }
        final policies = _policies;
        if (policies == null) {
          return const Center(child: CircularProgressIndicator());
        }
        final savedIds = widget.appController.savedPolicyIds;
        final saved = policies
            .where((policy) => savedIds.contains(policy.id))
            .toList();
        final missing = savedIds.length - saved.length;
        return _PageList(
          children: [
            const Text(
              '이 기기에 저장한 정책이에요.',
              style: TextStyle(color: Color(0xFF687386)),
            ),
            const SizedBox(height: 20),
            if (missing > 0) ...[
              Text('저장한 정책 중 $missing개는 현재 목록에 없어서 표시할 수 없어요.'),
              const SizedBox(height: 20),
            ],
            if (saved.isEmpty && missing == 0) ...[
              const Icon(
                Icons.bookmark_outline,
                size: 40,
                color: Color(0xFF4263EB),
              ),
              const SizedBox(height: 16),
              const Text(
                '저장한 정책이 없어요',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              const Text(
                '정책 상세에서 저장 버튼을 눌러 다시 찾아보세요.',
                textAlign: TextAlign.center,
              ),
            ],
            for (final policy in saved)
              _MenuRow(
                icon: Icons.bookmark,
                title: policy.name,
                subtitle: policy.summaryLine,
                oneLineSubtitle: true,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => PolicyDetailScreen(
                      policy: policy,
                      appController: widget.appController,
                      onViewSavedPolicies: widget.onViewSavedPolicies,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}

class _MyReviewsScreen extends StatefulWidget {
  const _MyReviewsScreen({
    required this.appController,
    required this.policyRepository,
    this.onViewSavedPolicies,
  });
  final AppController appController;
  final PolicyRepository policyRepository;
  final VoidCallback? onViewSavedPolicies;

  @override
  State<_MyReviewsScreen> createState() => _MyReviewsScreenState();
}

class _MyReviewsScreenState extends State<_MyReviewsScreen> {
  Map<String, Policy> _policiesById = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Reviews stay readable without the policies; only their links need them.
  Future<void> _load() async {
    try {
      final policies = await widget.policyRepository.getPolicies();
      if (!mounted) return;
      setState(
        () =>
            _policiesById = {for (final policy in policies) policy.id: policy},
      );
    } catch (_) {
      // Keep the reviews without links.
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('내 후기')),
    body: ListenableBuilder(
      listenable: widget.appController,
      builder: (context, _) {
        final appController = widget.appController;
        final policies = _policiesById;
        final reviews = [
          ...appController.publicReviews,
          ...appController.reviews,
        ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        return _PageList(
          children: [
            const Text(
              '공개 후기는 모든 이용자에게 보이며, 이 기기에서 쓴 것이 여기에 모여요. 나만 보는 메모는 이 기기에만 저장되고 서버로 전송되지 않아요.',
              style: TextStyle(color: Color(0xFF687386), height: 1.6),
            ),
            const SizedBox(height: 24),
            if (reviews.isEmpty) ...[
              const Text(
                '아직 작성한 후기가 없어요',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              const Text('정책 상세의 이용 후기에서 공개 후기나 나만 보는 메모를 남길 수 있어요.'),
            ],
            for (final review in reviews) ...[
              InkWell(
                key: ValueKey('myReview-${review.id}'),
                borderRadius: BorderRadius.circular(12),
                onTap: policies.containsKey(review.policyId)
                    ? () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => PolicyDetailScreen(
                            policy: policies[review.policyId]!,
                            appController: appController,
                            highlightedReviewId: review.id,
                            onViewSavedPolicies: widget.onViewSavedPolicies,
                          ),
                        ),
                      )
                    : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              review.policyName,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (policies.containsKey(review.policyId))
                            const Icon(
                              Icons.chevron_right,
                              size: 20,
                              color: Color(0xFF687386),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${review.isPublic ? '공개 후기' : '나만 보기'} · ${review.relativeCreatedAt(appController.currentTime)}${review.isEdited ? ' (수정됨)' : ''}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF687386),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(review.body, style: const TextStyle(height: 1.6)),
                    ],
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Divider(),
              ),
            ],
          ],
        );
      },
    ),
  );
}

/// Opens a policy from 알림함 or 알림 설정, once the policy list is known.
mixin _PolicyLinks<T extends StatefulWidget> on State<T> {
  Map<String, Policy> policiesById = const {};

  PolicyRepository get policyRepository;
  AppController get appController;
  VoidCallback? get onViewSavedPolicies;

  /// Alarms stay readable without the policies; only their links need them.
  Future<void> loadPolicies() async {
    try {
      final policies = await policyRepository.getPolicies();
      if (!mounted) return;
      setState(
        () => policiesById = {for (final policy in policies) policy.id: policy},
      );
    } catch (_) {
      // Keep the alarms without links.
    }
  }

  VoidCallback? openPolicy(String policyId) {
    final policy = policiesById[policyId];
    if (policy == null) return null;
    return () => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PolicyDetailScreen(
          policy: policy,
          appController: appController,
          onViewSavedPolicies: onViewSavedPolicies,
        ),
      ),
    );
  }
}

/// Why alarms cannot come here, or null when they can.
String? _alarmBlocker(AlarmController alarms) {
  if (!alarms.repository.hasServer) return '예시 데이터로 실행 중이라 알림을 보낼 수 없어요.';
  if (!alarms.isSupported) {
    return '이 브라우저에서는 알림을 받을 수 없어요. iPhone은 Safari에서 홈 화면에 추가한 뒤 그 앱으로 열어 주세요.';
  }
  return switch (alarms.permission) {
    AlarmPermission.denied =>
      kIsWeb
          ? '이 사이트의 알림이 차단돼 있어요. 주소창 옆 사이트 설정에서 알림을 허용해 주세요.'
          : '알림이 꺼져 있어요. 휴대폰 설정에서 이 앱의 알림을 허용해 주세요.',
    AlarmPermission.undecided =>
      '아직 알림을 켜지 않았어요. 정책 상세의 일정 알림 받기를 누르면 허용 여부를 물어봐요.',
    _ => null,
  };
}

const _alarmPrivacyNote = kIsWeb
    ? '알림을 보내려고 서버에는 이 브라우저의 알림용 ID와 알림을 켠 정책 번호, 최근 30일의 알림 기록만 저장돼요. 모든 일정 알림을 끄면 서버에서 함께 지워져요.'
    : '알림을 보내려고 서버에는 이 기기의 알림용 ID와 알림을 켠 정책 번호, 최근 30일의 알림 기록만 저장돼요. 모든 일정 알림을 끄면 서버에서 함께 지워져요.';

class _NotificationInboxScreen extends StatefulWidget {
  const _NotificationInboxScreen({
    required this.appController,
    required this.policyRepository,
    this.onViewSavedPolicies,
  });

  final AppController appController;
  final PolicyRepository policyRepository;
  final VoidCallback? onViewSavedPolicies;

  @override
  State<_NotificationInboxScreen> createState() =>
      _NotificationInboxScreenState();
}

class _NotificationInboxScreenState extends State<_NotificationInboxScreen>
    with _PolicyLinks {
  bool _refreshed = false;

  @override
  PolicyRepository get policyRepository => widget.policyRepository;
  @override
  AppController get appController => widget.appController;
  @override
  VoidCallback? get onViewSavedPolicies => widget.onViewSavedPolicies;

  @override
  void initState() {
    super.initState();
    loadPolicies();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_refreshed) return;
    _refreshed = true;
    AppServices.of(context).alarms.refresh();
  }

  void _openSettings() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => _NotificationSettingsScreen(
        appController: widget.appController,
        policyRepository: widget.policyRepository,
        onViewSavedPolicies: widget.onViewSavedPolicies,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final alarms = AppServices.of(context).alarms;
    return Scaffold(
      appBar: AppBar(title: const Text('알림함')),
      body: ListenableBuilder(
        listenable: alarms,
        builder: (context, _) {
          final inbox = alarms.inbox;
          if (!alarms.hasChecked || (alarms.isLoading && inbox.isEmpty)) {
            return const Center(child: CircularProgressIndicator());
          }
          final blocker = _alarmBlocker(alarms);
          final error = alarms.loadError;
          if (inbox.isEmpty) {
            return _PageList(
              children: [
                const Icon(
                  Icons.notifications_none,
                  size: 40,
                  color: Color(0xFF4263EB),
                ),
                const SizedBox(height: 20),
                const Text(
                  '받은 알림이 없어요',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                Text(
                  error ?? blocker ?? '정책 상세에서 일정 알림을 켜면 모집 시작일·마감 3일 전·마감 당일 알림이 최근 30일 동안 여기에 모여요.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(height: 1.6),
                ),
                const SizedBox(height: 20),
                if (error != null)
                  OutlinedButton(
                    onPressed: alarms.refresh,
                    child: const Text('다시 시도'),
                  )
                else
                  OutlinedButton(
                    onPressed: _openSettings,
                    child: const Text('알림 설정 보기'),
                  ),
              ],
            );
          }
          final now = widget.appController.currentTime;
          return _PageList(
            children: [
              const Text(
                '최근 30일 동안 받은 일정 알림이에요.',
                style: TextStyle(color: Color(0xFF687386), height: 1.6),
              ),
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const SizedBox(height: 12),
              for (final item in inbox)
                _MenuRow(
                  key: ValueKey('alarmInbox-${item.id}'),
                  icon: Icons.notifications_outlined,
                  title: item.title,
                  subtitle:
                      '${item.body}\n${relativeTimeLabel(item.sentAt, now)}',
                  onTap: openPolicy(item.policyId),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _NotificationSettingsScreen extends StatefulWidget {
  const _NotificationSettingsScreen({
    required this.appController,
    required this.policyRepository,
    this.onViewSavedPolicies,
  });

  final AppController appController;
  final PolicyRepository policyRepository;
  final VoidCallback? onViewSavedPolicies;

  @override
  State<_NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends State<_NotificationSettingsScreen>
    with _PolicyLinks {
  @override
  PolicyRepository get policyRepository => widget.policyRepository;
  @override
  AppController get appController => widget.appController;
  @override
  VoidCallback? get onViewSavedPolicies => widget.onViewSavedPolicies;

  @override
  void initState() {
    super.initState();
    loadPolicies();
  }

  Future<void> _turnOff(AlarmController alarms, String policyId) async {
    try {
      await alarms.setPolicy(policyId, enabled: false);
    } on AlarmException catch (error) {
      if (mounted) {
        showAppSnackBar(
          context,
          message: error.message,
          type: AppSnackBarType.error,
        );
      }
    }
  }

  Future<void> _clearAll(AlarmController alarms) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('모든 일정 알림을 끌까요?'),
        content: const Text('알림을 켠 정책과 알림함 기록이 서버에서 지워져요.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('취소'),
          ),
          TextButton(
            key: const ValueKey('confirmClearAlarms'),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('모두 끄기'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await alarms.clearAll();
      if (mounted) showAppSnackBar(context, message: '모든 일정 알림을 껐어요.');
    } on AlarmException catch (error) {
      if (mounted) {
        showAppSnackBar(
          context,
          message: error.message,
          type: AppSnackBarType.error,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final alarms = AppServices.of(context).alarms;
    return Scaffold(
      appBar: AppBar(title: const Text('알림 설정')),
      body: ListenableBuilder(
        listenable: alarms,
        builder: (context, _) {
          if (!alarms.hasChecked) {
            return const Center(child: CircularProgressIndicator());
          }
          final blocker = _alarmBlocker(alarms);
          final ids = alarms.policyIds.toList();
          final muted = const TextStyle(
            fontSize: 13,
            height: 1.6,
            color: Color(0xFF687386),
          );
          return _PageList(
            children: [
              const Text(
                '정책별 일정 알림',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              const Text(
                '정책 상세에서 알림을 켜면 모집 시작일, 마감 3일 전, 마감 당일 오전 9시에 알려드려요.',
                style: TextStyle(height: 1.6, color: Color(0xFF687386)),
              ),
              const SizedBox(height: 20),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  blocker == null
                      ? Icons.notifications_active_outlined
                      : Icons.notifications_off_outlined,
                ),
                title: Text(
                  blocker == null ? '알림 허용됨' : '알림을 받을 수 없어요',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: blocker == null ? null : Text(blocker),
              ),
              const Divider(),
              const SizedBox(height: 12),
              Text(
                '알림을 켠 정책 ${ids.length}개',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              if (alarms.loadError case final error?)
                Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                )
              else if (ids.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text('알림을 켠 정책이 없어요.'),
                ),
              for (final id in ids)
                ListTile(
                  key: ValueKey('alarmPolicy-$id'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    policiesById[id]?.name ?? '정책 번호 $id',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: policiesById[id] == null
                      ? null
                      : Text(policiesById[id]!.deadline),
                  onTap: openPolicy(id),
                  trailing: IconButton(
                    tooltip: '이 정책 알림 끄기',
                    onPressed: alarms.isChanging(id)
                        ? null
                        : () => _turnOff(alarms, id),
                    icon: const Icon(Icons.notifications_off_outlined),
                  ),
                ),
              if (ids.isNotEmpty || alarms.inbox.isNotEmpty) ...[
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  key: const ValueKey('clearAlarms'),
                  onPressed: alarms.isClearing ? null : () => _clearAll(alarms),
                  icon: const Icon(Icons.notifications_off_outlined, size: 18),
                  label: Text(alarms.isClearing ? '끄는 중…' : '모든 일정 알림 끄기'),
                ),
              ],
              const SizedBox(height: 24),
              Text(_alarmPrivacyNote, style: muted),
            ],
          );
        },
      ),
    );
  }
}

class _PageList extends StatelessWidget {
  const _PageList({super.key, required this.children, this.controller});
  final List<Widget> children;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 40),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: children,
        ),
      ),
    ),
  );
}
