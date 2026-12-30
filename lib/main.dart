import 'dart:io';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'auth.dart';
import 'biometrics.dart';
import 'database/database_helper.dart';
import 'login_page.dart';
import 'ride/device.dart';
import 'ride/place.dart';
import 'ride/ride_page.dart';
import 'ride/ride_recorder.dart';
import 'settings/settings_page.dart';
import 'splash.dart';

final FlutterLocalNotificationsPlugin vehicleNotifications = FlutterLocalNotificationsPlugin();

Future<void> initializeVehicleNotifications() async {
  tz_data.initializeTimeZones();
  try {
    final zone = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(zone.identifier));
  } catch (_) {
    tz.setLocalLocation(tz.getLocation('Asia/Kathmandu'));
  }
  const settings = InitializationSettings(
    android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    iOS: DarwinInitializationSettings(),
  );
  await vehicleNotifications.initialize(settings: settings);
  await vehicleNotifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeVehicleNotifications();
  runApp(const ExpenseTrackerApp());
}

const _reminderOffsets = [30, 7, 0];
int _reminderId(int recordId, int daysBefore) => recordId * 100 + daysBefore;

Future<void> cancelVehicleReminders(int recordId) async {
  for (final d in _reminderOffsets) {
    await vehicleNotifications.cancel(id: _reminderId(recordId, d));
  }
}

Future<void> scheduleVehicleReminder({required int id, required String title, required DateTime dueDate}) async {
  const details = NotificationDetails(
    android: AndroidNotificationDetails('vehicle_reminders', 'Vehicle reminders', channelDescription: 'Blue-book renewal and vehicle service reminders', importance: Importance.max, priority: Priority.high),
    iOS: DarwinNotificationDetails(),
  );
  for (final daysBefore in _reminderOffsets) {
    final when = DateTime(dueDate.year, dueDate.month, dueDate.day).subtract(Duration(days: daysBefore)).add(const Duration(hours: 9));
    if (when.isAfter(DateTime.now())) {
      await vehicleNotifications.zonedSchedule(
        id: _reminderId(id, daysBefore),
        title: title,
        body: daysBefore == 0 ? 'Due today' : 'Due in $daysBefore days',
        scheduledDate: tz.TZDateTime.from(when, tz.local),
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }
}

/// Navy is the base, orange marks actions and yellow draws the eye.
const accent = Color(0xFFFFC933);
const ink = Colors.white; // text
const surface = Color(0xFF102A4C); // cards, sheets and fields
const line = Color(0xFF24426B); // borders and tracks
const primary = Color(0xFFFF7A1A);
const navy = Color(0xFF0B1F3A);
const muted = Color(0xFF9FB0CC);
const background = Color(0xFF071529);
const surfaceTint = Color(0xFF27416B);
const green = Color(0xFF2FD09A);
const red = Color(0xFFFF6B81);

const brandGradient = [Color(0xFF12305A), Color(0xFF1A3F72), Color(0xFF23518C)];
const incomeGradient = [Color(0xFF0B7A63), Color(0xFF17BD89)];
const expenseGradient = [Color(0xFFC2325C), Color(0xFFFF7A7A)];

/// Icon and colour used wherever a category is shown.
({IconData icon, Color color}) categoryStyle(String category) => switch (category.trim()) {
  'Food' => (icon: Icons.restaurant_rounded, color: accent),
  'Clothes' => (icon: Icons.checkroom_rounded, color: const Color(0xFFD9519D)),
  'Utils' => (icon: Icons.bolt_rounded, color: const Color(0xFF2D9CDB)),
  'Vehicle' => (icon: Icons.two_wheeler_rounded, color: primary),
  'Salary' => (icon: Icons.work_rounded, color: green),
  'Business' => (icon: Icons.storefront_rounded, color: const Color(0xFF0E9F9A)),
  'Freelance' => (icon: Icons.laptop_mac_rounded, color: const Color(0xFF3B7DDD)),
  'Gift' => (icon: Icons.card_giftcard_rounded, color: const Color(0xFFE0608A)),
  _ => (icon: Icons.category_rounded, color: const Color(0xFF8A88A6)),
};

/// Compresses a selected photo until it is no larger than 1 MB.
Future<Uint8List> compressPhotoUnder1MB(String path) async {
  const maxBytes = 1024 * 1024;
  for (final dimension in [1600, 1280, 1024, 800, 640, 480]) {
    for (final quality in [85, 75, 65, 55, 45, 35, 25]) {
      final bytes = await FlutterImageCompress.compressWithFile(
        path,
        minWidth: dimension,
        minHeight: dimension,
        quality: quality,
        format: CompressFormat.jpeg,
        keepExif: false,
      );
      if (bytes != null && bytes.length <= maxBytes) return bytes;
    }
  }
  throw Exception(
    'Could not compress this photo below 1 MB. Please choose another photo.',
  );
}

class Expense {
  final int id;
  final String title, category, remarks;
  final double amount;
  final bool isIncome;
  final DateTime date;

  const Expense({
    required this.id,
    required this.title,
    required this.category,
    required this.amount,
    required this.isIncome,
    required this.date,
    required this.remarks,
  });

  factory Expense.fromMap(Map<String, dynamic> m) => Expense(
    id: m['id'] as int,
    title: m['title'] as String,
    category: m['category'] as String,
    amount: (m['amount'] as num).toDouble(),
    isIncome: m['isIncome'] == 1,
    date: DateTime.parse(m['date'] as String),
    remarks: (m['remarks'] as String?) ?? '',
  );
}

class ExpenseTrackerApp extends StatelessWidget {
  const ExpenseTrackerApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'Expense Tracker',
    theme: ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: background,
      colorScheme: ColorScheme.fromSeed(
        seedColor: primary,
        brightness: Brightness.dark,
        primary: primary,
        onPrimary: Colors.white,
        secondary: accent,
        surface: surface,
        onSurface: ink,
      ),
      fontFamily: 'Roboto',
      textTheme: const TextTheme(
        headlineSmall: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: ink, height: 1.15),
        titleLarge: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: ink),
        titleMedium: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: ink),
        bodyLarge: TextStyle(fontSize: 14, color: ink, height: 1.35),
        bodyMedium: TextStyle(fontSize: 13, color: ink, height: 1.35),
        labelLarge: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: background,
        foregroundColor: ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: ink, fontSize: 20, fontWeight: FontWeight.w800,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: navy,
        indicatorColor: surfaceTint,
        surfaceTintColor: Colors.transparent,
        elevation: 12,
        shadowColor: const Color(0x33000000),
        height: 70,
        iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
          color: states.contains(WidgetState.selected) ? primary : muted,
        )),
        labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
          fontSize: 11,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w800 : FontWeight.w500,
          color: states.contains(WidgetState.selected) ? primary : muted,
        )),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFF102A4C),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: Color(0xFF24426B))),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: primary, width: 1.5)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primary, foregroundColor: Colors.white,
          minimumSize: const Size(48, 48), padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primary, minimumSize: const Size(44, 44),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          side: const BorderSide(color: Color(0xFFFF7A1A)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: const Color(0xFF1B365E), selectedColor: surfaceTint,
        side: BorderSide.none, labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ink),
        secondaryLabelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: primary),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 7),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: accent)),
      segmentedButtonTheme: SegmentedButtonThemeData(style: SegmentedButton.styleFrom(
        selectedBackgroundColor: primary, selectedForegroundColor: Colors.white, side: const BorderSide(color: line),
      )),
      dividerTheme: const DividerThemeData(color: line),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: primary,
        foregroundColor: Colors.white,
        elevation: 4,
        shape: StadiumBorder(),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(30))),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: surfaceTint,
        contentTextStyle: const TextStyle(color: ink),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      iconTheme: const IconThemeData(color: ink, size: 22),
    ),
    home: const AuthGate(),
  );
}

/// Shows the login page until someone is signed in.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});
  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  Account? account;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    restore();
  }

  Future<void> restore() async {
    final animation = Future<void>.delayed(splashDuration);
    Account? saved;
    try {
      saved = await Auth.restore();
    } catch (_) {}
    await animation;
    if (mounted) setState(() { account = saved; loading = false; });
  }

  Future<void> logout() async {
    await RideRecorder.instance.stop();
    await Auth.logout();
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    ScaffoldMessenger.of(context).clearSnackBars();
    setState(() => account = null);
  }

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: const Duration(milliseconds: 550),
    switchInCurve: Curves.easeOutCubic,
    switchOutCurve: Curves.easeInCubic,
    transitionBuilder: (child, animation) => FadeTransition(
      opacity: animation,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, .05), end: Offset.zero).animate(animation),
        child: child,
      ),
    ),
    child: page(),
  );

  Widget page() {
    if (loading) return const SplashScreen();
    final current = account;
    if (current == null) {
      return LoginPage(key: const ValueKey('login'), onLoggedIn: (value) => setState(() => account = value));
    }
    return DashboardScreen(key: ValueKey(current.id), account: current, onLogout: logout);
  }
}

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, required this.account, required this.onLogout});
  final Account account;
  final Future<void> Function() onLogout;
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  int tab = 0;
  int moneyView = 0; // 0 expenses, 1 income, 2 history
  final rideKey = GlobalKey<RidePageState>();
  final trackerKey = GlobalKey<_TrackerPageState>();
  bool loading = true;
  List<Expense> transactions = [];
  String displayUsername = 'User';
  Uint8List? homePhoto;
  String historyType = 'All';
  String historyCategory = 'All';

  @override
  void initState() {
    super.initState();
    refresh();
    loadUsername();
    resumed = AppLifecycleListener(onResume: receiveSharedPlace);
    receiveSharedPlace();
  }

  late final AppLifecycleListener resumed;

  @override
  void dispose() {
    resumed.dispose();
    super.dispose();
  }

  /// Saves a place shared from Google Maps and shows it on the Ride screen.
  Future<void> receiveSharedPlace() async {
    final text = await Device.takeSharedText();
    if (text == null || !mounted) return;
    final place = parseSharedPlace(text);
    if (place == null) return message('That did not contain a map location.');
    await DatabaseHelper.instance.savePlace(place.name, place.link);
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    openRide();
  }

  Future<void> loadUsername() async {
    var name = widget.account.username;
    Uint8List? photo;
    try {
      final row = await DatabaseHelper.instance.getProfileData();
      if (row != null) {
        photo = row['image_data'] as Uint8List?;
        final data = jsonDecode(row['data'] as String) as Map<String, dynamic>;
        final saved = (data['username'] as String? ?? '').trim();
        if (saved.isNotEmpty) name = saved;
      }
    } catch (_) {}
    if (mounted) setState(() { displayUsername = name; homePhoto = photo; });
  }

  Future<void> refresh() async {
    try {
      final rows = await DatabaseHelper.instance.getTransactions();
      if (!mounted) return;
      setState(() {
        transactions = rows.map(Expense.fromMap).toList();
        loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => loading = false);
        message('Database error: $e');
      }
    }
  }

  double get income =>
      transactions.where((e) => e.isIncome).fold(0, (s, e) => s + e.amount);
  double get spending =>
      transactions.where((e) => !e.isIncome).fold(0, (s, e) => s + e.amount);
  double get balance => income - spending;

  double get monthlyIncome {
    final now = DateTime.now();
    return transactions
        .where((e) =>
    e.isIncome &&
        e.date.year == now.year &&
        e.date.month == now.month)
        .fold(0, (sum, e) => sum + e.amount);
  }

  double get monthlySpending {
    final now = DateTime.now();
    return transactions
        .where((e) =>
    !e.isIncome &&
        e.date.year == now.year &&
        e.date.month == now.month)
        .fold(0, (sum, e) => sum + e.amount);
  }

  void message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  Future<void> addIncome() async {
    final name = TextEditingController();
    final amount = TextEditingController();
    final remarks = TextEditingController();
    String category = 'Salary';
    DateTime date = DateTime.now();
    String? error;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: surface,
      builder: (sheet) => StatefulBuilder(
        builder: (context, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            MediaQuery.of(context).viewInsets.bottom + 20,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Add income',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: name,
                  decoration: deco('Income name', Icons.edit_rounded),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: amount,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: deco('Amount (NPR रु.)', Icons.payments_outlined),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: category,
                  decoration: deco('Category', Icons.category_outlined),
                  items: ['Salary', 'Business', 'Freelance', 'Gift', 'Others']
                      .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setSheet(() => category = v);
                  },
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () async {
                    final d = await showDatePicker(
                      context: context,
                      initialDate: date,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100),
                    );
                    if (d != null) setSheet(() => date = d);
                  },
                  icon: const Icon(Icons.calendar_month_rounded),
                  label: Text('Date: ${fmt(date)}'),
                ),
                TextField(
                  controller: remarks,
                  decoration: deco('Remarks (optional)', Icons.notes_rounded),
                ),
                if (error != null) _dialogError(error!),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () async {
                      final n = double.tryParse(amount.text.trim());
                      if (name.text.trim().isEmpty || n == null || n <= 0) {
                        setSheet(() => error = 'Enter a name and valid amount');
                        return;
                      }
                      await DatabaseHelper.instance.insertTransaction({
                        'title': name.text.trim(),
                        'category': category,
                        'amount': n,
                        'isIncome': 1,
                        'date': date.toIso8601String(),
                        'remarks': remarks.text.trim(),
                      });
                      if (sheet.mounted) Navigator.pop(sheet, true);
                    },
                    child: const Text('Save income'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (saved == true) {
      await refresh();
      message('Income saved');
    }
  }

  Future<void> chooseTransactionType() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: surface,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Row(
            children: [
              Expanded(child: actionCard('Add income', Icons.south_west_rounded, incomeGradient, () => Navigator.pop(sheet, 'income'))),
              const SizedBox(width: 12),
              Expanded(child: actionCard('Add expense', Icons.north_east_rounded, expenseGradient, () => Navigator.pop(sheet, 'expense'))),
            ],
          ),
        ),
      ),
    );
    if (choice == 'income') await addIncome();
    if (choice == 'expense') await addExpense();
  }

  Future<void> addExpense() async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const AddExpensePage()),
    );
    if (saved == true) {
      await refresh();
      message('Expense saved');
    }
  }

  Future<void> remove(Expense e) async {
    await DatabaseHelper.instance.deleteTransaction(e.id);
    await refresh();
    message('Transaction deleted');
  }

  void details(Expense e) {
    showModalBottomSheet(
      context: context,
      backgroundColor: surface,
      builder: (sheet) => Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Transaction details',
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Text(
              e.title,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            Text(
              '${e.isIncome ? '+' : '-'}${cash(e.amount)}',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                color: e.isIncome ? green : red,
              ),
            ),
            detail('Category', e.category),
            detail('Date', fmt(e.date)),
            detail('Remarks', e.remarks.isEmpty ? 'No remarks' : e.remarks),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: () async {
                Navigator.pop(sheet);
                final yes = await showDialog<bool>(
                  context: context,
                  builder: (d) => AlertDialog(
                    title: const Text('Delete transaction?'),
                    content: const Text(
                      'This transaction and its item records will be deleted.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(d, false),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(d, true),
                        child: const Text('Delete'),
                      ),
                    ],
                  ),
                );
                if (yes == true) await remove(e);
              },
              child: const Text('Delete transaction'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      home(),
      money(),
      RidePage(key: rideKey),
      TrackerPage(key: trackerKey, username: widget.account.username),
      SettingsPage(
        name: displayUsername,
        onProfile: openProfile,
        onLinksChanged: () => rideKey.currentState?.load(),
        onLogout: confirmLogout,
      ),
    ];
    return Scaffold(
      appBar: tab == 0
          ? null
          : AppBar(
              toolbarHeight: 60,
              title: Text(const ['Home', 'Money', 'Ride', 'Vehicle', 'Settings'][tab]),
            ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(bottom: false, child: IndexedStack(index: tab, children: pages)),
      floatingActionButton: tab < 2
          ? FloatingActionButton.extended(
              onPressed: tab == 1 && moneyView == 0
                  ? addExpense
                  : tab == 1 && moneyView == 1
                  ? addIncome
                  : chooseTransactionType,
              icon: const Icon(Icons.add_rounded),
              label: Text(
                tab == 1 && moneyView == 0
                    ? 'Add expense'
                    : tab == 1 && moneyView == 1
                    ? 'Add income'
                    : 'Add',
              ),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        selectedIndex: tab,
        onDestinationSelected: showTab,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.account_balance_wallet_outlined), selectedIcon: Icon(Icons.account_balance_wallet_rounded), label: 'Money'),
          NavigationDestination(icon: Icon(Icons.route_outlined), selectedIcon: Icon(Icons.route_rounded), label: 'Ride'),
          NavigationDestination(icon: Icon(Icons.two_wheeler_rounded), label: 'Vehicle'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings_rounded), label: 'Settings'),
        ],
      ),
    );
  }

  void showTab(int value) {
    setState(() => tab = value);
    if (value < 2) refresh();
    if (value == 0 || value == 4) loadUsername();
    if (value == 2) rideKey.currentState?.load();
    if (value == 3) trackerKey.currentState?.load();
  }

  void showHistory() {
    setState(() => moneyView = 2);
    showTab(1);
  }

  void openRide() => showTab(2);

  Future<void> openProfile() async {
    await Navigator.push(context, MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        appBar: AppBar(title: const Text('Profile')),
        body: ProfilePage(account: widget.account, onLogout: widget.onLogout),
      ),
    ));
    await loadUsername();
  }

  Future<void> confirmLogout() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text('Your records stay saved on this phone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Log out')),
        ],
      ),
    );
    if (yes == true) await widget.onLogout();
  }

  Widget money() => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 4),
        child: SizedBox(
          width: double.infinity,
          child: SegmentedButton<int>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 0, label: Text('Expenses')),
              ButtonSegment(value: 1, label: Text('Income')),
              ButtonSegment(value: 2, label: Text('History')),
            ],
            selected: {moneyView},
            onSelectionChanged: (value) => setState(() => moneyView = value.first),
          ),
        ),
      ),
      Expanded(child: IndexedStack(index: moneyView, children: [listPage(false), listPage(true), history()])),
    ],
  );

  Widget home() {
    final hour = DateTime.now().hour;
    final greeting = hour < 12 ? 'Good morning' : hour < 17 ? 'Good afternoon' : 'Good evening';
    final name = displayUsername.isEmpty ? 'User' : displayUsername;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 104),
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(greeting, style: const TextStyle(color: accent, fontSize: 13, fontWeight: FontWeight.w700)),
                  Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: ink)),
                ],
              ),
            ),
            Tooltip(
              message: 'Profile',
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: openProfile,
                child: CircleAvatar(
                  radius: 24,
                  backgroundColor: surfaceTint,
                  backgroundImage: homePhoto == null ? null : MemoryImage(homePhoto!),
                  child: homePhoto == null ? const Icon(Icons.person_rounded, color: primary) : null,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        HeroCard(
          colors: brandGradient,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Total balance', style: TextStyle(color: Colors.white70)),
              const SizedBox(height: 6),
              bigAmount(balance, 36),
              const SizedBox(height: 4),
              Text('This month: ${cash(monthlyIncome - monthlySpending)}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(child: summary('Income', monthlyIncome, Icons.south_west_rounded)),
                  const SizedBox(width: 10),
                  Expanded(child: summary('Expenses', monthlySpending, Icons.north_east_rounded)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            quickAction('Income', Icons.savings_rounded, green, addIncome),
            quickAction('Expense', Icons.shopping_bag_rounded, red, addExpense),
            quickAction('Vehicle', Icons.two_wheeler_rounded, primary, () {
              showTab(3);
            }),
            quickAction('Ride', Icons.route_rounded, const Color(0xFF2D9CDB), openRide),
            quickAction('History', Icons.history_rounded, const Color(0xFFF28C28), showHistory),
          ],
        ),
        sectionTitle('Spending this month'),
        spendingDonut(),
        sectionTitle('Income vs expenses'),
        monthlyFinanceChart(),
        sectionTitle('Recent transactions', action: transactions.length > 5
            ? TextButton(onPressed: showHistory, child: const Text('View all'))
            : null),
        if (transactions.isEmpty)
          emptyState(Icons.receipt_long_rounded, 'No transactions yet')
        else
          ...transactions.take(5).map(tile),
      ],
    );
  }

  Widget spendingDonut() {
    final now = DateTime.now();
    final totals = <String, double>{};
    for (final e in transactions) {
      if (e.isIncome || e.date.year != now.year || e.date.month != now.month) continue;
      final key = e.category.trim().isEmpty ? 'Others' : e.category.trim();
      totals.update(key, (v) => v + e.amount, ifAbsent: () => e.amount);
    }
    if (totals.isEmpty) return emptyState(Icons.donut_large_rounded, 'No expenses this month');
    final entries = totals.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final total = entries.fold<double>(0, (s, e) => s + e.value);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: card(),
      child: Row(
        children: [
          SizedBox(
            width: 116,
            height: 116,
            child: CustomPaint(
              painter: _DonutPainter([for (final e in entries) (e.value / total, categoryStyle(e.key).color)]),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('${entries.length}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: ink)),
                    Text(entries.length == 1 ? 'category' : 'categories', style: const TextStyle(fontSize: 10, color: muted)),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              children: [
                for (final e in entries)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Container(width: 9, height: 9, decoration: BoxDecoration(color: categoryStyle(e.key).color, shape: BoxShape.circle)),
                        const SizedBox(width: 8),
                        Expanded(child: Text(e.key, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
                        Text('${(e.value / total * 100).round()}%', style: const TextStyle(fontSize: 12, color: muted)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget quickAction(String label, IconData icon, Color color, VoidCallback onTap) => Expanded(
    child: InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          children: [
            iconBadge(icon, color, size: 52),
            const SizedBox(height: 6),
            Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: ink)),
          ],
        ),
      ),
    ),
  );

  Widget sectionTitle(String title, {Widget? action}) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 10),
    child: Row(
      children: [
        Expanded(child: Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: ink))),
        ?action,
      ],
    ),
  );


  Widget monthlyFinanceChart() {
    final now = DateTime.now();
    final months = List.generate(6, (index) {
      final date = DateTime(now.year, now.month - (5 - index), 1);
      double incomeTotal = 0;
      double expenseTotal = 0;
      for (final transaction in transactions) {
        if (transaction.date.year == date.year && transaction.date.month == date.month) {
          if (transaction.isIncome) {
            incomeTotal += transaction.amount;
          } else {
            expenseTotal += transaction.amount;
          }
        }
      }
      const names = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
      return <String, dynamic>{
        'label': names[date.month - 1],
        'income': incomeTotal,
        'expense': expenseTotal,
      };
    });
    final maxValue = months.fold<double>(0, (maximum, month) =>
        [maximum, month['income'] as double, month['expense'] as double].reduce((a, b) => a > b ? a : b));

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      decoration: card(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _chartLegend(green, 'Income'),
              const SizedBox(width: 18),
              _chartLegend(red, 'Expenses'),
              const Spacer(),
              const Text('Last 6 months', style: TextStyle(color: muted, fontSize: 11)),
            ],
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 170,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: months.map((month) {
                final incomeValue = month['income'] as double;
                final expenseValue = month['expense'] as double;
                final incomeHeight = maxValue == 0 ? 3.0 : (incomeValue / maxValue * 125).clamp(3.0, 125.0).toDouble();
                final expenseHeight = maxValue == 0 ? 3.0 : (expenseValue / maxValue * 125).clamp(3.0, 125.0).toDouble();
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Flexible(child: Container(width: 13, height: incomeHeight, decoration: BoxDecoration(gradient: const LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: incomeGradient), borderRadius: BorderRadius.circular(7)))),
                              const SizedBox(width: 4),
                              Flexible(child: Container(width: 13, height: expenseHeight, decoration: BoxDecoration(gradient: const LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: expenseGradient), borderRadius: BorderRadius.circular(7)))),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(month['label'] as String, style: const TextStyle(fontSize: 11, color: muted)),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          if (maxValue == 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Center(child: Text('No income or expense records yet', style: TextStyle(color: muted, fontSize: 12))),
            ),
        ],
      ),
    );
  }

  Widget _chartLegend(Color color, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(width: 9, height: 9, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
      const SizedBox(width: 5),
      Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
    ],
  );

  Widget summary(String title, double amount, IconData icon) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .14), borderRadius: BorderRadius.circular(18)),
    child: Row(
      children: [
        Icon(icon, size: 18, color: Colors.white),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(color: Colors.white70, fontSize: 11)),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(cash(amount), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14)),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget listPage(bool isIncome) {
    final items = transactions.where((e) => e.isIncome == isIncome).toList();
    final total = isIncome ? income : spending;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 104),
      children: [
        HeroCard(
          colors: isIncome ? incomeGradient : expenseGradient,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(isIncome ? 'Total income' : 'Total expenses', style: const TextStyle(color: Colors.white70)),
              const SizedBox(height: 6),
              bigAmount(total, 32),
              Text('${items.length} transactions', style: const TextStyle(color: Colors.white70, fontSize: 12)),
            ],
          ),
        ),
        const SizedBox(height: 18),
        if (items.isEmpty) emptyState(Icons.inbox_rounded, 'No records yet') else ...items.map(tile),
      ],
    );
  }

  Widget history() {
    final expenseCategories = <String>{'Food', 'Clothes', 'Utils', 'Others', ...transactions
        .where((e) => !e.isIncome)
        .map((e) => e.category.trim())
        .where((category) => category.isNotEmpty)}.toList()
      ..sort();
    final filtered = transactions.where((e) {
      final matchesType = historyType == 'All' ||
          (historyType == 'Income' && e.isIncome) ||
          (historyType == 'Expenses' && !e.isIncome);
      final matchesCategory = historyCategory == 'All' ||
          (!e.isIncome && e.category == historyCategory);
      return matchesType && matchesCategory;
    }).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    final filteredExpenses = filtered.where((e) => !e.isIncome).toList();
    final filteredTotal = filteredExpenses.fold<double>(
      0, (sum, e) => sum + e.amount,
    );
    final categoryTotals = <String, double>{};
    for (final expense in transactions.where((e) => !e.isIncome)) {
      categoryTotals.update(
        expense.category,
            (value) => value + expense.amount,
        ifAbsent: () => expense.amount,
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 104),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: historyType == 'Income' ? const Color(0xFF0F3B45) : const Color(0xFF3A2343),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            children: [
              Icon(Icons.account_balance_wallet_outlined, color: historyType == 'Income' ? green : red),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    historyType == 'Income'
                        ? 'Total income'
                        : historyCategory == 'All'
                        ? 'Total expenses'
                        : 'Total $historyCategory expenses',
                    style: const TextStyle(color: muted),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    cash(historyType == 'Income'
                        ? filtered.fold<double>(0, (sum, e) => sum + e.amount)
                        : filteredTotal),
                    style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold, color: historyType == 'Income' ? green : red),
                  ),
                ]),
              ),
              Text('${filtered.length} records', style: const TextStyle(color: muted)),
            ],
          ),
        ),
        const SizedBox(height: 18),
        const Text('Transaction type', style: TextStyle(fontWeight: FontWeight.w700, color: ink)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: ['All', 'Expenses', 'Income'].map((type) =>
            ChoiceChip(
              label: Text(type),
              selected: historyType == type,
              onSelected: (_) => setState(() {
                historyType = type;
                if (type != 'Expenses') historyCategory = 'All';
              }),
            ),
        ).toList()),
        const SizedBox(height: 16),
        const Text('Expense category', style: TextStyle(fontWeight: FontWeight.w700, color: ink)),
        const SizedBox(height: 8),
        if (expenseCategories.isEmpty)
          const Text('Categories will appear when you add expenses.', style: TextStyle(color: muted))
        else
          Wrap(spacing: 8, runSpacing: 2, children: ['All', ...expenseCategories].map((category) =>
              ChoiceChip(
                label: Text(category),
                selected: historyCategory == category,
                onSelected: (_) => setState(() {
                  historyCategory = category;
                  historyType = 'Expenses';
                }),
              ),
          ).toList()),
        if (categoryTotals.isNotEmpty && historyCategory == 'All' && historyType != 'Income') ...[
          const SizedBox(height: 16),
          const Text('Spending by category', style: TextStyle(fontWeight: FontWeight.w700, color: ink)),
          const SizedBox(height: 8),
          ...categorySummaryRows(categoryTotals),
        ],
        const SizedBox(height: 8),
        if (filtered.isEmpty)
          emptyState(Icons.filter_alt_off_rounded, 'No transactions match these filters.')
        else ...filtered.map(tile),
      ],
    );
  }

  List<Widget> categorySummaryRows(Map<String, double> totals) {
    final entries = totals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final maxValue = entries.fold<double>(0, (max, entry) => entry.value > max ? entry.value : max);
    return entries.map((entry) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() {
          historyCategory = entry.key;
          historyType = 'Expenses';
        }),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(12)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(entry.key, style: const TextStyle(fontWeight: FontWeight.w600, color: ink))),
              Text(cash(entry.value), style: const TextStyle(fontWeight: FontWeight.bold, color: red)),
            ]),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: maxValue == 0 ? 0 : entry.value / maxValue,
                minHeight: 7,
                backgroundColor: const Color(0xFF1B365E),
                color: categoryStyle(entry.key).color,
              ),
            ),
          ]),
        ),
      ),
    )).toList();
  }

  Widget tile(Expense e) {
    final category = e.category.trim().isEmpty ? 'Others' : e.category.trim();
    final style = categoryStyle(category);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: DecoratedBox(
        decoration: card(),
        child: Material(
          type: MaterialType.transparency,
          child: ListTile(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            onTap: () => details(e),
            leading: iconBadge(style.icon, style.color),
            title: Text(e.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, color: ink)),
            subtitle: Text('$category • ${fmt(e.date)}', style: const TextStyle(color: muted, fontSize: 12)),
            trailing: Text(
              '${e.isIncome ? '+' : '-'}${cash(e.amount)}',
              style: TextStyle(color: e.isIncome ? green : red, fontWeight: FontWeight.w800, fontSize: 13),
            ),
          ),
        ),
      ),
    );
  }
}

class AddExpensePage extends StatefulWidget {
  const AddExpensePage({super.key});
  @override
  State<AddExpensePage> createState() => _AddExpensePageState();
}

class _AddExpensePageState extends State<AddExpensePage> {
  static const List<String> itemCategories = ['Food', 'Clothes', 'Utils', 'Others'];
  List<Map<String, dynamic>> savedItems = [];
  bool loading = true;
  final picker = ImagePicker();
  final TextEditingController searchController = TextEditingController();
  String searchQuery = '';
  String selectedItemCategory = 'All';

  @override
  void initState() {
    super.initState();
    loadItems();
  }

  /// Adds the starter food catalogue to SQLite only once.
  /// A database marker prevents deleted starter items from reappearing later.
  Future<void> seedDefaultCatalogueItems() async {
    final db = await DatabaseHelper.instance.database;
    await db.transaction((txn) async {
      final userId = DatabaseHelper.instance.userId!;
      final seedKey = 'starter_foods_v1:$userId';
      final seeded = await txn.query(
        'catalogue_seed_state',
        where: 'seed_key = ?',
        whereArgs: [seedKey],
        limit: 1,
      );
      if (seeded.isNotEmpty) return;

      const defaultFoods = [
        'Momo',
        'Chowmein',
        'Coffee',
        'Black Tea',
        'Milk Tea',
      ];

      final existingRows = await txn.query('catalogue_items', columns: ['name'], where: 'user_id = ?', whereArgs: [userId]);
      final existingNames = existingRows
          .map((row) => (row['name'] as String).trim().toLowerCase())
          .toSet();

      for (final food in defaultFoods) {
        if (existingNames.add(food.toLowerCase())) {
          await txn.insert('catalogue_items', {
            'name': food,
            'category': 'Food',
            'image_path': null,
            'image_data': null,
            'user_id': userId,
          });
        }
      }

      await txn.insert('catalogue_seed_state', {
        'seed_key': seedKey,
      });
    });
  }

  Future<void> loadItems() async {
    await seedDefaultCatalogueItems();
    final rows = await DatabaseHelper.instance.getCatalogueItems();
    if (mounted) {
      setState(() {
        savedItems = rows;
        loading = false;
      });
    }
  }

  Future<void> addItem() async {
    final name = TextEditingController();
    Uint8List? imageData;
    String selectedCategory = 'Food';
    String? error;
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: const Text('Add Item'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                decoration: deco('Item name', Icons.inventory_2_outlined),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: selectedCategory,
                decoration: deco('Choose category', Icons.category_outlined),
                items: itemCategories.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
                onChanged: (value) { if (value != null) setDialog(() => selectedCategory = value); },
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  final image = await picker.pickImage(
                    source: ImageSource.gallery,
                    imageQuality: 80,
                  );
                  if (image != null) {
                    try {
                      imageData = await compressPhotoUnder1MB(image.path);
                      setDialog(() {});
                    } catch (e) {
                      if (context.mounted) {
                        setDialog(() => error = e.toString().replaceFirst('Exception: ', ''));
                      }
                    }
                  }
                },
                icon: const Icon(Icons.photo_library_outlined),
                label: Text(
                  imageData == null
                      ? 'Upload Photo'
                      : 'Photo selected (${(imageData!.length / 1024).toStringAsFixed(0)} KB)',
                ),
              ),
              if (imageData != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Image.memory(imageData!, height: 100),
                ),
              if (error != null) _dialogError(error!),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (name.text.trim().isEmpty) {
                  setDialog(() => error = 'Enter an item name');
                  return;
                }
                Navigator.pop(dialogContext, true);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (result == true) {
      await DatabaseHelper.instance.insertCatalogueItem({
        'name': name.text.trim(),
        'category': selectedCategory,
        'image_path': null,
        'image_data': imageData,
      });
      await loadItems();
    }
  }

  Future<void> editItem(Map<String, dynamic> item) async {
    final name = TextEditingController(text: item['name'] as String? ?? '');
    Uint8List? imageData = item['image_data'] as Uint8List?;
    String selectedCategory = item['category'] as String? ?? 'Others';
    if (!itemCategories.contains(selectedCategory)) selectedCategory = 'Others';
    String? error;
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: const Text('Edit Item'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                decoration: deco('Item name', Icons.inventory_2_outlined),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: selectedCategory,
                decoration: deco('Choose category', Icons.category_outlined),
                items: itemCategories.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
                onChanged: (value) { if (value != null) setDialog(() => selectedCategory = value); },
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  final image = await picker.pickImage(
                    source: ImageSource.gallery,
                    imageQuality: 80,
                  );
                  if (image != null) {
                    try {
                      imageData = await compressPhotoUnder1MB(image.path);
                      setDialog(() {});
                    } catch (e) {
                      if (context.mounted) {
                        setDialog(() => error = e.toString().replaceFirst('Exception: ', ''));
                      }
                    }
                  }
                },
                icon: const Icon(Icons.photo_outlined),
                label: Text(
                  imageData == null
                      ? 'Change photo'
                      : 'Photo selected (${(imageData!.length / 1024).toStringAsFixed(0)} KB)',
                ),
              ),
              if (imageData != null) Image.memory(imageData!, height: 90),
              if (error != null) _dialogError(error!),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (name.text.trim().isEmpty) {
                  setDialog(() => error = 'Enter an item name');
                  return;
                }
                Navigator.pop(dialogContext, true);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (result == true) {
      await DatabaseHelper.instance.updateCatalogueItem(item['id'] as int, {
        'name': name.text.trim(),
        'category': selectedCategory,
        'image_path': null,
        'image_data': imageData,
      });
      await loadItems();
    }
  }

  Future<void> deleteItem(Map<String, dynamic> item) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Delete item?'),
        content: Text('Delete "${item['name']}" from your saved items?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (yes == true) {
      await DatabaseHelper.instance.deleteCatalogueItem(item['id'] as int);
      await loadItems();
    }
  }

  Future<void> useItem(Map<String, dynamic> item) async {
    final quantity = TextEditingController(text: '1');
    final amount = TextEditingController();
    final description = TextEditingController();
    String? error;
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (context, setDialog) => AlertDialog(
        title: Text(item['name'] as String),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (item['image_data'] != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.memory(
                    item['image_data'] as Uint8List,
                    height: 120,
                    width: double.infinity,
                    fit: BoxFit.cover,
                  ),
                ),
              const SizedBox(height: 12),
              TextField(
                controller: quantity,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: deco('Quantity', Icons.numbers_rounded),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: deco(
                  'Amount per unit (रु.)',
                  Icons.payments_outlined,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: description,
                maxLines: 3,
                decoration: deco('Description', Icons.notes_rounded),
              ),
              if (error != null) _dialogError(error!),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final q = double.tryParse(quantity.text.trim());
              final a = double.tryParse(amount.text.trim());
              if (q == null || q <= 0 || a == null || a <= 0) {
                setDialog(() => error = 'Enter a valid quantity and amount');
                return;
              }
              Navigator.pop(dialogContext, true);
            },
            child: const Text('Save Expense'),
          ),
        ],
      )),
    );
    if (result == true) {
      final q = double.parse(quantity.text.trim());
      final unitAmount = double.parse(amount.text.trim());
      final total = q * unitAmount;
      final now = DateTime.now();
      final db = await DatabaseHelper.instance.database;
      await db.transaction((txn) async {
        final transactionId = await txn.insert('transactions', {
          'title': item['name'],
          'category': item['category'] as String? ?? 'Others',
          'amount': total,
          'isIncome': 0,
          'date': now.toIso8601String(),
          'remarks': description.text.trim(),
          'user_id': DatabaseHelper.instance.userId!,
        });
        await txn.insert('expense_items', {
          'transaction_id': transactionId,
          'name': item['name'],
          'quantity': q,
          'amount': unitAmount,
          'image_path': null,
          'image_data': item['image_data'],
          'catalogue_item_id': item['id'],
          'description': description.text.trim(),
        });
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Saved expense: ${cash(total)}')),
        );
      }
      if (mounted) Navigator.pop(context, true);
    }
  }

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = searchQuery.trim().toLowerCase();
    final filteredItems = savedItems.where((item) {
      final name = (item['name'] as String? ?? '').toLowerCase();
      final category = (item['category'] as String? ?? 'Others').trim();
      final matchesSearch = name.contains(query);
      final matchesCategory = selectedItemCategory == 'All' || category == selectedItemCategory;
      return matchesSearch && matchesCategory;
    }).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Expenses')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: addItem,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add Item'),
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : savedItems.isEmpty
          ? const Center(
        child: Text('No saved items yet. Tap Add Item to create one.'),
      )
          : Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Choose category', style: TextStyle(fontWeight: FontWeight.w700, color: ink)),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: ['All', ...itemCategories].map((category) => Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(category),
                        selected: selectedItemCategory == category,
                        onSelected: (_) => setState(() => selectedItemCategory = category),
                      ),
                    )).toList(),
                  ),
                ),
                const SizedBox(height: 4),
                Text('${filteredItems.length} items', style: const TextStyle(color: muted, fontSize: 12)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 10),
            child: TextField(
              controller: searchController,
              onChanged: (value) =>
                  setState(() => searchQuery = value),
              decoration: InputDecoration(
                hintText: 'Search expenses...',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: searchQuery.isNotEmpty
                    ? IconButton(
                  tooltip: 'Clear search',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () {
                    searchController.clear();
                    setState(() => searchQuery = '');
                  },
                )
                    : null,
                filled: true,
                fillColor: surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(
                    color: Color(0xFF24426B),
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(
                    color: primary,
                    width: 1.5,
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: filteredItems.isEmpty
                ? const Center(
              child: Text('No matching expenses found.'),
            )
                : ListView.builder(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 100),
              itemCount: filteredItems.length,
              itemBuilder: (context, index) {
                final item = filteredItems[index];
                final bytes = item['image_data'] as Uint8List?;
                return Card(
                  color: surface,
                  elevation: 0,
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    onTap: () => useItem(item),
                    leading: bytes == null
                        ? iconBadge(categoryStyle(item['category'] as String? ?? 'Others').icon, categoryStyle(item['category'] as String? ?? 'Others').color)
                        : ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: Image.memory(bytes, width: 44, height: 44, fit: BoxFit.cover),
                          ),
                    title: Text(
                      '${item['name']}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      '${item['category'] ?? 'Others'} • Tap to add an expense',
                    ),
                    trailing: PopupMenuButton<String>(
                      onSelected: (v) {
                        if (v == 'edit') editItem(item);
                        if (v == 'delete') deleteItem(item);
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          value: 'edit',
                          child: Text('Edit'),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: Text('Delete'),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key, required this.account, required this.onLogout});
  final Account account;
  final Future<void> Function() onLogout;
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final first = TextEditingController(text: '');
  final last = TextEditingController(text: '');
  final username = TextEditingController(text: '');
  final phone = TextEditingController(text: '');
  final bike = TextEditingController(text: '');
  final model = TextEditingController(text: '');
  final purchased = TextEditingController(text: '');
  bool loaded = false;
  Uint8List? profilePhotoData;
  final profilePicker = ImagePicker();
  bool canUseBiometrics = false;
  bool biometricOn = false;

  Future<void> loadBiometricSetting() async {
    try {
      final available = await Biometrics.instance.available();
      final enabled = await DatabaseHelper.instance.usesBiometric(widget.account.id);
      if (mounted) setState(() { canUseBiometrics = available; biometricOn = enabled; });
    } catch (_) {}
  }

  Future<void> toggleBiometric(bool value) async {
    try {
      final enabled = await Auth.setBiometric(widget.account, value);
      if (mounted) setState(() => biometricOn = value ? enabled : false);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  void initState() {
    super.initState();
    loadProfile();
    loadBiometricSetting();
  }

  Future<void> loadProfile() async {
    try {
      final saved = await DatabaseHelper.instance.getProfileData();
      if (saved != null) {
        final data = jsonDecode(saved['data'] as String) as Map<String, dynamic>;
        first.text = data['first'] ?? '';
        last.text = data['last'] ?? '';
        username.text = data['username'] ?? '';
        phone.text = data['phone'] ?? '';
        bike.text = data['bike'] ?? '';
        model.text = data['model'] ?? '';
        purchased.text = data['purchased'] ?? '';
        profilePhotoData = saved['image_data'] as Uint8List?;
        // Import a photo saved as a file by an older app version, once.
        final oldPath = data['profilePhotoPath'] as String?;
        if (profilePhotoData == null && oldPath != null && await File(oldPath).exists()) {
          profilePhotoData = await compressPhotoUnder1MB(oldPath);
          await DatabaseHelper.instance.saveProfileData(saved['data'] as String, imageData: profilePhotoData);
        }
      }
    } catch (_) {}
    if (mounted) setState(() => loaded = true);
  }

  Future<void> confirmLogout() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text('Your records stay saved on this phone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Log out')),
        ],
      ),
    );
    if (yes == true) await widget.onLogout();
  }

  Future<void> saveProfile() async {
    final data = {
      'first': first.text.trim(),
      'last': last.text.trim(),
      'username': username.text.trim(),
      'phone': phone.text.trim(),
      'bike': bike.text.trim(),
      'model': model.text.trim(),
      'purchased': purchased.text.trim(),
    };
    await DatabaseHelper.instance.saveProfileData(
      jsonEncode(data),
      imageData: profilePhotoData,
    );
    if (mounted) setState(() {});
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile saved on this phone')),
      );
    }
  }

  Future<void> uploadProfilePhoto() async {
    final image = await profilePicker.pickImage(source: ImageSource.gallery);
    if (image == null) return;
    try {
      profilePhotoData = await compressPhotoUnder1MB(image.path);
      await saveProfile();
      if (mounted) setState(() {});
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Photo saved (${(profilePhotoData!.length / 1024).toStringAsFixed(0)} KB)',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  Future<void> editSection({required bool personal}) async {
    final fields = personal
        ? <(String, TextEditingController)>[
      ('First name', first),
      ('Last name', last),
      ('Display name', username),
      ('Contact number', phone),
    ]
        : <(String, TextEditingController)>[
      ('Bike name', bike),
      ('Model number', model),
      ('Purchased date', purchased),
    ];
    final before = [for (final field in fields) field.$2.text];
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(personal ? 'Edit personal info' : 'Edit vehicle info'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final field in fields)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: TextField(
                    controller: field.$2,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: deco(field.$1, Icons.edit_rounded),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok == true) return saveProfile();
    for (var i = 0; i < fields.length; i++) {
      fields[i].$2.text = before[i];
    }
  }

  @override
  void dispose() {
    first.dispose();
    last.dispose();
    username.dispose();
    phone.dispose();
    bike.dispose();
    model.dispose();
    purchased.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!loaded) return const Center(child: CircularProgressIndicator());
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 104),
      children: [
        HeroCard(
          colors: brandGradient,
          child: Row(
            children: [
              GestureDetector(
                onTap: uploadProfilePhoto,
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                  ),
                  child: CircleAvatar(
                    radius: 34,
                    backgroundColor: const Color(0xFF27416B),
                    backgroundImage: profilePhotoData != null
                        ? MemoryImage(profilePhotoData!)
                        : null,
                    child: profilePhotoData == null
                        ? const Icon(
                      Icons.add_a_photo_rounded,
                      size: 28,
                      color: primary,
                    )
                        : null,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${first.text} ${last.text}'.trim().isEmpty
                          ? 'Your profile'
                          : '${first.text} ${last.text}'.trim(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (username.text.trim().isNotEmpty)
                      Text(
                        '@${username.text.trim()}',
                        style: const TextStyle(color: Colors.white70),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Center(
          child: TextButton.icon(
            onPressed: uploadProfilePhoto,
            icon: const Icon(Icons.photo_camera_outlined),
            label: const Text('Upload profile photo'),
          ),
        ),
        const SizedBox(height: 10),
        _profileCard(
          title: 'Personal Info',
          icon: Icons.person_rounded,
          onEdit: () => editSection(personal: true),
          children: [
            _profileLine('First name', first.text),
            _profileLine('Last name', last.text),
            _profileLine('Display name', username.text),
            _profileLine(
              'Contact No.',
              phone.text.isEmpty ? 'Not added' : phone.text,
            ),
          ],
        ),
        const SizedBox(height: 14),
        _profileCard(
          title: 'Vehicle Info',
          icon: Icons.two_wheeler_rounded,
          onEdit: () => editSection(personal: false),
          children: [
            _profileLine('Bike name', bike.text),
            _profileLine(
              'Model No.',
              model.text.isEmpty ? 'Not added' : model.text,
            ),
            _profileLine('Purchased date', purchased.text),
          ],
        ),
        if (canUseBiometrics) ...[
          const SizedBox(height: 14),
          Card(
            child: SwitchListTile(
              secondary: const Icon(Icons.fingerprint_rounded, color: primary),
              title: const Text('Fingerprint or face login'),
              subtitle: const Text('Anyone whose finger or face unlocks this phone can open this account.', style: TextStyle(fontSize: 11, color: muted)),
              value: biometricOn,
              onChanged: toggleBiometric,
            ),
          ),
        ],
        const SizedBox(height: 20),
        OutlinedButton.icon(
          onPressed: confirmLogout,
          icon: const Icon(Icons.logout_rounded),
          label: Text('Log out (${widget.account.username})'),
        ),
      ],
    );
  }

  Widget _profileCard({
    required String title,
    required IconData icon,
    required VoidCallback onEdit,
    required List<Widget> children,
  }) => Card(
    color: surface,
    elevation: 0,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: onEdit,
                icon: const Icon(Icons.edit_rounded, size: 16),
                label: const Text('Edit'),
              ),
            ],
          ),
          const Divider(),
          ...children,
        ],
      ),
    ),
  );

  Widget _profileLine(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        SizedBox(
          width: 115,
          child: Text(label, style: const TextStyle(color: muted)),
        ),
        Expanded(
          child: Text(
            value.isEmpty ? '—' : value,
            style: const TextStyle(fontWeight: FontWeight.w500),
          ),
        ),
      ],
    ),
  );
}

class TrackerPage extends StatefulWidget {
  const TrackerPage({super.key, required this.username});
  final String username;
  @override
  State<TrackerPage> createState() => _TrackerPageState();
}

class _TrackerPageState extends State<TrackerPage> {
  List<Map<String, dynamic>> rows = [];
  List<Map<String, dynamic>> fuelRows = [];

  @override
  void initState() { super.initState(); load(); }

  Future<void> load() async {
    final b = await DatabaseHelper.instance.getVehicleRecords('bluebook');
    final s = await DatabaseHelper.instance.getVehicleRecords('service');
    final f = await DatabaseHelper.instance.getFuelRecords();
    if (mounted) setState(() { rows = [...b, ...s]; fuelRows = f; });
  }

  Future<void> add(String type) async {
    final amount = TextEditingController();
    final note = TextEditingController();
    DateTime recordDate = DateTime.now();
    DateTime dueDate = DateTime.now().add(Duration(days: type == 'bluebook' ? 365 : 180));
    String? error;
    final ok = await showDialog<bool>(context: context, builder: (dc) => StatefulBuilder(builder: (context, setD) => AlertDialog(
      title: Text(type == 'bluebook' ? 'Blue-book renewal' : 'Vehicle service'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: deco('Amount (NPR रु.)', Icons.payments_outlined)),
        const SizedBox(height: 10), TextField(controller: note, maxLines: 2, decoration: deco('Remarks / service details', Icons.notes_rounded)),
        OutlinedButton.icon(onPressed: () async { final p = await showDatePicker(context: context, initialDate: recordDate, firstDate: DateTime(2000), lastDate: DateTime(2100)); if (p != null) setD(() => recordDate = p); }, icon: const Icon(Icons.calendar_month), label: Text('Record date: ${fmt(recordDate)}')),
        OutlinedButton.icon(onPressed: () async { final p = await showDatePicker(context: context, initialDate: dueDate, firstDate: DateTime(2000), lastDate: DateTime(2100)); if (p != null) setD(() => dueDate = p); }, icon: const Icon(Icons.event), label: Text('Next due: ${fmt(dueDate)}')),
        const Text('The amount is also added to Expenses.', style: TextStyle(fontSize: 12, color: muted)),
        if (error != null) _dialogError(error!),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(dc, false), child: const Text('Cancel')), FilledButton(onPressed: () { final v = double.tryParse(amount.text.trim()); if (v == null || v <= 0) { setD(() => error = 'Enter a valid amount'); return; } if (dueDate.isBefore(recordDate)) { setD(() => error = 'Next due date must be after the record date'); return; } Navigator.pop(dc, true); }, child: const Text('Save'))],
    )));
    if (ok == true) {
      final id = await DatabaseHelper.instance.insertVehicleRecord({'record_type': type, 'record_date': recordDate.toIso8601String(), 'due_date': dueDate.toIso8601String(), 'amount': double.parse(amount.text.trim()), 'remarks': note.text.trim(), 'image_path': null});
      await scheduleVehicleReminder(id: id, title: '${type == 'bluebook' ? 'Blue-book renewal' : 'Vehicle service'} reminder (${widget.username})', dueDate: dueDate);
      await load();
    }
  }

  Future<void> addFuel() async {
    final odo = TextEditingController(), litres = TextEditingController(), price = TextEditingController(), note = TextEditingController();
    DateTime date = DateTime.now();
    double totalCost = 0;
    final isFirstFuelEntry = fuelRows.isEmpty;
    String? error;
    final ok = await showDialog<bool>(context: context, builder: (dc) => StatefulBuilder(builder: (context, setD) => AlertDialog(
      title: Text(isFirstFuelEntry ? 'Set starting odometer & add fuel' : 'Add fuel record'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: odo, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: deco(isFirstFuelEntry ? 'Current ODO reading (km) — one-time starting reading' : 'Current ODO reading (km)', Icons.speed)),
        const SizedBox(height: 10),
        TextField(controller: litres, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: deco('Fuel quantity (litres)', Icons.local_gas_station_outlined), onChanged: (_) => setD(() { totalCost = (double.tryParse(litres.text) ?? 0) * (double.tryParse(price.text) ?? 0); })),
        const SizedBox(height: 10),
        TextField(controller: price, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: deco('Price per litre (NPR रु.)', Icons.payments_outlined), onChanged: (_) => setD(() { totalCost = (double.tryParse(litres.text) ?? 0) * (double.tryParse(price.text) ?? 0); })),
        const SizedBox(height: 12),
        Container(width: double.infinity, padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: primary.withValues(alpha: .08), borderRadius: BorderRadius.circular(10)), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          const Text('Total fuel cost', style: TextStyle(fontWeight: FontWeight.w600)),
          Text(cash(totalCost), style: const TextStyle(fontWeight: FontWeight.bold, color: primary)),
        ])),
        const SizedBox(height: 10), TextField(controller: note, decoration: deco('Remarks (optional)', Icons.notes)),
        OutlinedButton.icon(onPressed: () async { final p = await showDatePicker(context: context, initialDate: date, firstDate: DateTime(2000), lastDate: DateTime(2100)); if (p != null) setD(() => date = p); }, icon: const Icon(Icons.calendar_month), label: Text('Date: ${fmt(date)}')),
        Text(isFirstFuelEntry ? 'Your current ODO is saved as the starting reading once. Add a new ODO reading with each later fuel entry to calculate mileage.' : 'Mileage is calculated from the distance since the previous ODO reading divided by litres added.', style: const TextStyle(fontSize: 11, color: muted)),
        if (error != null) _dialogError(error!),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dc, false), child: const Text('Cancel')),
        FilledButton(onPressed: () {
          final o = double.tryParse(odo.text), l = double.tryParse(litres.text), p = double.tryParse(price.text);
          if (o == null || l == null || p == null || o <= 0 || l <= 0 || p <= 0) { setD(() => error = 'Enter valid ODO, litres and price'); return; }
          if (fuelRows.isNotEmpty && o <= (fuelRows.last['odometer'] as num).toDouble()) { setD(() => error = 'ODO must be higher than the last reading (${(fuelRows.last['odometer'] as num).toStringAsFixed(0)} km)'); return; }
          totalCost = l * p;
          Navigator.pop(dc, true);
        }, child: const Text('Save fuel')),
      ],
    )));
    if (ok == true) {
      final l = double.parse(litres.text), p = double.parse(price.text);
      await DatabaseHelper.instance.insertFuelRecord({'odometer': double.parse(odo.text), 'litres': l, 'amount': l * p, 'record_date': date.toIso8601String(), 'remarks': '${note.text.trim()}${note.text.trim().isEmpty ? '' : ' • '}Rate: NPR ${p.toStringAsFixed(2)}/L'});
      await load();
    }
  }

  Future<void> deleteFuel(Map<String, dynamic> r) async {
    final yes = await showDialog<bool>(context: context, builder: (d) => AlertDialog(title: const Text('Delete fuel record?'), content: const Text('Its linked expense will also be deleted.'), actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Delete'))]));
    if (yes == true) { await DatabaseHelper.instance.deleteFuelRecord(r['id'] as int); await load(); }
  }

  @override
  Widget build(BuildContext context) {
    final blue = rows.where((r) => r['record_type'] == 'bluebook').toList()..sort((a,b) => (b['record_date'] as String).compareTo(a['record_date'] as String));
    final service = rows.where((r) => r['record_type'] == 'service').toList()..sort((a,b) => (b['record_date'] as String).compareTo(a['record_date'] as String));
    final distanceRecords = fuelRows;
    double? latestKmL;
    double? distance;
    if (distanceRecords.length >= 2) { final previous = distanceRecords[distanceRecords.length-2]; final current = distanceRecords.last; distance = (current['odometer'] as num).toDouble() - (previous['odometer'] as num).toDouble(); final l = (current['litres'] as num).toDouble(); if (distance > 0 && l > 0) latestKmL = distance/l; }
    final latestOdo = distanceRecords.isEmpty ? null : (distanceRecords.last['odometer'] as num).toDouble();
    return ListView(padding: const EdgeInsets.fromLTRB(18, 16, 18, 104), children: [
      const Text('Mileage, fuel expenses, renewal dates and service history.', style: TextStyle(color: muted)),
      const SizedBox(height: 16),
      Container(padding: const EdgeInsets.all(16), decoration: card(), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [const Icon(Icons.speed, color: primary), const SizedBox(width: 8), const Expanded(child: Text('Mileage tracker', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold))), IconButton(onPressed: addFuel, icon: const Icon(Icons.add_circle_outline))]),
        Row(children: [Expanded(child: _metric('Latest odometer', latestOdo == null ? '—' : '${latestOdo.toStringAsFixed(0)} km')), Expanded(child: _metric('Last distance', distance == null ? '—' : '${distance.toStringAsFixed(1)} km')), Expanded(child: _metric('Mileage', latestKmL == null ? '—' : '${latestKmL.toStringAsFixed(2)} km/L'))]),
        const SizedBox(height: 8), const Text('Mileage is estimated from the difference between consecutive odometer readings divided by litres entered for the latest fill.', style: TextStyle(fontSize: 11, color: muted)),
        const Divider(), if (fuelRows.isEmpty) const Text('No fuel records yet.') else ...fuelRows.reversed.map((r) { final dt = DateTime.tryParse(r['record_date'] as String); return ListTile(contentPadding: EdgeInsets.zero, title: Text('${(r['odometer'] as num).toStringAsFixed(0)} km  •  ${(r['litres'] as num).toStringAsFixed(2)} L'), subtitle: Text('${dt == null ? '' : fmt(dt)}  •  ${cash((r['amount'] as num).toDouble())}'), trailing: IconButton(onPressed: () => deleteFuel(r), icon: const Icon(Icons.delete_outline, color: red))); }),
        OutlinedButton.icon(onPressed: addFuel, icon: const Icon(Icons.add), label: const Text('Add fuel record')),
      ])),
      const SizedBox(height: 14),
      _dueSummary('Blue-book renewal', blue, Icons.description_outlined),
      const SizedBox(height: 10),
      _dueSummary('Next service', service, Icons.build_circle_outlined),
      const SizedBox(height: 14), _recordSection('Blue-book renewal', 'bluebook', blue, Icons.description_outlined),
      const SizedBox(height: 14), _recordSection('Vehicle servicing', 'service', service, Icons.build_circle_outlined),
    ]);
  }

  Widget _metric(String label, String value) => Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: const TextStyle(fontSize: 11, color: muted)), const SizedBox(height: 4), Text(value, style: const TextStyle(fontWeight: FontWeight.bold, color: ink))]));

  int _daysUntil(DateTime due) {
    final now = DateTime.now();
    return DateTime(due.year, due.month, due.day).difference(DateTime(now.year, now.month, now.day)).inDays;
  }

  Widget _statusChip(String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(color: color.withValues(alpha: .10), borderRadius: BorderRadius.circular(20)),
    child: Text(label, style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w700)),
  );

  Widget _dueSummary(String title, List<Map<String, dynamic>> data, IconData icon) {
    final latest = data.isEmpty ? null : data.first;
    final due = latest == null ? null : DateTime.tryParse(latest['due_date'] as String? ?? '');
    final days = due == null ? null : _daysUntil(due);
    final expired = days != null && days < 0;
    final soon = days != null && days >= 0 && days <= 30;
    final color = expired ? red : soon ? accent : green;
    final status = latest == null ? 'Not added yet' : due == null ? 'Date not set' : expired ? 'Overdue by ${days.abs()} days' : days == 0 ? 'Due today' : soon ? 'Due in $days days' : 'Upcoming';
    final recorded = latest == null ? null : DateTime.tryParse(latest['record_date'] as String? ?? '');
    final total = due == null || recorded == null ? 1 : DateTime(due.year,due.month,due.day).difference(DateTime(recorded.year,recorded.month,recorded.day)).inDays.abs().clamp(1,100000);
    final progress = days == null ? 0.0 : (1 - days / total).clamp(0.0,1.0);
    return Container(padding: const EdgeInsets.all(15), decoration: card(), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [Container(width: 38,height: 38,decoration: BoxDecoration(color: primary.withValues(alpha:.10),borderRadius: BorderRadius.circular(11)),child: Icon(icon,color:primary)), const SizedBox(width:10), Expanded(child: Text(title,style: const TextStyle(fontWeight:FontWeight.w700,fontSize:14))), if (due != null) _statusChip(expired ? 'OVERDUE' : soon ? 'DUE SOON' : 'UPCOMING',color)]),
      const SizedBox(height:12), Text(status,style:TextStyle(fontSize:17,fontWeight:FontWeight.w800,color:latest == null ? muted : color)), const SizedBox(height:4),
      Text(due == null ? 'Add a record to track the due date' : 'Next due: ${fmt(due)}',style:TextStyle(fontSize:12,color:muted)),
      if (due != null) ...[const SizedBox(height:12),ClipRRect(borderRadius:BorderRadius.circular(8),child:LinearProgressIndicator(value:progress,minHeight:6,backgroundColor:line,valueColor:AlwaysStoppedAnimation<Color>(color)))],
      Align(alignment:Alignment.centerRight,child:TextButton.icon(onPressed:()=>add(title == 'Blue-book renewal' ? 'bluebook':'service'),icon:const Icon(Icons.add,size:16),label:const Text('Add record'))),
    ]));
  }

  Widget _recordSection(String title, String type, List<Map<String,dynamic>> data, IconData icon) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: card(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(width: 38, height: 38, decoration: BoxDecoration(color: primary.withValues(alpha: .10), borderRadius: BorderRadius.circular(11)), child: Icon(icon, color: primary)),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            Text('${data.length} ${data.length == 1 ? 'record' : 'records'}', style: TextStyle(color: muted, fontSize: 11)),
          ])),
          FilledButton.tonalIcon(onPressed: () => add(type), icon: const Icon(Icons.add, size: 17), label: const Text('Add')),
        ]),
        const SizedBox(height: 10),
        if (data.isEmpty)
          Container(width: double.infinity, padding: const EdgeInsets.all(18), decoration: BoxDecoration(color: const Color(0xFF0C2240), borderRadius: BorderRadius.circular(12)), child: Column(children: [
            Icon(Icons.event_note_outlined, size: 28, color: muted),
            const SizedBox(height: 7),
            Text('No ${type == 'bluebook' ? 'renewal' : 'service'} records yet', style: TextStyle(color: muted, fontWeight: FontWeight.w600)),
            const SizedBox(height: 3),
            Text('Tap Add to save your first record', style: TextStyle(color: muted, fontSize: 12)),
          ]))
        else
          SizedBox(height: 340, child: Scrollbar(child: ListView.separated(
            primary: false,
            padding: const EdgeInsets.only(right: 5, bottom: 4),
            itemCount: data.length,
            separatorBuilder: (_, _) => const SizedBox(height: 9),
            itemBuilder: (context, index) {
              final r = data[index];
              final isLatest = index == 0;
              final recordDate = DateTime.tryParse(r['record_date'] as String? ?? '');
              final due = DateTime.tryParse(r['due_date'] as String? ?? '');
              final days = due == null ? null : _daysUntil(due);
              final expired = isLatest && days != null && days < 0;
              final soon = isLatest && days != null && days >= 0 && days <= 30;
              final color = expired ? red : soon ? accent : green;
              final status = !isLatest ? 'Previous record' : days == null ? 'Date not set' : expired ? 'Overdue by ${days.abs()} days' : days == 0 ? 'Due today' : soon ? 'Due in $days days' : 'Upcoming';
              return Container(padding: const EdgeInsets.all(13), decoration: BoxDecoration(color: const Color(0xFF0C2240), borderRadius: BorderRadius.circular(13), border: Border.all(color: line)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(recordDate == null ? 'Record date unavailable' : fmt(recordDate), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                    const SizedBox(height: 4),
                    Text(cash((r['amount'] as num).toDouble()), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: ink)),
                  ])),
                  _statusChip(isLatest ? (expired ? 'OVERDUE' : soon ? 'DUE SOON' : days == 0 ? 'DUE TODAY' : 'UPCOMING') : 'PREVIOUS', isLatest ? color : muted),
                  IconButton(tooltip: 'Delete record', visualDensity: VisualDensity.compact, onPressed: () async {
                    final yes = await showDialog<bool>(context: context, builder: (d) => AlertDialog(title: const Text('Delete record?'), content: const Text('Its linked expense will also be deleted.'), actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Delete'))]));
                    if (yes != true) return;
                    await DatabaseHelper.instance.deleteVehicleRecord(r['id'] as int);
                    await cancelVehicleReminders(r['id'] as int);
                    await load();
                  }, icon: const Icon(Icons.delete_outline, color: red)),
                ]),
                if ((r['remarks'] as String? ?? '').trim().isNotEmpty) Padding(padding: const EdgeInsets.only(top: 5), child: Text((r['remarks'] as String).trim(), style: TextStyle(fontSize: 12, color: muted))),
                const Divider(height: 18),
                Row(children: [
                  Icon(Icons.event_available_outlined, size: 16, color: muted),
                  const SizedBox(width: 6),
                  Expanded(child: Text(due == null ? 'Next due date not set' : 'Next due: ${fmt(due)}', style: TextStyle(fontSize: 12, color: muted))),
                  if (isLatest && due != null) _statusChip(status, color),
                ]),
              ]));
            },
          ))),
      ]),
    );
  }

}


/// Gradient header card with two soft circles for depth.
class HeroCard extends StatelessWidget {
  const HeroCard({super.key, required this.colors, required this.child});
  final List<Color> colors;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
      borderRadius: BorderRadius.circular(28),
      boxShadow: [BoxShadow(color: colors.last.withValues(alpha: .30), blurRadius: 22, offset: const Offset(0, 10))],
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: Stack(
        children: [
          Positioned(top: -50, right: -30, child: _bubble(150)),
          Positioned(bottom: -70, right: 60, child: _bubble(120)),
          Padding(padding: const EdgeInsets.all(22), child: SizedBox(width: double.infinity, child: child)),
        ],
      ),
    ),
  );

  Widget _bubble(double size) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: .08)),
  );
}

class _DonutPainter extends CustomPainter {
  _DonutPainter(this.slices);
  final List<(double, Color)> slices;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 16.0;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    var start = -math.pi / 2;
    for (final (share, color) in slices) {
      final sweep = share * math.pi * 2;
      // A small gap separates neighbouring slices; a single slice stays closed.
      final gap = slices.length > 1 ? math.min(.05, sweep / 2) : 0.0;
      canvas.drawArc(rect, start + gap / 2, sweep - gap, false, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = color);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter old) => true;
}

Widget bigAmount(double value, double size) => FittedBox(
  fit: BoxFit.scaleDown,
  alignment: Alignment.centerLeft,
  child: Text(cash(value), style: TextStyle(color: Colors.white, fontSize: size, fontWeight: FontWeight.w800)),
);

Widget iconBadge(IconData icon, Color color, {double size = 44}) => Container(
  width: size,
  height: size,
  decoration: BoxDecoration(color: color.withValues(alpha: .13), borderRadius: BorderRadius.circular(size * .34)),
  child: Icon(icon, color: color, size: size * .5),
);

Widget emptyState(IconData icon, String text) => Container(
  width: double.infinity,
  padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 16),
  decoration: card(),
  child: Column(
    children: [
      iconBadge(icon, primary, size: 52),
      const SizedBox(height: 10),
      Text(text, textAlign: TextAlign.center, style: const TextStyle(color: muted, fontWeight: FontWeight.w600)),
    ],
  ),
);

Widget actionCard(String label, IconData icon, List<Color> colors, VoidCallback onTap) => Material(
  borderRadius: BorderRadius.circular(22),
  clipBehavior: Clip.antiAlias,
  child: Ink(
    decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors)),
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white, size: 30),
            const SizedBox(height: 10),
            Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
          ],
        ),
      ),
    ),
  ),
);

Widget _dialogError(String text) => Padding(
  padding: const EdgeInsets.only(top: 10),
  child: Align(
    alignment: Alignment.centerLeft,
    child: Text(text, style: const TextStyle(color: red, fontSize: 12, fontWeight: FontWeight.w600)),
  ),
);

Widget detail(String label, String value) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 6),
  child: Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text(label, style: const TextStyle(color: muted)),
      Flexible(child: Text(value, textAlign: TextAlign.end)),
    ],
  ),
);

InputDecoration deco(String label, IconData icon) => InputDecoration(
  labelText: label,
  prefixIcon: Icon(icon, size: 20, color: const Color(0xFF9FB0CC)),
  filled: true,
  fillColor: surface,
  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 17),
  labelStyle: const TextStyle(color: Color(0xFF9FB0CC), fontSize: 14),
  floatingLabelStyle: const TextStyle(
    color: primary,
    fontWeight: FontWeight.w600,
  ),
  border: OutlineInputBorder(
    borderRadius: BorderRadius.circular(15),
    borderSide: const BorderSide(color: Color(0xFF24426B)),
  ),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(15),
    borderSide: const BorderSide(color: Color(0xFF24426B)),
  ),
  focusedBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(15),
    borderSide: const BorderSide(color: primary, width: 1.6),
  ),
  errorBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(15),
    borderSide: const BorderSide(color: red),
  ),
);

BoxDecoration card() => BoxDecoration(
  color: surface,
  borderRadius: BorderRadius.circular(22),
  border: Border.all(color: const Color(0xFF1E3A62), width: 0.8),
  boxShadow: const [
    BoxShadow(color: Color(0x40000000), blurRadius: 18, offset: Offset(0, 6)),
  ],
);
String fmt(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
String cash(double v) {
  final negative = v < 0;
  final parts = v.abs().toStringAsFixed(2).split('.');
  final grouped = parts[0].replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
  return '${negative ? '-' : ''}रु. $grouped.${parts[1]}';
}

