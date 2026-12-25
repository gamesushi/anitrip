import 'local_json_store_stub.dart'
    if (dart.library.io) 'local_json_store_io.dart'
    if (dart.library.js_interop) 'local_json_store_web.dart'
    as impl;

/// A named JSON document kept on this device (a file in the app's support
/// folder; localStorage on the web). Replaced in tests.
abstract interface class LocalJsonStore {
  Future<String?> read();
  Future<void> write(String contents);
  Future<void> delete();
}

/// The default store for [name] (`<name>.json`).
LocalJsonStore localJsonStore(String name) => impl.createStore(name);

/// In-memory store for tests.
class MemoryJsonStore implements LocalJsonStore {
  MemoryJsonStore([this.value]);
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String contents) async => value = contents;
  @override
  Future<void> delete() async => value = null;
}
