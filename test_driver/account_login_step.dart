import 'dart:io';
import 'package:flutter_driver/flutter_driver.dart';

/// Signs in on the simulator in two runs, so a person can read the code
/// from the mail in between:
///   VM_URL=... EMAIL=a@b.c dart run test_driver/account_login_step.dart send
///   VM_URL=... CODE=123456 dart run test_driver/account_login_step.dart verify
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
  try {
    if (args.first == 'send') {
      await d.tap(find.text('我的'), timeout: t);
      await p(2);
      await d.tap(find.byValueKey('profile-account'), timeout: t);
      await p(2);
      await d.tap(find.byValueKey('account-email'), timeout: t);
      await d.enterText(Platform.environment['EMAIL']!);
      await p(1);
      await d.tap(find.byValueKey('account-send-code'), timeout: t);
      await p(4);
      await shot('acc-after-send');
    } else {
      await d.tap(find.byValueKey('account-code'), timeout: t);
      await d.enterText(Platform.environment['CODE']!);
      await p(1);
      await d.tap(find.byValueKey('account-verify'), timeout: t);
      await p(5);
      await shot('acc-after-verify');
    }
    stdout.writeln('done ${args.first}');
  } finally {
    await d.close();
  }
}
