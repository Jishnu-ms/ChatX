import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../core/ui.dart';
import '../core/store.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final email = TextEditingController(), password = TextEditingController();
  bool invalid = false;
  bool join = false, obscure = true, busy = false;
  static Future<void>? google;
  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> submit([String action = 'email']) async {
    if (busy) return;
    final address = email.text.trim(), pass = password.text;
    if (action != 'google' &&
        (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(address) ||
            action != 'reset' && pass.length < (join ? 8 : 1))) {
      setState(() => invalid = true);
      return;
    }
    setState(() {
      invalid = false;
      busy = true;
    });
    await guard(context, () async {
      final auth = FirebaseAuth.instance;
      if (action == 'reset') {
        await auth.sendPasswordResetEmail(email: address);
        if (mounted) toast(context, 'If the account exists, check your inbox.');
      } else if (action == 'google') {
        if (kIsWeb) {
          await auth.signInWithPopup(GoogleAuthProvider());
        } else {
          await (google ??= GoogleSignIn.instance.initialize());
          final account = await GoogleSignIn.instance.authenticate();
          await auth.signInWithCredential(
            GoogleAuthProvider.credential(
              idToken: account.authentication.idToken,
            ),
          );
        }
      } else if (join) {
        final result = await auth.createUserWithEmailAndPassword(
          email: address,
          password: pass,
        );
        await result.user?.sendEmailVerification();
      } else {
        await auth.signInWithEmailAndPassword(email: address, password: pass);
      }
    });
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 416),
              child: AutofillGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Row(
                      children: [
                        Mark(size: 46),
                        SizedBox(width: 12),
                        Text(
                          'ChatX',
                          style: TextStyle(
                            fontSize: 25,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 54),
                    Text(
                      join ? 'Create your account' : 'Welcome back',
                      style: theme.textTheme.headlineLarge,
                    ),
                    const SizedBox(height: 9),
                    Text(
                      join
                          ? 'Choose a private email and a strong password.'
                          : 'Sign in to pick up where you left off.',
                      style: TextStyle(
                        fontSize: 16,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 32),
                    TextField(
                      controller: email,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      decoration: const InputDecoration(
                        labelText: 'Email',
                        prefixIcon: Icon(Icons.alternate_email_rounded),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: password,
                      obscureText: obscure,
                      autofillHints: [
                        join
                            ? AutofillHints.newPassword
                            : AutofillHints.password,
                      ],
                      onSubmitted: (_) => submit(),
                      decoration: InputDecoration(
                        labelText: 'Password',
                        errorText: invalid
                            ? 'Check your email and password.'
                            : null,
                        prefixIcon: const Icon(Icons.lock_outline_rounded),
                        suffixIcon: IconButton(
                          tooltip: obscure ? 'Show password' : 'Hide password',
                          onPressed: () => setState(() => obscure = !obscure),
                          icon: Icon(
                            obscure
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                    ),
                    if (join)
                      ValueListenableBuilder(
                        valueListenable: password,
                        builder: (_, v, child) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              LinearProgressIndicator(
                                value: (v.text.length / 16).clamp(0, 1),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                v.text.length < 8
                                    ? 'Use at least 8 characters.'
                                    : v.text.length < 14
                                    ? 'Longer is stronger.'
                                    : 'Good length. Use a unique password.',
                              ),
                            ],
                          ),
                        ),
                      )
                    else
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: busy ? null : () => submit('reset'),
                          child: const Text('Forgot password?'),
                        ),
                      ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: busy ? null : () => submit(),
                      icon: busy
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.arrow_forward_rounded),
                      label: Text(join ? 'Create account' : 'Sign in'),
                    ),
                    if (kIsWeb ||
                        const bool.fromEnvironment('GOOGLE_ENABLED')) ...[
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: busy ? null : () => submit('google'),
                        child: const Text('Continue with Google'),
                      ),
                    ],
                    const SizedBox(height: 22),
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => setState(() {
                              invalid = false;
                              join = !join;
                            }),
                      child: Text(
                        join
                            ? 'Already a member? Sign in'
                            : 'New to ChatX? Create an account',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ProfileForm extends StatefulWidget {
  const ProfileForm(this.store, {super.key, this.onSaved, this.existing});
  final Store store;
  final VoidCallback? onSaved;
  final Data? existing;
  @override
  State<ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends State<ProfileForm> {
  late final name = TextEditingController(text: widget.existing?['name']),
      handle = TextEditingController(text: widget.existing?['handle']),
      bio = TextEditingController(text: widget.existing?['bio']);
  bool busy = false;
  @override
  void initState() {
    super.initState();
    if (widget.existing == null) load();
  }

  Future<void> load() async {
    try {
      final old = await widget.store.me.get();
      if (mounted && name.text.isEmpty) {
        name.text =
            old.data()?['username'] ??
            FirebaseAuth.instance.currentUser?.displayName ??
            '';
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    name.dispose();
    handle.dispose();
    bio.dispose();
    super.dispose();
  }

  Future<void> save() async {
    final h = handle.text.trim().toLowerCase();
    if (!RegExp(r'^[a-z0-9_]{3,24}$').hasMatch(h) || name.text.trim().isEmpty) {
      toast(context, 'Enter a name and a valid username.');
      return;
    }
    setState(() => busy = true);
    try {
      await widget.store.saveProfile(h, name.text.trim(), bio.text.trim());
      if (!mounted) return;
      if (widget.onSaved == null) {
        Navigator.pop(context);
      } else {
        widget.onSaved!();
      }
    } catch (e) {
      if (mounted) {
        toast(
          context,
          e is FirebaseException && e.code == 'permission-denied'
              ? 'Username unavailable or access denied. Try another.'
              : friendly(e),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Your profile'),
      actions: [
        if (widget.onSaved != null)
          TextButton(
            onPressed: FirebaseAuth.instance.signOut,
            child: const Text('Sign out'),
          ),
      ],
    ),
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ValueListenableBuilder(
                valueListenable: name,
                builder: (_, value, child) =>
                    Center(child: Avatar(value.text, radius: 40)),
              ),
              const SizedBox(height: 24),
              const Text(
                'Your name, username and bio are public to members. Your email stays private. Choose your permanent username carefully.',
              ),
              const SizedBox(height: 18),
              TextField(
                controller: name,
                maxLength: 48,
                decoration: const InputDecoration(labelText: 'Display name'),
              ),
              TextField(
                controller: handle,
                enabled: widget.existing == null,
                maxLength: 24,
                decoration: const InputDecoration(
                  labelText: 'Username',
                  prefixText: '@',
                  helperText: '3–24 letters, numbers or underscores',
                ),
              ),
              TextField(
                controller: bio,
                maxLength: 140,
                decoration: const InputDecoration(
                  labelText: 'About you (optional)',
                ),
              ),
              FilledButton(
                onPressed: busy ? null : save,
                child: Text(busy ? 'Saving…' : 'Save profile'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
