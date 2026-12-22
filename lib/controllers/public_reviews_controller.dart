import 'package:flutter/foundation.dart';

import '../repositories/review_repository.dart';

/// The public reviews of one policy, as the detail screen shows them.
class PublicReviewsController extends ChangeNotifier {
  PublicReviewsController({required this.repository, required this.policyId});

  static const _loadFailed = '공개 후기를 불러오지 못했어요.';

  final ReviewRepository repository;
  final String policyId;

  List<PublicReview> _reviews = const [];
  String? _nextCursor;
  bool _isLoading = false;
  bool _isLoadingMore = false;
  bool _hasLoaded = false;
  String? _error;
  int _generation = 0;
  bool _disposed = false;

  bool get isAvailable => repository.isAvailable;
  List<PublicReview> get reviews => _reviews;
  bool get hasMore => _nextCursor != null;
  bool get isLoading => _isLoading;
  bool get isLoadingMore => _isLoadingMore;
  bool get hasLoaded => _hasLoaded;
  String? get error => _error;

  /// Loads the newest page again. A load still running is ignored when done.
  Future<void> load() async {
    if (!isAvailable) return;
    final generation = ++_generation;
    _isLoading = true;
    _error = null;
    _notify();
    try {
      final page = await repository.list(policyId);
      if (generation != _generation) return;
      _reviews = page.reviews;
      _nextCursor = page.nextCursor;
      _hasLoaded = true;
    } catch (_) {
      // Reading has no failure the user can act on beyond trying again.
      if (generation == _generation) _error = _loadFailed;
    } finally {
      if (generation == _generation) {
        _isLoading = false;
        _notify();
      }
    }
  }

  Future<void> loadMore() async {
    final cursor = _nextCursor;
    if (cursor == null || _isLoading || _isLoadingMore) return;
    final generation = _generation;
    _isLoadingMore = true;
    _error = null;
    _notify();
    try {
      final page = await repository.list(policyId, after: cursor);
      if (generation != _generation) return;
      final shown = {for (final review in _reviews) review.id};
      _reviews = [
        ..._reviews,
        ...page.reviews.where((review) => !shown.contains(review.id)),
      ];
      _nextCursor = page.nextCursor;
    } catch (_) {
      // Reading has no failure the user can act on beyond trying again.
      if (generation == _generation) _error = _loadFailed;
    } finally {
      _isLoadingMore = false;
      _notify();
    }
  }

  /// Posts a review and shows it first. When the same id is refused, an
  /// earlier try reached the server after all, and that review is returned.
  Future<PublicReview> create({
    required String id,
    required String body,
    required String pin,
  }) async {
    try {
      final review = await repository.create(
        id: id,
        policyId: policyId,
        body: body,
        pin: pin,
      );
      _reviews = [review, ..._reviews.where((item) => item.id != review.id)];
      _hasLoaded = true;
      _notify();
      return review;
    } on ReviewException catch (error) {
      if (error.failure != ReviewFailure.changed) rethrow;
      await load();
      for (final review in _reviews) {
        if (review.id == id) return review;
      }
      rethrow;
    }
  }

  Future<PublicReview> update(
    PublicReview review, {
    required String body,
    required String pin,
  }) async {
    try {
      final updated = await repository.update(review, body: body, pin: pin);
      _reviews = [
        for (final item in _reviews) item.id == updated.id ? updated : item,
      ];
      _notify();
      return updated;
    } on ReviewException catch (error) {
      _afterStale(error, review.id);
      rethrow;
    }
  }

  /// A review that is already gone counts as deleted.
  Future<void> delete(PublicReview review, {required String pin}) async {
    try {
      await repository.delete(review, pin: pin);
    } on ReviewException catch (error) {
      if (error.failure != ReviewFailure.gone) {
        _afterStale(error, review.id);
        rethrow;
      }
    }
    _reviews = _reviews.where((item) => item.id != review.id).toList();
    _notify();
  }

  /// A deleted review leaves the list; a changed one is read again.
  void _afterStale(ReviewException error, String reviewId) {
    switch (error.failure) {
      case ReviewFailure.gone:
        _reviews = _reviews.where((item) => item.id != reviewId).toList();
        _notify();
      case ReviewFailure.changed:
        load();
      default:
        break;
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
