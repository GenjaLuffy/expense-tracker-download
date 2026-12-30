import 'package:local_auth/local_auth.dart';

/// Fingerprint or face check done by the phone. The app never sees the biometric data.
class Biometrics {
  /// Replaced by a fake in tests.
  static Biometrics instance = Biometrics();

  final _auth = LocalAuthentication();

  /// True when the phone has a fingerprint or face set up that apps may use.
  Future<bool> available() async {
    try {
      return await _auth.canCheckBiometrics && (await _auth.getAvailableBiometrics()).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// False if the user cancelled. Throws a readable message for other failures.
  Future<bool> confirm(String reason) async {
    try {
      return await _auth.authenticate(localizedReason: reason, biometricOnly: true, persistAcrossBackgrounding: true);
    } on LocalAuthException catch (e) {
      switch (e.code) {
        case LocalAuthExceptionCode.userCanceled:
        case LocalAuthExceptionCode.systemCanceled:
        case LocalAuthExceptionCode.timeout:
        case LocalAuthExceptionCode.authInProgress:
          return false;
        case LocalAuthExceptionCode.temporaryLockout:
        case LocalAuthExceptionCode.biometricLockout:
          throw 'Too many attempts. Use your password.';
        default:
          throw 'Fingerprint or face is not working. Use your password.';
      }
    }
  }
}
