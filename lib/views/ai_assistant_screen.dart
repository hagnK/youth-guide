import 'package:flutter/material.dart';

import '../app_services.dart';
import '../controllers/app_controller.dart';
import '../models/policy.dart';
import '../repositories/ai_repository.dart';
import '../widgets/ai_policy_cards.dart';
import 'policy_detail_screen.dart';
import 'profile_screen.dart';

class AiAssistantScreen extends StatefulWidget {
  const AiAssistantScreen({
    super.key,
    required this.mode,
    required this.appController,
    this.subject,
    this.onViewSavedPolicies,
    this.modeSwitcher,
  });

  final AiMode mode;
  final AppController appController;
  final String? subject;
  final VoidCallback? onViewSavedPolicies;

  /// Shown under the title in the AI 챗봇 tab to move between assistants.
  final Widget? modeSwitcher;

  @override
  State<AiAssistantScreen> createState() => _AiAssistantScreenState();
}

class _Turn {
  _Turn(this.question);
  final String question;
  final questionKey = GlobalKey();
  String? answer;
  List<Policy> policies = const [];
  bool showAllPolicies = false;
  bool policiesFailed = false;
  bool failed = false;
  String? errorMessage;
}

class _AiAssistantScreenState extends State<AiAssistantScreen> {
  final _question = TextEditingController();
  final _scroll = ScrollController();
  final _turns = <_Turn>[];
  bool _loading = false;
  int _generation = 0;
  bool _followLatest = true;

  static const _guideSuggestions = [
    '처음 자취할 때 무엇부터 준비해야 해?',
    '월세 계약 전에 꼭 확인할 사항은?',
    '사회초년생의 월급 관리 방법을 알려줘.',
  ];
  static const _policySuggestions = [
    '내 조건에 맞는 주거 지원을 찾아줘.',
    '취업 준비에 도움이 되는 정책을 추천해줘.',
    '지금 모집 중인 금융 지원이 있어?',
  ];

  bool get _isPolicy => widget.mode == AiMode.policy;
  AiRepository get _ai => AppServices.of(context).aiFor(widget.mode);

  @override
  void initState() {
    super.initState();
    _question.addListener(_draftChanged);
    _scroll.addListener(_scrollChanged);
  }

  void _draftChanged() => setState(() {});
  void _scrollChanged() {
    if (_scroll.hasClients) {
      _followLatest = _scroll.position.extentAfter < 80;
    }
  }

  @override
  void dispose() {
    _question.removeListener(_draftChanged);
    _scroll.removeListener(_scrollChanged);
    _question.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _revealLatest(bool follow) {
    if (!follow) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients || !_followLatest) return;
      // Jump avoids animated scrolling fighting with a reader's drag.
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  /// Starts at the question. Moving to the end would skip a long answer and
  /// suddenly show only the policies below it.
  void _revealAnswer(_Turn turn, bool follow) {
    if (!follow) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final question = turn.questionKey.currentContext;
      if (!mounted || question == null) return;
      Scrollable.ensureVisible(
        question,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    });
  }

  Future<void> _send([String? suggestion]) async {
    final text = (suggestion ?? _question.text).trim();
    if (_loading || text.isEmpty) return;
    final turn = _Turn(text);
    // A new question is always shown, even after reading an earlier answer.
    _followLatest = true;
    setState(() {
      _turns.add(turn);
      _question.clear();
    });
    await _request(turn);
  }

  Future<void> _request(_Turn turn) async {
    if (_loading) return;
    final generation = _generation;
    final follow = _followLatest;
    final ai = _ai;
    setState(() {
      _loading = true;
      turn.failed = false;
      turn.errorMessage = null;
    });
    _revealLatest(follow);
    try {
      final answer = await ai.answer(
        question: turn.question,
        // Only age and district code, and only for the real policy assistant.
        filter: _isPolicy && !ai.isExample
            ? widget.appController.profile?.policyFilter
            : null,
        subject: widget.subject,
        history: [
          for (final previous in _turns.takeWhile((item) => item != turn))
            if (previous.answer case final text?)
              AiExchange(question: previous.question, answer: text),
        ],
      );
      if (!mounted || generation != _generation) return;
      var policies = const <Policy>[];
      var policiesFailed = false;
      if (answer.policyIds.isNotEmpty) {
        try {
          policies = await _findPolicies(answer.policyIds);
        } catch (_) {
          policiesFailed = true;
        }
        if (!mounted || generation != _generation) return;
      }
      final stillFollowing = _followLatest;
      setState(() {
        turn.answer = answer.text;
        turn.policies = policies;
        turn.policiesFailed =
            policiesFailed || policies.length < answer.policyIds.length;
        _loading = false;
      });
      _revealAnswer(turn, stillFollowing);
    } catch (error) {
      if (!mounted || generation != _generation) return;
      final stillFollowing = _followLatest;
      setState(() {
        turn.failed = true;
        turn.errorMessage = error is AiException ? error.userMessage : null;
        _loading = false;
      });
      _revealLatest(stillFollowing);
    }
  }

  /// Returns policies in the order the assistant recommended them.
  Future<List<Policy>> _findPolicies(List<String> ids) async {
    final repository = AppServices.of(context).policyRepository;
    List<Policy> match(List<Policy> policies) {
      final byId = {for (final policy in policies) policy.id: policy};
      return [for (final id in ids) ?byId[id]];
    }

    final found = match(await repository.getPolicies());
    if (found.length == ids.length) return found;
    // The server may already be using a newer list than this app.
    return match(await repository.getPolicies(refresh: true));
  }

  void _openPolicy(Policy policy) {
    FocusScope.of(context).unfocus();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PolicyDetailScreen(
          policy: policy,
          appController: widget.appController,
          onViewSavedPolicies: widget.onViewSavedPolicies,
        ),
      ),
    );
  }

  Future<void> _newChat() async {
    if (_turns.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('새 상담을 시작할까요?'),
        content: const Text('현재 대화가 초기화돼요.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('새 상담'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() {
      _generation++;
      _turns.clear();
      _question.clear();
      _loading = false;
      _followLatest = true;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _editProfile() async {
    FocusScope.of(context).unfocus();
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => EditProfileScreen(appController: widget.appController),
      ),
    );
  }

  Widget _bubble(String text, {bool user = false}) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Row(
        mainAxisAlignment: user
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!user) ...[
            CircleAvatar(
              radius: 17,
              backgroundColor: colors.primaryContainer,
              child: Icon(
                Icons.smart_toy_outlined,
                size: 20,
                color: colors.primary,
              ),
            ),
            const SizedBox(width: 10),
          ],
          Flexible(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 570),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: user ? colors.primary : const Color(0xFFF0F1F6),
                borderRadius: BorderRadius.circular(20),
              ),
              child: SelectableText(
                text,
                style: TextStyle(
                  color: user ? colors.onPrimary : colors.onSurface,
                  fontSize: 15,
                  height: 1.65,
                ),
              ),
            ),
          ),
          if (user) const SizedBox(width: 4),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isExample = _ai.isExample;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                  child: Row(
                    children: [
                      if (Navigator.of(context).canPop()) const BackButton(),
                      CircleAvatar(
                        backgroundColor: colors.primaryContainer,
                        child: Icon(
                          Icons.smart_toy_outlined,
                          color: colors.primary,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.modeSwitcher != null
                                  ? 'AI 챗봇'
                                  : _isPolicy
                                  ? 'AI 정책 도우미'
                                  : 'AI 자립 가이드',
                              style: const TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              _isPolicy ? '정책을 찾아 추천해 드려요' : '청년 자립 상담 도우미',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF606875),
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: '새 상담',
                        icon: const Icon(Icons.add_comment_outlined),
                        onPressed: _newChat,
                      ),
                    ],
                  ),
                ),
                if (widget.modeSwitcher case final switcher?)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: SizedBox(width: double.infinity, child: switcher),
                  ),
                Expanded(
                  // Not a lazy list: scrolling to a question needs the exact
                  // height of every answer, and a conversation is short.
                  child: SingleChildScrollView(
                    key: const ValueKey('aiConversation'),
                    controller: _scroll,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF0F1F6),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            isExample
                                ? '현재 예시 답변으로 체험할 수 있어요. 실제 AI 서비스는 아직 연결되지 않았어요.'
                                : '대화 내용은 Google AI로 전송돼요. Google 서비스 개선에 쓰이거나 사람이 볼 수 있으니 이름·연락처·소득 같은 개인정보는 입력하지 마세요.',
                            style: const TextStyle(fontSize: 13, height: 1.5),
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (_isPolicy)
                          ListenableBuilder(
                            listenable: widget.appController,
                            builder: (context, _) {
                              final profile = widget.appController.profile;
                              return Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: colors.primaryContainer.withValues(
                                    alpha: 0.45,
                                  ),
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.person_outline,
                                      color: colors.primary,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          const Text(
                                            '상담 참고 정보',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            profile == null
                                                ? '개인 정보 미등록 · 질문 내용으로만 검색해요.'
                                                : isExample
                                                ? '개인 정보 등록됨 · 예시 답변에는 사용하지 않아요.'
                                                : !profile.hasRegion
                                                ? '${profile.summary}\n거주지역을 다시 선택하면 나이와 시·군·구로 정책을 찾아요. 그전에는 질문 내용으로만 검색해요.'
                                                : '${profile.summary}\n나이와 시·군·구만 우리 서버로 보내 정책을 찾고, Google AI에는 보내지 않아요. 활동 상태와 소득은 AI 추천에 쓰지 않아요.',
                                            style: const TextStyle(
                                              fontSize: 13,
                                              height: 1.5,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: _editProfile,
                                      child: Text(
                                        profile == null
                                            ? '정보 등록'
                                            : profile.hasRegion
                                            ? '수정'
                                            : '지역 선택',
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        if (widget.subject != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Text(
                              '상담 주제: ${widget.subject}',
                              style: TextStyle(color: colors.onSurfaceVariant),
                            ),
                          ),
                        _bubble(
                          _isPolicy
                              ? '안녕하세요! 어떤 지원이 필요한지 알려주시면 정책을 찾아볼게요.'
                              : '안녕하세요! 자립을 준비하며 궁금한 점을 물어보세요.',
                        ),
                        if (_turns.isEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 36, left: 4),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  '이런 질문은 어떠세요?',
                                  style: TextStyle(fontWeight: FontWeight.w600),
                                ),
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    for (final question
                                        in _isPolicy
                                            ? _policySuggestions
                                            : _guideSuggestions)
                                      OutlinedButton(
                                        onPressed: () => _send(question),
                                        child: Text(
                                          question,
                                          style: const TextStyle(fontSize: 13),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        for (final turn in _turns) ...[
                          KeyedSubtree(
                            key: turn.questionKey,
                            child: _bubble(turn.question, user: true),
                          ),
                          if (turn.answer != null) _bubble(turn.answer!),
                          if (turn.policies.isNotEmpty)
                            AiPolicyCards(
                              policies: turn.policies,
                              showAll: turn.showAllPolicies,
                              onShowAllChanged: (value) =>
                                  setState(() => turn.showAllPolicies = value),
                              onSelected: _openPolicy,
                            ),
                          if (turn.policiesFailed)
                            const Padding(
                              padding: EdgeInsets.only(top: 12, left: 44),
                              child: Text(
                                '일부 정책 정보를 불러오지 못했어요. 정책 탭에서 정책명으로 찾아보세요.',
                              ),
                            ),
                          if (turn.failed)
                            Padding(
                              padding: const EdgeInsets.only(top: 12, left: 44),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    turn.errorMessage ??
                                        '답변을 불러오지 못했어요. 다시 시도해 주세요.',
                                    style: TextStyle(color: colors.error),
                                  ),
                                  TextButton(
                                    onPressed: _loading
                                        ? null
                                        : () => _request(turn),
                                    child: const Text('다시 시도'),
                                  ),
                                ],
                              ),
                            ),
                        ],
                        if (_loading)
                          const Padding(
                            padding: EdgeInsets.only(top: 20, left: 44),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                                SizedBox(width: 12),
                                Text('답변 확인 중'),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(color: colors.outlineVariant),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: TextFormField(
                          key: const ValueKey('aiInput'),
                          controller: _question,
                          minLines: 1,
                          maxLines: 4,
                          maxLength: 1000,
                          decoration: InputDecoration(
                            hintText: _isPolicy
                                ? '찾고 싶은 지원을 알려주세요.'
                                : '자립에 관해 궁금한 점을 물어보세요.',
                            counterText: '',
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 14,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        key: const ValueKey('aiSend'),
                        tooltip: '전송',
                        onPressed: _loading || _question.text.trim().isEmpty
                            ? null
                            : () => _send(),
                        icon: const Icon(Icons.arrow_upward),
                        padding: const EdgeInsets.all(15),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
