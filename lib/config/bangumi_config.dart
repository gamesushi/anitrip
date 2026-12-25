import '../app_version.dart';

class BangumiConfig {
  const BangumiConfig._();

  static const apiBaseUrl = 'https://api.bgm.tv';
  /// 构建时用 --dart-define=BANGUMI_TOKEN=xxx 注入；不填则匿名请求。
  static const apiToken = String.fromEnvironment('BANGUMI_TOKEN');
  static const userAgent =
      'bilyhurington/anitrip/$anitripAppVersion '
      '(https://github.com/bilyhurington/anitrip)';
}
