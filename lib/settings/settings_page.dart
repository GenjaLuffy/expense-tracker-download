import 'package:android_intent_plus/android_intent.dart';
import 'package:android_intent_plus/flag.dart';
import 'package:flutter/material.dart';

import '../database/database_helper.dart';
import '../main.dart';
import '../ride/device.dart';
import 'app_links.dart';
import 'app_picker.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.name, required this.onProfile, required this.onLinksChanged, required this.onLogout});
  final String name;
  final VoidCallback onProfile;
  final VoidCallback onLinksChanged;
  final Future<void> Function() onLogout;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  static const slots = [
    (slot: musicSlot, label: 'Music', icon: Icons.music_note_rounded, kind: 'music'),
    (slot: mapsSlot, label: 'Maps and navigation', icon: Icons.map_rounded, kind: 'maps'),
    (slot: phoneSlot, label: 'Phone and contacts', icon: Icons.call_rounded, kind: 'phone'),
    (slot: bikeSlot, label: 'Bike app (e.g. KTMconnect)', icon: Icons.two_wheeler_rounded, kind: 'all'),
  ];

  List<AppLink> links = [];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final rows = await loadAppLinks();
    if (mounted) setState(() => links = rows);
  }

  void message(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<InstalledApp?> choose(String title, String kind) async {
    try {
      final apps = await Device.apps(kind);
      if (!mounted) return null;
      return await pickApp(context, title, apps);
    } catch (_) {
      message('Could not read the apps on this phone.');
      return null;
    }
  }

  Future<void> connect(String slot, String title, String kind) async {
    final app = await choose(title, kind);
    if (app == null) return;
    await DatabaseHelper.instance.saveAppLink(slot, app.name, app.package);
    await changed();
  }

  Future<void> addOther() async {
    final app = await choose('Add an app', 'all');
    if (app == null) return;
    await DatabaseHelper.instance.saveAppLink('$otherPrefix${app.package}', app.name, app.package);
    await changed();
  }

  Future<void> disconnect(String slot) async {
    await DatabaseHelper.instance.deleteAppLink(slot);
    await changed();
  }

  Future<void> changed() async {
    await load();
    widget.onLinksChanged();
  }

  Future<void> openBluetooth() async {
    try {
      await const AndroidIntent(action: 'android.settings.BLUETOOTH_SETTINGS', flags: [Flag.FLAG_ACTIVITY_NEW_TASK]).launch();
    } catch (_) {
      message('Open Bluetooth from the phone settings.');
    }
  }

  Widget heading(String text) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 8),
    child: Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: navy)),
  );

  Widget row({required IconData icon, required String title, String? subtitle, required VoidCallback onTap, Widget? trailing}) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: DecoratedBox(
      decoration: card(),
      child: Material(
        type: MaterialType.transparency,
        child: ListTile(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          leading: iconBadge(icon, primary),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, color: navy)),
          subtitle: subtitle == null ? null : Text(subtitle, style: const TextStyle(color: muted, fontSize: 12)),
          trailing: trailing ?? const Icon(Icons.chevron_right_rounded, color: muted),
          onTap: onTap,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final others = links.where((l) => l.slot.startsWith(otherPrefix)).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 40),
      children: [
        heading('Account'),
        row(icon: Icons.person_rounded, title: widget.name, subtitle: 'Profile, photo, vehicle details and fingerprint', onTap: widget.onProfile),
        if (canConnectApps) ...[
          heading('Connected apps'),
          for (final s in slots)
            Builder(builder: (context) {
              final link = links.where((l) => l.slot == s.slot).firstOrNull;
              return row(
                icon: s.icon,
                title: s.label,
                subtitle: link?.name ?? 'Not connected. Tap to choose.',
                onTap: () => connect(s.slot, s.label, s.kind),
                trailing: link == null ? null : IconButton(tooltip: 'Disconnect', icon: const Icon(Icons.link_off_rounded, color: red), onPressed: () => disconnect(s.slot)),
              );
            }),
          heading('Other apps'),
          for (final link in others)
            row(
              icon: Icons.apps_rounded,
              title: link.name,
              subtitle: 'Tap to open',
              onTap: () async {
                if (!await openLinkedApp(link)) message('Could not open ${link.name}.');
              },
              trailing: IconButton(tooltip: 'Remove', icon: const Icon(Icons.delete_outline, color: red), onPressed: () => disconnect(link.slot)),
            ),
          OutlinedButton.icon(onPressed: addOther, icon: const Icon(Icons.add_rounded), label: const Text('Add another app')),
          heading('Device'),
          row(icon: Icons.bluetooth_rounded, title: 'Bluetooth', subtitle: 'Pair your bike or headset', onTap: openBluetooth),
        ],
        const SizedBox(height: 16),
        OutlinedButton.icon(onPressed: widget.onLogout, icon: const Icon(Icons.logout_rounded), label: const Text('Log out')),
      ],
    );
  }
}
