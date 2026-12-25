import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

Future<File> _file() async {
  final directory = await getApplicationSupportDirectory();
  return File(p.join(directory.path, 'map_layers.json'));
}

Future<String?> readMapLayerPrefs() async {
  final file = await _file();
  return await file.exists() ? file.readAsString() : null;
}

Future<void> writeMapLayerPrefs(String contents) async {
  final file = await _file();
  await file.parent.create(recursive: true);
  await file.writeAsString(contents, flush: true);
}
