import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'database/database_helper.dart';

final FlutterLocalNotificationsPlugin vehicleNotifications = FlutterLocalNotificationsPlugin();

Future<void> initializeVehicleNotifications() async {
  tz_data.initializeTimeZones();
  tz.setLocalLocation(tz.getLocation('Asia/Kathmandu'));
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

Future<void> scheduleVehicleReminder({required int id, required String title, required DateTime dueDate}) async {
  const details = NotificationDetails(
    android: AndroidNotificationDetails('vehicle_reminders', 'Vehicle reminders', channelDescription: 'Blue-book renewal and vehicle service reminders', importance: Importance.max, priority: Priority.high),
    iOS: DarwinNotificationDetails(),
  );
  for (final daysBefore in [30, 7, 0]) {
    final when = DateTime(dueDate.year, dueDate.month, dueDate.day).subtract(Duration(days: daysBefore)).add(const Duration(hours: 9));
    if (when.isAfter(DateTime.now())) {
      await vehicleNotifications.zonedSchedule(
        id: id * 10 + daysBefore,
        title: title,
        body: daysBefore == 0 ? 'Due today' : 'Due in $daysBefore days',
        scheduledDate: tz.TZDateTime.from(when, tz.local),
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }
}

const primary = Color(0xFF635BDB);
const navy = Color(0xFF191B3A);
const background = Color(0xFFF6F7FC);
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
      colorScheme: ColorScheme.fromSeed(seedColor: primary),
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
  bool loading = true;
  List<Expense> transactions = [];
  String displayUsername = 'User';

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
        if (saved.isNotEmpty && mounted)
          setState(() => displayUsername = saved);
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
                  value: category,
                  decoration: deco('Category', Icons.category_outlined),
                  items: ['Salary', 'Business', 'Freelance', 'Gift', 'Other']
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
      const TrackerPage(),
      history(),
      const ProfilePage(),
    ];
    return Scaffold(
      appBar: AppBar(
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
          IconButton(
            onPressed: () => setState(() => tab = 4),
            icon: const Icon(Icons.notifications_active_outlined),
          ),
          IconButton(
            onPressed: () => setState(() => tab = 5),
            icon: const Icon(Icons.person_rounded),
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
            : () => setState(() => tab = 2),
        backgroundColor: primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: Text(
          tab == 1
              ? 'Add income'
              : tab == 2
              ? 'Add expense'
              : 'Add transaction',
        ),
      )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (v) {
          setState(() => tab = v);
          if (v == 0 || v == 2 || v == 4) refresh();
          if (v == 0 || v == 5) loadUsername();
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
          NavigationDestination(
            icon: Icon(Icons.person_rounded),
            label: 'Profile',
          ),
        ],
      ),
    );
  }

  Widget home() => ListView(
    padding: const EdgeInsets.all(18),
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
            Text(
              cash(balance),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 30,
                fontWeight: FontWeight.bold,
              ),
            ),
            const Divider(color: Colors.white24, height: 28),
            Text(
              'This month income  ${cash(monthlyIncome)}',
              style: const TextStyle(color: Colors.white),
            ),
            Text(
              'This month expenses  ${cash(monthlySpending)}',
              style: const TextStyle(color: Colors.white),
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
      Container(
        height: 370,
        padding: const EdgeInsets.all(14),
        decoration: card(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Recent transactions',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: navy,
                    ),
                  ),
                ),
                Text(
                  '${transactions.length} records',
                  style: const TextStyle(color: Colors.grey, fontSize: 12),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Expanded(
              child: transactions.isEmpty
                  ? const Center(child: Text('No transactions yet'))
                  : Scrollbar(
                child: ListView.separated(
                  padding: EdgeInsets.zero,
                  itemCount: transactions.length,
                  itemBuilder: (context, index) => tile(transactions[index]),
                  separatorBuilder: (_, __) => const SizedBox(height: 2),
                ),
              ),
            ),
          ],
        ),
      ),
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

  String _chartAmount(double value) {
    if (value >= 10000000) return 'रु.${(value / 10000000).toStringAsFixed(1)}Cr';
    if (value >= 100000) return 'रु.${(value / 100000).toStringAsFixed(1)}L';
    if (value >= 1000) return 'रु.${(value / 1000).toStringAsFixed(1)}K';
    return 'रु.${value.toStringAsFixed(0)}';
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
      padding: const EdgeInsets.all(18),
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

  Widget history() => ListView(
    padding: const EdgeInsets.all(18),
    children: [
      const Text(
        'All transactions',
        style: TextStyle(
          fontSize: 23,
          fontWeight: FontWeight.bold,
          color: navy,
        ),
      ),
      const SizedBox(height: 14),
      if (transactions.isEmpty)
        const Text('No transaction history')
      else
        ...transactions.map(tile),
    ],
  );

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
        subtitle: Text('${e.category} • ${fmt(e.date)}'),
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
  List<Map<String, dynamic>> savedItems = [];
  bool loading = true;
  final picker = ImagePicker();
  final TextEditingController searchController = TextEditingController();
  String searchQuery = '';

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
    if (mounted)
      setState(() {
        savedItems = rows;
        loading = false;
      });
  }

  Future<void> addItem() async {
    final name = TextEditingController();
    Uint8List? imageData;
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
                      if (context.mounted)
                        ScaffoldMessenger.of(
                          context,
                        ).showSnackBar(SnackBar(content: Text(e.toString())));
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
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Enter an item name')),
                  );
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
                      if (context.mounted)
                        ScaffoldMessenger.of(
                          context,
                        ).showSnackBar(SnackBar(content: Text(e.toString())));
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
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, name.text.trim().isNotEmpty),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (result == true) {
      await DatabaseHelper.instance.updateCatalogueItem(item['id'] as int, {
        'name': name.text.trim(),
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
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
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
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Enter a valid quantity and amount'),
                  ),
                );
                return;
              }
              Navigator.pop(dialogContext, true);
            },
            child: const Text('Save Expense'),
          ),
        ],
      ),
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
          'category': 'Other',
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
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Saved expense: ${cash(total)}')),
        );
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
      return name.contains(query);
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
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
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
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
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
                    subtitle: const Text(
                      'Tap to add an expense',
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
    if (mounted)
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile saved on this phone')),
      );
  }

  Future<void> uploadProfilePhoto() async {
    final image = await profilePicker.pickImage(source: ImageSource.gallery);
    if (image == null) return;
    try {
      profilePhotoData = await compressPhotoUnder1MB(image.path);
      await saveProfile();
      if (mounted) setState(() {});
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Photo saved in database (${(profilePhotoData!.length / 1024).toStringAsFixed(0)} KB)',
            ),
          ),
        );
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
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
      padding: const EdgeInsets.all(18),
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
                      '${first.text} ${last.text}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      '@${username.text}',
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
    final ok = await showDialog<bool>(context: context, builder: (dc) => StatefulBuilder(builder: (context, setD) => AlertDialog(
      title: Text(type == 'bluebook' ? 'Blue-book renewal' : 'Vehicle service'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: deco('Amount (NPR रु.)', Icons.payments_outlined)),
        const SizedBox(height: 10), TextField(controller: note, maxLines: 2, decoration: deco('Remarks / service details', Icons.notes_rounded)),
        OutlinedButton.icon(onPressed: () async { final p = await showDatePicker(context: context, initialDate: recordDate, firstDate: DateTime(2000), lastDate: DateTime(2100)); if (p != null) setD(() => recordDate = p); }, icon: const Icon(Icons.calendar_month), label: Text('Record date: ${fmt(recordDate)}')),
        OutlinedButton.icon(onPressed: () async { final p = await showDatePicker(context: context, initialDate: dueDate, firstDate: DateTime(2000), lastDate: DateTime(2100)); if (p != null) setD(() => dueDate = p); }, icon: const Icon(Icons.event), label: Text('Next due: ${fmt(dueDate)}')),
        const Text('The amount is also added to Expenses.', style: TextStyle(fontSize: 12, color: Colors.grey)),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(dc, false), child: const Text('Cancel')), FilledButton(onPressed: () { final v = double.tryParse(amount.text); if (v == null || v <= 0 || dueDate.isBefore(recordDate)) return; Navigator.pop(dc, true); }, child: const Text('Save'))],
    )));
    if (ok == true) {
      final id = await DatabaseHelper.instance.insertVehicleRecord({'record_type': type, 'record_date': recordDate.toIso8601String(), 'due_date': dueDate.toIso8601String(), 'amount': double.parse(amount.text), 'remarks': note.text.trim(), 'image_path': null});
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
    final ok = await showDialog<bool>(context: context, builder: (dc) => StatefulBuilder(builder: (context, setD) => AlertDialog(
      title: Text(isFirstFuelEntry ? 'Set starting odometer & add fuel' : 'Add fuel record'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: odo, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: deco(isFirstFuelEntry ? 'Current ODO reading (km) — one-time starting reading' : 'Current ODO reading (km)', Icons.speed)),
        const SizedBox(height: 10),
        TextField(controller: litres, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: deco('Fuel quantity (litres)', Icons.local_gas_station_outlined), onChanged: (_) => setD(() { totalCost = (double.tryParse(litres.text) ?? 0) * (double.tryParse(price.text) ?? 0); })),
        const SizedBox(height: 10),
        TextField(controller: price, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: deco('Price per litre (NPR रु.)', Icons.payments_outlined), onChanged: (_) => setD(() { totalCost = (double.tryParse(litres.text) ?? 0) * (double.tryParse(price.text) ?? 0); })),
        const SizedBox(height: 12),
        Container(width: double.infinity, padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: primary.withOpacity(.08), borderRadius: BorderRadius.circular(10)), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          const Text('Total fuel cost', style: TextStyle(fontWeight: FontWeight.w600)),
          Text(cash(totalCost), style: const TextStyle(fontWeight: FontWeight.bold, color: primary)),
        ])),
        const SizedBox(height: 10), TextField(controller: note, decoration: deco('Remarks (optional)', Icons.notes)),
        OutlinedButton.icon(onPressed: () async { final p = await showDatePicker(context: context, initialDate: date, firstDate: DateTime(2000), lastDate: DateTime(2100)); if (p != null) setD(() => date = p); }, icon: const Icon(Icons.calendar_month), label: Text('Date: ${fmt(date)}')),
        Text(isFirstFuelEntry ? 'Your current ODO is saved as the starting reading once. Add a new ODO reading with each later fuel entry to calculate mileage.' : 'Mileage is calculated from the distance since the previous ODO reading divided by litres added.', style: const TextStyle(fontSize: 11, color: Colors.grey)),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dc, false), child: const Text('Cancel')),
        FilledButton(onPressed: () {
          final o = double.tryParse(odo.text), l = double.tryParse(litres.text), p = double.tryParse(price.text);
          if (o == null || l == null || p == null || o <= 0 || l <= 0 || p <= 0) return;
          if (fuelRows.isNotEmpty && o <= (fuelRows.last['odometer'] as num).toDouble()) return;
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
    return ListView(padding: const EdgeInsets.all(18), children: [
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
      Row(children: [Expanded(child: _dueSummary('Blue-book renewal', blue, Icons.description_outlined)), const SizedBox(width: 10), Expanded(child: _dueSummary('Next service', service, Icons.build_circle_outlined))]),
      const SizedBox(height: 14), _recordSection('Blue-book renewal', 'bluebook', blue, Icons.description_outlined),
      const SizedBox(height: 14), _recordSection('Vehicle servicing', 'service', service, Icons.build_circle_outlined),
    ]);
  }

  Widget _metric(String label, String value) => Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: const TextStyle(fontSize: 11, color: Colors.grey)), const SizedBox(height: 4), Text(value, style: const TextStyle(fontWeight: FontWeight.bold, color: navy))]));

  Widget _dueSummary(String title, List<Map<String, dynamic>> data, IconData icon) {
    if (data.isEmpty) {
      return Container(padding: const EdgeInsets.all(12), decoration: card(), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(icon, color: primary), const SizedBox(height: 8), Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)), const SizedBox(height: 6), const Text('No date set', style: TextStyle(color: Colors.grey, fontSize: 12))]));
    }
    final latest = data.first;
    final due = DateTime.tryParse(latest['due_date'] as String? ?? '');
    final recorded = DateTime.tryParse(latest['record_date'] as String? ?? '');
    if (due == null) return const SizedBox.shrink();
    final today = DateTime.now();
    final remaining = DateTime(due.year, due.month, due.day).difference(DateTime(today.year, today.month, today.day)).inDays;
    final total = recorded == null ? 1 : DateTime(due.year, due.month, due.day).difference(DateTime(recorded.year, recorded.month, recorded.day)).inDays.abs().clamp(1, 100000);
    final progress = (1 - (remaining / total)).clamp(0.0, 1.0);
    final expired = remaining < 0;
    final dueSoon = remaining >= 0 && remaining <= 30;
    final statusColor = expired ? red : dueSoon ? Colors.orange : Colors.green;
    final status = expired ? 'Overdue by ${remaining.abs()} days' : remaining == 0 ? 'Due today' : '$remaining days left';
    return Container(padding: const EdgeInsets.all(12), decoration: card(), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Row(children: [Icon(icon, color: primary, size: 20), const SizedBox(width: 6), Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12), maxLines: 2))]), const SizedBox(height: 10), Text(status, style: TextStyle(color: statusColor, fontWeight: FontWeight.bold, fontSize: 14)), const SizedBox(height: 8), ClipRRect(borderRadius: BorderRadius.circular(8), child: LinearProgressIndicator(value: progress, minHeight: 8, backgroundColor: Colors.grey.shade200, valueColor: AlwaysStoppedAnimation<Color>(statusColor))), const SizedBox(height: 6), Text('Due ${fmt(due)}', style: const TextStyle(fontSize: 10, color: Colors.grey))]));
  }

  Widget _recordSection(String title, String type, List<Map<String,dynamic>> data, IconData icon) => Container(padding: const EdgeInsets.all(16), decoration: card(), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Row(children: [Icon(icon, color: primary), const SizedBox(width: 8), Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))), IconButton(onPressed: () => add(type), icon: const Icon(Icons.add_circle_outline))]), if (data.isEmpty) const Text('No records saved yet') else ...data.map((r) { final due = DateTime.tryParse(r['due_date'] as String? ?? ''); final days = due?.difference(DateTime.now()).inDays; return ListTile(contentPadding: EdgeInsets.zero, title: Text('${fmt(DateTime.parse(r['record_date'] as String))}  •  ${cash((r['amount'] as num).toDouble())}'), subtitle: Text('${r['remarks'] ?? ''}${due == null ? '' : '\nDue ${fmt(due)}${days == null ? '' : days < 0 ? ' • overdue' : ' • $days days left'}'}'), isThreeLine: true, trailing: IconButton(onPressed: () async { await DatabaseHelper.instance.deleteVehicleRecord(r['id'] as int); await vehicleNotifications.cancel(id: (r['id'] as int)*10+30); await vehicleNotifications.cancel(id: (r['id'] as int)*10+7); await vehicleNotifications.cancel(id: (r['id'] as int)*10); await load(); }, icon: const Icon(Icons.delete_outline, color: red))); }), OutlinedButton.icon(onPressed: () => add(type), icon: const Icon(Icons.add), label: const Text('Add record'))]));
}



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

BoxDecoration card() =>
    BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(19));
String fmt(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
String cash(double v) => 'NPR रु. ${v.toStringAsFixed(2)}';

