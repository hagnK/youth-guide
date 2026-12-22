/// A review anyone can read. Only the PIN chosen when writing it can change
/// it, and the server never sends the PIN or its hash.
class PublicReview {
  const PublicReview({
    required this.id,
    required this.policyId,
    required this.body,
    required this.createdAt,
    required this.version,
    this.updatedAt,
  });

  factory PublicReview.fromJson(Map<String, dynamic> json) => PublicReview(
    id: json['id'] as String,
    policyId: json['policyId'] as String,
    body: json['body'] as String,
    createdAt: DateTime.parse(json['createdAt'] as String).toLocal(),
    updatedAt: switch (json['updatedAt']) {
      final String value => DateTime.parse(value).toLocal(),
      _ => null,
    },
    version: (json['version'] as num).toInt(),
  );

  final String id;
  final String policyId;
  final String body;
  final DateTime createdAt;
  final DateTime? updatedAt;

  /// Goes up with every edit. An edit or delete names the version it saw, so
  /// a review changed in the meantime is never overwritten.
  final int version;

  bool get isEdited => updatedAt != null;
}

/// Newest first. [nextCursor] is null on the last page.
class PublicReviewPage {
  const PublicReviewPage(this.reviews, {this.nextCursor});

  final List<PublicReview> reviews;
  final String? nextCursor;
}
