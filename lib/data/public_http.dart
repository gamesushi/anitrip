import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

// Ported from MiriaGo (MIT): GET requests that never reach this device or
// the local network, even through redirects.

/// Sends a GET that follows redirects itself, refusing any hop that leaves
/// public hosts, so a public address cannot bounce a request into the local
/// network. Browsers follow redirects themselves; only the first hop is
/// checked on the web.
Future<http.StreamedResponse> sendPublicGet(
  http.Client client,
  Uri uri, {
  int maxRedirects = 5,
  Map<String, String>? headers,
}) async {
  var current = uri;
  for (var redirects = 0; ; redirects++) {
    if (!isPublicWebUri(current)) {
      throw http.ClientException('Refusing a non-public address', current);
    }
    final request = http.Request('GET', current)..followRedirects = kIsWeb;
    if (headers != null) request.headers.addAll(headers);
    final response = await client.send(request);
    final location = response.headers['location'];
    if (!_redirectStatuses.contains(response.statusCode) || location == null) {
      return response;
    }
    await response.stream.listen(null).cancel();
    if (redirects >= maxRedirects) {
      throw http.ClientException('Too many redirects', current);
    }
    try {
      current = current.resolve(location);
    } on FormatException catch (error) {
      throw http.ClientException('Invalid redirect: ${error.message}', current);
    }
  }
}

/// [sendPublicGet] with the body read into memory.
Future<http.Response> getPublic(
  http.Client client,
  Uri uri, {
  Map<String, String>? headers,
}) async => http.Response.fromStream(
  await sendPublicGet(client, uri, headers: headers),
);

bool isPublicWebUri(Uri uri) =>
    uri.scheme == 'https' &&
    uri.host.isNotEmpty &&
    uri.userInfo.isEmpty &&
    !isLocalOrPrivateHost(uri.host);

const _redirectStatuses = {301, 302, 303, 307, 308};

bool isLocalOrPrivateHost(String host) {
  var normalized = host.toLowerCase().trim();
  if (normalized.startsWith('[') && normalized.endsWith(']')) {
    normalized = normalized.substring(1, normalized.length - 1);
  }
  while (normalized.endsWith('.')) {
    normalized = normalized.substring(0, normalized.length - 1);
  }
  if (normalized.isEmpty ||
      normalized == 'localhost' ||
      _localSuffixes.any(normalized.endsWith)) {
    return true;
  }
  if (normalized.contains(':')) {
    final List<int> bytes;
    try {
      bytes = Uri.parseIPv6Address(normalized.split('%').first);
    } on FormatException {
      return true;
    }
    return _isReservedIPv6(bytes);
  }
  // Dart keeps non-ASCII and percent-encoded host characters as they are,
  // while browsers and web views decode and IDNA-map them (a full-width
  // "１２７.０.０.１" becomes 127.0.0.1). Real internationalised names arrive
  // as punycode, so anything else is refused.
  if (!_asciiHost.hasMatch(normalized)) {
    return true;
  }
  if (!_numericHost.hasMatch(normalized)) {
    return false;
  }
  final parts = normalized.split('.');
  final octets = [
    for (final part in parts)
      if (_decimalOctet.hasMatch(part)) int.parse(part),
  ];
  if (parts.length != 4 ||
      octets.length != 4 ||
      octets.any((octet) => octet > 255)) {
    return true;
  }
  return _isReservedIPv4(octets);
}

/// Names reserved for private networks (RFC 6762, 6761, 8375; ICANN's
/// `.internal`) and the widely used `.lan`.
const _localSuffixes = [
  '.localhost',
  '.local',
  '.home.arpa',
  '.internal',
  '.lan',
];

final _asciiHost = RegExp(r'^[a-z0-9._-]+$');
final _numericHost = RegExp(r'^(0x[0-9a-f]*|\d+)(\.(0x[0-9a-f]*|\d+))*$');
final _decimalOctet = RegExp(r'^(0|[1-9]\d{0,2})$');

bool _isReservedIPv4(List<int> octets) {
  final first = octets[0];
  final second = octets[1];
  return first == 0 ||
      first == 10 ||
      (first == 100 && second >= 64 && second <= 127) ||
      first == 127 ||
      (first == 169 && second == 254) ||
      (first == 172 && second >= 16 && second <= 31) ||
      (first == 192 && second == 0 && octets[2] == 0) ||
      (first == 192 && second == 168) ||
      (first == 198 && (second == 18 || second == 19)) ||
      first >= 224;
}

bool _isReservedIPv6(List<int> bytes) {
  bool zero(int from, int to) =>
      bytes.sublist(from, to).every((byte) => byte == 0);
  final embeddedIPv4 = bytes.sublist(12, 16);
  // ::, ::1 and IPv4-compatible (::a.b.c.d).
  if (zero(0, 12)) {
    return true;
  }
  // IPv4-mapped (::ffff:a.b.c.d).
  if (zero(0, 10) && bytes[10] == 0xff && bytes[11] == 0xff) {
    return _isReservedIPv4(embeddedIPv4);
  }
  // NAT64 (64:ff9b::a.b.c.d).
  if (bytes[0] == 0x00 &&
      bytes[1] == 0x64 &&
      bytes[2] == 0xff &&
      bytes[3] == 0x9b &&
      zero(4, 12)) {
    return _isReservedIPv4(embeddedIPv4);
  }
  // Local-use NAT64 (64:ff9b:1::/48) reaches the gateway's private side.
  if (bytes[0] == 0x00 &&
      bytes[1] == 0x64 &&
      bytes[2] == 0xff &&
      bytes[3] == 0x9b &&
      bytes[4] == 0x00 &&
      bytes[5] == 0x01) {
    return true;
  }
  return (bytes[0] & 0xfe) == 0xfc || // unique local fc00::/7
      (bytes[0] == 0xfe && (bytes[1] & 0xc0) == 0x80) || // link local
      (bytes[0] == 0xfe && (bytes[1] & 0xc0) == 0xc0) || // site local
      bytes[0] == 0xff; // multicast
}
