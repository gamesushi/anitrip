import 'dart:io';
import 'package:flutter_driver/flutter_driver.dart';

/// Run after `account_login_step.dart` (signed in, on the account page).
///   VM_URL=... dart run test_driver/account_features_step.dart favorite
///   VM_URL=... dart run test_driver/account_features_step.dart submit
Future<void> main(List<String> args) async {
  final shots = Platform.environment['SHOTS'] ?? 'build/smoke_shots';
  Directory(shots).createSync(recursive: true);
  final d = await FlutterDriver.connect(
    dartVmServiceUrl: Platform.environment['VM_URL'],
    timeout: const Duration(seconds: 30),
  );
  const t = Duration(seconds: 20);
  Future<void> shot(String n) async =>
      File('$shots/$n.png').writeAsBytesSync(await d.screenshot());
  Future<void> p(int s) => Future.delayed(Duration(seconds: s));
  Future<void> key(String k) => d.tap(find.byValueKey(k), timeout: t);
  try {
    switch (args.first) {
      case 'favorite':
        await d.tap(find.byTooltip('返回'), timeout: t);
        await p(1);
        await d.tap(find.text('探索'), timeout: t);
        await p(2);
        await d.tap(
          find.byValueKey('favorite-button'),
          timeout: t,
        );
        await p(2);
        await shot('fav-1-hearted');
        await d.tap(find.text('我的'), timeout: t);
        await p(1);
        await key('profile-account');
        await p(1);
        await key('account-sync');
        await p(5);
        await shot('fav-2-synced');
      case 'submit':
        await key('account-my-submissions');
        await p(2);
        await key('submissions-new');
        await p(2);
        await key('submit-name');
        await d.enterText('测试投稿（可删除）');
        await key('submit-work');
        await d.enterText('测试作品');
        await p(1);
        await shot('sub-1-form');
        await key('submit-send');
        await p(6);
        await shot('sub-2-sent');
    }
    stdout.writeln('done ${args.first}');
  } finally {
    await d.close();
  }
}
