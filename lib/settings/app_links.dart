import 'package:android_intent_plus/android_intent.dart';
import 'package:android_intent_plus/flag.dart';
import 'package:flutter/foundation.dart';

import '../database/database_helper.dart';
import '../ride/device.dart';

/// An installed app the user connected in Settings.
typedef AppLink = ({String slot, String name, String package});

/// The fixed places an app can be connected to. Anything else is an extra app.
const musicSlot = 'music', mapsSlot = 'maps', phoneSlot = 'phone', bikeSlot = 'bike';
const otherPrefix = 'other:';

/// Connecting apps relies on Android; other platforms keep the defaults.
bool get canConnectApps => defaultTargetPlatform == TargetPlatform.android;

Future<List<AppLink>> loadAppLinks() async => [
  for (final row in await DatabaseHelper.instance.getAppLinks())
    (slot: row['slot'] as String, name: row['name'] as String, package: row['package'] as String),
];

Future<AppLink?> appLink(String slot) async => (await loadAppLinks()).where((link) => link.slot == slot).firstOrNull;

/// Hands a `geo:` or `tel:` address to one particular app. False if it cannot take it.
Future<bool> sendToApp(AppLink link, String action, String data) async {
  try {
    await AndroidIntent(action: action, data: data, package: link.package, flags: const [Flag.FLAG_ACTIVITY_NEW_TASK]).launch();
    return true;
  } catch (_) {
    return false;
  }
}

Future<bool> openLinkedApp(AppLink link) async {
  try {
    return await Device.openApp(link.package);
  } catch (_) {
    return false;
  }
}
