import 'package:flutter/material.dart';

import 'auth.dart';
import 'biometrics.dart';
import 'main.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.onLoggedIn});
  final ValueChanged<Account> onLoggedIn;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final username = TextEditingController();
  final password = TextEditingController();
  final confirm = TextEditingController();
  bool creating = false;
  bool busy = false;
  bool hidden = true;
  String? error;
  bool canUseBiometrics = false;
  bool useBiometrics = false;
  List<Account> biometricAccounts = [];

  @override
  void initState() {
    super.initState();
    loadBiometrics();
  }

  Future<void> loadBiometrics() async {
    try {
      if (!await Biometrics.instance.available()) return;
      final accounts = await Auth.biometricAccounts();
      if (!mounted) return;
      setState(() { canUseBiometrics = true; biometricAccounts = accounts; });
      final locked = Auth.locked;
      if (locked != null) await unlock(locked);
    } catch (_) {}
  }

  Future<void> unlock(Account account) async {
    if (busy) return;
    setState(() { busy = true; error = null; });
    String? failure;
    try {
      if (await Auth.biometricLogin(account)) {
        if (mounted) widget.onLoggedIn(account);
        return;
      }
    } catch (e) {
      failure = '$e';
    }
    if (mounted) setState(() { busy = false; error = failure; });
  }

  @override
  void dispose() {
    username.dispose();
    password.dispose();
    confirm.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy) return;
    if (creating && password.text != confirm.text) {
      setState(() => error = 'Passwords do not match');
      return;
    }
    setState(() { busy = true; error = null; });
    try {
      final account = creating
          ? await Auth.register(username.text, password.text)
          : await Auth.login(username.text, password.text);
      if (useBiometrics) {
        // The password was right, so a failed check must not block the login.
        try {
          await Auth.setBiometric(account, true);
        } catch (_) {}
      }
      if (mounted) widget.onLoggedIn(account);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = e is AuthException ? e.message : 'Something went wrong: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                HeroCard(
                  colors: brandGradient,
                  child: Column(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(22),
                        child: Image.asset('assets/app_icon.png', width: 76, height: 76, fit: BoxFit.cover),
                      ),
                      const SizedBox(height: 14),
                      Text(creating ? 'Create your account' : 'Welcome back', style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      const Text('Your money, kept separately for you', style: TextStyle(color: Colors.white70)),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                TextField(
                  controller: username,
                  enabled: !busy,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  decoration: deco('Username', Icons.person_outline_rounded),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: password,
                  enabled: !busy,
                  obscureText: hidden,
                  textInputAction: creating ? TextInputAction.next : TextInputAction.done,
                  onSubmitted: creating ? null : (_) => submit(),
                  decoration: deco('Password', Icons.lock_outline_rounded).copyWith(
                    suffixIcon: IconButton(
                      tooltip: hidden ? 'Show password' : 'Hide password',
                      icon: Icon(hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                      onPressed: () => setState(() => hidden = !hidden),
                    ),
                  ),
                ),
                if (creating) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: confirm,
                    enabled: !busy,
                    obscureText: hidden,
                    onSubmitted: (_) => submit(),
                    decoration: deco('Confirm password', Icons.lock_outline_rounded),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Remember this password. It cannot be reset, because your account exists only on this phone.',
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                ],
                if (canUseBiometrics)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: useBiometrics,
                    onChanged: busy ? null : (value) => setState(() => useBiometrics = value ?? false),
                    title: const Text('Use fingerprint or face next time'),
                    subtitle: const Text('Anyone whose finger or face unlocks this phone can open the account.', style: TextStyle(fontSize: 11, color: muted)),
                  ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(error!, style: const TextStyle(color: red, fontWeight: FontWeight.w600)),
                  ),
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: busy ? null : submit,
                  child: busy
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(creating ? 'Create account' : 'Log in'),
                ),
                if (!creating)
                  for (final account in biometricAccounts)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: OutlinedButton.icon(
                        onPressed: busy ? null : () => unlock(account),
                        icon: const Icon(Icons.fingerprint_rounded),
                        label: Text('Log in as ${account.username} with fingerprint or face'),
                      ),
                    ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: busy ? null : () => setState(() { creating = !creating; error = null; confirm.clear(); }),
                  child: Text(creating ? 'I already have an account' : 'New here? Create an account'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
