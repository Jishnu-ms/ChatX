import 'package:chat_app/features/media/media.dart';
import 'package:image/image.dart' as im;
import 'dart:typed_data';
import 'package:chat_app/core/store.dart';
import 'package:chat_app/core/ui.dart';
import 'package:chat_app/screens/chat_screen.dart';
import 'package:chat_app/screens/login_screen.dart';
import 'package:chat_app/features/settings/settings.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'media preparation bounds size, preserves aspect ratio and rejects garbage',
    () {
      final raw = im.encodePng(im.Image(width: 1600, height: 800));
      final jpg = compress((raw, false));
      expect(jpg.length, lessThan(maxMedia));
      expect(im.decodeJpg(jpg)!.width, 1280);
      expect(im.decodeJpg(jpg)!.height, 640);
      expect(im.decodeJpg(compress((raw, true)))!.width, 1600);
      expect(() => compress((Uint8List(32), false)), throwsA(isA<Notice>()));
    },
  );
  test('locked conversation suppresses search and inbox previews', () {
    final room = Room('a_b', {
      'users': ['a', 'b'],
      'lastMessage': 'private',
      'seq': 4,
      'read': {'a': 1},
      'own': {'a': 2},
    });
    expect(room.preview({'lock': true}), 'Locked conversation');
    expect(room.unread('a'), 1);
  });
  test('legacy direct IDs and note namespace', () {
    expect(directId('xyz', 'abc'), 'abc_xyz');
    expect(directId('abc', 'xyz'), 'abc_xyz');
    expect(directId('abc', 'abc'), 'n-abc');
  });
  test('clearing hides the cutoff, never later messages', () {
    final t = Timestamp(123, 42);
    expect(visible({'clear': t}, 'a', t), isFalse);
    expect(visible({'clear': t}, 'b', Timestamp(123, 43)), isTrue);
    expect(
      visible(
        {
          'hidden': ['b'],
        },
        'b',
        Timestamp(124, 0),
      ),
      isFalse,
    );
    expect(visible({}, 'b', t), isTrue);
  });
  test('shared document survives both private deletion operations', () async {
    final db = FakeFirebaseFirestore(),
        a = Store('amy', db),
        b = Store('ben', db);
    final room = Room.direct(a.uid, b.uid), ref = a.message(room.id);
    await a.send(room, ref, 'A message');
    final parent = (await a.chat(room.id).get()).data()!;
    expect(parent['lastId'], ref.id);
    expect(parent['lastMessage'], (await ref.get()).data()!['text']);
    expect(Room(room.id, parent).unread(b.uid), 1);
    expect(Room(room.id, parent).unread(a.uid), 0);
    await b.send(room, b.message(room.id), 'Hi');
    expect(
      Room(room.id, (await b.chat(room.id).get()).data()!).unread(a.uid),
      1,
    );
    await a.hide(room.id, ref.id);
    expect(
      Room(room.id, parent).preview((await a.pref(room.id).get()).data()!),
      'Message hidden',
    );
    await a.clear(room);
    expect((await b.pref(room.id).get()).exists, isFalse);
    expect((await ref.get()).data()!['text'], 'A message');
    expect((await b.chat(room.id).get()).exists, isTrue);
  });
  test('edits and tombstones cannot replace a newer preview', () async {
    final db = FakeFirebaseFirestore(), a = Store('amy', db);
    final room = Room.direct('amy', 'ben'),
        first = a.message(room.id),
        second = a.message(room.id);
    await a.send(room, first, 'First');
    await a.send(room, second, 'Last', reply: await first.get());
    await a.edit(first, 'Edited');
    expect((await a.chat(room.id).get()).data()?['lastMessage'], 'Last');
    await a.edit(second, null);
    expect(
      (await a.chat(room.id).get()).data()?['lastMessage'],
      'Message deleted',
    );
    expect((await second.get()).data()!.containsKey('replyTo'), isFalse);
  });
  testWidgets('invalid account input stays local and switches between forms', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(theme: design(false), home: const LoginScreen()),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Check your email and password.'), findsOneWidget);
    await tester.tap(find.text('New to ChatX? Create an account'));
    await tester.pumpAndSettle();
    expect(find.text('Create your account'), findsOneWidget);
    expect(find.text('Use at least 8 characters.'), findsOneWidget);
  });
  testWidgets('deleted messages hide body and quote in all themes', (
    tester,
  ) async {
    for (final mode in [
      design(false),
      design(true),
      design(true, black: true),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: mode,
          home: const Scaffold(
            body: Bubble(
              {'isDeleted': true, 'text': 'secret', 'replyTo': 'private'},
              mine: true,
              color: Colors.indigo,
              time: '10:10',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Message deleted'), findsOneWidget);
      expect(find.text('private'), findsNothing);
      expect(find.text('secret'), findsNothing);
    }
  });
  testWidgets('lock covers previous route on startup', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: design(false),
        home: const SessionLock(
          enabled: true,
          child: Scaffold(body: Text('private history')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Unlock ChatX'), findsOneWidget);
    expect(find.text('private history'), findsNothing);
  });
}
