import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

// Keep in step with setGlobalOptions in functions/src/index.ts.
const _region = 'asia-northeast3';

/// A callable Cloud Function refused the call. [code] is the callable error
/// code, such as `invalid-argument`; [message] is the server's own, if any.
class FunctionCallException implements Exception {
  const FunctionCallException(this.code, [this.message]);

  final String code;
  final String? message;

  @override
  String toString() => 'FunctionCallException($code, $message)';
}

/// Calls one of this app's callable Cloud Functions and returns its result.
/// Sign in first where the function needs an account.
///
/// On the web the call goes straight to the function in the callable
/// protocol. There the Functions SDK fetches an FCM token for every call once
/// notifications are allowed, and that token replaces the browser's FCM
/// registration by installation id (FID), which the alarm sender targets.
Future<Object?> callFunction(
  String name,
  Object? data, {
  required Duration timeout,
}) async {
  if (!kIsWeb) {
    try {
      final result = await FirebaseFunctions.instanceFor(region: _region)
          .httpsCallable(name, options: HttpsCallableOptions(timeout: timeout))
          .call<Object?>(data);
      return result.data;
    } on FirebaseFunctionsException catch (error) {
      throw FunctionCallException(error.code, error.message);
    }
  }
  final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
  final host =
      '$_region-${Firebase.app().options.projectId}.cloudfunctions.net';
  final reply = await http
      .post(
        Uri.https(host, '/$name'),
        headers: {
          'Content-Type': 'application/json',
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode({'data': data}),
      )
      .timeout(timeout);
  return callableResult(reply.statusCode, utf8.decode(reply.bodyBytes));
}

/// The result in a callable function's reply, or its error as a
/// [FunctionCallException].
@visibleForTesting
Object? callableResult(int status, String body) {
  Object? json;
  try {
    json = jsonDecode(body);
  } on FormatException {
    json = null;
  }
  if (status == 200 && json is Map && json.containsKey('result')) {
    return json['result'];
  }
  final error = json is Map ? json['error'] : null;
  final code = error is Map ? error['status'] : null;
  final message = error is Map ? error['message'] : null;
  throw FunctionCallException(
    code is String ? code.toLowerCase().replaceAll('_', '-') : _codeOf(status),
    message is String ? message : null,
  );
}

/// The callable error code for an HTTP status without an error body.
String _codeOf(int status) => switch (status) {
  200 => 'internal',
  400 => 'invalid-argument',
  401 => 'unauthenticated',
  403 => 'permission-denied',
  404 => 'not-found',
  409 => 'aborted',
  429 => 'resource-exhausted',
  499 => 'cancelled',
  500 => 'internal',
  501 => 'unimplemented',
  503 => 'unavailable',
  504 => 'deadline-exceeded',
  _ => 'unknown',
};
