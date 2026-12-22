import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/policy.dart';
import 'policy_repository.dart';

/// Reads the list that functions/src/catalog.ts publishes every day.
class FirestorePolicyRepository implements PolicyRepository {
  FirestorePolicyRepository({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;
  Future<List<Policy>>? _policies;

  /// Screens share one download; a failed one is not kept.
  @override
  Future<List<Policy>> getPolicies({bool refresh = false}) {
    final existing = _policies;
    if (existing != null && !refresh) return existing;
    final next = _load();
    _policies = next;
    next.then<void>(
      (_) {},
      onError: (Object _) {
        if (identical(_policies, next)) _policies = null;
      },
    );
    return next;
  }

  Future<List<Policy>> _load() async {
    final root = _firestore.collection('policyCatalog');
    final current = (await root.doc('current').get()).data();
    if (current == null) throw StateError('아직 동기화된 정책이 없습니다.');
    final chunkCount = current['chunkCount'] as int;
    final query = root
        .doc(current['version'] as String)
        .collection('chunks')
        .orderBy('index');

    // A published version never changes, so a complete cached copy is current
    // and costs no reads.
    QuerySnapshot<Map<String, dynamic>>? chunks;
    try {
      chunks = await query.get(const GetOptions(source: Source.cache));
    } on FirebaseException {
      // No usable cache (for example on the web): read from the server below.
    }
    if (chunks == null || chunks.docs.length != chunkCount) {
      chunks = await query.get(const GetOptions(source: Source.server));
    }
    if (chunks.docs.length != chunkCount) {
      throw StateError('정책 목록을 모두 받지 못했습니다.');
    }
    return List.unmodifiable([
      for (final chunk in chunks.docs)
        for (final policy in chunk.data()['policies'] as List)
          Policy.fromJson(Map<String, dynamic>.from(policy as Map)),
    ]);
  }
}
