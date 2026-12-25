// Web keeps the switches for the session only.
String? _memory;

Future<String?> readMapLayerPrefs() async => _memory;

Future<void> writeMapLayerPrefs(String contents) async => _memory = contents;
