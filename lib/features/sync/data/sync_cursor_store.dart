import 'package:shared_preferences/shared_preferences.dart';

final class SyncCursorStore {
  SyncCursorStore({Future<SharedPreferences> Function()? preferences})
    : _preferences = preferences ?? SharedPreferences.getInstance;

  static const _key = 'sync_server_cursor_v1';
  final Future<SharedPreferences> Function() _preferences;

  String _storageKey(String? scope) =>
      (scope == null || scope.isEmpty) ? _key : '${_key}_$scope';

  Future<int> read({String? scope}) async =>
      (await _preferences()).getInt(_storageKey(scope)) ?? 0;

  Future<void> write(int cursor, {String? scope}) async {
    if (cursor < 0) throw ArgumentError.value(cursor, 'cursor');
    final ok = await (await _preferences()).setInt(_storageKey(scope), cursor);
    if (!ok) throw StateError('Unable to persist sync cursor');
  }

  Future<void> clear({String? scope}) async =>
      (await _preferences()).remove(_storageKey(scope));
}
