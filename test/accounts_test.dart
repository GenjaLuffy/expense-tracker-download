import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:expenses_tracker/auth.dart';
import 'package:expenses_tracker/biometrics.dart';
import 'package:expenses_tracker/database/database_helper.dart';
import 'package:expenses_tracker/ride/place.dart';
import 'package:expenses_tracker/ride/ride_recorder.dart';

class FakeBiometrics extends Biometrics {
  bool passes = true;
  @override
  Future<bool> available() async => true;
  @override
  Future<bool> confirm(String reason) async => passes;
}

void main() {
  final db = DatabaseHelper.instance;
  late Directory dir;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('accounts_test');
    await databaseFactory.setDatabasesPath(dir.path);
  });

  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  Future<int> register(String name) async {
    final id = await db.createUser(username: name, salt: 'c2FsdA==', passwordHash: 'x');
    await db.startSession(id);
    return id;
  }

  Map<String, dynamic> expense(String title) =>
      {'title': title, 'category': 'Food', 'amount': 10.0, 'isIncome': 0, 'date': '2026-01-01', 'remarks': ''};

  test('password hash matches the PBKDF2-HMAC-SHA256 reference value', () {
    // password "password", salt "salt", 2 rounds.
    expect(hashPassword('password', 'c2FsdA==', rounds: 2), 'rk0Mla9rRtMtCt/5KPBt0CowP47zwlHf1uLYWpVHTEM=');
  });

  test('each user sees and changes only their own records', () async {
    final ram = await register('ram');
    await db.insertTransaction(expense('Momo'));
    await db.insertFuelRecord({'odometer': 100.0, 'litres': 2.0, 'amount': 300.0, 'record_date': '2026-01-02'});
    await db.saveProfileData('{"first":"Ram"}');
    final momoId = (await db.getTransactions()).last['id'] as int;
    final fuelId = (await db.getFuelRecords()).single['id'] as int;

    await register('sita');
    expect(await db.getTransactions(), isEmpty);
    expect(await db.getFuelRecords(), isEmpty);
    expect(await db.getProfileData(), isNull);
    await db.deleteTransaction(momoId);
    await db.deleteFuelRecord(fuelId);
    await db.saveProfileData('{"first":"Sita"}');

    await db.startSession(ram);
    expect((await db.getTransactions()).length, 2);
    expect((await db.getFuelRecords()).length, 1);
    expect((await db.getProfileData())!['data'], '{"first":"Ram"}');
  });

  test('usernames ignore case and the login is remembered until logout', () async {
    await register('Ram');
    expect(await db.findUser('ram'), isNotNull);
    await expectLater(db.createUser(username: 'RAM', salt: 's', passwordHash: 'x'), throwsA(anything));
    db.userId = null;
    expect((await db.restoreSession())!['username'], 'Ram');
    await db.endSession();
    expect(await db.restoreSession(), isNull);
    expect(() => db.getTransactions(), throwsStateError);
  });

  test('rides and contacts belong to one user', () async {
    await register('ram');
    await db.insertRide({'started_at': '2026-01-01T10:00:00', 'ended_at': '2026-01-01T10:30:00', 'distance_m': 5000.0, 'max_speed': 60.0, 'points': '[]'});
    await db.insertContact({'name': 'Home', 'phone': '100'});
    await register('sita');
    expect(await db.getRides(), isEmpty);
    expect(await db.getContacts(), isEmpty);
  });

  test('a ride adds up real movement and ignores GPS noise', () {
    final track = RideTrack();
    final start = DateTime(2026);
    bool at(double lat, int second, {double accuracy = 5}) =>
        track.add(lat: lat, lng: 85.0, accuracy: accuracy, speedMps: 10, time: start.add(Duration(seconds: second)));

    expect(at(27.7000, 0), isTrue);
    expect(at(27.7001, 10), isTrue); // about 11 m
    expect(at(27.70011, 12), isFalse); // wandering while stopped
    expect(at(27.7500, 14), isFalse); // 5 km in seconds
    expect(at(27.7003, 20, accuracy: 100), isFalse); // poor signal
    expect(at(27.7003, 25), isTrue);
    expect(track.distance, closeTo(33, 1));
    expect(track.maxSpeed, 36);
  });

  test('a place shared from Google Maps gives its name and link', () {
    final place = parseSharedPlace('Boudha Stupa\nBoudha Rd, Kathmandu\nhttps://maps.app.goo.gl/abc123')!;
    expect(place.name, 'Boudha Stupa, Boudha Rd, Kathmandu');
    expect(place.link, 'https://maps.app.goo.gl/abc123');
    expect(parseSharedPlace('https://maps.google.com/?q=27.7,85.3')!.name, unnamedPlace);
    expect(parseSharedPlace('hello'), isNull);
    expect(parseSharedPlace('Look https://example.com/maps'), isNull);
  });

  test('shared places are saved once, for one user', () async {
    await register('ram');
    await db.savePlace('A', 'https://maps.app.goo.gl/a');
    await db.savePlace('B', 'https://maps.app.goo.gl/b');
    await db.savePlace('A', 'https://maps.app.goo.gl/a');
    expect([for (final p in await db.getPlaces()) p['name']], ['A', 'B']);
    await register('sita');
    expect(await db.getPlaces(), isEmpty);
  });

  test('connected apps are kept per user, one per slot', () async {
    await register('ram');
    await db.saveAppLink('music', 'Player', 'a.player');
    await db.saveAppLink('music', 'Other player', 'b.player');
    expect((await db.getAppLinks()).single['package'], 'b.player');
    await register('sita');
    expect(await db.getAppLinks(), isEmpty);
    await db.deleteAppLink('music');
    await db.startSession((await db.findUser('ram'))!['id'] as int);
    expect(await db.getAppLinks(), hasLength(1));
  });

  test('fingerprint login locks the remembered account until the check passes', () async {
    final phone = FakeBiometrics();
    Biometrics.instance = phone;
    final ram = (id: await register('ram'), username: 'ram');

    phone.passes = false;
    expect(await Auth.setBiometric(ram, true), isFalse);
    expect(await Auth.biometricAccounts(), isEmpty);

    phone.passes = true;
    expect(await Auth.setBiometric(ram, true), isTrue);
    db.userId = null; // the app was closed and started again
    expect(await Auth.restore(), isNull);
    expect(Auth.locked, ram);
    expect(db.userId, isNull);

    phone.passes = false;
    expect(await Auth.biometricLogin(ram), isFalse);
    expect(db.userId, isNull);
    phone.passes = true;
    expect(await Auth.biometricLogin(ram), isTrue);
    expect(db.userId, ram.id);

    await Auth.setBiometric(ram, false);
    await Auth.logout();
    expect(await Auth.biometricLogin(ram), isFalse);
  });

  test('data from the version without accounts goes to the first account', () async {
    final old = await databaseFactory.openDatabase('${dir.path}/expenses_tracker.db', options: OpenDatabaseOptions(
      version: 7,
      onCreate: (d, _) async {
        for (final sql in [
          'CREATE TABLE transactions (id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL, category TEXT NOT NULL, amount REAL NOT NULL, isIncome INTEGER NOT NULL, date TEXT NOT NULL, remarks TEXT)',
          "CREATE TABLE catalogue_items (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, category TEXT NOT NULL DEFAULT 'Others', image_path TEXT, image_data BLOB)",
          'CREATE TABLE vehicle_records (id INTEGER PRIMARY KEY AUTOINCREMENT, record_type TEXT NOT NULL, record_date TEXT NOT NULL, due_date TEXT, amount REAL, remarks TEXT, image_path TEXT, expense_transaction_id INTEGER, image_data BLOB)',
          'CREATE TABLE fuel_records (id INTEGER PRIMARY KEY AUTOINCREMENT, odometer REAL NOT NULL, litres REAL NOT NULL, amount REAL NOT NULL, record_date TEXT NOT NULL, remarks TEXT, expense_transaction_id INTEGER)',
          'CREATE TABLE profile (id INTEGER PRIMARY KEY CHECK (id = 1), data TEXT NOT NULL, image_data BLOB)',
        ]) {
          await d.execute(sql);
        }
      },
    ));
    await old.insert('transactions', expense('Old momo'));
    await old.insert('profile', {'id': 1, 'data': '{"first":"Owner"}'});
    await old.close();

    await register('owner');
    expect((await db.getTransactions()).single['title'], 'Old momo');
    expect((await db.getProfileData())!['data'], '{"first":"Owner"}');

    await register('guest');
    expect(await db.getTransactions(), isEmpty);
    expect(await db.getProfileData(), isNull);
  });
}
