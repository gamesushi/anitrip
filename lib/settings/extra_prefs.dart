import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../data/local_json_store.dart';
import '../data/valhalla_service_config.dart';

/// Small settings kept outside the main settings table, so adding them
/// needs no database migration. Unknown or damaged values fall back to
/// their defaults one by one.
class ExtraPrefs extends ChangeNotifier {
  ExtraPrefs({LocalJsonStore? store})
    : _store = store ?? localJsonStore('extra_prefs');

  static final instance = ExtraPrefs();

  final LocalJsonStore _store;
  Future<void>? _loading;
  Future<void> _writing = Future.value();

  /// Index into `CompositionGuideMode.values` (0 = off).
  int compositionGuide = 0;

  /// Index into `PhotoLocationStrategy.values` (0 = ask on first capture).
  int photoLocationStrategy = 0;

  /// Walking-route service; empty means [defaultValhallaBaseUrl].
  String valhallaBaseUrl = '';

  String get valhallaUrlOrDefault => normalizeValhallaBaseUrl(valhallaBaseUrl);

  Future<void> ensureLoaded() => _loading ??= () async {
    try {
      final raw = await _store.read();
      if (raw != null && raw.isNotEmpty) {
        final json = jsonDecode(raw);
        if (json is Map) {
          final guide = json['compositionGuide'];
          if (guide is int && guide >= 0) compositionGuide = guide;
          final location = json['photoLocationStrategy'];
          if (location is int && location >= 0) {
            photoLocationStrategy = location;
          }
          final url = json['valhallaBaseUrl'];
          if (url is String) valhallaBaseUrl = url;
        }
      }
    } catch (error) {
      debugPrint('Extra prefs could not be read: $error');
    }
    notifyListeners();
  }();

  Future<void> setCompositionGuide(int value) {
    compositionGuide = value;
    return _changed();
  }

  Future<void> setPhotoLocationStrategy(int value) {
    photoLocationStrategy = value;
    return _changed();
  }

  /// Stores [value] trimmed; an empty value means the default service.
  Future<void> setValhallaBaseUrl(String value) {
    valhallaBaseUrl = value.trim();
    return _changed();
  }

  Future<void> _changed() {
    notifyListeners();
    final contents = jsonEncode({
      'compositionGuide': compositionGuide,
      'valhallaBaseUrl': valhallaBaseUrl,
      'photoLocationStrategy': photoLocationStrategy,
    });
    final next = _writing.then((_) => _store.write(contents));
    _writing = next.catchError((Object error) {
      debugPrint('Extra prefs could not be saved: $error');
    });
    return _writing;
  }
}
