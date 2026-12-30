import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:android_intent_plus/android_intent.dart';
import 'package:android_intent_plus/flag.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_native_contact_picker/flutter_native_contact_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../database/database_helper.dart';
import '../main.dart';
import '../settings/app_links.dart';
import 'device.dart';
import 'place.dart';
import 'ride_recorder.dart';

/// Ride recording and history, plus shortcuts that work with any bike or headset.
class RidePage extends StatefulWidget {
  const RidePage({super.key});
  @override
  State<RidePage> createState() => RidePageState();
}

class RidePageState extends State<RidePage> {
  final recorder = RideRecorder.instance;
  List<Map<String, dynamic>> rides = [];
  List<Map<String, dynamic>> contacts = [];
  Timer? clock;
  bool busy = false;
  List<String> bluetooth = [];
  List<Map<String, dynamic>> places = [];
  List<AppLink> links = [];

  @override
  void initState() {
    super.initState();
    recorder.addListener(redraw);
    // Keeps the ride time ticking between GPS updates.
    clock = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (recorder.recording) redraw();
      if (timer.tick % 3 == 0) checkBluetooth();
    });
    load();
    checkBluetooth();
  }

  Future<void> checkBluetooth() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    final names = await Device.bluetoothAudio();
    if (mounted && !listEquals(names, bluetooth)) setState(() => bluetooth = names);
  }

  @override
  void dispose() {
    clock?.cancel();
    recorder.removeListener(redraw);
    super.dispose();
  }

  void redraw() {
    if (mounted) setState(() {});
  }

  void message(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> load() async {
    final r = await DatabaseHelper.instance.getRides();
    final c = await DatabaseHelper.instance.getContacts();
    final p = await DatabaseHelper.instance.getPlaces();
    final l = await loadAppLinks();
    if (mounted) setState(() { rides = r; contacts = c; places = p; links = l; });
  }

  Future<void> toggleRide() async {
    if (busy) return;
    setState(() => busy = true);
    if (recorder.recording) {
      final saved = await recorder.stop();
      message(saved ? 'Ride saved' : 'Ride was too short to save');
      await load();
    } else {
      final error = await recorder.start();
      if (error != null) message(error);
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> open(Uri uri) async {
    // Send map links to the Google Maps app itself, not the browser.
    if (defaultTargetPlatform == TargetPlatform.android && isMapLink(uri)) {
      try {
        await AndroidIntent(
          action: 'android.intent.action.VIEW',
          data: uri.toString(),
          package: 'com.google.android.apps.maps',
          flags: const [Flag.FLAG_ACTIVITY_NEW_TASK],
        ).launch();
        return;
      } catch (_) {
        // Google Maps is not installed: fall back to whatever can show the link.
      }
    }
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    message('No app on this phone can open that.');
  }

  AppLink? linked(String slot) => links.where((l) => l.slot == slot).firstOrNull;

  /// Uses the connected map app; Google Maps when none is connected.
  Future<void> directions(String destination) async {
    final maps = linked(mapsSlot);
    if (maps == null || maps.package == 'com.google.android.apps.maps') return open(directionsTo(destination));
    if (!await sendToApp(maps, 'android.intent.action.VIEW', 'geo:0,0?q=${Uri.encodeComponent(destination)}')) {
      await open(directionsTo(destination));
    }
  }

  Future<void> openMaps() async {
    final maps = linked(mapsSlot);
    if (maps != null && await openLinkedApp(maps)) return;
    await open(Uri.https('www.google.com', '/maps'));
  }

  Future<void> call(String number) async {
    final phone = linked(phoneSlot);
    if (phone != null && await sendToApp(phone, 'android.intent.action.DIAL', 'tel:${Uri.encodeComponent(number)}')) return;
    await open(Uri(scheme: 'tel', path: number));
  }

  Future<void> openExtra(AppLink link) async {
    if (!await openLinkedApp(link)) message('Could not open ${link.name}.');
  }

  Future<void> navigate() async {
    var destination = '';
    final go = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Where to?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              autofocus: true,
              decoration: deco('Place or address', Icons.place_outlined),
              onChanged: (value) => destination = value,
              onSubmitted: (_) => Navigator.pop(d, true),
            ),
            const SizedBox(height: 10),
            const Text('Or leave it empty, choose a place in Google Maps, tap Share and pick Expenses Tracker.', style: TextStyle(fontSize: 12, color: muted)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Open Maps')),
        ],
      ),
    );
    if (go != true) return;
    // With no destination, just open the map so one can be chosen there.
    if (destination.trim().isEmpty) return openMaps();
    await directions(destination.trim());
  }

  Future<void> openMusic() async {
    final music = linked(musicSlot);
    if (music != null && await openLinkedApp(music)) return;
    if (defaultTargetPlatform != TargetPlatform.android) return open(Uri.parse('music://'));
    try {
      final apps = await Device.musicApps();
      if (apps.isEmpty) return message('No music app found. Open your music app and press play.');
      if (!mounted) return;
      final package = apps.length == 1
          ? apps.first.package
          : await showModalBottomSheet<String>(
              context: context,
              isScrollControlled: true,
              builder: (sheet) => SafeArea(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final app in apps)
                      ListTile(
                        leading: const Icon(Icons.music_note_rounded, color: primary),
                        title: Text(app.name),
                        onTap: () => Navigator.pop(sheet, app.package),
                      ),
                  ],
                ),
              ),
            );
      if (package != null && !await Device.openApp(package)) message('Could not open that app.');
    } catch (_) {
      message('Could not open a music app.');
    }
  }

  Future<void> addContact() async {
    try {
      final picked = await FlutterNativeContactPicker().selectPhoneNumber();
      final number = picked?.selectedPhoneNumber ?? picked?.phoneNumbers?.firstOrNull;
      if (number == null) return;
      await DatabaseHelper.instance.insertContact({'name': picked?.fullName ?? number, 'phone': number});
      await load();
    } catch (_) {
      message('Could not open your contacts.');
    }
  }

  Future<bool> confirmDelete(String title) async => await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(title),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Delete')),
      ],
    ),
  ) == true;

  @override
  Widget build(BuildContext context) {
    final track = recorder.track;
    final past = rides.where((r) => !(recorder.recording && r['started_at'] == recorder.startedAt?.toIso8601String())).toList();
    final total = past.fold<double>(0, (sum, r) => sum + (r['distance_m'] as num));
    return ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 40),
        children: [
          HeroCard(
            colors: brandGradient,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(recorder.recording ? 'Recording ride' : 'Ready to ride', style: const TextStyle(color: Colors.white70)),
                const SizedBox(height: 6),
                Text(kilometres(track?.distance ?? 0), style: const TextStyle(color: Colors.white, fontSize: 40, fontWeight: FontWeight.w800)),
                Text(
                  track == null
                      ? 'Records your route with the phone GPS'
                      : '${duration(DateTime.now().difference(recorder.startedAt!))}  •  ${track.speed.round()} km/h',
                  style: const TextStyle(color: Colors.white),
                ),
                if (recorder.problem != null) Text(recorder.problem!, style: const TextStyle(color: Colors.amberAccent)),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: busy ? null : toggleRide,
                    style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: primary),
                    icon: Icon(recorder.recording ? Icons.stop_rounded : Icons.play_arrow_rounded),
                    label: Text(recorder.recording ? 'Stop ride' : 'Start ride'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: actionCard('Navigate', Icons.navigation_rounded, incomeGradient, navigate)),
              const SizedBox(width: 12),
              Expanded(child: actionCard('Music', Icons.music_note_rounded, expenseGradient, openMusic)),
            ],
          ),
          const SizedBox(height: 8),
          if (defaultTargetPlatform == TargetPlatform.android)
            Row(
              children: [
                Icon(bluetooth.isEmpty ? Icons.bluetooth_disabled_rounded : Icons.bluetooth_connected_rounded, size: 18, color: bluetooth.isEmpty ? muted : green),
                const SizedBox(width: 6),
                Expanded(child: Text(bluetooth.isEmpty ? 'No Bluetooth audio connected' : 'Sound goes to: ${bluetooth.join(', ')}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
              ],
            ),
          const SizedBox(height: 4),
          const Text('For sound and calls, pair your headset or bike in the phone Bluetooth settings. This app cannot tell whether KTMconnect is linked to the bike.', style: TextStyle(fontSize: 11, color: muted)),
          if (links.any((l) => l.slot == bikeSlot || l.slot.startsWith(otherPrefix))) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                for (final link in links.where((l) => l.slot == bikeSlot || l.slot.startsWith(otherPrefix)))
                  ActionChip(
                    avatar: Icon(link.slot == bikeSlot ? Icons.two_wheeler_rounded : Icons.apps_rounded, size: 16, color: primary),
                    label: Text(link.name),
                    onPressed: () => openExtra(link),
                  ),
              ],
            ),
          ],
          if (places.isNotEmpty) ...[
            heading('Places from Maps', trailing: const SizedBox()),
            for (final p in places)
              tile(
                leading: iconBadge(Icons.place_rounded, red),
                title: p['name'] as String,
                subtitle: 'Tap to open in Google Maps',
                onTap: () => open(Uri.parse(p['link'] as String)),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (p['name'] != unnamedPlace)
                      IconButton(tooltip: 'Directions', icon: const Icon(Icons.directions_rounded, color: primary), onPressed: () => directions(p['name'] as String)),
                    IconButton(
                      tooltip: 'Remove place',
                      icon: const Icon(Icons.delete_outline, color: red),
                      onPressed: () async {
                        if (!await confirmDelete('Remove this place?')) return;
                        await DatabaseHelper.instance.deletePlace(p['id'] as int);
                        await load();
                      },
                    ),
                  ],
                ),
              ),
          ],
          heading('Favourite contacts', trailing: TextButton.icon(onPressed: addContact, icon: const Icon(Icons.add, size: 18), label: const Text('Add'))),
          if (contacts.isEmpty)
            emptyState(Icons.contacts_rounded, 'Add the people you call while riding')
          else
            for (final c in contacts)
              tile(
                leading: iconBadge(Icons.person_rounded, primary),
                title: c['name'] as String,
                subtitle: c['phone'] as String,
                onTap: () => call(c['phone'] as String),
                trailing: IconButton(
                  tooltip: 'Remove contact',
                  icon: const Icon(Icons.delete_outline, color: red),
                  onPressed: () async {
                    if (!await confirmDelete('Remove ${c['name']}?')) return;
                    await DatabaseHelper.instance.deleteContact(c['id'] as int);
                    await load();
                  },
                ),
              ),
          heading('Travel history', trailing: Text('${past.length} ${past.length == 1 ? 'ride' : 'rides'} • ${kilometres(total)}', style: const TextStyle(color: muted, fontSize: 12))),
          if (past.isEmpty)
            emptyState(Icons.route_rounded, 'No rides yet')
          else
            for (final r in past)
              tile(
                leading: iconBadge(Icons.route_rounded, green),
                title: kilometres(r['distance_m'] as num),
                subtitle: '${fmt(DateTime.parse(r['started_at'] as String))}  ${clockTime(DateTime.parse(r['started_at'] as String))}  •  ${duration(rideLength(r))}',
                onTap: () => showRide(r),
                trailing: const Icon(Icons.chevron_right_rounded, color: muted),
              ),
        ],
    );
  }

  Widget heading(String title, {required Widget trailing}) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 10),
    child: Row(
      children: [
        Expanded(child: Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: navy))),
        trailing,
      ],
    ),
  );

  Widget tile({required Widget leading, required String title, required String subtitle, required VoidCallback onTap, required Widget trailing}) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: DecoratedBox(
      decoration: card(),
      child: Material(
        type: MaterialType.transparency,
        child: ListTile(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          leading: leading,
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, color: navy)),
          subtitle: Text(subtitle, style: const TextStyle(color: muted, fontSize: 12)),
          trailing: trailing,
          onTap: onTap,
        ),
      ),
    ),
  );

  void showRide(Map<String, dynamic> ride) {
    final points = [
      for (final p in jsonDecode(ride['points'] as String) as List) ((p[0] as num).toDouble(), (p[1] as num).toDouble()),
    ];
    final length = rideLength(ride);
    final km = (ride['distance_m'] as num) / 1000;
    final average = length.inSeconds == 0 ? 0 : km / (length.inSeconds / 3600);
    Uri place((double, double) p) => Uri.https('www.google.com', '/maps/search/', {'api': '1', 'query': '${p.$1},${p.$2}'});
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 20),
          child: Column(
            children: [
              if (points.length > 1)
                SizedBox(height: 220, width: double.infinity, child: CustomPaint(painter: _RoutePainter(points))),
              const SizedBox(height: 12),
              detail('Distance', kilometres(ride['distance_m'] as num)),
              detail('Time', duration(length)),
              detail('Average speed', '${average.round()} km/h'),
              detail('Top speed', '${(ride['max_speed'] as num).round()} km/h'),
              const SizedBox(height: 10),
              if (points.length > 1) Row(
                children: [
                  Expanded(child: OutlinedButton(onPressed: () => open(place(points.first)), child: const Text('Start in Maps'))),
                  const SizedBox(width: 10),
                  Expanded(child: OutlinedButton(onPressed: () => open(place(points.last)), child: const Text('End in Maps'))),
                ],
              ),
              TextButton(
                onPressed: () async {
                  Navigator.pop(sheet);
                  if (!await confirmDelete('Delete this ride?')) return;
                  await DatabaseHelper.instance.deleteRide(ride['id'] as int);
                  await load();
                },
                child: const Text('Delete ride', style: TextStyle(color: red)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String kilometres(num metres) => '${(metres / 1000).toStringAsFixed(2)} km';

String duration(Duration d) => d.inHours > 0 ? '${d.inHours} h ${d.inMinutes % 60} min' : '${d.inMinutes} min ${d.inSeconds % 60} s';

String clockTime(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

Duration rideLength(Map<String, dynamic> ride) =>
    DateTime.parse(ride['ended_at'] as String).difference(DateTime.parse(ride['started_at'] as String));

/// Draws the shape of a ride without needing map data or a network.
class _RoutePainter extends CustomPainter {
  _RoutePainter(this.points);
  final List<(double, double)> points; // latitude, longitude

  @override
  void paint(Canvas canvas, Size size) {
    // A degree of longitude is shorter than a degree of latitude away from the equator.
    final shrink = math.cos(points.first.$1 * math.pi / 180);
    final xs = [for (final p in points) p.$2 * shrink];
    final ys = [for (final p in points) -p.$1];
    final left = xs.reduce(math.min), top = ys.reduce(math.min);
    final width = xs.reduce(math.max) - left, height = ys.reduce(math.max) - top;
    const pad = 14.0;
    final scale = math.min((size.width - pad * 2) / math.max(width, 1e-6), (size.height - pad * 2) / math.max(height, 1e-6));
    final dx = (size.width - width * scale) / 2, dy = (size.height - height * scale) / 2;
    Offset at(int i) => Offset(dx + (xs[i] - left) * scale, dy + (ys[i] - top) * scale);

    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < points.length; i++) {
      path.lineTo(at(i).dx, at(i).dy);
    }
    canvas.drawPath(path, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = primary);
    canvas.drawCircle(at(0), 7, Paint()..color = green);
    canvas.drawCircle(at(points.length - 1), 7, Paint()..color = red);
  }

  @override
  bool shouldRepaint(_RoutePainter old) => old.points != points;
}
