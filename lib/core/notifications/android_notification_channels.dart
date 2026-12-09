import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class AndroidNotificationChannels {
  AndroidNotificationChannels._();
  static const MethodChannel _platform =
      MethodChannel('tototl/notification_channels');

  static Future<void> create() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _platform.invokeMethod<bool>('createChannels');
    } on PlatformException catch (error) {
      debugPrint('[TOTOTL][PUSH] android channels unavailable: ${error.code}');
    } on MissingPluginException {
      debugPrint('[TOTOTL][PUSH] channel bridge unavailable');
    }
  }
}
