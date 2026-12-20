import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'database/database_helper.dart';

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

const primary = Color(0xFF6257D9);
const navy = Color(0xFF242044);
const background = Color(0xFFF7F6FC);
const surfaceTint = Color(0xFFECEAFF);
const green = Color(0xFF16A779);
const red = Color(0xFFE65C69);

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
        brightness: Brightness.light,
        surface: Colors.white,
      ),
      fontFamily: 'Roboto',
      textTheme: const TextTheme(
        headlineSmall: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: navy, height: 1.15),
        titleLarge: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: navy),
        titleMedium: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: navy),
        bodyLarge: TextStyle(fontSize: 14, color: navy, height: 1.35),
        bodyMedium: TextStyle(fontSize: 13, color: navy, height: 1.35),
        labelLarge: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: background,
        foregroundColor: navy,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: navy, fontSize: 20, fontWeight: FontWeight.w800,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: surfaceTint,
        elevation: 8,
        height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
          fontSize: 11,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w800 : FontWeight.w500,
          color: states.contains(WidgetState.selected) ? primary : Colors.grey.shade600,
        )),
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFFF8F7FD),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: Color(0xFFEAE8F4))),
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
          side: const BorderSide(color: Color(0xFFDCD8F7)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: const Color(0xFFF1F0FA), selectedColor: surfaceTint,
        side: BorderSide.none, labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: navy),
        secondaryLabelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: primary),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 7),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: primary,
        foregroundColor: Colors.white,
        elevation: 3,
        shape: StadiumBorder(),
      ),
      iconTheme: const IconThemeData(color: navy, size: 22),
    ),
    home: const DashboardScreen(),
  );
}

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  int tab = 0;
  final trackerKey = GlobalKey<_TrackerPageState>();
  bool loading = true;
  List<Expense> transactions = [];
  String displayUsername = 'User';
  String historyType = 'All';
  String historyCategory = 'All';

  @override
  void initState() {
    super.initState();
    refresh();
    loadUsername();
  }

  Future<void> loadUsername() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/profile_info.json');
      if (await file.exists()) {
        final data =
        jsonDecode(await file.readAsString()) as Map<String, dynamic>;
        final saved = (data['username'] as String? ?? '').trim();
        if (saved.isNotEmpty && mounted) {
          setState(() => displayUsername = saved);
        }
      }
    } catch (_) {}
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

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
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
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () async {
                      final n = double.tryParse(amount.text.trim());
                      if (name.text.trim().isEmpty || n == null || n <= 0) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Enter a name and valid amount'),
                          ),
                        );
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
    name.dispose();
    amount.dispose();
    remarks.dispose();
    if (saved == true) {
      await refresh();
      message('Income saved');
    }
  }

  Future<void> chooseTransactionType() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const CircleAvatar(backgroundColor: Color(0xFFE5F6EF), child: Icon(Icons.savings_outlined, color: green)),
                title: const Text('Add income', style: TextStyle(fontWeight: FontWeight.w700)),
                onTap: () => Navigator.pop(sheet, 'income'),
              ),
              ListTile(
                leading: const CircleAvatar(backgroundColor: Color(0xFFFFECEE), child: Icon(Icons.receipt_long_outlined, color: red)),
                title: const Text('Add expense', style: TextStyle(fontWeight: FontWeight.w700)),
                onTap: () => Navigator.pop(sheet, 'expense'),
              ),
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
      backgroundColor: Colors.white,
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
      listPage(true),
      listPage(false),
      TrackerPage(key: trackerKey),
      history(),
      const ProfilePage(),
    ];
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 64,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tab == 0
                  ? 'Expense Tracker'
                  : [
                'Home',
                'Income',
                'Expenses',
                'Vehicle tracker',
                'History',
                'Profile',
              ][tab],
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: navy,
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: IconButton.filledTonal(
              tooltip: 'Profile',
              onPressed: () => setState(() => tab = 5),
              style: IconButton.styleFrom(
                backgroundColor: surfaceTint, foregroundColor: primary,
                fixedSize: const Size(42, 42),
              ),
              icon: const Icon(Icons.person_rounded, size: 21),
            ),
          ),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : IndexedStack(index: tab, children: pages),
      floatingActionButton: tab < 3
          ? FloatingActionButton.extended(
        onPressed: tab == 1
            ? addIncome
            : tab == 2
            ? addExpense
            : chooseTransactionType,
        backgroundColor: primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: Text(
          tab == 1
              ? 'Add income'
              : tab == 2
              ? 'Add expense'
              : 'Add',
        ),
      )
          : null,
      bottomNavigationBar: NavigationBar(
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        selectedIndex: tab == 5 ? 0 : tab,
        onDestinationSelected: (v) {
          setState(() => tab = v);
          if (v == 0 || v == 2 || v == 4) refresh();
          if (v == 3) trackerKey.currentState?.load();
          if (v == 0) loadUsername();
        },
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_rounded), label: 'Home'),
          NavigationDestination(
            icon: Icon(Icons.savings_outlined),
            label: 'Income',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            label: 'Expenses',
          ),
          NavigationDestination(
            icon: Icon(Icons.two_wheeler_rounded),
            label: 'Tracker',
          ),
          NavigationDestination(
            icon: Icon(Icons.history_rounded),
            label: 'History',
          ),
        ],
      ),
    );
  }

  Widget home() => ListView(
    padding: const EdgeInsets.fromLTRB(18, 16, 18, 104),
    children: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF766CF0), Color(0xFF4E46B8)],
              ),
              borderRadius: BorderRadius.circular(17),
              boxShadow: [
                BoxShadow(
                  color: primary.withValues(alpha: .22),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(17),
              child: Image.asset(
                'assets/app_icon.png',
                width: 54,
                height: 54,
                fit: BoxFit.cover,
              ),
            ),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Text(
              'Welcome back, ${displayUsername.isEmpty ? 'User' : displayUsername}!',
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: navy,
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 20),
      Container(
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF25284E), Color(0xFF625BCE)],
          ),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Total balance',
              style: TextStyle(color: Colors.white70),
            ),
            const SizedBox(height: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                cash(balance),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 30,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'This month: ${cash(monthlyIncome - monthlySpending)}',
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
        ),
      ),
      const SizedBox(height: 18),
      Row(
        children: [
          Expanded(child: summary('Monthly income', monthlyIncome, green)),
          const SizedBox(width: 10),
          Expanded(child: summary('Monthly expenses', monthlySpending, red)),
        ],
      ),
      const SizedBox(height: 22),
      const Text(
        'Monthly income & expenses',
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.bold,
          color: navy,
        ),
      ),
      const SizedBox(height: 10),
      monthlyFinanceChart(),
      const SizedBox(height: 22),
      Row(
        children: [
          const Expanded(
            child: Text(
              'Recent transactions',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: navy),
            ),
          ),
          if (transactions.length > 5)
            TextButton(
              onPressed: () => setState(() => tab = 4),
              child: const Text('View all'),
            ),
        ],
      ),
      const SizedBox(height: 6),
      if (transactions.isEmpty)
        Container(
          padding: const EdgeInsets.symmetric(vertical: 28),
          decoration: card(),
          child: const Center(child: Text('No transactions yet', style: TextStyle(color: Colors.black54))),
        )
      else
        ...transactions.take(5).map(tile),
    ],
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
              Text('Last 6 months', style: TextStyle(color: Colors.grey.shade600, fontSize: 11)),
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
                              Flexible(child: Container(width: 13, height: incomeHeight, decoration: BoxDecoration(color: green, borderRadius: const BorderRadius.vertical(top: Radius.circular(4))))),
                              const SizedBox(width: 4),
                              Flexible(child: Container(width: 13, height: expenseHeight, decoration: BoxDecoration(color: red, borderRadius: const BorderRadius.vertical(top: Radius.circular(4))))),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(month['label'] as String, style: const TextStyle(fontSize: 11, color: Colors.grey)),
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
              child: Center(child: Text('No income or expense records yet', style: TextStyle(color: Colors.grey.shade600, fontSize: 12))),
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

  Widget summary(String title, double amount, Color color) => Container(
    padding: const EdgeInsets.all(16),
    decoration: card(),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(color: Colors.grey)),
        const SizedBox(height: 6),
        Text(
          cash(amount),
          style: TextStyle(
            color: color,
            fontWeight: FontWeight.bold,
            fontSize: 18,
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
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: isIncome ? const Color(0xFFE5F6EF) : const Color(0xFFFFECEE),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(isIncome ? 'Total income' : 'Total expenses'),
              const SizedBox(height: 8),
              Text(
                cash(total),
                style: TextStyle(
                  fontSize: 27,
                  fontWeight: FontWeight.bold,
                  color: isIncome ? green : red,
                ),
              ),
              Text('${items.length} transactions'),
            ],
          ),
        ),
        const SizedBox(height: 18),
        if (items.isEmpty) const Text('No records yet') else ...items.map(tile),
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
        const Text(
          'Transaction history',
          style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold, color: navy),
        ),
        const SizedBox(height: 5),
        const Text('Browse your expenses by category or transaction type.',
            style: TextStyle(color: Colors.black54)),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: historyType == 'Income' ? const Color(0xFFE5F6EF) : const Color(0xFFFFECEE),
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
                    style: const TextStyle(color: Colors.black54),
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
              Text('${filtered.length} records', style: const TextStyle(color: Colors.black54)),
            ],
          ),
        ),
        const SizedBox(height: 18),
        const Text('Transaction type', style: TextStyle(fontWeight: FontWeight.w700, color: navy)),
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
        const Text('Expense category', style: TextStyle(fontWeight: FontWeight.w700, color: navy)),
        const SizedBox(height: 8),
        if (expenseCategories.isEmpty)
          const Text('Categories will appear when you add expenses.', style: TextStyle(color: Colors.black54))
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
          const Text('Spending by category', style: TextStyle(fontWeight: FontWeight.w700, color: navy)),
          const SizedBox(height: 8),
          ...categorySummaryRows(categoryTotals),
        ],
        const SizedBox(height: 8),
        if (filtered.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: Center(child: Text('No transactions match these filters.')),
          )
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
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(entry.key, style: const TextStyle(fontWeight: FontWeight.w600, color: navy))),
              Text(cash(entry.value), style: const TextStyle(fontWeight: FontWeight.bold, color: red)),
            ]),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: maxValue == 0 ? 0 : entry.value / maxValue,
                minHeight: 7,
                backgroundColor: const Color(0xFFF0EFF8),
                color: primary,
              ),
            ),
          ]),
        ),
      ),
    )).toList();
  }

  Widget tile(Expense e) {
    final color = e.isIncome ? green : red;
    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 9),
      child: ListTile(
        onTap: () => details(e),
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: .12),
          child: Icon(
            e.isIncome ? Icons.savings_outlined : Icons.receipt_long_outlined,
            color: color,
          ),
        ),
        title: Text(
          e.title,
          style: const TextStyle(fontWeight: FontWeight.w600, color: navy),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!e.isIncome)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: primary.withValues(alpha: .10),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    e.category.trim().isEmpty ? 'Others' : e.category,
                    style: const TextStyle(
                      color: primary,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                )
              else
                const Text('Income', style: TextStyle(color: green, fontSize: 11, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(fmt(e.date), style: const TextStyle(color: Colors.black54, fontSize: 12)),
            ],
          ),
        ),
        trailing: Text(
          '${e.isIncome ? '+' : '-'}${cash(e.amount)}',
          style: TextStyle(color: color, fontWeight: FontWeight.bold),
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
      await txn.execute("""
        CREATE TABLE IF NOT EXISTS catalogue_seed_state (
          seed_key TEXT PRIMARY KEY
        )
      """);

      final seeded = await txn.query(
        'catalogue_seed_state',
        where: 'seed_key = ?',
        whereArgs: ['starter_foods_v1'],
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

      final existingRows = await txn.query('catalogue_items', columns: ['name']);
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
          });
        }
      }

      await txn.insert('catalogue_seed_state', {
        'seed_key': 'starter_foods_v1',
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
    name.dispose();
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
    name.dispose();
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
    quantity.dispose();
    amount.dispose();
    description.dispose();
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
                const Text('Choose category', style: TextStyle(fontWeight: FontWeight.w700, color: navy)),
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
                Text('${filteredItems.length} items', style: const TextStyle(color: Colors.black54, fontSize: 12)),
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
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(
                    color: Color(0xFFE7E8F0),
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
                  color: Colors.white,
                  elevation: 0,
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    onTap: () => useItem(item),
                    leading: CircleAvatar(
                      backgroundColor: background,
                      foregroundImage: bytes != null
                          ? MemoryImage(bytes)
                          : null,
                      child: bytes == null
                          ? const Icon(Icons.shopping_bag_rounded)
                          : null,
                    ),
                    title: Text(
                      '${index + 1}.  ${item['name']}',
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
  const ProfilePage({super.key});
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

  Future<File> get profileFile async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/profile_info.json');
  }

  @override
  void initState() {
    super.initState();
    loadProfile();
  }

  Future<void> loadProfile() async {
    try {
      final file = await profileFile;
      if (await file.exists()) {
        final data =
        jsonDecode(await file.readAsString()) as Map<String, dynamic>;
        first.text = data['first'] ?? first.text;
        last.text = data['last'] ?? last.text;
        username.text = data['username'] ?? username.text;
        phone.text = data['phone'] ?? phone.text;
        bike.text = data['bike'] ?? bike.text;
        model.text = data['model'] ?? model.text;
        purchased.text = data['purchased'] ?? purchased.text;
      }
    } catch (_) {}
    try {
      final saved = await DatabaseHelper.instance.getProfileData();
      if (saved != null && saved['image_data'] != null) {
        profilePhotoData = saved['image_data'] as Uint8List;
      } else {
        // Import a photo saved by an older app version into SQLite once.
        final legacyFile = await profileFile;
        if (await legacyFile.exists()) {
          final old = jsonDecode(
            await legacyFile.readAsString(),
          ) as Map<String, dynamic>;
          final oldPath = old['profilePhotoPath'] as String?;
          if (oldPath != null && await File(oldPath).exists()) {
            profilePhotoData = await compressPhotoUnder1MB(oldPath);
            await DatabaseHelper.instance.saveProfileData(
              jsonEncode(old),
              imageData: profilePhotoData,
            );
          }
        }
      }
    } catch (_) {}
    if (mounted) setState(() => loaded = true);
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
    final file = await profileFile;
    await file.writeAsString(jsonEncode(data));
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
      ('Username', username),
      ('Contact number', phone),
    ]
        : <(String, TextEditingController)>[
      ('Bike name', bike),
      ('Model number', model),
      ('Purchased date', purchased),
    ];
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
    if (ok == true) await saveProfile();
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
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF25284E), Color(0xFF625BCE)],
            ),
            borderRadius: BorderRadius.circular(20),
          ),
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
                    backgroundColor: const Color(0xFFEDEBFF),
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
            _profileLine('Username', username.text),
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
      ],
    );
  }

  Widget _profileCard({
    required String title,
    required IconData icon,
    required VoidCallback onEdit,
    required List<Widget> children,
  }) => Card(
    color: Colors.white,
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
          child: Text(label, style: const TextStyle(color: Colors.grey)),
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
  const TrackerPage({super.key});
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
        const Text('The amount is also added to Expenses.', style: TextStyle(fontSize: 12, color: Colors.grey)),
        if (error != null) _dialogError(error!),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(dc, false), child: const Text('Cancel')), FilledButton(onPressed: () { final v = double.tryParse(amount.text.trim()); if (v == null || v <= 0) { setD(() => error = 'Enter a valid amount'); return; } if (dueDate.isBefore(recordDate)) { setD(() => error = 'Next due date must be after the record date'); return; } Navigator.pop(dc, true); }, child: const Text('Save'))],
    )));
    if (ok == true) {
      final id = await DatabaseHelper.instance.insertVehicleRecord({'record_type': type, 'record_date': recordDate.toIso8601String(), 'due_date': dueDate.toIso8601String(), 'amount': double.parse(amount.text.trim()), 'remarks': note.text.trim(), 'image_path': null});
      await scheduleVehicleReminder(id: id, title: type == 'bluebook' ? 'Blue-book renewal reminder' : 'Vehicle service reminder', dueDate: dueDate);
      await load();
    }
    amount.dispose(); note.dispose();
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
        Text(isFirstFuelEntry ? 'Your current ODO is saved as the starting reading once. Add a new ODO reading with each later fuel entry to calculate mileage.' : 'Mileage is calculated from the distance since the previous ODO reading divided by litres added.', style: const TextStyle(fontSize: 11, color: Colors.grey)),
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
    odo.dispose(); litres.dispose(); price.dispose(); note.dispose();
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
      const Text('Vehicle tracker', style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold, color: navy)),
      const SizedBox(height: 6), const Text('Mileage, fuel expenses, renewal dates and service history.'),
      const SizedBox(height: 16),
      Container(padding: const EdgeInsets.all(16), decoration: card(), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [const Icon(Icons.speed, color: primary), const SizedBox(width: 8), const Expanded(child: Text('Mileage tracker', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold))), IconButton(onPressed: addFuel, icon: const Icon(Icons.add_circle_outline))]),
        Row(children: [Expanded(child: _metric('Latest odometer', latestOdo == null ? '—' : '${latestOdo.toStringAsFixed(0)} km')), Expanded(child: _metric('Last distance', distance == null ? '—' : '${distance.toStringAsFixed(1)} km')), Expanded(child: _metric('Mileage', latestKmL == null ? '—' : '${latestKmL.toStringAsFixed(2)} km/L'))]),
        const SizedBox(height: 8), const Text('Mileage is estimated from the difference between consecutive odometer readings divided by litres entered for the latest fill.', style: TextStyle(fontSize: 11, color: Colors.grey)),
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

  Widget _metric(String label, String value) => Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: const TextStyle(fontSize: 11, color: Colors.grey)), const SizedBox(height: 4), Text(value, style: const TextStyle(fontWeight: FontWeight.bold, color: navy))]));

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
    final color = expired ? red : soon ? Colors.deepOrange : Colors.green.shade700;
    final status = latest == null ? 'Not added yet' : due == null ? 'Date not set' : expired ? 'Overdue by ${days.abs()} days' : days == 0 ? 'Due today' : soon ? 'Due in $days days' : 'Upcoming';
    final recorded = latest == null ? null : DateTime.tryParse(latest['record_date'] as String? ?? '');
    final total = due == null || recorded == null ? 1 : DateTime(due.year,due.month,due.day).difference(DateTime(recorded.year,recorded.month,recorded.day)).inDays.abs().clamp(1,100000);
    final progress = days == null ? 0.0 : (1 - days / total).clamp(0.0,1.0);
    return Container(padding: const EdgeInsets.all(15), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.grey.shade200)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [Container(width: 38,height: 38,decoration: BoxDecoration(color: primary.withValues(alpha:.10),borderRadius: BorderRadius.circular(11)),child: Icon(icon,color:primary)), const SizedBox(width:10), Expanded(child: Text(title,style: const TextStyle(fontWeight:FontWeight.w700,fontSize:14))), if (due != null) _statusChip(expired ? 'OVERDUE' : soon ? 'DUE SOON' : 'UPCOMING',color)]),
      const SizedBox(height:12), Text(status,style:TextStyle(fontSize:17,fontWeight:FontWeight.w800,color:latest == null ? Colors.grey : color)), const SizedBox(height:4),
      Text(due == null ? 'Add a record to track the due date' : 'Next due: ${fmt(due)}',style:TextStyle(fontSize:12,color:Colors.grey.shade600)),
      if (due != null) ...[const SizedBox(height:12),ClipRRect(borderRadius:BorderRadius.circular(8),child:LinearProgressIndicator(value:progress,minHeight:6,backgroundColor:Colors.grey.shade100,valueColor:AlwaysStoppedAnimation<Color>(color)))],
      Align(alignment:Alignment.centerRight,child:TextButton.icon(onPressed:()=>add(title == 'Blue-book renewal' ? 'bluebook':'service'),icon:const Icon(Icons.add,size:16),label:const Text('Add record'))),
    ]));
  }

  Widget _recordSection(String title, String type, List<Map<String,dynamic>> data, IconData icon) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.grey.shade200)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(width: 38, height: 38, decoration: BoxDecoration(color: primary.withValues(alpha: .10), borderRadius: BorderRadius.circular(11)), child: Icon(icon, color: primary)),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            Text('${data.length} ${data.length == 1 ? 'record' : 'records'}', style: TextStyle(color: Colors.grey.shade600, fontSize: 11)),
          ])),
          FilledButton.tonalIcon(onPressed: () => add(type), icon: const Icon(Icons.add, size: 17), label: const Text('Add')),
        ]),
        const SizedBox(height: 10),
        if (data.isEmpty)
          Container(width: double.infinity, padding: const EdgeInsets.all(18), decoration: BoxDecoration(color: const Color(0xFFF7F8FC), borderRadius: BorderRadius.circular(12)), child: Column(children: [
            Icon(Icons.event_note_outlined, size: 28, color: Colors.grey.shade500),
            const SizedBox(height: 7),
            Text('No ${type == 'bluebook' ? 'renewal' : 'service'} records yet', style: TextStyle(color: Colors.grey.shade700, fontWeight: FontWeight.w600)),
            const SizedBox(height: 3),
            Text('Tap Add to save your first record', style: TextStyle(color: Colors.grey.shade500, fontSize: 12)),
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
              final color = expired ? red : soon ? Colors.deepOrange : Colors.green.shade700;
              final status = !isLatest ? 'Previous record' : days == null ? 'Date not set' : expired ? 'Overdue by ${days.abs()} days' : days == 0 ? 'Due today' : soon ? 'Due in $days days' : 'Upcoming';
              return Container(padding: const EdgeInsets.all(13), decoration: BoxDecoration(color: const Color(0xFFF9FAFD), borderRadius: BorderRadius.circular(13), border: Border.all(color: Colors.grey.shade100)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(recordDate == null ? 'Record date unavailable' : fmt(recordDate), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                    const SizedBox(height: 4),
                    Text(cash((r['amount'] as num).toDouble()), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: navy)),
                  ])),
                  _statusChip(isLatest ? (expired ? 'OVERDUE' : soon ? 'DUE SOON' : days == 0 ? 'DUE TODAY' : 'UPCOMING') : 'PREVIOUS', isLatest ? color : Colors.blueGrey),
                  IconButton(tooltip: 'Delete record', visualDensity: VisualDensity.compact, onPressed: () async {
                    await DatabaseHelper.instance.deleteVehicleRecord(r['id'] as int);
                    await cancelVehicleReminders(r['id'] as int);
                    await load();
                  }, icon: const Icon(Icons.delete_outline, color: red)),
                ]),
                if ((r['remarks'] as String? ?? '').trim().isNotEmpty) Padding(padding: const EdgeInsets.only(top: 5), child: Text((r['remarks'] as String).trim(), style: TextStyle(fontSize: 12, color: Colors.grey.shade700))),
                const Divider(height: 18),
                Row(children: [
                  Icon(Icons.event_available_outlined, size: 16, color: Colors.grey.shade600),
                  const SizedBox(width: 6),
                  Expanded(child: Text(due == null ? 'Next due date not set' : 'Next due: ${fmt(due)}', style: TextStyle(fontSize: 12, color: Colors.grey.shade700))),
                  if (isLatest && due != null) _statusChip(status, color),
                ]),
              ]));
            },
          ))),
      ]),
    );
  }

}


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
      Text(label, style: const TextStyle(color: Colors.grey)),
      Flexible(child: Text(value, textAlign: TextAlign.end)),
    ],
  ),
);

InputDecoration deco(String label, IconData icon) => InputDecoration(
  labelText: label,
  prefixIcon: Icon(icon, size: 20, color: const Color(0xFF77758F)),
  filled: true,
  fillColor: Colors.white,
  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 17),
  labelStyle: const TextStyle(color: Color(0xFF77758F), fontSize: 14),
  floatingLabelStyle: const TextStyle(
    color: primary,
    fontWeight: FontWeight.w600,
  ),
  border: OutlineInputBorder(
    borderRadius: BorderRadius.circular(15),
    borderSide: const BorderSide(color: Color(0xFFE5E6EF)),
  ),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(15),
    borderSide: const BorderSide(color: Color(0xFFE5E6EF)),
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
  color: Colors.white,
  borderRadius: BorderRadius.circular(22),
  border: Border.all(color: const Color(0xFFEDEBF6), width: 0.8),
  boxShadow: const [
    BoxShadow(color: Color(0x0D29205C), blurRadius: 18, offset: Offset(0, 6)),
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

