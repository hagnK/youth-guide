import 'package:flutter/foundation.dart';

import '../models/public_review.dart';
import '../models/user_profile.dart';
import '../repositories/app_storage.dart';

export '../models/user_profile.dart';

class AppController extends ChangeNotifier {
  AppController({AppStorage? storage, DateTime Function()? now})
    : _storage = storage ?? SharedPreferencesAppStorage(),
      _now = now ?? DateTime.now {
    _lastDate = _dateOnly(_now());
  }

  final AppStorage _storage;
  final DateTime Function() _now;
  late DateTime _lastDate;
  UserProfile? _profile;
  Set<String> _savedPolicyIds = {};
  List<LocalReview> _reviews = [];
  List<LocalReview> _publicReviews = [];
  bool _isLoading = true;
  int _pendingWrites = 0;
  String? _storageError;
  String? _loadError;
  bool _hasLoaded = false;
  bool _loadInProgress = false;
  bool _disposed = false;
  Future<void> _writeQueue = Future<void>.value();

  UserProfile? get profile => _profile;
  Set<String> get savedPolicyIds => Set.unmodifiable(_savedPolicyIds);

  /// Private memos, kept only here.
  List<LocalReview> get reviews => List.unmodifiable(_reviews);

  /// Copies of the public reviews written here, newest first, so 내 후기 can
  /// list them. The server holds the real ones.
  List<LocalReview> get publicReviews => List.unmodifiable(_publicReviews);
  bool get isLoading => _isLoading;
  bool get isSaving => _pendingWrites > 0;
  String? get storageError => _storageError;
  String? get loadError => _loadError;
  bool get hasLoaded => _hasLoaded;
  DateTime get currentTime => _now();

  Future<void> load() async {
    if (_loadInProgress) return;
    _loadInProgress = true;
    _isLoading = true;
    _storageError = null;
    _loadError = null;
    _notify();
    try {
      await _writeQueue;
      final data = await _storage.read();
      final profile = data?['profile'];
      final loadedProfile = profile == null
          ? null
          : UserProfile.fromJson(
              Map<String, dynamic>.from(profile as Map),
              today: _now(),
            );
      final saved = (data?['savedPolicyIds'] as List? ?? []).cast<String>();
      List<LocalReview> reviewsIn(String key) => (data?[key] as List? ?? [])
          .map(
            (item) =>
                LocalReview.fromJson(Map<String, dynamic>.from(item as Map)),
          )
          .toList();
      final reviews = reviewsIn('reviews');
      final publicReviews = reviewsIn('publicReviews');
      _profile = loadedProfile;
      _savedPolicyIds = saved.toSet();
      _reviews = reviews;
      _publicReviews = publicReviews;
      _hasLoaded = true;
    } catch (_) {
      _storageError = '저장된 정보를 불러오지 못했어요. 다시 시도해 주세요.';
      _loadError = _storageError;
    } finally {
      _loadInProgress = false;
      _isLoading = false;
      _notify();
    }
  }

  Future<bool> saveProfile(UserProfile profile) {
    if (!profile.hasValidAgeOn(_now()) || !profile.hasRegion) {
      _storageError = '생년월일과 거주 지역을 확인해 주세요.';
      _notify();
      return Future.value(false);
    }
    if (!profile.hasValidAnnualIncome) {
      _storageError = '연간 소득은 만원 단위의 0 이상 정수로 입력해 주세요.';
      _notify();
      return Future.value(false);
    }
    return _persist(
      changes: () => {'profile': profile.toJson()},
      apply: () => _profile = profile,
    );
  }

  Future<bool> toggleSavedPolicy(String policyId) => _persist(
    changes: () {
      final ids = {..._savedPolicyIds};
      if (!ids.add(policyId)) ids.remove(policyId);
      return {'savedPolicyIds': ids.toList()};
    },
    apply: () {
      if (!_savedPolicyIds.add(policyId)) _savedPolicyIds.remove(policyId);
    },
  );

  Future<bool> addReview({
    required String policyId,
    required String policyName,
    required String body,
  }) {
    final trimmed = body.trim();
    if (trimmed.isEmpty || trimmed.length > 2000) {
      _storageError = '후기는 1~2,000자로 작성해 주세요.';
      _notify();
      return Future.value(false);
    }
    final createdAt = _now();
    final review = LocalReview(
      id: '${policyId}_${createdAt.microsecondsSinceEpoch}_${_reviews.length}',
      policyId: policyId,
      policyName: policyName,
      body: trimmed,
      createdAt: createdAt,
    );
    return _persist(
      changes: () => {
        'reviews': [review, ..._reviews].map((item) => item.toJson()).toList(),
      },
      apply: () => _reviews = [review, ..._reviews],
    );
  }

  Future<bool> updateReview({required String reviewId, required String body}) {
    final trimmed = body.trim();
    if (trimmed.isEmpty || trimmed.length > 2000) {
      _storageError = '후기는 1~2,000자로 작성해 주세요.';
      _notify();
      return Future.value(false);
    }
    if (!_reviews.any((review) => review.id == reviewId)) {
      _storageError = '수정할 후기를 찾지 못했어요.';
      _notify();
      return Future.value(false);
    }
    late List<LocalReview> updatedReviews;
    return _persist(
      changes: () {
        updatedReviews = [..._reviews];
        final index = updatedReviews.indexWhere(
          (review) => review.id == reviewId,
        );
        updatedReviews[index] = updatedReviews[index].copyWith(
          body: trimmed,
          updatedAt: _now(),
        );
        return {
          'reviews': updatedReviews.map((review) => review.toJson()).toList(),
        };
      },
      apply: () => _reviews = updatedReviews,
    );
  }

  Future<bool> deleteReview(String reviewId) {
    if (!_reviews.any((review) => review.id == reviewId)) {
      _storageError = '삭제할 후기를 찾지 못했어요.';
      _notify();
      return Future.value(false);
    }
    late List<LocalReview> updatedReviews;
    return _persist(
      changes: () {
        updatedReviews = _reviews
            .where((review) => review.id != reviewId)
            .toList();
        return {
          'reviews': updatedReviews.map((review) => review.toJson()).toList(),
        };
      },
      apply: () => _reviews = updatedReviews,
    );
  }

  /// Keeps or refreshes this device's copy of a public review it wrote.
  Future<bool> rememberPublicReview(
    PublicReview review, {
    required String policyName,
  }) {
    final copy = LocalReview(
      id: review.id,
      policyId: review.policyId,
      policyName: policyName,
      body: review.body,
      createdAt: review.createdAt,
      updatedAt: review.updatedAt,
      publicVersion: review.version,
    );
    late List<LocalReview> updated;
    return _persist(
      changes: () {
        final index = _publicReviews.indexWhere((item) => item.id == review.id);
        updated = index < 0
            ? [copy, ..._publicReviews]
            : ([..._publicReviews]..[index] = copy);
        return {'publicReviews': updated.map((item) => item.toJson()).toList()};
      },
      apply: () => _publicReviews = updated,
    );
  }

  /// Drops the copy once the public review is deleted.
  Future<bool> forgetPublicReview(String reviewId) {
    if (!_publicReviews.any((review) => review.id == reviewId)) {
      return Future.value(true);
    }
    late List<LocalReview> updated;
    return _persist(
      changes: () {
        updated = _publicReviews
            .where((review) => review.id != reviewId)
            .toList();
        return {'publicReviews': updated.map((item) => item.toJson()).toList()};
      },
      apply: () => _publicReviews = updated,
    );
  }

  /// 로그아웃: forgets everything kept on this device, even after a failed
  /// read. Public reviews stay on the server, editable with their PIN.
  Future<bool> logOut() => _persist(
    replacesAll: true,
    changes: () => {
      'profile': null,
      'savedPolicyIds': <String>[],
      'reviews': <Object>[],
      'publicReviews': <Object>[],
    },
    apply: () {
      _profile = null;
      _savedPolicyIds = {};
      _reviews = [];
      _publicReviews = [];
    },
  );

  /// Re-evaluate derived age after midnight or when the app resumes.
  void refreshDate() {
    final date = _dateOnly(_now());
    if (date == _lastDate) return;
    _lastDate = date;
    _notify();
  }

  static DateTime _dateOnly(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  Map<String, dynamic> _snapshot() => {
    'version': 3,
    'profile': _profile?.toJson(),
    'savedPolicyIds': _savedPolicyIds.toList(),
    'reviews': _reviews.map((review) => review.toJson()).toList(),
    'publicReviews': _publicReviews.map((review) => review.toJson()).toList(),
  };

  Future<bool> _persist({
    required Map<String, dynamic> Function() changes,
    required VoidCallback apply,
    bool replacesAll = false,
  }) async {
    // Never replace unread local data with an empty snapshot after a read
    // error, unless replacing all of it is the point.
    if (_isLoading || (!replacesAll && (!_hasLoaded || _loadError != null))) {
      _storageError = '저장된 정보를 먼저 불러와야 해요. 상단의 다시 시도를 눌러 주세요.';
      _notify();
      return false;
    }
    _pendingWrites++;
    _storageError = null;
    _notify();
    var succeeded = false;
    final operation = _writeQueue.then((_) async {
      try {
        await _storage.write({..._snapshot(), ...changes()});
        apply();
        if (replacesAll) {
          _hasLoaded = true;
          _loadError = null;
        }
        _storageError = null;
        succeeded = true;
      } catch (_) {
        _storageError = '기기에 저장하지 못했어요. 입력을 확인하고 다시 시도해 주세요.';
      } finally {
        _pendingWrites--;
        _notify();
      }
    });
    _writeQueue = operation;
    await operation;
    return succeeded;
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
