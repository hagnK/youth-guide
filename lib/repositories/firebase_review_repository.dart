import 'package:firebase_auth/firebase_auth.dart';

import 'function_call.dart';
import 'review_repository.dart';

/// Public reviews through the policyReviews Cloud Function. Firestore rules
/// keep the collection closed, so a PIN hash never reaches a browser.
class FirebaseReviewRepository implements ReviewRepository {
  const FirebaseReviewRepository();

  static const _offline = '연결이 원활하지 않아요. 잠시 후 다시 시도해 주세요.';

  @override
  bool get isAvailable => true;

  @override
  Future<PublicReviewPage> list(String policyId, {String? after}) async {
    final data = await _call({
      'action': 'list',
      'policyId': policyId,
      'after': ?after,
    });
    return _parse(
      () => PublicReviewPage([
        for (final item in data['reviews'] as List)
          PublicReview.fromJson(Map<String, dynamic>.from(item as Map)),
      ], nextCursor: data['nextCursor'] as String?),
    );
  }

  @override
  Future<PublicReview> create({
    required String id,
    required String policyId,
    required String body,
    required String pin,
  }) async {
    final data = await _call({
      'action': 'create',
      'id': id,
      'policyId': policyId,
      'body': body,
      'pin': pin,
    }, signIn: true);
    return _review(data);
  }

  @override
  Future<PublicReview> update(
    PublicReview review, {
    required String body,
    required String pin,
  }) async {
    final data = await _call({
      'action': 'update',
      'id': review.id,
      'body': body,
      'pin': pin,
      'version': review.version,
    });
    return _review(data);
  }

  @override
  Future<void> delete(PublicReview review, {required String pin}) => _call({
    'action': 'delete',
    'id': review.id,
    'pin': pin,
    'version': review.version,
  });

  PublicReview _review(Map<String, dynamic> data) => _parse(
    () =>
        PublicReview.fromJson(Map<String, dynamic>.from(data['review'] as Map)),
  );

  static T _parse<T>(T Function() read) {
    try {
      return read();
    } catch (_) {
      throw const ReviewException(ReviewFailure.unavailable, _offline);
    }
  }

  /// Errors the server explains keep its message; others say to retry.
  Future<Map<String, dynamic>> _call(
    Map<String, Object?> data, {
    bool signIn = false,
  }) async {
    try {
      if (signIn) {
        // An anonymous account, used only for the daily writing limit.
        final auth = FirebaseAuth.instance;
        if (auth.currentUser == null) await auth.signInAnonymously();
      }
      final result = await callFunction(
        'policyReviews',
        data,
        timeout: const Duration(seconds: 30),
      );
      return Map<String, dynamic>.from(result! as Map);
    } on FunctionCallException catch (error) {
      final failure = switch (error.code) {
        'permission-denied' => ReviewFailure.wrongPin,
        'resource-exhausted' => ReviewFailure.limited,
        'not-found' => ReviewFailure.gone,
        'aborted' || 'already-exists' => ReviewFailure.changed,
        'invalid-argument' || 'unauthenticated' => ReviewFailure.rejected,
        _ => ReviewFailure.unavailable,
      };
      final message = error.message;
      throw ReviewException(
        failure,
        failure == ReviewFailure.unavailable || message == null
            ? _offline
            : message,
      );
    } on ReviewException {
      rethrow;
    } catch (_) {
      throw const ReviewException(ReviewFailure.unavailable, _offline);
    }
  }
}
