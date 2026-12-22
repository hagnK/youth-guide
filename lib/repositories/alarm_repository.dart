/// Whether this browser or device may show alarms.
enum AlarmPermission {
  granted,
  denied,

  /// Not asked yet.
  undecided,

  /// Push does not work here: no server, an older browser, or an iPhone
  /// browser outside the home screen.
  unsupported,
}

/// One alarm the server sent, as 알림함 lists it.
class AlarmInboxItem {
  const AlarmInboxItem({
    required this.id,
    required this.policyId,
    required this.policyName,
    required this.title,
    required this.body,
    required this.sentAt,
  });

  factory AlarmInboxItem.fromJson(Map<String, dynamic> json) => AlarmInboxItem(
    id: json['id'] as String,
    policyId: json['policyId'] as String,
    policyName: json['policyName'] as String? ?? '',
    title: json['title'] as String? ?? '',
    body: json['body'] as String? ?? '',
    sentAt: DateTime.parse(json['sentAt'] as String).toLocal(),
  );

  final String id;
  final String policyId;
  final String policyName;
  final String title;
  final String body;
  final DateTime sentAt;
}

/// What the server keeps for this app installation.
class AlarmStatus {
  const AlarmStatus({this.policyIds = const {}, this.inbox = const []});

  final Set<String> policyIds;

  /// The last 30 days, newest first.
  final List<AlarmInboxItem> inbox;
}

/// An alarm that arrived while the app was open. The browser shows nothing
/// then, so the app does.
class AlarmNotice {
  const AlarmNotice({required this.title, required this.body, this.policyId});

  final String title;
  final String body;
  final String? policyId;
}

class AlarmException implements Exception {
  const AlarmException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Schedule alarms for single policies: 모집 시작, 마감 3일 전 and 마감 당일.
abstract interface class AlarmRepository {
  /// False with example data, where no server sends alarms.
  bool get hasServer;

  Future<bool> isSupported();

  Future<AlarmPermission> permission();

  /// Shows the browser's own question. Call it only right after a tap.
  Future<AlarmPermission> requestPermission();

  /// What the server keeps for this installation. Needs permission.
  Future<AlarmStatus> load();

  /// Returns the policies with alarms after the change.
  Future<Set<String>> setPolicy(String policyId, {required bool enabled});

  /// Turns every alarm off, and the server forgets this installation.
  Future<void> clear();

  Stream<AlarmNotice> get notices;
}

/// Used with example data, where there is no server to send alarms.
class UnsupportedAlarmRepository implements AlarmRepository {
  const UnsupportedAlarmRepository();

  @override
  bool get hasServer => false;

  @override
  Future<bool> isSupported() async => false;

  @override
  Future<AlarmPermission> permission() async => AlarmPermission.unsupported;

  @override
  Future<AlarmPermission> requestPermission() async =>
      AlarmPermission.unsupported;

  @override
  Future<AlarmStatus> load() async => const AlarmStatus();

  @override
  Future<Set<String>> setPolicy(String policyId, {required bool enabled}) =>
      throw const AlarmException('이 환경에서는 알림을 받을 수 없어요.');

  @override
  Future<void> clear() async {}

  @override
  Stream<AlarmNotice> get notices => const Stream.empty();
}
