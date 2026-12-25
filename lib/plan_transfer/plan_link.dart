import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../data/public_http.dart';
import 'plan_package.dart' show seichiPlanFileExtension;

// Link parsing and GitHub release handling ported from MiriaGo (MIT).

/// Why a link could not be used. The screen turns each into a message.
enum PlanLinkError {
  empty,
  invalid,
  notHttps,
  notPublic,
  notFound,
  refused,
  httpError,
  releaseNotFound,
  rateLimited,
  releaseUnreadable,
  noPlanFiles,
  tooLarge,
  network,
  notAPlan,
  unavailable,
}

class PlanLinkException implements Exception {
  const PlanLinkException(this.error, {this.statusCode});

  final PlanLinkError error;
  final int? statusCode;

  @override
  String toString() => 'PlanLinkException($error, $statusCode)';
}

/// What a pasted link points at.
sealed class PlanLink {
  const PlanLink();

  /// Reads [input] as a link to a plan file or a GitHub release. Accepts a
  /// missing scheme ("github.com/…"); refuses anything but public HTTPS.
  static PlanLink parse(String input) {
    var text = input.trim();
    if (text.isEmpty) throw const PlanLinkException(PlanLinkError.empty);
    if (!text.contains('://')) text = 'https://$text';
    final Uri uri;
    try {
      uri = Uri.parse(text);
    } on FormatException {
      throw const PlanLinkException(PlanLinkError.invalid);
    }
    if (uri.scheme != 'https') {
      throw const PlanLinkException(PlanLinkError.notHttps);
    }
    if (uri.host.isEmpty || uri.userInfo.isNotEmpty) {
      throw const PlanLinkException(PlanLinkError.invalid);
    }
    if (!isPublicWebUri(uri)) {
      throw const PlanLinkException(PlanLinkError.notPublic);
    }
    final host = uri.host.toLowerCase();
    if (host == 'github.com' || host == 'www.github.com') {
      return _parseGitHub(uri) ?? PlanFileLink(uri);
    }
    return PlanFileLink(uri);
  }

  static PlanLink? _parseGitHub(Uri uri) {
    final segments = [
      for (final segment in uri.pathSegments)
        if (segment.isNotEmpty) segment,
    ];
    if (segments.length < 2) return null;
    final owner = segments[0];
    final repo = segments[1].endsWith('.git')
        ? segments[1].substring(0, segments[1].length - 4)
        : segments[1];
    final rest = segments.sublist(2);
    // .../releases/download/<tag>/<file> and .../releases/latest/download/<file>.
    if ((rest.length >= 4 && rest[0] == 'releases' && rest[1] == 'download') ||
        (rest.length >= 4 &&
            rest[0] == 'releases' &&
            rest[1] == 'latest' &&
            rest[2] == 'download')) {
      return PlanFileLink(uri);
    }
    if (rest.length >= 3 && rest[0] == 'raw') return PlanFileLink(uri);
    // A blob page is HTML; fetch the raw file instead.
    if (rest.length >= 3 && rest[0] == 'blob') {
      return PlanFileLink(
        Uri.https(
          'raw.githubusercontent.com',
          [owner, repo, ...rest.sublist(1)].join('/'),
        ),
      );
    }
    if (rest.length >= 3 && rest[0] == 'releases' && rest[1] == 'tag') {
      return GitHubReleaseLink(
        owner: owner,
        repo: repo,
        tag: rest.sublist(2).join('/'),
      );
    }
    // The repository, its release list or "latest": the newest release.
    return GitHubReleaseLink(owner: owner, repo: repo);
  }
}

/// A file to download as is.
class PlanFileLink extends PlanLink {
  const PlanFileLink(this.uri);

  final Uri uri;

  String get fileName {
    final segments = uri.pathSegments.where((s) => s.isNotEmpty);
    return segments.isEmpty ? uri.host : Uri.decodeComponent(segments.last);
  }
}

/// A GitHub release whose plan files are listed through the GitHub API.
class GitHubReleaseLink extends PlanLink {
  const GitHubReleaseLink({required this.owner, required this.repo, this.tag});

  final String owner;
  final String repo;

  /// Null for the latest release.
  final String? tag;

  Uri get apiUri => Uri(
    scheme: 'https',
    host: 'api.github.com',
    pathSegments: [
      'repos',
      owner,
      repo,
      'releases',
      ...tag == null ? ['latest'] : ['tags', tag!],
    ],
  );

  String get label => tag == null ? '$owner/$repo' : '$owner/$repo $tag';
}

/// A downloadable file of a GitHub release.
@immutable
class GitHubReleaseAsset {
  const GitHubReleaseAsset({
    required this.name,
    required this.size,
    required this.downloadUri,
  });

  final String name;
  final int size;
  final Uri downloadUri;

  bool get isPlan => name.toLowerCase().endsWith('.$seichiPlanFileExtension');
}

/// The release name and its plan-like files (.sjhplan first, then .zip).
({String releaseName, List<GitHubReleaseAsset> assets}) parseGitHubRelease(
  String body,
) {
  final Object? json;
  try {
    json = jsonDecode(body);
  } on FormatException {
    throw const PlanLinkException(PlanLinkError.releaseUnreadable);
  }
  if (json is! Map) {
    throw const PlanLinkException(PlanLinkError.releaseUnreadable);
  }
  final name = json['name'];
  final tag = json['tag_name'];
  final assets = <GitHubReleaseAsset>[];
  final rawAssets = json['assets'];
  if (rawAssets is List) {
    for (final asset in rawAssets) {
      if (asset is! Map) continue;
      final assetName = asset['name'];
      final url = asset['browser_download_url'];
      final size = asset['size'];
      if (assetName is! String || url is! String) continue;
      final lower = assetName.toLowerCase();
      if (!lower.endsWith('.$seichiPlanFileExtension') &&
          !lower.endsWith('.zip')) {
        continue;
      }
      final uri = Uri.tryParse(url);
      if (uri == null || uri.scheme != 'https') continue;
      assets.add(
        GitHubReleaseAsset(
          name: assetName,
          size: size is int ? size : 0,
          downloadUri: uri,
        ),
      );
    }
  }
  assets.sort((a, b) {
    if (a.isPlan != b.isPlan) return a.isPlan ? -1 : 1;
    return a.name.compareTo(b.name);
  });
  return (
    releaseName: name is String && name.trim().isNotEmpty
        ? name.trim()
        : tag is String
        ? tag
        : '',
    assets: assets,
  );
}

/// One plan file found in a download.
@immutable
class DownloadedPlan {
  const DownloadedPlan({required this.fileName, required this.bytes});
  final String fileName;
  final Uint8List bytes;
}

/// The plans a download holds: the file itself when it is a plan, or each
/// `.sjhplan` inside a plain ZIP (a release often zips its plan files).
List<DownloadedPlan> plansInDownload(String fileName, Uint8List bytes) {
  final isZip = bytes.length >= 4 && bytes[0] == 0x50 && bytes[1] == 0x4b;
  if (!isZip) return [DownloadedPlan(fileName: fileName, bytes: bytes)];
  final Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes);
  } catch (_) {
    throw const PlanLinkException(PlanLinkError.notAPlan);
  }
  // A plan package is itself a ZIP with a manifest at its root.
  if (archive.findFile('manifest.json') != null) {
    return [DownloadedPlan(fileName: fileName, bytes: bytes)];
  }
  final inner = [
    for (final entry in archive)
      if (entry.isFile &&
          entry.name.toLowerCase().endsWith('.$seichiPlanFileExtension') &&
          !entry.name.split('/').last.startsWith('.'))
        DownloadedPlan(
          fileName: entry.name.split('/').last,
          bytes: Uint8List.fromList(entry.content as List<int>),
        ),
  ];
  if (inner.isEmpty) throw const PlanLinkException(PlanLinkError.notAPlan);
  return inner;
}

typedef PlanLinkProgress = void Function(int received, int? total);

/// Largest download accepted; the import reads it into memory.
const planLinkMaxBytes = 300 * 1024 * 1024;

/// Network work behind "import from a link"; replaced in tests.
class PlanLinkService {
  PlanLinkService({http.Client Function()? clientFactory})
    : _clientFactory = clientFactory ?? http.Client.new;

  final http.Client Function() _clientFactory;

  /// GitHub asks API clients to name themselves.
  static const _userAgent = 'anitrip';

  /// Browsers block these downloads (no CORS headers on release files).
  bool get available => !kIsWeb;

  Future<String> fetchRelease(GitHubReleaseLink link) async {
    final client = _clientFactory();
    try {
      final response = await getPublic(
        client,
        link.apiUri,
        headers: const {
          'Accept': 'application/vnd.github+json',
          'User-Agent': _userAgent,
        },
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode == 404) {
        throw const PlanLinkException(PlanLinkError.releaseNotFound);
      }
      if (response.statusCode == 403 || response.statusCode == 429) {
        throw const PlanLinkException(PlanLinkError.rateLimited);
      }
      if (response.statusCode != 200) {
        throw PlanLinkException(
          PlanLinkError.httpError,
          statusCode: response.statusCode,
        );
      }
      return utf8.decode(response.bodyBytes);
    } on PlanLinkException {
      rethrow;
    } catch (_) {
      throw const PlanLinkException(PlanLinkError.network);
    } finally {
      client.close();
    }
  }

  /// Downloads [uri] into memory. Closing [cancel] stops it.
  Future<Uint8List> download(
    Uri uri, {
    PlanLinkProgress? onProgress,
    Future<void>? cancel,
  }) async {
    final client = _clientFactory();
    var cancelled = false;
    unawaited(
      cancel?.then((_) {
        cancelled = true;
        client.close();
      }),
    );
    try {
      final response = await sendPublicGet(
        client,
        uri,
        headers: const {'User-Agent': _userAgent},
      ).timeout(const Duration(seconds: 30));
      final status = response.statusCode;
      if (status < 200 || status >= 300) {
        await response.stream.listen(null).cancel();
        throw PlanLinkException(
          status == 404
              ? PlanLinkError.notFound
              : status == 403 || status == 429
              ? PlanLinkError.refused
              : PlanLinkError.httpError,
          statusCode: status,
        );
      }
      final total = response.contentLength;
      if (total != null && total > planLinkMaxBytes) {
        await response.stream.listen(null).cancel();
        throw const PlanLinkException(PlanLinkError.tooLarge);
      }
      final builder = BytesBuilder(copy: false);
      onProgress?.call(0, total);
      await for (final chunk in response.stream.timeout(
        const Duration(seconds: 60),
      )) {
        builder.add(chunk);
        if (builder.length > planLinkMaxBytes) {
          throw const PlanLinkException(PlanLinkError.tooLarge);
        }
        onProgress?.call(builder.length, total);
      }
      return builder.takeBytes();
    } on PlanLinkException {
      rethrow;
    } on http.ClientException catch (error) {
      if (cancelled) rethrow;
      throw PlanLinkException(
        error.message.contains('non-public')
            ? PlanLinkError.notPublic
            : PlanLinkError.network,
      );
    } catch (_) {
      if (cancelled) rethrow;
      throw const PlanLinkException(PlanLinkError.network);
    } finally {
      client.close();
    }
  }
}

/// "41.7 MB"-style size.
String formatPlanLinkBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
