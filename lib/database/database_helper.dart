import 'dart:io';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;
  DatabaseHelper._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('expenses_tracker.db');
    return _database!;
  }

  Future<Database> _initDB(String fileName) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, fileName);
    return openDatabase(path, version: 7,
        onConfigure: (db) async { await db.execute('PRAGMA foreign_keys = ON'); },
        onCreate: _createDB, onUpgrade: _upgradeDB);
  }

  Future<void> _createDB(Database db, int version) async {
    await _createTransactionsTable(db);
    await _createAdditionalTables(db);
    await _createFuelRecordsTable(db);
    await _createCatalogueTables(db);
    await db.execute('ALTER TABLE expense_items ADD COLUMN image_data BLOB');
    await db.execute('ALTER TABLE vehicle_records ADD COLUMN image_data BLOB');
    await db.execute('ALTER TABLE catalogue_items ADD COLUMN image_data BLOB');
    await db.execute('ALTER TABLE profile ADD COLUMN image_data BLOB');
  }

  Future<void> _upgradeDB(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) await _createAdditionalTables(db);
    if (oldVersion < 3) {
      await _createCatalogueTables(db);
      final columns = await db.rawQuery('PRAGMA table_info(expense_items)');
      final names = columns.map((c) => c['name'] as String).toSet();
      if (!names.contains('description')) await db.execute('ALTER TABLE expense_items ADD COLUMN description TEXT');
      if (!names.contains('catalogue_item_id')) await db.execute('ALTER TABLE expense_items ADD COLUMN catalogue_item_id INTEGER');
    }
    if (oldVersion < 4) {
      final columns = await db.rawQuery('PRAGMA table_info(vehicle_records)');
      final names = columns.map((c) => c['name'] as String).toSet();
      if (!names.contains('expense_transaction_id')) await db.execute('ALTER TABLE vehicle_records ADD COLUMN expense_transaction_id INTEGER');
      final oldRecords = await db.query('vehicle_records', where: 'expense_transaction_id IS NULL');
      for (final record in oldRecords) {
        final type = record['record_type'] as String? ?? 'service';
        final transactionId = await db.insert('transactions', {
          'title': type == 'bluebook' ? 'Bluebook renewal' : 'Vehicle servicing',
          'category': 'Vehicle', 'amount': (record['amount'] as num?)?.toDouble() ?? 0,
          'isIncome': 0, 'date': record['record_date'], 'remarks': record['remarks'] ?? '',
        });
        await db.update('vehicle_records', {'expense_transaction_id': transactionId}, where: 'id = ?', whereArgs: [record['id']]);
      }
    }
    if (oldVersion < 5) {
      await _addBlobColumn(db, 'expense_items', 'image_data');
      await _addBlobColumn(db, 'vehicle_records', 'image_data');
      await _addBlobColumn(db, 'catalogue_items', 'image_data');
      await _addBlobColumn(db, 'profile', 'image_data');
      await _migrateLegacyImages(db, 'catalogue_items');
      await _migrateLegacyImages(db, 'expense_items');
      await _migrateLegacyImages(db, 'vehicle_records');
    }
    if (oldVersion < 6) {
      await _createFuelRecordsTable(db);
    }
    if (oldVersion < 7) {
      final columns = await db.rawQuery('PRAGMA table_info(catalogue_items)');
      if (!columns.any((c) => c['name'] == 'category')) {
        await db.execute("ALTER TABLE catalogue_items ADD COLUMN category TEXT NOT NULL DEFAULT 'Others'");
      }
      // Keep historical generic categories consistent with the new category names.
      await db.update('transactions', {'category': 'Others'}, where: 'category = ?', whereArgs: ['Other']);
    }
  }

  Future<void> _addBlobColumn(DatabaseExecutor db, String table, String column) async {
    final columns = await db.rawQuery('PRAGMA table_info($table)');
    if (!columns.any((c) => c['name'] == column)) await db.execute('ALTER TABLE $table ADD COLUMN $column BLOB');
  }

  Future<void> _migrateLegacyImages(Database db, String table) async {
    final rows = await db.query(table, columns: ['id', 'image_path'], where: 'image_path IS NOT NULL');
    for (final row in rows) {
      final path = row['image_path'] as String?;
      if (path == null || path.isEmpty) continue;
      try {
        final file = File(path);
        if (await file.exists()) {
          await db.update(table, {'image_data': await file.readAsBytes()}, where: 'id = ?', whereArgs: [row['id']]);
        }
      } catch (_) {}
    }
  }

  Future<void> _createTransactionsTable(Database db) async {
    await db.execute('''CREATE TABLE transactions (
      id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL,
      category TEXT NOT NULL, amount REAL NOT NULL, isIncome INTEGER NOT NULL,
      date TEXT NOT NULL, remarks TEXT)''');
  }

  Future<void> _createAdditionalTables(Database db) async {
    await db.execute('''CREATE TABLE expense_items (
      id INTEGER PRIMARY KEY AUTOINCREMENT, transaction_id INTEGER NOT NULL,
      name TEXT NOT NULL, quantity REAL NOT NULL DEFAULT 1, amount REAL NOT NULL,
      image_path TEXT, description TEXT, catalogue_item_id INTEGER,
      FOREIGN KEY (transaction_id) REFERENCES transactions(id) ON DELETE CASCADE)''');
    await db.execute('''CREATE TABLE vehicles (
      id INTEGER PRIMARY KEY AUTOINCREMENT, bike_name TEXT NOT NULL,
      model_number TEXT, purchased_date TEXT)''');
    await db.execute('''CREATE TABLE vehicle_records (
      id INTEGER PRIMARY KEY AUTOINCREMENT, record_type TEXT NOT NULL,
      record_date TEXT NOT NULL, due_date TEXT, amount REAL NOT NULL DEFAULT 0,
      remarks TEXT, image_path TEXT, expense_transaction_id INTEGER)''');
    await db.execute('''CREATE TABLE reminders (
      id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL,
      record_type TEXT NOT NULL, reminder_date TEXT NOT NULL,
      notification_id INTEGER, is_enabled INTEGER NOT NULL DEFAULT 1)''');
  }

  Future<void> _createCatalogueTables(Database db) async {
    await db.execute('''CREATE TABLE IF NOT EXISTS catalogue_items (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL, category TEXT NOT NULL DEFAULT 'Others', image_path TEXT, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)''');
    await db.execute('''CREATE TABLE IF NOT EXISTS profile (
      id INTEGER PRIMARY KEY CHECK (id = 1), data TEXT NOT NULL)''');
  }

  Future<int> insertTransaction(Map<String, dynamic> data) async => (await database).insert('transactions', data);
  Future<List<Map<String, dynamic>>> getTransactions() async => (await database).query('transactions', orderBy: 'date DESC, id DESC');
  Future<int> deleteTransaction(int id) async {
    final db = await database;
    return db.transaction((txn) async {
      await txn.update('vehicle_records', {'expense_transaction_id': null}, where: 'expense_transaction_id = ?', whereArgs: [id]);
      await txn.update('fuel_records', {'expense_transaction_id': null}, where: 'expense_transaction_id = ?', whereArgs: [id]);
      return txn.delete('transactions', where: 'id = ?', whereArgs: [id]);
    });
  }
  Future<int> updateTransaction(int id, Map<String, dynamic> data) async => (await database).update('transactions', data, where: 'id = ?', whereArgs: [id]);

  Future<int> insertExpenseItem(Map<String, dynamic> data) async => (await database).insert('expense_items', data);
  Future<List<Map<String, dynamic>>> getExpenseItems(int transactionId) async => (await database).query('expense_items', where: 'transaction_id = ?', whereArgs: [transactionId]);
  Future<int> updateExpenseItem(int id, Map<String, dynamic> data) async => (await database).update('expense_items', data, where: 'id = ?', whereArgs: [id]);
  Future<int> deleteExpenseItem(int id) async => (await database).delete('expense_items', where: 'id = ?', whereArgs: [id]);

  /// Inserts default catalogue entries only when their names do not already exist.
  Future<void> seedDefaultCatalogueItems(Map<String, List<int>> defaultItems) async {
    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query('catalogue_items', columns: ['name']);
      final existingNames = rows
          .map((row) => (row['name'] as String).trim().toLowerCase())
          .toSet();
      for (final entry in defaultItems.entries) {
        if (existingNames.add(entry.key.trim().toLowerCase())) {
          await txn.insert('catalogue_items', {
            'name': entry.key,
            'image_path': null,
            'image_data': entry.value,
          });
        }
      }
    });
  }

  Future<int> insertCatalogueItem(Map<String, dynamic> data) async => (await database).insert('catalogue_items', data);
  Future<List<Map<String, dynamic>>> getCatalogueItems() async => (await database).query('catalogue_items', orderBy: 'name COLLATE NOCASE ASC');
  Future<int> updateCatalogueItem(int id, Map<String, dynamic> data) async => (await database).update('catalogue_items', data, where: 'id = ?', whereArgs: [id]);
  Future<int> deleteCatalogueItem(int id) async => (await database).delete('catalogue_items', where: 'id = ?', whereArgs: [id]);

  Future<void> saveProfileData(String data, {List<int>? imageData}) async {
    await (await database).insert('profile', {'id': 1, 'data': data, 'image_data': imageData}, conflictAlgorithm: ConflictAlgorithm.replace);
  }
  Future<Map<String, dynamic>?> getProfileData() async {
    final rows = await (await database).query('profile', where: 'id = ?', whereArgs: [1], limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  Future<int> insertVehicle(Map<String, dynamic> data) async => (await database).insert('vehicles', data);
  Future<List<Map<String, dynamic>>> getVehicles() async => (await database).query('vehicles');
  Future<int> insertVehicleRecord(Map<String, dynamic> data) async {
    final db = await database;
    return db.transaction((txn) async {
      final type = data['record_type'] as String? ?? 'service';
      final transactionId = await txn.insert('transactions', {
        'title': type == 'bluebook' ? 'Bluebook renewal' : 'Vehicle servicing', 'category': 'Vehicle',
        'amount': (data['amount'] as num?)?.toDouble() ?? 0, 'isIncome': 0,
        'date': data['record_date'], 'remarks': data['remarks'] ?? '',
      });
      final recordData = Map<String, dynamic>.from(data)..['expense_transaction_id'] = transactionId;
      return txn.insert('vehicle_records', recordData);
    });
  }
  Future<List<Map<String, dynamic>>> getVehicleRecords(String recordType) async => (await database).query('vehicle_records', where: 'record_type = ?', whereArgs: [recordType], orderBy: 'record_date DESC, id DESC');
  Future<int> deleteVehicleRecord(int recordId) async {
    final db = await database;
    return db.transaction((txn) async {
      final rows = await txn.query('vehicle_records', columns: ['expense_transaction_id'], where: 'id = ?', whereArgs: [recordId], limit: 1);
      if (rows.isEmpty) return 0;
      final transactionId = rows.first['expense_transaction_id'] as int?;
      await txn.delete('vehicle_records', where: 'id = ?', whereArgs: [recordId]);
      if (transactionId != null) await txn.delete('transactions', where: 'id = ?', whereArgs: [transactionId]);
      return 1;
    });
  }
  Future<void> _createFuelRecordsTable(DatabaseExecutor db) async {
    await db.execute('''CREATE TABLE IF NOT EXISTS fuel_records (
      id INTEGER PRIMARY KEY AUTOINCREMENT, odometer REAL NOT NULL,
      litres REAL NOT NULL, amount REAL NOT NULL, record_date TEXT NOT NULL,
      remarks TEXT, expense_transaction_id INTEGER)''');
  }

  Future<int> insertFuelRecord(Map<String, dynamic> data) async {
    final db = await database;
    return db.transaction((txn) async {
      final expenseId = await txn.insert('transactions', {
        'title': 'Fuel', 'category': 'Vehicle',
        'amount': (data['amount'] as num).toDouble(), 'isIncome': 0,
        'date': data['record_date'],
        'remarks': 'Fuel: ${data['litres']} L; Odometer: ${data['odometer']} km. ${data['remarks'] ?? ''}'.trim(),
      });
      return txn.insert('fuel_records', Map<String, dynamic>.from(data)..['expense_transaction_id'] = expenseId);
    });
  }

  Future<List<Map<String, dynamic>>> getFuelRecords() async =>
      (await database).query('fuel_records', orderBy: 'odometer ASC, record_date ASC, id ASC');

  Future<int> deleteFuelRecord(int id) async {
    final db = await database;
    return db.transaction((txn) async {
      final rows = await txn.query('fuel_records', columns: ['expense_transaction_id'], where: 'id = ?', whereArgs: [id], limit: 1);
      if (rows.isEmpty) return 0;
      final expenseId = rows.first['expense_transaction_id'] as int?;
      await txn.delete('fuel_records', where: 'id = ?', whereArgs: [id]);
      if (expenseId != null) await txn.delete('transactions', where: 'id = ?', whereArgs: [expenseId]);
      return 1;
    });
  }

  Future<int> insertReminder(Map<String, dynamic> data) async => (await database).insert('reminders', data);
  Future<List<Map<String, dynamic>>> getReminders() async => (await database).query('reminders', orderBy: 'reminder_date ASC');
  Future<int> deleteReminder(int id) async => (await database).delete('reminders', where: 'id = ?', whereArgs: [id]);

  Future<void> close() async { if (_database != null) { await _database!.close(); _database = null; } }
}
