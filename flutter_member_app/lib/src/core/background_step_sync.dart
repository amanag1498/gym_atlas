import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'config.dart';

class BackgroundStepSync {
  static const _channel = MethodChannel(
    'com.techybugs.gymatlas.member/background_steps',
  );

  static Future<void> start(String token) => _invoke('start', {
    'baseUrl': MemberConfig.apiBaseUrl,
    'token': token,
    'appVersion': MemberConfig.appVersion,
    'appBuild': MemberConfig.appBuildNumber.toString(),
  });

  static Future<void> stop() => _invoke('stop');

  static Future<void> _invoke(
    String method, [
    Map<String, String>? arguments,
  ]) async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.iOS &&
            defaultTargetPlatform != TargetPlatform.android)) {
      return;
    }
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } on MissingPluginException {
      // An older native build or a widget test can still use foreground sync.
    } on PlatformException catch (error) {
      debugPrint('[steps][background] $method failed (${error.code})');
    }
  }
}
