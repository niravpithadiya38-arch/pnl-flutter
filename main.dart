import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'firebase_options.dart';

const green = Color(0xFF4ADE80);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(MaterialApp(
    title: 'PnL Tracker',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: const Color(0xFF111418),
      colorScheme: const ColorScheme.dark(primary: green, onPrimary: Color(0xFF04210F)),
      inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(16)))),
    ),
    home: StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        return snap.data == null ? const AuthScreen() : const HomeScreen();
      },
    ),
  ));
}

enum Mode { login, signup, forgot }

Future<void> confirmExit(BuildContext context) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('Exit app?'),
      content: const Text('Do you want to close PnL Tracker?'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('No')),
        FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Yes')),
      ],
    ),
  );
  if (yes == true) await SystemNavigator.pop();
}

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final name = TextEditingController();
  final email = TextEditingController();
  final password = TextEditingController();
  Mode mode = Mode.login;
  bool busy = false;
  bool hide = true;
  String message = '';

  @override
  void dispose() {
    name.dispose();
    email.dispose();
    password.dispose();
    super.dispose();
  }

  void go(Mode m) => setState(() {
        mode = m;
        message = '';
      });

  String? check() {
    if (!RegExp(r'^\S+@\S+\.\S+$').hasMatch(email.text.trim())) return 'Enter a valid email';
    final p = password.text;
    if (mode == Mode.login && p.isEmpty) return 'Enter your password';
    if (mode == Mode.signup) {
      if (name.text.trim().isEmpty) return 'Enter your name';
      final strong = p.length >= 8 &&
          RegExp(r'[a-z]').hasMatch(p) &&
          RegExp(r'[A-Z]').hasMatch(p) &&
          RegExp(r'\d').hasMatch(p) &&
          RegExp(r'[^A-Za-z0-9]').hasMatch(p);
      if (!strong) return 'Password: 8+ characters, A, a, 1 and @';
    }
    return null;
  }

  Future<void> submit() async {
    final error = check();
    if (error != null) {
      setState(() => message = error);
      return;
    }
    setState(() {
      busy = true;
      message = '';
    });
    final auth = FirebaseAuth.instance;
    final mail = email.text.trim().toLowerCase();
    var result = '';
    try {
      if (mode == Mode.login) {
        await auth.signInWithEmailAndPassword(email: mail, password: password.text);
      } else if (mode == Mode.signup) {
        final c = await auth.createUserWithEmailAndPassword(email: mail, password: password.text);
        await c.user?.updateDisplayName(name.text.trim());
      } else {
        await auth.sendPasswordResetEmail(email: mail);
        result = 'If an account exists, a reset link has been sent. Check spam too.';
      }
    } on FirebaseAuthException catch (e) {
      result = switch (e.code) {
        'email-already-in-use' => 'This email is already registered',
        'invalid-credential' || 'wrong-password' || 'user-not-found' => 'Wrong email or password',
        'network-request-failed' => 'Check your internet',
        _ => 'Something went wrong (${e.code})',
      };
    }
    if (!mounted) return;
    setState(() {
      busy = false;
      message = result;
    });
  }

  @override
  Widget build(BuildContext context) {
    final title = switch (mode) {
      Mode.login => 'Login',
      Mode.signup => 'Sign up',
      Mode.forgot => 'Forgot Password',
    };
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (mode == Mode.login) {
          confirmExit(context);
        } else if (!busy) {
          go(Mode.login);
        }
      },
      child: Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(24), children: [
          const SizedBox(height: 32),
          const Icon(Icons.trending_up, size: 72, color: green),
          Text(title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
          const SizedBox(height: 24),
          if (mode == Mode.signup) ...[
            TextField(controller: name, decoration: const InputDecoration(labelText: 'Your name')),
            const SizedBox(height: 12),
          ],
          TextField(
              controller: email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Email')),
          if (mode != Mode.forgot) ...[
            const SizedBox(height: 12),
            TextField(
              controller: password,
              obscureText: hide,
              decoration: InputDecoration(
                labelText: 'Password',
                suffixIcon: IconButton(
                    icon: Icon(hide ? Icons.visibility : Icons.visibility_off),
                    onPressed: () => setState(() => hide = !hide)),
              ),
            ),
          ],
          if (mode == Mode.login)
            Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                    onPressed: busy ? null : () => go(Mode.forgot),
                    child: const Text('Forgot Password?'))),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: busy ? null : submit,
            style: FilledButton.styleFrom(padding: const EdgeInsets.all(16)),
            child: Text(busy
                ? 'Please wait...'
                : mode == Mode.forgot
                    ? 'Send reset link'
                    : title),
          ),
          Padding(padding: const EdgeInsets.all(12), child: Text(message, textAlign: TextAlign.center)),
          TextButton(
            onPressed: busy ? null : () => go(mode == Mode.login ? Mode.signup : Mode.login),
            child: Text(mode == Mode.login ? "Don't have an account? Sign up" : 'Back to Login'),
          ),
        ]),
      ),
      ),
    );
  }
}

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) confirmExit(context);
      },
      child: Scaffold(
      appBar: AppBar(title: const Text('PnL Tracker'), actions: [
        IconButton(icon: const Icon(Icons.logout), onPressed: () => FirebaseAuth.instance.signOut()),
      ]),
      body: Center(child: Text('Welcome, ${user?.displayName ?? user?.email ?? ''}')),
      ),
    );
  }
}
