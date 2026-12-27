import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The phone's free space, as the Library's storage card shows it. Asked of
/// Android (StatFs on the app's files folder, in MainActivity.kt); null where
/// it cannot be known (iOS, the web, or the call failed), and the card then
/// leaves the free space out.
class DeviceStorage {
  static const _channel = MethodChannel('oneverse/storage');

  /// Bytes free where the app keeps its files. Tests put a fake here.
  static Future<int?> Function() freeBytes = _ask;

  static Future<int?> _ask() async {
    if (kIsWeb || !Platform.isAndroid) return null;
    try {
      final n = await _channel.invokeMethod<int>('free');
      return n != null && n >= 0 ? n : null;
    } catch (e) {
      debugPrint('Free space: $e');
      return null;
    }
  }
}
