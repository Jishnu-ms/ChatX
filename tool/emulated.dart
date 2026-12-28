// Local web QA entrypoint. This cannot connect to a production Firebase project.
import 'package:chat_app/core/ui.dart';
import 'package:chat_app/main.dart' show ChatX;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: const FirebaseOptions(
      apiKey: 'demo-emulator-only',
      appId: '1:123456789:web:123456789',
      messagingSenderId: '123456789',
      projectId: 'demo-chatx',
      authDomain: 'demo-chatx.firebaseapp.com',
    ),
  );
  await FirebaseAuth.instance.useAuthEmulator('127.0.0.1', 9099);
  FirebaseFirestore.instance.useFirestoreEmulator('127.0.0.1', 8080);
  final semantics = WidgetsBinding.instance.ensureSemantics();
  runApp(ChatX(Style(await SharedPreferences.getInstance())));
  // Retain web accessibility for test automation throughout the run.
  assert(semantics.runtimeType.toString().isNotEmpty);
}
