import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:local_auth/local_auth.dart';

const accents = [
  Color(0xff5846ed),
  Color(0xff006d78),
  Color(0xffb42b69),
  Color(0xff325acb),
];

class Style extends ChangeNotifier {
  Style(this.storage);
  final SharedPreferences storage;
  int get mode => storage.getInt('mode') ?? 0;
  int get accent => storage.getInt('accent') ?? 0;
  String get language => storage.getString('language') ?? 'en';
  Future<void> set(String key, Object v) async {
    if (v is int) {
      await storage.setInt(key, v);
    } else {
      await storage.setString(key, v.toString());
    }
    notifyListeners();
  }

  ThemeMode get themeMode =>
      [ThemeMode.system, ThemeMode.light, ThemeMode.dark, ThemeMode.dark][mode];
}

ThemeData design(bool dark, {int accent = 0, bool black = false}) {
  final ink = dark ? const Color(0xfff1f2fd) : const Color(0xff14182b);
  final canvas = dark
      ? (black ? Colors.black : const Color(0xff0b1020))
      : const Color(0xfff8f9fc);
  final panel = dark
      ? (black ? const Color(0xff101010) : const Color(0xff161c31))
      : Colors.white;
  final palette =
      ColorScheme.fromSeed(
        seedColor: accents[accent],
        brightness: dark ? Brightness.dark : Brightness.light,
      ).copyWith(
        surface: panel,
        onSurface: ink,
        primary: dark
            ? Color.lerp(accents[accent], Colors.white, .53)
            : accents[accent],
      );
  final base = ThemeData(useMaterial3: true, colorScheme: palette);
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(18),
    borderSide: BorderSide.none,
  );
  return base.copyWith(
    scaffoldBackgroundColor: canvas,
    textTheme: base.textTheme
        .apply(bodyColor: ink, displayColor: ink)
        .copyWith(
          headlineLarge: TextStyle(
            fontFamily: 'Roboto',
            fontSize: 34,
            height: 1.12,
            letterSpacing: -1.35,
            fontWeight: FontWeight.w800,
            color: ink,
          ),
          titleMedium: TextStyle(
            fontFamily: 'Roboto',
            fontSize: 16,
            letterSpacing: -.25,
            fontWeight: FontWeight.w600,
            color: ink,
          ),
        ),
    appBarTheme: AppBarTheme(
      backgroundColor: canvas,
      foregroundColor: ink,
      centerTitle: false,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        fontFamily: 'Roboto',
        fontSize: 20,
        fontWeight: FontWeight.w700,
        letterSpacing: -.6,
        color: ink,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: panel,
      height: 72,
      indicatorColor: palette.primary.withValues(alpha: .13),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: accents[accent],
      foregroundColor: Colors.white,
      elevation: 3,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: panel,
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: BorderSide(color: palette.primary, width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 17),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}

String friendly(Object e) {
  final code = e is FirebaseException ? e.code : '';
  return switch (code) {
    'invalid-email' => 'Check the email address.',
    'email-already-in-use' => 'Try signing in or resetting your password.',
    'weak-password' => 'Choose a longer password.',
    'invalid-credential' ||
    'wrong-password' ||
    'user-not-found' => 'Check your sign-in details and try again.',
    'network-request-failed' ||
    'unavailable' => 'Connection interrupted. Try again when online.',
    'resource-exhausted' ||
    'too-many-requests' => 'A usage limit was reached. Try again later.',
    'permission-denied' => 'This action isn’t allowed. Check your access.',
    'requires-recent-login' => 'Sign out and back in to confirm your identity.',
    _ =>
      e is Notice
          ? e.message
          : 'Couldn’t complete that action. Please try again.',
  };
}

class Notice implements Exception {
  final String message;
  const Notice(this.message);
}

void toast(BuildContext context, String message) {
  if (context.mounted) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

Future<bool> guard(BuildContext context, Future<void> Function() work) async {
  try {
    await work();
    return true;
  } catch (e) {
    if (context.mounted) toast(context, friendly(e));
    return false;
  }
}

Future<bool> verifyDevice() async {
  try {
    return await LocalAuthentication().authenticate(
      localizedReason: 'Unlock ChatX',
      persistAcrossBackgrounding: true,
    );
  } catch (_) {
    return false;
  }
}

Future<String?> prompt(
  BuildContext context,
  String title, {
  String initial = '',
  int limit = 50,
  bool secret = false,
}) async {
  String value = initial;
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextFormField(
        initialValue: initial,
        autofocus: true,
        maxLength: limit,
        obscureText: secret,
        maxLines: secret ? 1 : 4,
        minLines: 1,
        onChanged: (s) => value = s,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (value.trim().isNotEmpty) {
              Navigator.pop(ctx, secret ? value : value.trim());
            }
          },
          child: const Text('Save'),
        ),
      ],
    ),
  );
}

Future<bool> confirm(BuildContext context, String title, String message) =>
    showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Continue'),
          ),
        ],
      ),
    ).then((v) => v == true);

class Mark extends StatelessWidget {
  const Mark({super.key, this.size = 64});
  final double size;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: .85, end: 1),
    duration: const Duration(milliseconds: 480),
    curve: Curves.easeOutBack,
    builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(size * .29),
      child: Image.asset(
        'assets/chatx.png',
        width: size,
        height: size,
        semanticLabel: 'ChatX',
      ),
    ),
  );
}

class Avatar extends StatelessWidget {
  const Avatar(this.name, {super.key, this.icon, this.radius = 25});
  final String name;
  final IconData? icon;
  final double radius;
  @override
  Widget build(BuildContext context) {
    final c = accents[name.codeUnits.fold<int>(0, (a, b) => a + b) % 4];
    return CircleAvatar(
      radius: radius,
      backgroundColor: Color.alphaBlend(c.withValues(alpha: .14), Colors.white),
      foregroundColor: c,
      child: icon != null
          ? Icon(icon)
          : Text(
              name.trim().isEmpty
                  ? '?'
                  : name.trim().characters.first.toUpperCase(),
              style: const TextStyle(
                fontFamily: 'Roboto',
                fontWeight: FontWeight.bold,
              ),
            ),
    );
  }
}

class Empty extends StatelessWidget {
  const Empty(this.icon, this.title, this.detail, {super.key});
  final IconData icon;
  final String title, detail;
  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Avatar(title, icon: icon, radius: 34),
          const SizedBox(height: 18),
          Text(
            title,
            style: Theme.of(context).textTheme.titleLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            detail,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
        ],
      ),
    ),
  );
}
