import 'dart:async';

import 'package:flutter/foundation.dart';

import '../repositories/alarm_repository.dart';

export '../repositories/alarm_repository.dart';

/// Schedule alarms for single policies, shared by every screen.
class AlarmController extends ChangeNotifier {
  AlarmController(this.repository) {
    _ready = _start();
  }

  final AlarmRepository repository;
  late final Future<void> _ready;

  AlarmPermission _permission = AlarmPermission.undecided;
  bool _hasChecked = false;
  Set<String> _policyIds = {};
  List<AlarmInboxItem> _inbox = const [];
  final Set<String> _changing = {};
  bool _isLoading = false;
  bool _isClearing = false;
  String? _loadError;
  // Counts changes, so a load that started earlier cannot undo one.
  int _changes = 0;
  StreamSubscription<AlarmNotice>? _subscription;
  final _notices = StreamController<AlarmNotice>.broadcast();
  bool _disposed = false;

  /// False until this browser's support and permission are known.
  bool get hasChecked => _hasChecked;
  bool get isSupported => _permission != AlarmPermission.unsupported;
  AlarmPermission get permission => _permission;
  Set<String> get policyIds => Set.unmodifiable(_policyIds);
  List<AlarmInboxItem> get inbox => _inbox;
  bool isOn(String policyId) => _policyIds.contains(policyId);
  bool isChanging(String policyId) => _changing.contains(policyId);
  bool get isLoading => _isLoading;
  bool get isClearing => _isClearing;
  String? get loadError => _loadError;

  /// Alarms that arrive while the app is open.
  Stream<AlarmNotice> get notices => _notices.stream;

  Future<void> _start() async {
    try {
      _permission = await repository.isSupported()
          ? await repository.permission()
          : AlarmPermission.unsupported;
    } catch (_) {
      _permission = AlarmPermission.unsupported;
    }
    _hasChecked = true;
    _notify();
    if (_permission == AlarmPermission.granted) {
      _listen();
      await _load();
    }
  }

  void _listen() {
    if (_disposed) return;
    _subscription ??= repository.notices.listen((notice) {
      _notices.add(notice);
      _load();
    });
  }

  /// Reads this installation's alarms and inbox from the server again.
  Future<void> refresh() async {
    await _ready;
    await _load();
  }

  Future<void> _load() async {
    if (_permission != AlarmPermission.granted || _disposed) return;
    final changes = _changes;
    _isLoading = true;
    _loadError = null;
    _notify();
    try {
      final status = await repository.load();
      if (changes == _changes) _policyIds = {...status.policyIds};
      _inbox = status.inbox;
    } on AlarmException catch (error) {
      _loadError = error.message;
    } catch (_) {
      _loadError = '알림 정보를 불러오지 못했어요.';
    } finally {
      _isLoading = false;
      _notify();
    }
  }

  /// Shows the browser's own question. Call it only right after a tap.
  Future<AlarmPermission> requestPermission() async {
    // Browsers ask only right after a tap, so add no wait once checked.
    if (!_hasChecked) await _ready;
    try {
      _permission = await repository.requestPermission();
    } catch (_) {
      _permission = AlarmPermission.denied;
    }
    _notify();
    if (_permission == AlarmPermission.granted) {
      _listen();
      unawaited(_load());
    }
    return _permission;
  }

  /// Turns one policy's alarm on or off. Throws [AlarmException], whose
  /// message is for the user.
  Future<void> setPolicy(String policyId, {required bool enabled}) async {
    if (!_changing.add(policyId)) return;
    _notify();
    try {
      final ids = await repository.setPolicy(policyId, enabled: enabled);
      _changes++;
      _policyIds = {...ids};
    } finally {
      _changing.remove(policyId);
      _notify();
    }
  }

  /// Turns every alarm off; the server forgets this installation and its
  /// inbox. Throws [AlarmException].
  Future<void> clearAll() async {
    if (_isClearing) return;
    _isClearing = true;
    _notify();
    try {
      await repository.clear();
      _changes++;
      _policyIds = {};
      _inbox = const [];
    } finally {
      _isClearing = false;
      _notify();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _subscription?.cancel();
    _notices.close();
    super.dispose();
  }
}
