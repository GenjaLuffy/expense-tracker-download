import 'package:flutter/services.dart';

/// Android features with no plugin here; see MainActivity.kt.
class Device {
  static const _channel = MethodChannel('expenses_tracker/device');

  static Future<List<({String name, String package})>> musicApps() => apps('music');

  /// Installed apps of one [kind]: music, maps, phone or all.
  static Future<List<({String name, String package})>> apps(String kind) async {
    final found = await _channel.invokeListMethod<Map<Object?, Object?>>('apps', kind) ?? [];
    return [for (final a in found) (name: a['name'] as String, package: a['package'] as String)];
  }

  static Future<bool> openApp(String package) async =>
      await _channel.invokeMethod<bool>('openApp', package) ?? false;

  /// Text another app shared with this one, returned once.
  static Future<String?> takeSharedText() async {
    try {
      return await _channel.invokeMethod<String>('takeSharedText');
    } catch (_) {
      return null; // Not available on this platform.
    }
  }

  /// Names of the Bluetooth devices the phone can send sound to right now.
  static Future<List<String>> bluetoothAudio() async {
    try {
      return await _channel.invokeListMethod<String>('bluetoothAudio') ?? [];
    } catch (_) {
      return []; // Not available on this platform.
    }
  }
}
