import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../account/account_controller.dart';
import '../account/supabase_api.dart';
import '../data/local_json_store.dart';
import 'photo_bytes_stub.dart'
    if (dart.library.io) 'photo_bytes_io.dart'
    as photo_bytes;

enum SubmissionStatus {
  /// Saved here; sent when the user is signed in and online.
  queued,
  sent,

  /// Reviewed on the server.
  approved,
  rejected,
}

/// A new pilgrimage spot the user proposes.
@immutable
class Submission {
  const Submission({
    required this.id,
    required this.name,
    required this.workTitle,
    required this.position,
    required this.createdAt,
    this.bangumiId,
    this.episode,
    this.note,
    this.photoPath,
    this.status = SubmissionStatus.queued,
    this.remoteId,
    this.error,
  });

  final String id;
  final String name;
  final String workTitle;
  final int? bangumiId;
  final LatLng position;
  final String? episode;
  final String? note;

  /// A photo of the place, copied into the app's files.
  final String? photoPath;
  final DateTime createdAt;
  final SubmissionStatus status;
  final String? remoteId;

  /// Why the last send failed, shown to the user.
  final String? error;

  Submission copyWith({
    SubmissionStatus? status,
    String? remoteId,
    String? error,
    bool clearError = false,
  }) => Submission(
    id: id,
    name: name,
    workTitle: workTitle,
    bangumiId: bangumiId,
    position: position,
    episode: episode,
    note: note,
    photoPath: photoPath,
    createdAt: createdAt,
    status: status ?? this.status,
    remoteId: remoteId ?? this.remoteId,
    error: clearError ? null : (error ?? this.error),
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'workTitle': workTitle,
    'bangumiId': bangumiId,
    'lat': position.latitude,
    'lng': position.longitude,
    'episode': episode,
    'note': note,
    'photoPath': photoPath,
    'createdAt': createdAt.toIso8601String(),
    'status': status.name,
    'remoteId': remoteId,
    'error': error,
  };

  static Submission? tryParse(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final lat = json['lat'];
    final lng = json['lng'];
    if (id is! String || lat is! num || lng is! num) return null;
    return Submission(
      id: id,
      name: '${json['name'] ?? ''}',
      workTitle: '${json['workTitle'] ?? ''}',
      bangumiId: json['bangumiId'] is int ? json['bangumiId'] as int : null,
      position: LatLng(lat.toDouble(), lng.toDouble()),
      episode: json['episode'] as String?,
      note: json['note'] as String?,
      photoPath: json['photoPath'] as String?,
      createdAt: DateTime.tryParse('${json['createdAt']}') ?? DateTime(2000),
      status: SubmissionStatus.values.firstWhere(
        (s) => s.name == json['status'],
        orElse: () => SubmissionStatus.queued,
      ),
      remoteId: json['remoteId'] as String?,
      error: json['error'] as String?,
    );
  }

  /// The row sent to the server's `submissions` table.
  Map<String, Object?> toRow({String? photoObject}) => {
    'name': name,
    'work_title': workTitle,
    'bangumi_id': bangumiId,
    'lat': position.latitude,
    'lng': position.longitude,
    'episode': episode,
    'note': note,
    'photo_path': photoObject,
    'client_id': id,
  };
}

String newSubmissionId() {
  final random = math.Random.secure();
  final suffix = List.generate(
    6,
    (_) => random.nextInt(36).toRadixString(36),
  ).join();
  return '${DateTime.now().millisecondsSinceEpoch}-$suffix';
}

typedef PhotoBytesReader = Future<Uint8List?> Function(String path);

/// The user's submissions, kept on this device and sent when possible.
class SubmissionStore extends ChangeNotifier {
  SubmissionStore({
    LocalJsonStore? store,
    AccountController? account,
    PhotoBytesReader? readPhoto,
  }) : _store = store ?? localJsonStore('submissions'),
       _account = account ?? AccountController.instance,
       _readPhoto = readPhoto ?? photo_bytes.readPhotoBytes;

  static final instance = SubmissionStore();

  final LocalJsonStore _store;
  final AccountController _account;
  final PhotoBytesReader? _readPhoto;
  final List<Submission> _items = [];
  Future<void>? _loading;
  bool _sending = false;

  List<Submission> get items => List.unmodifiable(_items);
  bool get sending => _sending;
  int get pending =>
      _items.where((s) => s.status == SubmissionStatus.queued).length;

  Future<void> ensureLoaded() => _loading ??= () async {
    try {
      final raw = await _store.read();
      if (raw != null && raw.isNotEmpty) {
        for (final entry in (jsonDecode(raw) as List? ?? const [])) {
          final item = Submission.tryParse(entry);
          if (item != null) _items.add(item);
        }
      }
    } catch (error) {
      debugPrint('Submissions could not be read: $error');
    }
    notifyListeners();
  }();

  Future<void> add(Submission submission) async {
    await ensureLoaded();
    _items.insert(0, submission);
    await _save();
  }

  Future<void> remove(String id) async {
    await ensureLoaded();
    _items.removeWhere((s) => s.id == id);
    await _save();
  }

  /// Sends every queued submission. Returns how many were sent. Stops at the
  /// first offline error; a refused one keeps its error and stays queued.
  Future<int> sendQueued() async {
    await ensureLoaded();
    if (_sending || !_account.isConfigured || !_account.isSignedIn) return 0;
    _sending = true;
    notifyListeners();
    var sent = 0;
    try {
      final tokens = await _account.validTokens();
      for (var i = 0; i < _items.length; i++) {
        final item = _items[i];
        if (item.status != SubmissionStatus.queued) continue;
        try {
          String? photoObject;
          final photo = item.photoPath;
          final reader = _readPhoto;
          if (photo != null && reader != null) {
            final bytes = await reader(photo);
            if (bytes != null) {
              photoObject = await _account.api.uploadSubmissionPhoto(
                tokens,
                name: '${item.id}.jpg',
                bytes: bytes,
              );
            }
          }
          final remoteId = await _account.api.insertSubmission(
            tokens,
            item.toRow(photoObject: photoObject),
          );
          _items[i] = item.copyWith(
            status: SubmissionStatus.sent,
            remoteId: remoteId,
            clearError: true,
          );
          sent++;
        } on BackendException catch (error) {
          _items[i] = item.copyWith(error: error.message);
          if (error.offline || error.unauthorized) break;
        }
      }
    } on BackendException {
      // Not signed in any more; everything stays queued.
    } finally {
      _sending = false;
      await _save();
    }
    return sent;
  }

  /// Reads the review result of sent submissions from the server.
  Future<void> refreshStatuses() async {
    await ensureLoaded();
    if (!_account.isSignedIn) return;
    try {
      final tokens = await _account.validTokens();
      final statuses = await _account.api.submissionStatuses(tokens);
      for (var i = 0; i < _items.length; i++) {
        final remote = statuses[_items[i].remoteId];
        final status = switch (remote) {
          'approved' => SubmissionStatus.approved,
          'rejected' => SubmissionStatus.rejected,
          _ => null,
        };
        if (status != null) _items[i] = _items[i].copyWith(status: status);
      }
      await _save();
    } on BackendException {
      // Shown as they were.
    }
  }

  Future<void> _save() async {
    notifyListeners();
    await _store.write(jsonEncode([for (final s in _items) s.toJson()]));
  }
}
