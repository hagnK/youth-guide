import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;

import '../app_services.dart';
import '../controllers/alarm_controller.dart';
import '../controllers/app_controller.dart';
import '../repositories/policy_repository.dart';
import '../widgets/app_snackbar.dart';
import '../widgets/navigation_scroll_boundary.dart';
import 'ai_chat_screen.dart';
import 'policy_screen.dart';
import 'profile_screen.dart';

/// Each tab owns a Navigator so routes, drafts and scroll offsets survive switches.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.policyRepository,
    this.appController,
  });
  final PolicyRepository policyRepository;
  final AppController? appController;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late final AppController _appController;
  StreamSubscription<AlarmNotice>? _alarmNotices;
  final _navigators = List.generate(3, (_) => GlobalKey<NavigatorState>());
  final _scrollToTopSignals = List.generate(3, (_) => ValueNotifier<int>(0));
  final _navigationBarKey = GlobalKey();
  late final AnimationController _navigationAnimation;
  late final CurvedAnimation _navigationCurve;
  int _selectedTab = 0;
  bool _tabsReady = false;
  bool _handlingBack = false;
  bool _navigationVisible = true;
  bool? _pendingNavigationVisibility;
  bool _visibilityUpdateScheduled = false;
  ScrollDirection _scrollDirection = ScrollDirection.idle;
  double _scrollDistance = 0;
  bool _userScrollActive = false;
  bool _keyboardScrollActive = false;
  bool _navigationInteractionLocked = false;

  static const _navigationScrollThreshold = 28.0;

  @override
  void initState() {
    super.initState();
    _navigationAnimation = AnimationController(
      vsync: this,
      value: 1,
      duration: const Duration(milliseconds: 220),
    );
    _navigationCurve = CurvedAnimation(
      parent: _navigationAnimation,
      curve: Curves.easeInOutCubic,
    );
    _appController = widget.appController ?? AppController();
    WidgetsBinding.instance.addObserver(this);
    if (!_appController.hasLoaded) _appController.load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // With the app in front the browser shows no alarm, so the app does.
    _alarmNotices ??= AppServices.of(context).alarms.notices.listen((notice) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        message: notice.body.isEmpty
            ? notice.title
            : '${notice.title} · ${notice.body}',
        type: AppSnackBarType.info,
      );
    });
  }

  @override
  void dispose() {
    _alarmNotices?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _navigationCurve.dispose();
    _navigationAnimation.dispose();
    for (final signal in _scrollToTopSignals) {
      signal.dispose();
    }
    if (widget.appController == null) _appController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _appController.refreshDate();
  }

  void _toggleNavigation() {
    if (_isKeyboardVisible ||
        _selectedTab == 2 ||
        _selectedTab == 1 ||
        _navigationInteractionLocked) {
      return;
    }
    final current = _pendingNavigationVisibility ?? _navigationVisible;
    _requestNavigationVisibility(!current);
  }

  bool get _isKeyboardVisible =>
      (MediaQuery.maybeOf(context)?.viewInsets.bottom ?? 0) > 0;

  void _handleSurfaceTap() {
    if (_isKeyboardVisible) {
      FocusManager.instance.primaryFocus?.unfocus();
      return;
    }
    _toggleNavigation();
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (NavigationScrollBoundary.contains(notification.context)) return false;
    if (_isKeyboardVisible) {
      if (notification case UserScrollNotification(:final direction)) {
        _keyboardScrollActive = direction != ScrollDirection.idle;
      } else if (notification is ScrollEndNotification) {
        _keyboardScrollActive = false;
      }
      return false;
    }
    if (_keyboardScrollActive) {
      if (notification is ScrollEndNotification ||
          (notification is UserScrollNotification &&
              notification.direction == ScrollDirection.idle)) {
        _keyboardScrollActive = false;
      }
      return false;
    }
    if (_selectedTab == 2 || _selectedTab == 1 || _navigationInteractionLocked)
      return false;
    if (notification.metrics.axis != Axis.vertical) return false;
    if (notification case UserScrollNotification(:final direction)) {
      _userScrollActive = direction != ScrollDirection.idle;
      if (!_userScrollActive) {
        _scrollDirection = ScrollDirection.idle;
        _scrollDistance = 0;
      }
      return false;
    }
    if (notification is ScrollEndNotification) {
      _userScrollActive = false;
      _scrollDirection = ScrollDirection.idle;
      _scrollDistance = 0;
      return false;
    }
    if (!_userScrollActive) return false;
    if (notification case ScrollUpdateNotification(:final scrollDelta?)) {
      if (scrollDelta == 0) return false;
      final direction = scrollDelta > 0
          ? ScrollDirection.reverse
          : ScrollDirection.forward;
      if (_scrollDirection != direction) {
        _scrollDirection = direction;
        _scrollDistance = 0;
      }
      _scrollDistance += scrollDelta.abs();
      if (_scrollDistance < _navigationScrollThreshold) return false;
      _scrollDistance = 0;
      _requestNavigationVisibility(direction == ScrollDirection.forward);
    }
    return false;
  }

  void _requestNavigationVisibility(bool visible) {
    _pendingNavigationVisibility = visible;
    if (_visibilityUpdateScheduled) return;
    _visibilityUpdateScheduled = true;
    // Metrics notifications and route changes can arrive during layout/build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _visibilityUpdateScheduled = false;
      if (!mounted) return;
      final next = _pendingNavigationVisibility;
      _pendingNavigationVisibility = null;
      if (next == null || next == _navigationVisible) return;
      setState(() => _navigationVisible = next);
      if (MediaQuery.disableAnimationsOf(context)) {
        _navigationAnimation.value = next ? 1 : 0;
      } else if (next) {
        _navigationAnimation.forward();
      } else {
        _navigationAnimation.reverse();
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _popActiveTab(int index) async {
    // A vetoed outer pop calls every registered PopScope, including handlers
    // whose enabled flag is false. Never pop a hidden tab or its first route.
    if (index != _selectedTab || _handlingBack) return;
    final navigator = _navigators[index].currentState;
    if (navigator == null || !navigator.canPop()) return;
    _handlingBack = true;
    try {
      // Respect any PopScope on the current route and Flutter's route-change
      // checks instead of unconditionally removing an entry with pop().
      await navigator.maybePop();
    } finally {
      _handlingBack = false;
    }
  }

  void _openSavedPolicies() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _selectedTab = 2);
    _requestNavigationVisibility(true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final navigator = _navigators[2].currentState;
      if (navigator == null) return;
      navigator.popUntil((route) => route.isFirst);
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => SavedPoliciesScreen(
            appController: _appController,
            repository: widget.policyRepository,
            onViewSavedPolicies: _openSavedPolicies,
          ),
        ),
      );
    });
  }

  void _selectTab(int index) {
    FocusManager.instance.primaryFocus?.unfocus();
    _appController.refreshDate();
    if (index == 2 || index == 1) _requestNavigationVisibility(true);
    if (index != _selectedTab) {
      setState(() => _selectedTab = index);
      return;
    }

    final navigator = _navigators[index].currentState;
    navigator?.popUntil((route) => route.isFirst);
    final signal = _scrollToTopSignals[index];
    signal.value++;
  }

  /// After 로그아웃: new keys drop every tab's screens, so nothing the last
  /// person typed, asked or opened stays, and the app starts afresh.
  void _restartAfterLogOut() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      for (var index = 0; index < _navigators.length; index++) {
        _navigators[index] = GlobalKey<NavigatorState>();
      }
      _selectedTab = 0;
    });
    _setFilterInteraction(false);
    _requestNavigationVisibility(true);
    showAppSnackBar(context, message: '로그아웃했어요.');
  }

  void _setFilterInteraction(bool active) {
    _navigationInteractionLocked = active;
    _userScrollActive = false;
    _scrollDirection = ScrollDirection.idle;
    _scrollDistance = 0;
  }

  Widget _tab(int index, Widget root) => NavigatorPopHandler<Object?>(
    enabled: _selectedTab == index,
    onPopWithResult: (_) => _popActiveTab(index),
    child: ScaffoldMessenger(
      child: Navigator(
        key: _navigators[index],
        onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => root),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _appController,
    builder: (context, _) {
      if (!_appController.isLoading) _tabsReady = true;
      final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
      return Scaffold(
        resizeToAvoidBottomInset: false,
        body: NotificationListener<ScrollNotification>(
          onNotification: _handleScrollNotification,
          child: GestureDetector(
            key: const ValueKey('navigationToggleSurface'),
            behavior: HitTestBehavior.translucent,
            onTap: _tabsReady ? _handleSurfaceTap : null,
            child: !_tabsReady
                ? const Center(
                    child: CircularProgressIndicator(
                      semanticsLabel: '저장된 정보 불러오는 중',
                    ),
                  )
                : Column(
                    children: [
                      if (_appController.loadError != null)
                        SafeArea(
                          bottom: false,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 8,
                            ),
                            child: Wrap(
                              spacing: 12,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                const Text(
                                  '기기 정보를 읽지 못했어요. 정책과 AI 챗봇은 이용할 수 있어요.',
                                ),
                                TextButton(
                                  onPressed: _appController.load,
                                  child: const Text('다시 시도'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (_appController.isLoading)
                        const LinearProgressIndicator(),
                      Expanded(
                        child: IndexedStack(
                          index: _selectedTab,
                          children: [
                            _tab(
                              0,
                              PolicyScreen(
                                repository: widget.policyRepository,
                                appController: _appController,
                                onViewSavedPolicies: _openSavedPolicies,
                                scrollToTop: _scrollToTopSignals[0],
                                onFilterInteractionChanged:
                                    _setFilterInteraction,
                              ),
                            ),
                            _tab(
                              1,
                              AiChatScreen(
                                appController: _appController,
                                onViewSavedPolicies: _openSavedPolicies,
                              ),
                            ),
                            _tab(
                              2,
                              ProfileScreen(
                                appController: _appController,
                                policyRepository: widget.policyRepository,
                                onViewSavedPolicies: _openSavedPolicies,
                                scrollToTop: _scrollToTopSignals[2],
                                onLoggedOut: _restartAfterLogOut,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
        ),
        bottomNavigationBar: keyboardVisible
            ? const SizedBox.shrink(
                key: ValueKey('keyboardNavigationBarHidden'),
              )
            : SizeTransition(
                key: const ValueKey('navigationBarViewport'),
                sizeFactor: _navigationCurve,
                alignment: Alignment.topCenter,
                child: IgnorePointer(
                  ignoring: !_navigationVisible,
                  child: ExcludeSemantics(
                    excluding: !_navigationVisible,
                    child: DecoratedBox(
                      key: _navigationBarKey,
                      decoration: const BoxDecoration(
                        border: Border(
                          top: BorderSide(color: Color(0xFFE6E9EF)),
                        ),
                      ),
                      child: NavigationBar(
                        selectedIndex: _selectedTab,
                        onDestinationSelected: _selectTab,
                        destinations: const [
                          NavigationDestination(
                            icon: Icon(
                              Icons.format_list_bulleted_outlined,
                              size: 24,
                            ),
                            selectedIcon: Icon(
                              Icons.format_list_bulleted,
                              size: 24,
                            ),
                            label: '정책',
                          ),
                          NavigationDestination(
                            icon: Icon(Icons.smart_toy_outlined, size: 24),
                            selectedIcon: Icon(Icons.smart_toy, size: 24),
                            label: 'AI 챗봇',
                          ),
                          NavigationDestination(
                            icon: Icon(Icons.person_outline, size: 24),
                            selectedIcon: Icon(Icons.person, size: 24),
                            label: '내 정보',
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      );
    },
  );
}
