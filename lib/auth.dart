import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

import 'biometrics.dart';
import 'database/database_helper.dart';

/// An account stored on this phone.
typedef Account = ({int id, String username});

/// A readable reason why signing in or registering failed.
class AuthException implements Exception {
  const AuthException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// PBKDF2-HMAC-SHA256, so that passwords are never stored as typed.
String hashPassword(String password, String salt, {int rounds = 100000}) {
  final hmac = Hmac(sha256, utf8.encode(password));
  var block = hmac.convert([...base64Decode(salt), 0, 0, 0, 1]).bytes;
  final result = Uint8List.fromList(block);
  for (var i = 1; i < rounds; i++) {
    block = hmac.convert(block).bytes;
    for (var j = 0; j < result.length; j++) {
      result[j] ^= block[j];
    }
  }
  return base64Encode(result);
}

// Hashing is deliberately slow, so keep it off the UI thread.
Future<String> _hashInBackground(String password, String salt) => Isolate.run(() => hashPassword(password, salt));

class Auth {
  static final _db = DatabaseHelper.instance;

  static Account _account(Map<String, dynamic> row) => (id: row['id'] as int, username: row['username'] as String);

  /// The account to open straight away. Null when nobody is logged in, or when
  /// the remembered account is locked behind fingerprint or face.
  static Future<Account?> restore() async {
    final row = await _db.restoreSession();
    if (row == null) return null;
    if (row['biometric'] != 1) return _account(row);
    _db.userId = null;
    _locked = _account(row);
    return null;
  }

  static Account? _locked;

  /// The remembered account waiting for fingerprint or face, if any.
  static Account? get locked => _locked;

  static Future<List<Account>> biometricAccounts() async =>
      (await _db.getBiometricUsers()).map(_account).toList();

  /// Returns false if the fingerprint or face check was cancelled or failed.
  static Future<bool> biometricLogin(Account account) async {
    if (!await _db.usesBiometric(account.id)) return false;
    if (!await Biometrics.instance.confirm('Log in as ${account.username}')) return false;
    await _db.startSession(account.id);
    _locked = null;
    return true;
  }

  /// Turning it on needs a successful check first. Returns the resulting setting.
  static Future<bool> setBiometric(Account account, bool enabled) async {
    if (enabled && !await Biometrics.instance.confirm('Turn on fingerprint or face login')) return false;
    await _db.setBiometric(account.id, enabled);
    return enabled;
  }

  static Future<Account> login(String username, String password) async {
    final row = await _db.findUser(username.trim());
    if (row == null || await _hashInBackground(password, row['salt'] as String) != row['password_hash']) {
      throw const AuthException('Wrong username or password');
    }
    await _db.startSession(row['id'] as int);
    _locked = null;
    return _account(row);
  }

  static Future<Account> register(String username, String password) async {
    final name = username.trim();
    if (name.length < 3) throw const AuthException('Username needs at least 3 characters');
    if (password.length < 4) throw const AuthException('Password needs at least 4 characters');
    if (await _db.findUser(name) != null) throw const AuthException('That username is already taken');
    final random = Random.secure();
    final salt = base64Encode(List.generate(16, (_) => random.nextInt(256)));
    final id = await _db.createUser(
      username: name,
      salt: salt,
      passwordHash: await _hashInBackground(password, salt),
      legacyProfile: await _legacyProfile(),
    );
    await _db.startSession(id);
    _locked = null;
    return (id: id, username: name);
  }

  static Future<void> logout() {
    _locked = null;
    return _db.endSession();
  }

  /// Profile file written by versions of the app that had no accounts.
  static Future<String?> _legacyProfile() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/profile_info.json');
      if (!await file.exists()) return null;
      final text = await file.readAsString();
      jsonDecode(text) as Map<String, dynamic>; // Skip a damaged file.
      return text;
    } catch (_) {
      return null;
    }
  }
}
