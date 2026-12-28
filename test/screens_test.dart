import 'dart:io';
import 'dart:ui' as ui;
import 'package:chat_app/core/store.dart';
import 'package:chat_app/core/ui.dart';
import 'package:chat_app/screens/chat_list_screen.dart';
import 'package:chat_app/screens/chat_screen.dart';
import 'package:chat_app/screens/login_screen.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

// The in-memory accounts exist only inside the widget test process.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const render = bool.fromEnvironment('CAPTURE');
  setUpAll(() async {
    if (!render) return;
    final base =
        '${Platform.environment["FLUTTER_ROOT"]}/bin/cache/artifacts/material_fonts';
    for (final entry in {
      'Roboto': ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf'],
      'MaterialIcons': ['MaterialIcons-Regular.otf'],
    }.entries) {
      final fonts = FontLoader(entry.key);
      for (final file in entry.value) {
        fonts.addFont(
          File(
            '$base/$file',
          ).readAsBytes().then((b) => ByteData.sublistView(b)),
        );
      }
      await fonts.load();
    }
  });
  for (final sample in ['welcome', 'inbox', 'thread']) {
    testWidgets('$sample fits a compact Android display', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final style = Style(await SharedPreferences.getInstance());
      final db = FakeFirebaseFirestore();
      final me = Store('jay', db);
      final names = [
        'Anika Thomas',
        'Rohan Das',
        'Mira Joseph',
        'Anand Rao',
        'Nila George',
        'Zain Ali',
      ];
      final phrases = [
        'See you at the library',
        'I’ll bring the sketches',
        'The new colors look great!',
        'On my way',
        'Let’s meet at four',
        'I sent the notes',
      ];
      for (final item in names.indexed) {
        final peer = 'peer${item.$1}',
            room = Room.direct(me.uid, peer),
            other = Store(peer, db);
        await other.profile.set({'name': item.$2, 'handle': peer, 'bio': ''});
        await other.send(room, other.message(room.id), phrases[item.$1]);
      }
      final room = Room.direct(me.uid, 'peer0');
      final other = Store('peer0', db);
      await me.send(room, me.message(room.id), 'I saved us the window seats.');
      final ref = other.message(room.id);
      await other.send(
        room,
        ref,
        'Perfect. Should we go over the prototype first?',
      );
      await me.send(
        room,
        me.message(room.id),
        'Yes, let’s start with the new inbox.',
        reply: await ref.get(),
      );
      await other.send(
        room,
        other.message(room.id),
        'Great! I’ll be there in ten minutes.',
      );
      await me.preference(room.id, {'pin': true});
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: design(sample == 'thread'),
            home: switch (sample) {
              'welcome' => const LoginScreen(),
              'inbox' => ChatListScreen(me, style),
              _ => ChatScreen(me, room, names.first),
            },
          ),
        ),
      );
      await tester.pump();
      if (render && sample == 'welcome') {
        await tester.runAsync(() async {
          await precacheImage(
            const AssetImage('assets/chatx.png'),
            tester.element(find.byType(LoginScreen)),
          );
        });
      }
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        find.text(switch (sample) {
          'welcome' => 'Welcome back',
          'inbox' => 'Anika Thomas',
          _ => 'I saved us the window seats.',
        }),
        findsOneWidget,
      );
      if (render) {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          await Directory('docs/screens').create(recursive: true);
          await File(
            'docs/screens/$sample.png',
          ).writeAsBytes(png!.buffer.asUint8List());
        });
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    });
  }
}
