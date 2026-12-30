import 'dart:io';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;
  DatabaseHelper._init();

  /// Account whose records are read and written. Null while logged out.
  int? userId;
  int get _uid => userId ?? (throw StateError('No user is logged in'));

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('expenses_tracker.db');
    return _database!;
  }

  Future<Database> _initDB(String fileName) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, fileName);
    return openDatabase(path, version: 12,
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
    await _addAccounts(db);
    await _addBiometricChoice(db);
    await _createRideTables(db);
    await _createPlacesTable(db);
    await _createAppLinksTable(db);
  }

  /// Version 12: apps the user connected in Settings.
  Future<void> _createAppLinksTable(Database db) async {
    await db.execute('''CREATE TABLE app_links (
      user_id INTEGER NOT NULL, slot TEXT NOT NULL, name TEXT NOT NULL, package TEXT NOT NULL,
      PRIMARY KEY (user_id, slot))''');
  }

  /// Version 11: places shared from a map app.
  Future<void> _createPlacesTable(Database db) async {
    await db.execute('''CREATE TABLE places (
      id INTEGER PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL, name TEXT NOT NULL, link TEXT NOT NULL)''');
  }

  /// Version 10: travel history and favourite contacts.
  Future<void> _createRideTables(Database db) async {
    await db.execute('''CREATE TABLE rides (
      id INTEGER PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL, started_at TEXT NOT NULL,
      ended_at TEXT NOT NULL, distance_m REAL NOT NULL, max_speed REAL NOT NULL, points TEXT NOT NULL)''');
    await db.execute('''CREATE TABLE contacts (
      id INTEGER PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL, name TEXT NOT NULL, phone TEXT NOT NULL)''');
  }

  /// Version 9: whether an account may be opened with fingerprint or face.
  Future<void> _addBiometricChoice(Database db) async {
    await db.execute('ALTER TABLE users ADD COLUMN biometric INTEGER NOT NULL DEFAULT 0');
  }

  /// Version 8: accounts. Rows saved by older versions keep a null `user_id`
  /// (0 for the profile) until the first account is created and claims them.
  Future<void> _addAccounts(Database db) async {
    await db.execute('''CREATE TABLE users (
      id INTEGER PRIMARY KEY AUTOINCREMENT, username TEXT NOT NULL UNIQUE COLLATE NOCASE,
      salt TEXT NOT NULL, password_hash TEXT NOT NULL)''');
    await db.execute('CREATE TABLE session (id INTEGER PRIMARY KEY CHECK (id = 1), user_id INTEGER NOT NULL)');
    await db.execute('CREATE TABLE IF NOT EXISTS catalogue_seed_state (seed_key TEXT PRIMARY KEY)');
    for (final table in _ownedTables) {
      await db.execute('ALTER TABLE $table ADD COLUMN user_id INTEGER');
    }
    // The old profile table only allowed a single row, so rebuild it.
    await db.execute('CREATE TABLE profile_v8 (user_id INTEGER PRIMARY KEY, data TEXT NOT NULL, image_data BLOB)');
    await db.execute('INSERT INTO profile_v8 (user_id, data, image_data) SELECT 0, data, image_data FROM profile');
    await db.execute('DROP TABLE profile');
    await db.execute('ALTER TABLE profile_v8 RENAME TO profile');
  }

  static const _ownedTables = ['transactions', 'catalogue_items', 'vehicle_records', 'fuel_records'];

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
    if (oldVersion < 8) await _addAccounts(db);
    if (oldVersion < 9) await _addBiometricChoice(db);
    if (oldVersion < 10) await _createRideTables(db);
    if (oldVersion < 11) await _createPlacesTable(db);
    if (oldVersion < 12) await _createAppLinksTable(db);
  }

  // ---------- accounts ----------

  Future<Map<String, dynamic>?> findUser(String username) async {
    final rows = await (await database).query('users', where: 'username = ?', whereArgs: [username], limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  Future<List<Map<String, dynamic>>> getBiometricUsers() async =>
      (await database).query('users', where: 'biometric = 1', orderBy: 'username');

  Future<bool> usesBiometric(int id) async =>
      (await (await database).query('users', where: 'id = ? AND biometric = 1', whereArgs: [id])).isNotEmpty;

  Future<void> setBiometric(int id, bool enabled) async {
    await (await database).update('users', {'biometric': enabled ? 1 : 0}, where: 'id = ?', whereArgs: [id]);
  }

  /// Creates an account. The first one takes over everything already on the phone;
  /// [legacyProfile] is the profile file written by older versions, if any.
  Future<int> createUser({required String username, required String salt, required String passwordHash, String? legacyProfile}) async {
    final db = await database;
    return db.transaction((txn) async {
      final isFirst = (await txn.query('users', limit: 1)).isEmpty;
      final id = await txn.insert('users', {'username': username, 'salt': salt, 'password_hash': passwordHash});
      if (!isFirst) return id;
      for (final table in _ownedTables) {
        await txn.update(table, {'user_id': id}, where: 'user_id IS NULL');
      }
      await txn.update('profile', {'user_id': id}, where: 'user_id = 0');
      if (legacyProfile != null) {
        await txn.insert('profile', {'user_id': id, 'data': legacyProfile}, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      // Starter items the owner deleted must not come back.
      final seeded = await txn.query('catalogue_seed_state', where: 'seed_key = ?', whereArgs: ['starter_foods_v1']);
      if (seeded.isNotEmpty) {
        await txn.insert('catalogue_seed_state', {'seed_key': 'starter_foods_v1:$id'});
      }
      return id;
    });
  }

  /// Returns the remembered account, if one is still logged in.
  Future<Map<String, dynamic>?> restoreSession() async {
    final rows = await (await database).rawQuery(
      'SELECT users.* FROM session JOIN users ON users.id = session.user_id');
    if (rows.isEmpty) return null;
    userId = rows.first['id'] as int;
    return rows.first;
  }

  Future<void> startSession(int id) async {
    await (await database).insert('session', {'id': 1, 'user_id': id}, conflictAlgorithm: ConflictAlgorithm.replace);
    userId = id;
  }

  Future<void> endSession() async {
    await (await database).delete('session');
    userId = null;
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

  Map<String, dynamic> _owned(Map<String, dynamic> data) => {...data, 'user_id': _uid};

  Future<int> insertTransaction(Map<String, dynamic> data) async => (await database).insert('transactions', _owned(data));
  Future<List<Map<String, dynamic>>> getTransactions() async => (await database).query('transactions', where: 'user_id = ?', whereArgs: [_uid], orderBy: 'date DESC, id DESC');
  Future<int> deleteTransaction(int id) async {
    final db = await database;
    final uid = _uid;
    return db.transaction((txn) async {
      await txn.update('vehicle_records', {'expense_transaction_id': null}, where: 'expense_transaction_id = ? AND user_id = ?', whereArgs: [id, uid]);
      await txn.update('fuel_records', {'expense_transaction_id': null}, where: 'expense_transaction_id = ? AND user_id = ?', whereArgs: [id, uid]);
      return txn.delete('transactions', where: 'id = ? AND user_id = ?', whereArgs: [id, uid]);
    });
  }

  Future<int> insertCatalogueItem(Map<String, dynamic> data) async => (await database).insert('catalogue_items', _owned(data));
  Future<List<Map<String, dynamic>>> getCatalogueItems() async => (await database).query('catalogue_items', where: 'user_id = ?', whereArgs: [_uid], orderBy: 'name COLLATE NOCASE ASC');
  Future<int> updateCatalogueItem(int id, Map<String, dynamic> data) async => (await database).update('catalogue_items', data, where: 'id = ? AND user_id = ?', whereArgs: [id, _uid]);
  Future<int> deleteCatalogueItem(int id) async => (await database).delete('catalogue_items', where: 'id = ? AND user_id = ?', whereArgs: [id, _uid]);

  Future<void> saveProfileData(String data, {List<int>? imageData}) async {
    await (await database).insert('profile', {'user_id': _uid, 'data': data, 'image_data': imageData}, conflictAlgorithm: ConflictAlgorithm.replace);
  }
  Future<Map<String, dynamic>?> getProfileData() async {
    final rows = await (await database).query('profile', where: 'user_id = ?', whereArgs: [_uid], limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  Future<int> insertVehicleRecord(Map<String, dynamic> data) async {
    final db = await database;
    final owned = _owned(data);
    return db.transaction((txn) async {
      final type = data['record_type'] as String? ?? 'service';
      final transactionId = await txn.insert('transactions', {
        'title': type == 'bluebook' ? 'Bluebook renewal' : 'Vehicle servicing', 'category': 'Vehicle',
        'amount': (data['amount'] as num?)?.toDouble() ?? 0, 'isIncome': 0,
        'date': data['record_date'], 'remarks': data['remarks'] ?? '', 'user_id': owned['user_id'],
      });
      return txn.insert('vehicle_records', {...owned, 'expense_transaction_id': transactionId});
    });
  }
  Future<List<Map<String, dynamic>>> getVehicleRecords(String recordType) async => (await database).query('vehicle_records', where: 'record_type = ? AND user_id = ?', whereArgs: [recordType, _uid], orderBy: 'record_date DESC, id DESC');
  Future<int> deleteVehicleRecord(int recordId) => _deleteWithExpense('vehicle_records', recordId);

  /// Deletes a vehicle or fuel record together with the expense it created.
  Future<int> _deleteWithExpense(String table, int id) async {
    final db = await database;
    final uid = _uid;
    return db.transaction((txn) async {
      final rows = await txn.query(table, columns: ['expense_transaction_id'], where: 'id = ? AND user_id = ?', whereArgs: [id, uid], limit: 1);
      if (rows.isEmpty) return 0;
      final expenseId = rows.first['expense_transaction_id'] as int?;
      await txn.delete(table, where: 'id = ?', whereArgs: [id]);
      if (expenseId != null) await txn.delete('transactions', where: 'id = ?', whereArgs: [expenseId]);
      return 1;
    });
  }

  Future<int> insertRide(Map<String, dynamic> data) async => (await database).insert('rides', _owned(data));
  // No user filter: a ride is still saved if its owner is logging out.
  Future<int> updateRide(int id, Map<String, dynamic> data) async => (await database).update('rides', data, where: 'id = ?', whereArgs: [id]);
  Future<List<Map<String, dynamic>>> getRides() async => (await database).query('rides', where: 'user_id = ?', whereArgs: [_uid], orderBy: 'started_at DESC');
  Future<int> deleteRide(int id) async => (await database).delete('rides', where: 'id = ? AND user_id = ?', whereArgs: [id, _uid]);

  Future<int> insertContact(Map<String, dynamic> data) async => (await database).insert('contacts', _owned(data));
  Future<List<Map<String, dynamic>>> getContacts() async => (await database).query('contacts', where: 'user_id = ?', whereArgs: [_uid], orderBy: 'name COLLATE NOCASE');
  Future<int> deleteContact(int id) async => (await database).delete('contacts', where: 'id = ? AND user_id = ?', whereArgs: [id, _uid]);

  /// Sharing a place again moves it to the top instead of listing it twice.
  Future<void> savePlace(String name, String link) async {
    final db = await database;
    final uid = _uid;
    await db.transaction((txn) async {
      await txn.delete('places', where: 'link = ? AND user_id = ?', whereArgs: [link, uid]);
      await txn.insert('places', {'name': name, 'link': link, 'user_id': uid});
    });
  }
  Future<List<Map<String, dynamic>>> getPlaces() async => (await database).query('places', where: 'user_id = ?', whereArgs: [_uid], orderBy: 'id DESC');
  Future<int> deletePlace(int id) async => (await database).delete('places', where: 'id = ? AND user_id = ?', whereArgs: [id, _uid]);

  Future<void> saveAppLink(String slot, String name, String package) async {
    await (await database).insert('app_links', _owned({'slot': slot, 'name': name, 'package': package}), conflictAlgorithm: ConflictAlgorithm.replace);
  }
  Future<List<Map<String, dynamic>>> getAppLinks() async => (await database).query('app_links', where: 'user_id = ?', whereArgs: [_uid], orderBy: 'name COLLATE NOCASE');
  Future<int> deleteAppLink(String slot) async => (await database).delete('app_links', where: 'slot = ? AND user_id = ?', whereArgs: [slot, _uid]);

  Future<void> _createFuelRecordsTable(DatabaseExecutor db) async {
    await db.execute('''CREATE TABLE IF NOT EXISTS fuel_records (
      id INTEGER PRIMARY KEY AUTOINCREMENT, odometer REAL NOT NULL,
      litres REAL NOT NULL, amount REAL NOT NULL, record_date TEXT NOT NULL,
      remarks TEXT, expense_transaction_id INTEGER)''');
  }

  Future<int> insertFuelRecord(Map<String, dynamic> data) async {
    final db = await database;
    final owned = _owned(data);
    return db.transaction((txn) async {
      final expenseId = await txn.insert('transactions', {
        'title': 'Fuel', 'category': 'Vehicle',
        'amount': (data['amount'] as num).toDouble(), 'isIncome': 0,
        'date': data['record_date'],
        'remarks': 'Fuel: ${data['litres']} L; Odometer: ${data['odometer']} km. ${data['remarks'] ?? ''}'.trim(),
        'user_id': owned['user_id'],
      });
      return txn.insert('fuel_records', {...owned, 'expense_transaction_id': expenseId});
    });
  }

  Future<List<Map<String, dynamic>>> getFuelRecords() async =>
      (await database).query('fuel_records', where: 'user_id = ?', whereArgs: [_uid], orderBy: 'odometer ASC, record_date ASC, id ASC');

  Future<int> deleteFuelRecord(int id) => _deleteWithExpense('fuel_records', id);

  Future<void> close() async { if (_database != null) { await _database!.close(); _database = null; userId = null; } }
}
