import 'features/settings/settings.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'firebase_options.dart';
import 'screens/login_screen.dart';
import 'screens/chat_list_screen.dart';
import 'core/store.dart';
import 'core/ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    if (!kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android &&
        const bool.fromEnvironment('APP_CHECK')) {
      await FirebaseAppCheck.instance.activate();
    }
    final style = Style(await SharedPreferences.getInstance());
    runApp(ChatX(style));
  } catch (_) {
    runApp(
      MaterialApp(
        theme: design(false),
        home: const Scaffold(
          body: Empty(
            Icons.cloud_off_rounded,
            'ChatX couldn’t start',
            'Check your connection and Firebase configuration, then reopen the app.',
          ),
        ),
      ),
    );
  }
}

class ChatX extends StatelessWidget {
  ChatX(this.style, {super.key});
  final Style style;
  final Stream<User?> auth = FirebaseAuth.instance.authStateChanges();
  @override
  Widget build(BuildContext context) => StreamBuilder<User?>(
    stream: auth,
    builder: (_, s) {
      final user = s.data;
      return ListenableBuilder(
        listenable: style,
        builder: (_, child) => MaterialApp(
          builder: (_, child) => SessionLock(
            key: ValueKey(user?.uid),
            enabled:
                user != null && style.storage.getInt('lock.${user.uid}') == 1,
            child: child!,
          ),
          key: ValueKey(user?.uid),
          debugShowCheckedModeBanner: false,
          title: 'ChatX',
          supportedLocales: const [Locale('en'), Locale('ml'), Locale('hi')],
          locale: Locale(style.language),
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: design(false, accent: style.accent),
          darkTheme: design(true, accent: style.accent, black: style.mode == 3),
          themeMode: style.themeMode,
          home: s.connectionState == ConnectionState.waiting
              ? const Scaffold(body: Center(child: Mark()))
              : user == null
              ? const LoginScreen()
              : Session(user, style, key: ValueKey(user.uid)),
        ),
      );
    },
  );
}

class Session extends StatefulWidget {
  const Session(this.user, this.style, {super.key});
  final User user;
  final Style style;
  @override
  State<Session> createState() => _SessionState();
}

class _SessionState extends State<Session> {
  late final store = Store(widget.user.uid, FirebaseFirestore.instance);
  late Future<Doc> profile = store.profile.get();
  @override
  Widget build(BuildContext context) => FutureBuilder<Doc>(
    future: profile,
    builder: (_, s) {
      if (s.hasError) {
        return Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(friendly(s.error!)),
                TextButton(
                  onPressed: () =>
                      setState(() => profile = store.profile.get()),
                  child: const Text('Retry'),
                ),
                TextButton(
                  onPressed: FirebaseAuth.instance.signOut,
                  child: const Text('Sign out'),
                ),
              ],
            ),
          ),
        );
      }
      if (!s.hasData) return const Scaffold(body: Center(child: Mark()));
      if (!s.data!.exists) {
        return ProfileForm(
          store,
          onSaved: () => setState(() => profile = store.profile.get()),
        );
      }
      return ChatListScreen(store, widget.style);
    },
  );
}
