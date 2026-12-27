import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('网页没有“所有路径都回首页”的规则，不存在的网址才能返回 404', () {
    final redirects = File('web/_redirects').readAsStringSync();
    expect(redirects, isNot(contains('/* /index.html')));
    // 代理和分享页的规则还在
    expect(redirects, contains('/__anitabi_static__/*'));
    expect(redirects, contains('/plan.html'));
  });

  test('有 404 页面，并告诉搜索引擎不要收录；发布流程会把它复制进去', () {
    final page = File('web/404.html').readAsStringSync();
    expect(page, contains('noindex'));
    final workflow = File('.github/workflows/deploy-pages.yml').readAsStringSync();
    expect(workflow, contains('cp web/404.html build/web/'));
  });

  test('应用用 # 路由，不依赖服务器把所有路径回到首页', () {
    final main = File('lib/main.dart').readAsStringSync();
    expect(main, isNot(contains('usePathUrlStrategy')));
  });
}
