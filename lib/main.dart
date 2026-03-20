import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart'; // Import Auth
import 'firebase_options.dart';
import 'screens/login_screen.dart';
import 'screens/chat_list_screen.dart'; // Import your ChatListScreen

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  runApp(MyApp());
}

class MyApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      // We use a StreamBuilder to listen to the auth state in real-time
      home: StreamBuilder<User?>(
        stream: FirebaseAuth.instance.authStateChanges(),
        builder: (context, snapshot) {
          // 1. While waiting for Firebase to check the login status, show a spinner
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }

          // 2. If snapshot has data, the user is logged in
          if (snapshot.hasData) {
            return ChatListScreen();
          }

          // 3. Otherwise, show the Login screen
          return LoginScreen();
        },
      ),
    );
  }
}