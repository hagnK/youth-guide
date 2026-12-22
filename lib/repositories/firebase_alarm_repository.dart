import 'dart:async';

import 'package:firebase_app_installations/firebase_app_installations.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import 'alarm_repository.dart';
import 'function_call.dart';

/// Schedule alarms through Firebase Cloud Messaging. FCM sends to this app
/// installation's id (FID), which the policyAlarms Cloud Function keeps with
/// the chosen policy ids. Nothing else about the user is sent.
class FirebaseAlarmRepository implements AlarmRepository {
  FirebaseAlarmRepository();

  static const _offline = '연결이 원활하지 않아요. 잠시 후 다시 시도해 주세요.';
  static const _notRegistered = '알림을 연결하지 못했어요. 브라우저의 알림 권한을 확인한 뒤 다시 시도해 주세요.';

  final _messaging = FirebaseMessaging.instance;
  Future<String>? _fid;
  StreamSubscription<String>? _registrations;

  @override
  bool get hasServer => true;

  @override
  Future<bool> isSupported() async {
    try {
      return await _messaging.isSupported();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<AlarmPermission> permission() async => _permissionOf(
    (await _messaging.getNotificationSettings()).authorizationStatus,
  );

  @override
  Future<AlarmPermission> requestPermission() async =>
      _permissionOf((await _messaging.requestPermission()).authorizationStatus);

  static AlarmPermission _permissionOf(AuthorizationStatus status) =>
      switch (status) {
        AuthorizationStatus.authorized ||
        AuthorizationStatus.provisional => AlarmPermission.granted,
        AuthorizationStatus.denied ||
        AuthorizationStatus.deniedPermanently => AlarmPermission.denied,
        AuthorizationStatus.notDetermined => AlarmPermission.undecided,
      };

  /// Registers with FCM once per run, then reads the id FCM sends to.
  Future<String> _installationId() => _fid ??= _register();

  Future<String> _register() async {
    try {
      // The web SDK refuses register() until something listens for its
      // result. The id itself is read from Installations on every platform.
      _registrations ??= _messaging.onRegistered.listen(
        (_) {},
        onError: (Object _) {},
      );
      await _messaging.register();
      return await FirebaseInstallations.instance.getId();
    } catch (_) {
      _fid = null;
      throw const AlarmException(_notRegistered);
    }
  }

  @override
  Future<AlarmStatus> load() async {
    final data = await _call({'action': 'get', 'fid': await _installationId()});
    return _parse(
      () => AlarmStatus(
        policyIds: {...(data['policyIds'] as List).cast<String>()},
        inbox: [
          for (final item in data['inbox'] as List)
            AlarmInboxItem.fromJson(Map<String, dynamic>.from(item as Map)),
        ],
      ),
    );
  }

  @override
  Future<Set<String>> setPolicy(
    String policyId, {
    required bool enabled,
  }) async {
    final data = await _call({
      'action': 'set',
      'fid': await _installationId(),
      'policyId': policyId,
      'enabled': enabled,
    }, signIn: true);
    return _parse(() => {...(data['policyIds'] as List).cast<String>()});
  }

  @override
  Future<void> clear() async {
    await _call({'action': 'clear', 'fid': await _installationId()});
    // FCM stops sending here too; turning an alarm on later registers again.
    try {
      await _messaging.unregister();
    } catch (_) {
      // The server has already forgotten this installation.
    }
    _fid = null;
  }

  @override
  Stream<AlarmNotice> get notices => FirebaseMessaging.onMessage.map(
    (message) => AlarmNotice(
      title: message.notification?.title ?? '정책 일정 알림',
      body: message.notification?.body ?? '',
      policyId: message.data['policyId'] as String?,
    ),
  );

  static T _parse<T>(T Function() read) {
    try {
      return read();
    } catch (_) {
      throw const AlarmException(_offline);
    }
  }

  /// Errors the server explains keep its message; others say to retry.
  Future<Map<String, dynamic>> _call(
    Map<String, Object?> data, {
    bool signIn = false,
  }) async {
    try {
      if (signIn) {
        // An anonymous account; the server only checks that there is one.
        final auth = FirebaseAuth.instance;
        if (auth.currentUser == null) await auth.signInAnonymously();
      }
      final result = await callFunction(
        'policyAlarms',
        data,
        timeout: const Duration(seconds: 30),
      );
      return Map<String, dynamic>.from(result! as Map);
    } on FunctionCallException catch (error) {
      // FCM refused this id: register again next time.
      if (error.code == 'invalid-argument') _fid = null;
      throw AlarmException(switch (error.code) {
        'invalid-argument' ||
        'resource-exhausted' ||
        'unauthenticated' => error.message ?? _offline,
        _ => _offline,
      });
    } catch (_) {
      throw const AlarmException(_offline);
    }
  }
}
