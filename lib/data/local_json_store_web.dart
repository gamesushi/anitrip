import 'package:web/web.dart' as web;

import 'local_json_store.dart';

LocalJsonStore createStore(String name) => _WebStore('anitrip.$name');

class _WebStore implements LocalJsonStore {
  _WebStore(this.key);
  final String key;
  @override
  Future<String?> read() async => web.window.localStorage.getItem(key);
  @override
  Future<void> write(String contents) async =>
      web.window.localStorage.setItem(key, contents);
  @override
  Future<void> delete() async => web.window.localStorage.removeItem(key);
}
