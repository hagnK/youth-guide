import '../models/policy.dart';

abstract interface class PolicyRepository {
  /// [refresh] skips any list already held in memory.
  Future<List<Policy>> getPolicies({bool refresh = false});
}
