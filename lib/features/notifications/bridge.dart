import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../../core/ui.dart';

class Bridge {
  static const endpoint = String.fromEnvironment('CHATX_EDGE_URL');
  static bool get ready => endpoint.startsWith('https://');
  static bool get pushSupported =>
      ready && !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static Future<Uint8List> request(
    String op, {
    String? room,
    String? id,
    String? kind,
    Object? body,
  }) async {
    if (!ready) {
      throw const Notice('Media and push need a configured ChatX server.');
    }
    final token = await FirebaseAuth.instance.currentUser?.getIdToken();
    if (token == null) throw const Notice('Please sign in again.');
    final url = Uri.parse(endpoint).replace(
      queryParameters: {'op': op, 'room': ?room, 'id': ?id, 'kind': ?kind},
    );
    final response = await http
        .post(url, headers: {'Authorization': 'Bearer $token'}, body: body)
        .timeout(const Duration(seconds: 45));
    if (response.statusCode >= 300) {
      throw Notice(switch (response.statusCode) {
        429 =>
          'Free usage limit reached. Text messages still work if Firestore is available.',
        413 || 415 => 'Unsupported file or larger than 4 MB.',
        401 || 403 => 'Access denied. Check your membership.',
        404 => 'Chat or file unavailable. Send a text first in new chats.',
        _ => 'Service unavailable. Try again later.',
      });
    }
    return response.bodyBytes;
  }

  static Future<void> notify(
    String room,
    String id, {
    bool call = false,
  }) async {
    if (!ready) return;
    try {
      await request(call ? 'call' : 'notify', room: room, id: id);
    } catch (_) {
      /* A push failure must never repeat a committed send. */
    }
  }

  static Future<void> register({bool remove = false, String? refresh}) async {
    if (!pushSupported) return;
    final fcm = FirebaseMessaging.instance;
    if (!remove) {
      final permission = await fcm.requestPermission();
      if (permission.authorizationStatus != AuthorizationStatus.authorized) {
        throw const Notice('Allow notifications in Android settings.');
      }
    }
    final token = refresh ?? await fcm.getToken();
    if (token == null) {
      throw const Notice('Notification registration unavailable.');
    }
    await request(remove ? 'unregister' : 'register', body: token);
    if (remove) await fcm.deleteToken();
  }
}
