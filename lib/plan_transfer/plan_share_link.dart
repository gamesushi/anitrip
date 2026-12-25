import 'dart:convert';

import 'package:archive/archive.dart';

import '../plan/pilgrimage_models.dart';
import 'plan_export_v2.dart';

const anitripShareLinkFormat = 'anitrip_share_link';
const anitripShareLinkSchemaVersion = anitripExportSchemaVersion;

/// 分享落地页的根地址（Cloudflare Pages 上部署的静态页面）。
///
/// 链接形如 `https://anitrip.pages.dev/plan.html#<payload>`，payload 放在
/// URL 片段里，因此不会发送到服务器——整个预览在浏览器本地完成，无需后端。
const anitripLandingPageBaseUrl = 'https://anitrip.pages.dev/';

/// 落地页文件名（需与 web/plan.html 以及 _redirects 的直通规则保持一致）。
const anitripLandingPagePath = 'plan.html';

/// 从分享链接导入时打的提示：链接只含计划结构，不含图片资源。
const anitripShareLinkImportWarning = '从分享链接导入，未包含图片资源';

/// QR 版本 40（字节模式 / EC level L）可容纳的最大 URL 长度（字节）。
///
/// 超过这个长度就无法塞进一个二维码，此时只给链接、不渲染二维码。
const planShareLinkQrMaxUrlBytes = 2953;

/// 将分享信封（plan.json 结构）压缩为可在 URL 片段里安全传输的字符串。
///
/// 流程：JSON → UTF-8 → zlib（archive 包，纯 Dart，Web 安全）→ base64url
/// （无填充）。落地页（JS `DecompressionStream('deflate')`）与 App 内 deep
/// link 用对称方式还原。
String encodePlanShareLinkPayload(Map<String, Object?> envelope) {
  final json = jsonEncode(envelope);
  final bytes = utf8.encode(json);
  final compressed = ZLibEncoder().encode(bytes);
  return base64Url.encode(compressed).replaceAll('=', '');
}

/// 解码 [encodePlanShareLinkPayload] 产生的字符串，还原为分享信封。
Map<String, Object?> decodePlanShareLinkPayload(String payload) {
  final normalized = payload.trim();
  if (normalized.isEmpty) {
    throw const FormatException('Empty anitrip share link payload.');
  }
  final bytes = _base64UrlDecode(normalized);
  final decompressed = ZLibDecoder().decodeBytes(bytes);
  final json = utf8.decode(decompressed);
  final decoded = jsonDecode(json);
  if (decoded is! Map<String, Object?>) {
    throw const FormatException('Invalid anitrip share link payload.');
  }
  return decoded;
}

List<int> _base64UrlDecode(String input) {
  var s = input.replaceAll('-', '+').replaceAll('_', '/').trim();
  while (s.length % 4 != 0) {
    s += '=';
  }
  return base64Url.decode(s);
}

/// 一份「分享链接」的全部可传输产物。
class PlanShareLink {
  const PlanShareLink({
    required this.payload,
    required this.url,
    required this.byteLength,
  });

  /// 仅 plan 结构、已 base64url 编码、放在 URL 片段里的内容。
  final String payload;

  /// 完整落地页链接（含 #payload 片段）。
  final String url;

  /// [url] 的 UTF-8 字节长度，用于判断二维码是否装得下。
  final int byteLength;

  /// 二维码能否容纳该链接。超出时只给链接、不渲染二维码。
  bool get qrSafe => byteLength <= planShareLinkQrMaxUrlBytes;

  /// 调起 App 的自定义 scheme（供落地页「用 AniTrip 打开」按钮使用）。
  String get deepLink => 'anitrip://plan?p=$payload';
}

/// 构建一份分享链接。
///
/// [mode] 仅影响 plan.json 里是否带 visitRecords 的元数据——照片等二进制
/// 资源永远不会进链接（链接容量有限，且不含隐私文件）。默认只带计划结构，
/// 这样大多数清单都能塞进一个二维码。
PlanShareLink buildPlanShareLink({
  required PilgrimagePlan plan,
  required List<PilgrimageVisitRecord> visitRecords,
  PlanExportV2Mode mode = PlanExportV2Mode.planOnly,
  String baseUrl = anitripLandingPageBaseUrl,
}) {
  final options = PlanExportV2Options(
    mode: mode,
    includeFullReferenceCache: false,
  );
  final planV2Json = buildPlanV2Json(
    plan: plan,
    records: visitRecords,
    options: options,
  );
  final envelope = <String, Object?>{
    'format': anitripShareLinkFormat,
    'schemaVersion': anitripShareLinkSchemaVersion,
    'plan': planV2Json,
  };
  final payload = encodePlanShareLinkPayload(envelope);
  final url = '$baseUrl$anitripLandingPagePath#$payload';
  return PlanShareLink(
    payload: payload,
    url: url,
    byteLength: utf8.encode(url).length,
  );
}
