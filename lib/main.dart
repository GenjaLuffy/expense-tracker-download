import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';

import 'database/database_helper.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ExpenseTrackerApp());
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
  final double budget = 30000;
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
        'Monthly budget',
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.bold,
          color: navy,
        ),
      ),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.all(17),
        decoration: card(),
        child: Column(
          children: [
            LinearProgressIndicator(
              value: (monthlySpending / budget).clamp(0.0, 1.0),
              color: monthlySpending > budget ? red : primary,
              minHeight: 9,
            ),
            const SizedBox(height: 10),
            Text('${cash(monthlySpending)} spent of ${cash(budget)} this month'),
          ],
        ),
      ),
      const SizedBox(height: 22),
      const Text(
        'Recent transactions',
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.bold,
          color: navy,
        ),
      ),
      const SizedBox(height: 10),
      if (transactions.isEmpty)
        const Text('No transactions yet')
      else
        ...transactions.take(5).map(tile),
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

  @override
  void initState() {
    super.initState();
    loadItems();
  }

  Future<void> loadItems() async {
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
  Widget build(BuildContext context) => Scaffold(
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
        : ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: savedItems.length,
      itemBuilder: (context, index) {
        final item = savedItems[index];
        final bytes = item['image_data'] as Uint8List?;
        return Card(
          color: Colors.white,
          elevation: 0,
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            onTap: () => useItem(item),
            leading: CircleAvatar(
              backgroundColor: background,
              foregroundImage: bytes != null ? MemoryImage(bytes) : null,
              child: bytes == null
                  ? const Icon(Icons.shopping_bag_rounded)
                  : null,
            ),
            title: Text(
              '${index + 1}.  ${item['name']}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text('Tap to add an expense'),
            trailing: PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'edit') editItem(item);
                if (v == 'delete') deleteItem(item);
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: Text('Edit')),
                PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
            ),
          ),
        );
      },
    ),
  );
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

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final bluebook = await DatabaseHelper.instance.getVehicleRecords(
      'bluebook',
    );
    final service = await DatabaseHelper.instance.getVehicleRecords('service');
    if (mounted) setState(() => rows = [...bluebook, ...service]);
  }

  Future<void> add(String type) async {
    final amount = TextEditingController();
    final note = TextEditingController();
    DateTime recordDate = DateTime.now();
    DateTime dueDate = DateTime.now().add(
      Duration(days: type == 'bluebook' ? 365 : 180),
    );

    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: Text(
            type == 'bluebook' ? 'Blue-book renewal' : 'Vehicle service',
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: amount,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: deco('Amount (NPR रु.)', Icons.payments_outlined),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: note,
                  maxLines: 2,
                  decoration: deco(
                    'Remarks / service details',
                    Icons.notes_rounded,
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.calendar_month_rounded),
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: recordDate,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100),
                    );
                    if (picked != null) {
                      setDialog(
                            () => recordDate = DateTime(
                          picked.year,
                          picked.month,
                          picked.day,
                          recordDate.hour,
                          recordDate.minute,
                        ),
                      );
                    }
                  },
                  label: Text('Record date: ${fmt(recordDate)}'),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.event_available_rounded),
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: dueDate,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100),
                    );
                    if (picked != null) setDialog(() => dueDate = picked);
                  },
                  label: Text('Next due date: ${fmt(dueDate)}'),
                ),
                const SizedBox(height: 6),
                const Text(
                  'This record will also be saved automatically in Expenses.',
                  style: TextStyle(color: Colors.grey, fontSize: 12),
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
                final cost = double.tryParse(amount.text.trim());
                if (cost == null || cost <= 0) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Enter a valid amount in NPR'),
                    ),
                  );
                  return;
                }
                if (dueDate.isBefore(recordDate)) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Due date must be after the record date'),
                    ),
                  );
                  return;
                }
                Navigator.pop(dialogContext, true);
              },
              child: const Text('Save record'),
            ),
          ],
        ),
      ),
    );

    if (ok == true) {
      await DatabaseHelper.instance.insertVehicleRecord({
        'record_type': type,
        'record_date': recordDate.toIso8601String(),
        'due_date': dueDate.toIso8601String(),
        'amount': double.parse(amount.text.trim()),
        'remarks': note.text.trim(),
        'image_path': null,
      });
      await load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Vehicle record and expense saved')),
        );
      }
    }

    amount.dispose();
    note.dispose();
  }

  Future<void> deleteRecord(Map<String, dynamic> record) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Delete vehicle record?'),
        content: const Text(
          'This will delete the tracker record and its linked expense.',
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
    if (yes == true) {
      await DatabaseHelper.instance.deleteVehicleRecord(record['id'] as int);
      await load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final bluebook = rows.where((r) => r['record_type'] == 'bluebook').toList()
      ..sort(
            (a, b) =>
            (b['record_date'] as String).compareTo(a['record_date'] as String),
      );
    final service = rows.where((r) => r['record_type'] == 'service').toList()
      ..sort(
            (a, b) =>
            (b['record_date'] as String).compareTo(a['record_date'] as String),
      );

    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        const Text(
          'Vehicle tracker',
          style: TextStyle(
            fontSize: 23,
            fontWeight: FontWeight.bold,
            color: navy,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Your renewal and servicing history, due dates, and expenses.',
        ),
        const SizedBox(height: 18),
        trackerCard(
          'Blue-book renewal',
          'bluebook',
          bluebook,
          Icons.description_outlined,
        ),
        const SizedBox(height: 14),
        trackerCard(
          'Vehicle servicing',
          'service',
          service,
          Icons.build_circle_outlined,
        ),
      ],
    );
  }

  Widget trackerCard(
      String title,
      String type,
      List<Map<String, dynamic>> data,
      IconData icon,
      ) {
    final latest = data.isEmpty ? null : data.first;
    final due = latest == null || latest['due_date'] == null
        ? null
        : DateTime.tryParse(latest['due_date'] as String);
    final days = due?.difference(DateTime.now()).inDays;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: card(),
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
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Add record',
                onPressed: () => add(type),
                icon: const Icon(Icons.add_circle_outline),
              ),
            ],
          ),
          if (latest == null)
            const Text(
              'No records saved yet',
              style: TextStyle(color: Colors.grey),
            )
          else ...[
            if (due != null)
              Text('Next due: ${fmt(due)}')
            else
              const Text(
                'Next due date not set',
                style: TextStyle(color: Colors.grey),
              ),
            if (days != null)
              Text(
                days < 0 ? '${days.abs()} days overdue' : 'Due in $days days',
                style: TextStyle(
                  color: days < 0 || days <= 30 ? red : green,
                  fontWeight: FontWeight.bold,
                ),
              ),
            const SizedBox(height: 12),
            const Divider(),
            const Text(
              'Record history',
              style: TextStyle(fontWeight: FontWeight.w700, color: navy),
            ),
            const SizedBox(height: 8),
            ...data.asMap().entries.map(
                  (entry) => recordTile(entry.value, isCompleted: entry.key > 0),
            ),
          ],
          const SizedBox(height: 6),
          OutlinedButton.icon(
            onPressed: () => add(type),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Add record'),
          ),
        ],
      ),
    );
  }

  Widget recordTile(
      Map<String, dynamic> record, {
        required bool isCompleted,
      }) {
    final recordDate = DateTime.tryParse(
      record['record_date'] as String? ?? '',
    );
    final dueDate = DateTime.tryParse(record['due_date'] as String? ?? '');
    final now = DateTime.now();
    final daysLeft = dueDate?.difference(now).inDays;
    final totalDays = recordDate != null && dueDate != null
        ? dueDate.difference(recordDate).inDays
        : 0;
    final elapsed = recordDate == null ? 0 : now.difference(recordDate).inDays;
    final progress = totalDays <= 0
        ? 1.0
        : (elapsed / totalDays).clamp(0.0, 1.0).toDouble();
    final overdue = daysLeft != null && daysLeft < 0;
    final progressColor = overdue || (daysLeft != null && daysLeft <= 30)
        ? red
        : primary;
    final amount = (record['amount'] as num?)?.toDouble() ?? 0;
    final remarks = record['remarks'] as String? ?? '';

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F7FC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE8E8F1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  recordDate == null
                      ? 'Record saved'
                      : 'Recorded ${fmt(recordDate)}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: navy,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: isCompleted
                      ? green.withValues(alpha: 0.12)
                      : primary.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  isCompleted ? 'Completed' : 'Upcoming',
                  style: TextStyle(
                    color: isCompleted ? green : primary,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Delete record and linked expense',
                visualDensity: VisualDensity.compact,
                onPressed: () => deleteRecord(record),
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  color: red,
                  size: 20,
                ),
              ),
            ],
          ),
          if (!isCompleted && dueDate != null && daysLeft != null) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    fmt(recordDate ?? dueDate),
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ),
                const Icon(
                  Icons.arrow_forward_rounded,
                  size: 14,
                  color: Colors.grey,
                ),
                Expanded(
                  child: Text(
                    'Due ${fmt(dueDate)}',
                    textAlign: TextAlign.end,
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7),
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 8,
                color: progressColor,
                backgroundColor: const Color(0xFFE4E4EF),
              ),
            ),
            const SizedBox(height: 5),
            Text(
              overdue
                  ? 'Overdue by ${daysLeft.abs()} days'
                  : 'Time remaining: $daysLeft days',
              style: TextStyle(
                fontSize: 12,
                color: progressColor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 6),
          Text(
            'Expense: ${cash(amount)}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          if (remarks.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                remarks,
                style: const TextStyle(color: Colors.black54),
              ),
            ),
        ],
      ),
    );
  }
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