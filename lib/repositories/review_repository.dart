import 'dart:math';

import '../models/public_review.dart';

export '../models/public_review.dart';

/// Why a public review request failed. Each has a message for the user.
enum ReviewFailure {
  /// The PIN does not match.
  wrongPin,

  /// Locked after five wrong PINs, or the daily writing limit was reached.
  limited,

  /// The review was deleted.
  gone,

  /// The review changed since it was read, or its id is taken.
  changed,

  /// The request itself was refused, such as text that is too short.
  rejected,

  /// No connection or a server problem; trying again later may work.
  unavailable,
}

class ReviewException implements Exception {
  const ReviewException(this.failure, this.message);

  final ReviewFailure failure;
  final String message;

  @override
  String toString() => message;
}

/// Public reviews, shared by everyone who uses the app.
abstract interface class ReviewRepository {
  /// False when the app runs without its server, with example data.
  bool get isAvailable;

  Future<PublicReviewPage> list(String policyId, {String? after});

  /// [id] is chosen by the app before sending, so a retried request cannot
  /// post the same review twice.
  Future<PublicReview> create({
    required String id,
    required String policyId,
    required String body,
    required String pin,
  });

  Future<PublicReview> update(
    PublicReview review, {
    required String body,
    required String pin,
  });

  Future<void> delete(PublicReview review, {required String pin});
}

/// A new review id: 20 random letters and digits.
String newReviewId([Random? random]) {
  const letters =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
  final source = random ?? Random.secure();
  return String.fromCharCodes(
    List.generate(20, (_) => letters.codeUnitAt(source.nextInt(62))),
  );
}

/// Used with example data: nothing is shared, so only private memos exist.
class UnavailableReviewRepository implements ReviewRepository {
  const UnavailableReviewRepository();

  static const _message = '공개 후기는 서버에 연결된 앱에서 쓸 수 있어요.';

  @override
  bool get isAvailable => false;

  @override
  Future<PublicReviewPage> list(String policyId, {String? after}) async =>
      const PublicReviewPage([]);

  @override
  Future<PublicReview> create({
    required String id,
    required String policyId,
    required String body,
    required String pin,
  }) => throw const ReviewException(ReviewFailure.unavailable, _message);

  @override
  Future<PublicReview> update(
    PublicReview review, {
    required String body,
    required String pin,
  }) => throw const ReviewException(ReviewFailure.unavailable, _message);

  @override
  Future<void> delete(PublicReview review, {required String pin}) =>
      throw const ReviewException(ReviewFailure.unavailable, _message);
}
