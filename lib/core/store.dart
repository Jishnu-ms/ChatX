import 'package:characters/characters.dart';
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../features/notifications/bridge.dart';

typedef Data = Map<String, dynamic>;
typedef Doc = DocumentSnapshot<Data>;
typedef Ref = DocumentReference<Data>;

String directId(String a, String b) =>
    a == b ? 'n-$a' : ([a, b]..sort()).join('_');
DateTime? timeOf(dynamic stamp) => (stamp as Timestamp?)?.toDate();
String safeName(String uid) =>
    'Member · ${uid.substring(0, uid.length.clamp(0, 5))}';
bool visible(Data prefs, String id, dynamic timestamp) {
  if ((prefs['hidden'] as List? ?? []).contains(id)) return false;
  final cutoff = prefs['clear'] as Timestamp?;
  return cutoff == null ||
      timestamp == null ||
      (timestamp as Timestamp).compareTo(cutoff) > 0;
}

class Room {
  final String id;
  final Data data;
  Room(this.id, this.data);
  Room.direct(String uid, String peer)
    : this(directId(uid, peer), {
        'users': uid == peer ? [uid] : ([uid, peer]..sort()),
      });
  List<String> get users => List<String>.from(data['users']);
  bool get group => data.containsKey('owner');
  bool get notes => !group && users.length == 1;
  String peer(String uid) =>
      users.firstWhere((s) => s != uid, orElse: () => uid);
  int get seq => data['seq'] ?? 0;
  int read(String uid) => data['read']?[uid] ?? 0;
  int unread(String uid) =>
      (seq - read(uid) - ((data['own']?[uid] as int?) ?? 0)).clamp(0, seq);
  String preview(Data prefs) => prefs['lock'] == true
      ? 'Locked conversation'
      : visible(prefs, data['lastId'] ?? '', data['lastTimestamp'])
      ? data['lastMessage'] ?? 'Group created'
      : 'Message hidden';
}

class Store {
  Store(this.uid, this.db);
  final String uid;
  final FirebaseFirestore db;
  final Map<String, Future<String>> names = {};
  Ref get me => db.doc('users/$uid');
  Ref get profile => db.doc('profiles/$uid');
  Ref pref(String id) => me.collection('prefs').doc(id);
  Ref chat(String id) => db.doc('chats/$id');
  Ref message(String id) => chat(id).collection('messages').doc();
  Future<String> name(String id) => names.putIfAbsent(
    id,
    () async =>
        (await db.doc('profiles/$id').get()).data()?['name'] ?? safeName(id),
  );
  Future<String> title(Room c) async => c.group
      ? c.data['title']
      : c.notes
      ? 'Private notes'
      : name(c.peer(uid));
  Future<void> saveProfile(String handle, String name, String bio) async {
    final batch = db.batch();
    if (!(await profile.get()).exists) {
      batch.set(db.doc('handles/$handle'), {'uid': uid});
    }
    batch.set(profile, {'handle': handle, 'name': name, 'bio': bio});
    await batch.commit();
    names.remove(uid);
  }

  Query<Data> get inbox => db
      .collection('chats')
      .where('users', arrayContains: uid)
      .orderBy('lastTimestamp', descending: true);
  Query<Data> history(String id) =>
      chat(id).collection('messages').orderBy('timestamp', descending: true);
  Future<void> preference(String id, Data changes) =>
      pref(id).set(changes, SetOptions(merge: true));
  Future<void> clear(Room c) => preference(c.id, {
    'clear': FieldValue.serverTimestamp(),
    'draft': FieldValue.delete(),
  });
  Future<void> hide(String cid, String mid) => preference(cid, {
    'hidden': FieldValue.arrayUnion([mid]),
  });
  Future<Room> createGroup(String title, List<String> peers) async {
    final ref = chat('g-${db.collection("chats").doc().id}');
    final value = {
      'users': [uid, ...peers],
      'title': title,
      'owner': uid,
      'seq': 0,
      'announce': false,
      'lastTimestamp': FieldValue.serverTimestamp(),
    };
    await ref.set(value);
    return Room(ref.id, value);
  }

  /// Keep a stable document reference across a failed write and explicit retries.
  Future<void> send(
    Room room,
    Ref ref,
    String text, {
    Doc? reply,
    Data? media,
  }) async {
    final batch = db.batch();
    final stamp = FieldValue.serverTimestamp();
    final quote = reply?.data()?['text'] as String?;
    batch.set(ref, {
      'text': text,
      'timestamp': stamp,
      'sender': uid,
      'kind': 'text',
      ...?media,
      if (quote != null && quote.isNotEmpty) ...{
        'replyTo': quote.characters.take(120).toString().substringSafe(200),
        'replyId': reply!.id,
      },
    });
    batch.set(chat(room.id), {
      if (!room.group) 'users': room.users..sort(),
      'lastTimestamp': stamp,
      'lastId': ref.id,
      'lastSender': uid,
      'lastMessage': text,
      'seq': FieldValue.increment(1),
      'own': {uid: FieldValue.increment(1)},
    }, SetOptions(merge: true));
    await batch.commit();
    if (!room.notes) unawaited(Bridge.notify(room.id, ref.id));
  }

  Future<void> edit(Ref ref, String? replacement) async {
    final parent = ref.parent.parent!;
    await db.runTransaction((tx) async {
      final room = await tx.get(parent);
      final msg = await tx.get(ref);
      if (msg.data()?['sender'] != uid || msg.data()?['isDeleted'] == true) {
        throw StateError('Not editable');
      }
      final text = replacement ?? 'Message deleted';
      tx.update(ref, {
        'text': text,
        if (replacement != null)
          'edited': FieldValue.serverTimestamp()
        else ...{
          'kind': 'text',
          'isDeleted': true,
          for (final key in [
            'object',
            'size',
            'replyId',
            'replyTo',
            'reactions',
            'votes',
          ])
            key: FieldValue.delete(),
        },
      });
      if (room.data()?['lastId'] == ref.id ||
          (room.data()?['lastId'] == null &&
              room.data()?['lastTimestamp'] == msg.data()?['timestamp'])) {
        tx.update(parent, {
          'lastMessage': text,
          if (room.data()?['lastId'] == null) 'lastId': ref.id,
        });
      }
    });
  }
}

extension on String {
  String substringSafe(int max) =>
      length <= max ? this : characters.take(max ~/ 4).toString();
}
