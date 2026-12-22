import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

abstract interface class AppStorage {
  Future<Map<String, dynamic>?> read();
  Future<void> write(Map<String, dynamic> value);
}

/// A single snapshot prevents partial profile/bookmark/review writes.
/// On the web it lives in the browser's localStorage, so it survives a
/// refresh and later visits, like the app's storage on a phone.
class SharedPreferencesAppStorage implements AppStorage {
  static const storageKey = 'youth_guide.local_state.v1';

  @override
  Future<Map<String, dynamic>?> read() async {
    final preferences = await SharedPreferences.getInstance();
    final raw = preferences.getString(storageKey);
    if (raw == null) return null;
    return jsonDecode(raw) as Map<String, dynamic>;
  }

  @override
  Future<void> write(Map<String, dynamic> value) async {
    final preferences = await SharedPreferences.getInstance();
    final saved = await preferences.setString(storageKey, jsonEncode(value));
    if (!saved) throw StateError('기기에 정보를 저장하지 못했습니다.');
  }
}

/// Memory only, for tests and development previews. A new instance starts
/// empty, while reads from the same instance retain changes.
class MemoryAppStorage implements AppStorage {
  MemoryAppStorage([Map<String, dynamic>? initialValue])
    : _value = initialValue;

  Map<String, dynamic>? _value;

  @override
  Future<Map<String, dynamic>?> read() async => _copy(_value);

  @override
  Future<void> write(Map<String, dynamic> value) async {
    _value = _copy(value);
  }

  Map<String, dynamic>? _copy(Map<String, dynamic>? value) => value == null
      ? null
      : jsonDecode(jsonEncode(value)) as Map<String, dynamic>;
}
