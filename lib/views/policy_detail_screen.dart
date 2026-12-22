import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_services.dart';
import '../controllers/alarm_controller.dart';
import '../controllers/app_controller.dart';
import '../controllers/public_reviews_controller.dart';
import '../models/policy.dart';
import '../repositories/ai_repository.dart';
import '../repositories/review_repository.dart';
import '../widgets/app_widgets.dart';
import '../widgets/navigation_scroll_boundary.dart';
import '../widgets/app_snackbar.dart';
import '../widgets/public_reviews_section.dart';
import 'ai_assistant_screen.dart';

enum _PolicySaveNotice { saved, removed }

/// What a review form or dialog reports when it closes.
class _ReviewResult {
  const _ReviewResult(this.message, {this.failed = false});

  final String message;
  final bool failed;
}

final _fourDigits = RegExp(r'^\d{4}$');

class PolicyDetailScreen extends StatefulWidget {
  const PolicyDetailScreen({
    super.key,
    required this.policy,
    this.appController,
    this.highlightedReviewId,
    this.onViewSavedPolicies,
  });

  final Policy policy;
  final AppController? appController;
  final String? highlightedReviewId;
  final VoidCallback? onViewSavedPolicies;

  @override
  State<PolicyDetailScreen> createState() => _PolicyDetailScreenState();
}

class _PolicyDetailScreenState extends State<PolicyDetailScreen> {
  final ScrollController _scrollController = ScrollController();
  final Map<String, GlobalKey> _reviewKeys = {};
  bool _openingLink = false;
  bool _savingPolicy = false;
  String? _activeHighlightId;
  String? _scheduledReviewId;
  Timer? _highlightTimer;
  // The policy save notice and a review result share the spot at the top.
  Timer? _noticeTimer;
  _PolicySaveNotice? _saveNotice;
  String? _reviewNotice;
  PublicReviewsController? _publicReviews;
  bool _publicRevealDone = false;

  @override
  void initState() {
    super.initState();
    _scheduleReviewReveal();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_publicReviews != null) return;
    _publicReviews = PublicReviewsController(
      repository: AppServices.of(context).reviewRepository,
      policyId: widget.policy.id,
    )..addListener(_onPublicReviewsChanged);
    _publicReviews!.load();
  }

  /// Refreshes this device's copies of its reviews, and shows a requested
  /// public review once it has loaded.
  void _onPublicReviewsChanged() {
    final reviews = _publicReviews!.reviews;
    final app = widget.appController;
    if (app != null && app.hasLoaded && app.loadError == null) {
      final copies = {for (final copy in app.publicReviews) copy.id: copy};
      for (final review in reviews) {
        final copy = copies[review.id];
        if (copy != null && copy.publicVersion != review.version) {
          app.rememberPublicReview(review, policyName: widget.policy.name);
        }
      }
    }
    final wanted = widget.highlightedReviewId;
    if (wanted != null &&
        !_publicRevealDone &&
        reviews.any((review) => review.id == wanted)) {
      _publicRevealDone = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _revealReview(wanted);
      });
    }
  }

  @override
  void didUpdateWidget(covariant PolicyDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.highlightedReviewId != widget.highlightedReviewId) {
      _scheduledReviewId = null;
      _scheduleReviewReveal();
    }
  }

  @override
  void dispose() {
    _highlightTimer?.cancel();
    _noticeTimer?.cancel();
    _publicReviews
      ?..removeListener(_onPublicReviewsChanged)
      ..dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scheduleReviewReveal() {
    final reviewId = widget.highlightedReviewId;
    if (reviewId == null || _scheduledReviewId == reviewId) return;
    _scheduledReviewId = reviewId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _revealReview(reviewId);
    });
  }

  Future<void> _revealReview(String reviewId) async {
    final app = widget.appController;
    final belongsToPolicy =
        app != null &&
        [...app.reviews, ...app.publicReviews].any(
          (review) =>
              review.id == reviewId && review.policyId == widget.policy.id,
        );
    if (!belongsToPolicy) return;

    for (var attempt = 0; attempt < 2; attempt++) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final targetContext = _reviewKeys[reviewId]?.currentContext;
      if (targetContext != null) break;
      if (_scrollController.hasClients) {
        await _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
        );
      }
    }

    if (!mounted) return;
    final targetContext = _reviewKeys[reviewId]?.currentContext;
    if (targetContext == null || !targetContext.mounted) return;
    setState(() => _activeHighlightId = reviewId);
    await Scrollable.ensureVisible(
      targetContext,
      duration: const Duration(milliseconds: 360),
      curve: Curves.easeOutCubic,
      alignment: .16,
    );
    if (!mounted) return;
    _highlightTimer?.cancel();
    _highlightTimer = Timer(const Duration(seconds: 2), () {
      if (mounted && _activeHighlightId == reviewId) {
        setState(() => _activeHighlightId = null);
      }
    });
  }

  bool _validLink(String value) {
    final uri = Uri.tryParse(value);
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;
  }

  Future<void> _openLink(String value) async {
    if (_openingLink || !_validLink(value)) return;
    setState(() => _openingLink = true);
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.parse(value),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      opened = false;
    }
    if (!mounted) return;
    setState(() => _openingLink = false);
    if (!opened) {
      showAppSnackBar(
        context,
        message: '페이지를 열지 못했어요. 연결 상태와 브라우저를 확인해 주세요.',
        type: AppSnackBarType.error,
        actionLabel: '재시도',
        onAction: () => _openLink(value),
      );
    }
  }

  Future<void> _toggleSaved() async {
    final app = widget.appController;
    if (app == null || _savingPolicy) return;
    setState(() => _savingPolicy = true);
    final success = await app.toggleSavedPolicy(widget.policy.id);
    if (!mounted) return;
    setState(() => _savingPolicy = false);
    if (success) {
      _showPolicySaveNotice(
        app.savedPolicyIds.contains(widget.policy.id)
            ? _PolicySaveNotice.saved
            : _PolicySaveNotice.removed,
      );
      return;
    }
    showAppSnackBar(
      context,
      message: app.storageError ?? '저장하지 못했어요. 다시 시도해 주세요.',
      type: AppSnackBarType.error,
    );
  }

  void _showPolicySaveNotice(_PolicySaveNotice notice) =>
      _showTopNotice(() => _saveNotice = notice);

  /// Shows a notice at the top for a while. A new one replaces the one
  /// already there.
  void _showTopNotice(VoidCallback show) {
    _noticeTimer?.cancel();
    setState(() {
      _saveNotice = null;
      _reviewNotice = null;
      show();
    });
    _noticeTimer = Timer(appTopFloatingNoticeDuration, () {
      if (!mounted) return;
      setState(() {
        _saveNotice = null;
        _reviewNotice = null;
      });
    });
  }

  void _viewSavedPolicies() {
    _noticeTimer?.cancel();
    setState(() => _saveNotice = null);
    widget.onViewSavedPolicies?.call();
  }

  void _openAi() {
    final app = widget.appController;
    if (app == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AiAssistantScreen(
          mode: AiMode.policy,
          appController: app,
          subject: widget.policy.name,
          onViewSavedPolicies: widget.onViewSavedPolicies,
        ),
      ),
    );
  }

  Future<void> _openReviewForm({
    LocalReview? existingReview,
    PublicReview? existingPublic,
  }) async {
    final app = widget.appController;
    if (app == null) return;
    final result = await showModalBottomSheet<_ReviewResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => NavigationScrollBoundary(
        child: _ReviewForm(
          policy: widget.policy,
          appController: app,
          publicReviews: _publicReviews,
          existingReview: existingReview,
          existingPublic: existingPublic,
        ),
      ),
    );
    if (mounted && result != null) _showReviewResult(result);
  }

  /// A review that was posted, edited or deleted is confirmed at the top, like
  /// a saved policy. A failure stays an error snack bar, as a failed save does.
  void _showReviewResult(_ReviewResult result) {
    if (result.failed) {
      showAppSnackBar(
        context,
        message: result.message,
        type: AppSnackBarType.error,
      );
      return;
    }
    _showTopNotice(() => _reviewNotice = result.message);
  }

  Future<void> _writeReview() => _openReviewForm();

  Future<void> _editReview(LocalReview review) =>
      _openReviewForm(existingReview: review);

  Future<void> _editPublicReview(PublicReview review) =>
      _openReviewForm(existingPublic: review);

  Future<void> _deletePublicReview(PublicReview review) async {
    final reviews = _publicReviews;
    if (reviews == null) return;
    final result = await showDialog<_ReviewResult>(
      context: context,
      builder: (_) => _PinDeleteDialog(review: review, reviews: reviews),
    );
    if (result == null) return;
    if (!result.failed)
      await widget.appController?.forgetPublicReview(review.id);
    if (mounted) _showReviewResult(result);
  }

  Future<void> _toggleAlarm() async {
    final alarms = AppServices.of(context).alarms;
    final policy = widget.policy;
    final turningOn = !alarms.isOn(policy.id);
    if (turningOn && alarms.permission != AlarmPermission.granted) {
      if (alarms.permission == AlarmPermission.denied) {
        showAppSnackBar(
          context,
          message: kIsWeb
              ? '이 사이트의 알림이 차단돼 있어요. 주소창 옆 사이트 설정에서 알림을 허용해 주세요.'
              : '알림이 꺼져 있어요. 휴대폰 설정에서 이 앱의 알림을 허용해 주세요.',
          type: AppSnackBarType.error,
        );
        return;
      }
      final permission = await showDialog<AlarmPermission>(
        context: context,
        builder: (_) => _AlarmPermissionDialog(alarms: alarms),
      );
      if (!mounted || permission == null) return;
      if (permission != AlarmPermission.granted) {
        showAppSnackBar(
          context,
          message: '알림이 허용되지 않아 일정 알림을 켜지 못했어요.',
          type: AppSnackBarType.error,
        );
        return;
      }
    }
    try {
      await alarms.setPolicy(policy.id, enabled: turningOn);
      if (!mounted) return;
      showAppSnackBar(
        context,
        message: turningOn
            ? '일정 알림을 켰어요. 받은 알림은 알림함에도 모여요.'
            : '이 정책의 일정 알림을 껐어요.',
      );
    } on AlarmException catch (error) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        message: error.message,
        type: AppSnackBarType.error,
      );
    }
  }

  /// The alarm button, for a policy whose dates are still ahead.
  Widget _alarmControl(Policy policy) {
    final alarms = AppServices.of(context).alarms;
    return ListenableBuilder(
      listenable: alarms,
      builder: (context, _) {
        final on = alarms.isOn(policy.id);
        if (!alarms.hasChecked ||
            !alarms.repository.hasServer ||
            (!on && !policy.alarmable)) {
          return const SizedBox.shrink();
        }
        final muted = TextStyle(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          fontSize: 12.5,
          height: 1.5,
        );
        if (!alarms.isSupported) {
          return Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              '이 브라우저에서는 일정 알림을 받을 수 없어요. iPhone은 Safari에서 홈 화면에 추가한 뒤 그 앱으로 열어 주세요.',
              style: muted,
            ),
          );
        }
        final busy = alarms.isChanging(policy.id);
        final onPressed = busy ? null : _toggleAlarm;
        return Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (on)
                FilledButton.tonalIcon(
                  key: const ValueKey('policyAlarm'),
                  onPressed: onPressed,
                  icon: const Icon(Icons.notifications_active, size: 18),
                  label: const Text('일정 알림 받는 중'),
                )
              else
                OutlinedButton.icon(
                  key: const ValueKey('policyAlarm'),
                  onPressed: onPressed,
                  icon: const Icon(Icons.notifications_none, size: 18),
                  label: const Text('일정 알림 받기'),
                ),
              const SizedBox(height: 6),
              Text(
                on
                    ? '모집 시작일·마감 3일 전·마감 당일 오전 9시에 알려드려요. 한 번 더 누르면 꺼져요.'
                    : '모집 시작일·마감 3일 전·마감 당일 오전 9시에 알려드려요.',
                style: muted,
              ),
            ],
          ),
        );
      },
    );
  }

  static String _reviewsNote({required bool publicAvailable}) {
    if (publicAvailable) {
      return '공개 후기는 모든 이용자에게 보이고, 작성할 때 정한 비밀번호 4자리로 수정·삭제할 수 있어요. '
          '나만 보는 메모는 이 기기에만 저장돼요.';
    }
    return '이 기기에 저장한 내 메모예요. 공개 후기는 서버에 연결된 앱에서 볼 수 있어요.';
  }

  Future<void> _deleteReview(LocalReview review) async {
    final app = widget.appController;
    if (app == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('후기를 삭제할까요?'),
        content: const Text('삭제한 후기는 다시 복구할 수 없어요.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('취소'),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('삭제'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    final deleted = await app.deleteReview(review.id);
    if (!mounted) return;
    if (!deleted) {
      showAppSnackBar(
        context,
        message: app.storageError ?? '후기를 삭제하지 못했어요.',
        type: AppSnackBarType.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.appController;
    if (app == null) return _buildScreen(context);
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) => _buildScreen(context),
    );
  }

  Widget _buildScreen(BuildContext context) {
    final policy = widget.policy;
    final app = widget.appController;
    final colors = Theme.of(context).colorScheme;
    final saveNotice = _saveNotice;
    final reviewNotice = _reviewNotice;
    final reviews =
        app?.reviews.where((review) => review.policyId == policy.id).toList() ??
        [];
    final publicReviews = _publicReviews;
    final publicAvailable = publicReviews?.isAvailable ?? false;
    final canApply = !policy.isDemo && _validLink(policy.applicationUrl);
    return Scaffold(
      key: ValueKey('policyDetail-${policy.id}'),
      appBar: AppBar(
        title: const Text('정책 상세'),
        actions: [
          if (app != null)
            IconButton(
              tooltip: app.savedPolicyIds.contains(policy.id)
                  ? '정책 저장 해제'
                  : '정책 저장',
              onPressed: _savingPolicy ? null : _toggleSaved,
              icon: Icon(
                app.savedPolicyIds.contains(policy.id)
                    ? Icons.bookmark
                    : Icons.bookmark_border,
              ),
            ),
        ],
      ),
      body: Stack(
        children: [
          SafeArea(
            bottom: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView(
                  key: PageStorageKey('policy-detail-${policy.id}'),
                  controller: _scrollController,
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
                  children: [
                    if (policy.isDemo || policy.isExample) ...[
                      if (policy.isDemo)
                        const ExampleNotice(
                          text: '테스트용 가상 정책 · 실제 지원 사업이 아니에요.',
                        )
                      else
                        const ExampleNotice(),
                      const SizedBox(height: 20),
                    ],
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        RequirementLabel(policy.keyword),
                        RequirementLabel(policy.recruitmentStatus),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(
                      policy.name,
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      policy.description,
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        height: 1.6,
                      ),
                    ),
                    const SizedBox(height: 28),
                    _section('혜택', policy.supportContent),
                    const SizedBox(height: 20),
                    _section('신청 기한', policy.deadline),
                    _alarmControl(policy),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),
                      child: Divider(),
                    ),
                    const SectionHeading('지원 요건'),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: policy.requirementLabels
                          .map(RequirementLabel.new)
                          .toList(),
                    ),
                    if (policy.additionalConditions.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      _section('추가 조건', policy.additionalConditions),
                    ],
                    const SizedBox(height: 12),
                    Text(
                      policy.isDemo ? '위 조건은 추천 기능을 체험하기 위한 가상 조건이에요.' : '나이와 지역이 맞아도 소득·재산·중복 수혜 등 추가 요건을 확인해야 해요. 최종 지원 여부는 담당 기관의 심사로 결정됩니다.',
                      style: const TextStyle(height: 1.6),
                    ),
                    if (app != null) ...[
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: _openAi,
                          icon: const Icon(Icons.chat_bubble_outline, size: 18),
                          label: const Text('AI에게 이 정책 질문하기'),
                        ),
                      ),
                    ],
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),
                      child: Divider(),
                    ),
                    _section('신청 방법', policy.applicationMethod),
                    const SizedBox(height: 20),
                    const SectionHeading('준비 서류'),
                    const SizedBox(height: 12),
                    if (policy.documents.isEmpty)
                      const Text('공식 공고에서 제출 서류를 확인해 주세요.')
                    else
                      ...policy.documents.map(
                        (document) => Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Padding(
                                padding: EdgeInsets.only(top: 3),
                                child: Icon(Icons.check, size: 18),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  document,
                                  style: const TextStyle(height: 1.5),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),
                      child: Divider(),
                    ),
                    _section(
                      policy.isDemo ? '데이터 안내' : '공식 출처',
                      policy.supervisingOrganization,
                    ),
                    if (!policy.isDemo && _validLink(policy.sourceUrl)) ...[
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: _openingLink
                              ? null
                              : () => _openLink(policy.sourceUrl),
                          icon: const Icon(Icons.open_in_new, size: 18),
                          label: const Text('공식 안내 확인하기'),
                        ),
                      ),
                      Text(
                        Uri.parse(policy.sourceUrl).host,
                        style: TextStyle(
                          color: colors.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ] else
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text('공식 출처 링크 확인이 필요해요.'),
                      ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),
                      child: Divider(),
                    ),
                    const SectionHeading('이용 후기'),
                    const SizedBox(height: 8),
                    Text(
                      _reviewsNote(publicAvailable: publicAvailable),
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (reviews.isEmpty && !publicAvailable)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text('아직 작성한 후기가 없어요.'),
                      )
                    else
                      ...reviews.map(
                        (review) => KeyedSubtree(
                          key: _reviewKeys.putIfAbsent(
                            review.id,
                            GlobalKey.new,
                          ),
                          child: AnimatedContainer(
                            key: ValueKey('policyReview-${review.id}'),
                            duration: const Duration(milliseconds: 280),
                            curve: Curves.easeOutCubic,
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.fromLTRB(16, 16, 10, 8),
                            decoration: BoxDecoration(
                              color: _activeHighlightId == review.id
                                  ? colors.primaryContainer
                                  : colors.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '나만 보기 · ${review.relativeCreatedAt(app?.currentTime ?? DateTime.now())}${review.isEdited ? ' (수정됨)' : ''}',
                                  style: TextStyle(
                                    color: colors.onSurfaceVariant,
                                    fontSize: 12,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  review.body,
                                  style: const TextStyle(height: 1.6),
                                ),
                                const SizedBox(height: 8),
                                // Private memos exist only on this device, so
                                // changing them needs no PIN.
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: Wrap(
                                    spacing: 4,
                                    children: [
                                      TextButton.icon(
                                        key: ValueKey(
                                          'editReview-${review.id}',
                                        ),
                                        style: TextButton.styleFrom(
                                          minimumSize: const Size(64, 44),
                                        ),
                                        onPressed: app?.isSaving == true
                                            ? null
                                            : () => _editReview(review),
                                        icon: const Icon(
                                          Icons.edit_outlined,
                                          size: 17,
                                        ),
                                        label: const Text('수정'),
                                      ),
                                      TextButton.icon(
                                        key: ValueKey(
                                          'deleteReview-${review.id}',
                                        ),
                                        style: TextButton.styleFrom(
                                          foregroundColor: colors.error,
                                          minimumSize: const Size(64, 44),
                                        ),
                                        onPressed: app?.isSaving == true
                                            ? null
                                            : () => _deleteReview(review),
                                        icon: const Icon(
                                          Icons.delete_outline_rounded,
                                          size: 17,
                                        ),
                                        label: const Text('삭제'),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (publicReviews != null)
                      PublicReviewsSection(
                        controller: publicReviews,
                        now: app?.currentTime ?? DateTime.now(),
                        myReviewIds: {
                          for (final copy in app?.publicReviews ?? const [])
                            copy.id,
                        },
                        highlightedId: _activeHighlightId,
                        keyFor: (id) =>
                            _reviewKeys.putIfAbsent(id, GlobalKey.new),
                        onEdit: _editPublicReview,
                        onDelete: _deletePublicReview,
                      ),
                    if (app != null)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton.icon(
                          key: const ValueKey('writeReview'),
                          onPressed: _writeReview,
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          label: const Text('후기 작성'),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          AppTopFloatingNotice(
            visible: saveNotice != null,
            message: saveNotice == _PolicySaveNotice.saved
                ? '내 정보의 저장한 정책에 보관했어요.'
                : '저장한 정책에서 삭제했어요.',
            noticeKey: ValueKey(
              saveNotice == _PolicySaveNotice.saved
                  ? 'policySavedNotice'
                  : 'policySaveRemovedNotice',
            ),
            hiddenKey: const ValueKey('policySavedNoticeHidden'),
            actionKey: const ValueKey('viewSavedPolicies'),
            actionLabel: saveNotice == _PolicySaveNotice.saved ? '보기' : null,
            onAction: widget.onViewSavedPolicies == null
                ? null
                : _viewSavedPolicies,
          ),
          AppTopFloatingNotice(
            visible: reviewNotice != null,
            message: reviewNotice ?? '',
            noticeKey: const ValueKey('reviewResultNotice'),
            hiddenKey: const ValueKey('reviewResultNoticeHidden'),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!canApply) ...[
                Text(
                  policy.isDemo
                      ? '테스트용 가상 정책으로 실제 신청을 받지 않아요.'
                      : '현재 연결할 신청 페이지가 없어요. 공식 안내를 확인해 주세요.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 8),
              ],
              SizedBox(
                width: 680,
                height: 56,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    textStyle: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  onPressed: canApply && !_openingLink
                      ? () => _openLink(policy.applicationUrl)
                      : null,
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: Text(
                    policy.isDemo
                        ? '테스트용 정책 · 신청 불가'
                        : _openingLink
                        ? '페이지 여는 중…'
                        : '공식 신청 페이지로 이동',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _section(String title, String content) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SectionHeading(title),
      const SizedBox(height: 10),
      Text(
        content.isEmpty ? '공식 공고에서 확인해 주세요.' : content,
        style: const TextStyle(height: 1.6),
      ),
    ],
  );
}

class _ReviewForm extends StatefulWidget {
  const _ReviewForm({
    required this.policy,
    required this.appController,
    this.publicReviews,
    this.existingReview,
    this.existingPublic,
  });

  final Policy policy;
  final AppController appController;

  /// Without it, or without a server, only a private memo can be written.
  final PublicReviewsController? publicReviews;
  final LocalReview? existingReview;
  final PublicReview? existingPublic;

  @override
  State<_ReviewForm> createState() => _ReviewFormState();
}

class _ReviewFormState extends State<_ReviewForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _text;
  final _pin = TextEditingController();
  final _pinAgain = TextEditingController();
  // Chosen once, so sending again after a lost answer cannot post twice.
  final _newId = newReviewId();
  late bool _public;
  bool _saving = false;
  String? _error;

  bool get _isNew =>
      widget.existingReview == null && widget.existingPublic == null;
  bool get _canPublish => widget.publicReviews?.isAvailable ?? false;

  @override
  void initState() {
    super.initState();
    _text = TextEditingController(
      text: widget.existingPublic?.body ?? widget.existingReview?.body ?? '',
    );
    _public = widget.existingPublic != null || (_isNew && _canPublish);
  }

  @override
  void dispose() {
    _text.dispose();
    _pin.dispose();
    _pinAgain.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final body = _text.text.trim();
    final app = widget.appController;
    if (!_public) {
      final success = widget.existingReview == null
          ? await app.addReview(
              policyId: widget.policy.id,
              policyName: widget.policy.name,
              body: body,
            )
          : await app.updateReview(
              reviewId: widget.existingReview!.id,
              body: body,
            );
      if (!mounted) return;
      if (success) {
        Navigator.of(context).pop();
      } else {
        setState(() {
          _saving = false;
          _error = app.storageError ?? '후기를 저장하지 못했어요. 다시 시도해 주세요.';
        });
      }
      return;
    }

    final reviews = widget.publicReviews!;
    final existing = widget.existingPublic;
    try {
      final saved = existing == null
          ? await reviews.create(id: _newId, body: body, pin: _pin.text)
          : await reviews.update(existing, body: body, pin: _pin.text);
      // 내 후기 keeps the reviews written here, and those it already knows.
      if (existing == null || app.publicReviews.any((r) => r.id == saved.id)) {
        await app.rememberPublicReview(saved, policyName: widget.policy.name);
      }
      if (!mounted) return;
      Navigator.of(
        context,
      ).pop(_ReviewResult(existing == null ? '공개 후기를 등록했어요.' : '후기를 수정했어요.'));
    } on ReviewException catch (error) {
      if (!mounted) return;
      switch (error.failure) {
        // Nothing left to save: the list now shows what the server has.
        case ReviewFailure.gone || ReviewFailure.changed:
          if (error.failure == ReviewFailure.gone && existing != null) {
            await app.forgetPublicReview(existing.id);
          }
          if (!mounted) return;
          Navigator.of(context).pop(_ReviewResult(error.message, failed: true));
        default:
          setState(() {
            _saving = false;
            _error = error.message;
          });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '후기를 저장하지 못했어요. 다시 시도해 주세요.';
      });
    }
  }

  String get _title => _isNew
      ? '후기 작성'
      : widget.existingPublic != null
      ? '공개 후기 수정'
      : '나만 보는 메모 수정';

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final muted = TextStyle(color: colors.onSurfaceVariant, height: 1.5);
    final editingPublic = widget.existingPublic != null;
    return SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(
        24,
        8,
        24,
        MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeading(_title),
            const SizedBox(height: 12),
            if (_isNew && _canPublish) ...[
              SegmentedButton<bool>(
                key: const ValueKey('reviewVisibility'),
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: true,
                    icon: Icon(Icons.public, size: 18),
                    label: Text('공개 후기'),
                  ),
                  ButtonSegment(
                    value: false,
                    icon: Icon(Icons.lock_outline, size: 18),
                    label: Text('나만 보기'),
                  ),
                ],
                selected: {_public},
                onSelectionChanged: _saving
                    ? null
                    : (selection) => setState(() {
                        _public = selection.first;
                        _error = null;
                      }),
              ),
              const SizedBox(height: 12),
            ],
            Text(
              _public
                  ? '모든 이용자에게 공개돼요. 이름·연락처 같은 개인정보는 적지 마세요.'
                  : '이 기기에만 저장되며 다른 사람에게 공개되지 않아요.',
              style: muted,
            ),
            const SizedBox(height: 16),
            TextFormField(
              key: const ValueKey('reviewBody'),
              controller: _text,
              minLines: 3,
              maxLines: 6,
              maxLength: 1000,
              decoration: const InputDecoration(
                labelText: '이용 경험',
                hintText: '신청 과정이나 준비하며 알게 된 점을 남겨 보세요.',
              ),
              validator: (value) => (value?.trim().characters.length ?? 0) < 3
                  ? '후기를 3자 이상 입력해 주세요.'
                  : null,
            ),
            if (_public) ...[
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _PinField(
                      key: const ValueKey('reviewPin'),
                      controller: _pin,
                      label: '비밀번호 4자리',
                    ),
                  ),
                  if (!editingPublic) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: _PinField(
                        key: const ValueKey('reviewPinAgain'),
                        controller: _pinAgain,
                        label: '비밀번호 확인',
                        validator: (value) =>
                            value == _pin.text ? null : '비밀번호가 서로 달라요.',
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Text(
                editingPublic
                    ? '후기를 쓸 때 정한 비밀번호를 입력해 주세요. 5번 틀리면 5분 동안 잠겨요.'
                    : '수정·삭제할 때 필요해요. 잊어버리면 바꾸거나 지울 수 없어요.',
                style: muted.copyWith(fontSize: 12.5),
              ),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_error!, style: TextStyle(color: colors.error)),
              ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _saving
                        ? null
                        : () => Navigator.of(context).pop(),
                    child: const Text('취소'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('saveReview'),
                    onPressed: _saving ? null : _save,
                    child: Text(
                      _saving
                          ? '저장 중…'
                          : !_isNew
                          ? '수정 저장'
                          : _public
                          ? '후기 등록'
                          : '메모 저장',
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Four digits, hidden as they are typed.
class _PinField extends StatelessWidget {
  const _PinField({
    super.key,
    required this.controller,
    required this.label,
    this.validator,
    this.errorText,
    this.autofocus = false,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String label;
  final FormFieldValidator<String>? validator;
  final String? errorText;
  final bool autofocus;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    autofocus: autofocus,
    obscureText: true,
    enableSuggestions: false,
    autocorrect: false,
    keyboardType: TextInputType.number,
    inputFormatters: [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(4),
    ],
    decoration: InputDecoration(
      labelText: label,
      errorText: errorText,
      errorMaxLines: 3,
    ),
    validator: (value) => _fourDigits.hasMatch(value ?? '')
        ? validator?.call(value)
        : '숫자 4자리로 입력해 주세요.',
    onFieldSubmitted: onSubmitted,
  );
}

/// Deleting a public review needs the PIN it was written with.
class _PinDeleteDialog extends StatefulWidget {
  const _PinDeleteDialog({required this.review, required this.reviews});

  final PublicReview review;
  final PublicReviewsController reviews;

  @override
  State<_PinDeleteDialog> createState() => _PinDeleteDialogState();
}

class _PinDeleteDialogState extends State<_PinDeleteDialog> {
  final _pin = TextEditingController();
  bool _deleting = false;
  String? _error;

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (_deleting) return;
    if (!_fourDigits.hasMatch(_pin.text)) {
      setState(() => _error = '비밀번호는 숫자 4자리로 입력해 주세요.');
      return;
    }
    setState(() {
      _deleting = true;
      _error = null;
    });
    try {
      await widget.reviews.delete(widget.review, pin: _pin.text);
      if (mounted) Navigator.of(context).pop(const _ReviewResult('후기를 삭제했어요.'));
    } on ReviewException catch (error) {
      if (!mounted) return;
      if (error.failure == ReviewFailure.changed) {
        Navigator.of(context).pop(_ReviewResult(error.message, failed: true));
        return;
      }
      setState(() {
        _deleting = false;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _deleting = false;
        _error = '후기를 삭제하지 못했어요. 다시 시도해 주세요.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('공개 후기를 삭제할까요?'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('후기를 쓸 때 정한 비밀번호 4자리를 입력해 주세요. 삭제한 후기는 다시 복구할 수 없어요.'),
        const SizedBox(height: 16),
        _PinField(
          key: const ValueKey('deleteReviewPin'),
          controller: _pin,
          label: '비밀번호 4자리',
          errorText: _error,
          autofocus: true,
          onSubmitted: (_) => _delete(),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: _deleting ? null : () => Navigator.of(context).pop(),
        child: const Text('취소'),
      ),
      TextButton(
        key: const ValueKey('confirmDeleteReview'),
        style: TextButton.styleFrom(
          foregroundColor: Theme.of(context).colorScheme.error,
        ),
        onPressed: _deleting ? null : _delete,
        child: Text(_deleting ? '삭제 중…' : '삭제'),
      ),
    ],
  );
}

/// Says what turning alarms on means, then asks the browser. Browsers ask
/// only in answer to a tap, so the question comes from this dialog's button.
class _AlarmPermissionDialog extends StatelessWidget {
  const _AlarmPermissionDialog({required this.alarms});

  final AlarmController alarms;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('일정 알림을 받을까요?'),
    content: const Text(
      kIsWeb
          ? '모집 시작일, 마감 3일 전, 마감 당일 오전 9시에 알려드려요.\n\n'
                '알림을 보내려고 이 브라우저의 알림용 ID와 알림을 켠 정책 번호만 서버에 저장해요. '
                '이어서 뜨는 브라우저 창에서 허용을 눌러 주세요.'
          : '모집 시작일, 마감 3일 전, 마감 당일 오전 9시에 알려드려요.\n\n'
                '알림을 보내려고 이 기기의 알림용 ID와 알림을 켠 정책 번호만 서버에 저장해요. '
                '이어서 뜨는 창에서 허용을 눌러 주세요.',
      style: TextStyle(height: 1.5),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('취소'),
      ),
      FilledButton(
        key: const ValueKey('allowAlarms'),
        onPressed: () async {
          final permission = await alarms.requestPermission();
          if (context.mounted) Navigator.of(context).pop(permission);
        },
        child: const Text('알림 허용'),
      ),
    ],
  );
}
