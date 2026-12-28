import '../core/outbox.dart';
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart' hide Settings;
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../core/store.dart';
import '../core/ui.dart';
import '../features/calls/calls.dart';
import '../features/settings/settings.dart';
import '../features/updates/updates.dart';
import '../features/notifications/bridge.dart';
import 'chat_screen.dart';
import 'user_list_screen.dart';

class ChatListScreen extends StatefulWidget {
  const ChatListScreen(this.store, this.style, {super.key});
  final Store store;
  final Style style;
  @override
  State<ChatListScreen> createState() => _ChatListScreenState();
}

class _ChatListScreenState extends State<ChatListScreen> {
  Store get store => widget.store;
  final subs = <StreamSubscription>[];
  final rooms = <String, Room>{},
      prefs = <String, Data>{},
      titles = <String, String>{};
  final selected = <String>{};
  String search = '', filter = 'All';
  bool loading = true,
      more = false,
      paging = false,
      wide = false,
      ready = false;
  String? error;
  Room? current;
  Doc? cursor;
  int tab = 0;
  late final outbox = Outbox(store);
  Timer? tasks;
  void runTasks() {
    outbox.process(context).catchError((_) {});
  }

  @override
  void initState() {
    super.initState();
    subs.add(
      store.inbox.limit(35).snapshots().listen(receive, onError: failed),
    );
    subs.add(
      store.me.collection('prefs').snapshots().listen((s) {
        if (!mounted) return;
        setState(() {
          prefs.clear();
          for (final p in s.docs) {
            prefs[p.id] = p.data();
          }
          ready = true;
        });
      }, onError: failed),
    );
    subs.add(
      callQuery(store).limit(1).snapshots().listen((s) {
        if (s.docs.isEmpty || !mounted) return;
        final d = s.docs.first;
        if (incoming(d, store.uid) &&
            !callInProgress &&
            prefs[directId(store.uid, d['users'][0])]?['mute'] != true) {
          openCall(context, store, d);
        }
      }, onError: (_) {}),
    );
    if (Bridge.pushSupported) notifications();
    tasks = Timer.periodic(const Duration(seconds: 30), (_) => runTasks());
    runTasks();
  }

  Future<void> notifications() async {
    subs.add(
      FirebaseMessaging.onMessage.listen((m) {
        if (mounted) {
          toast(
            context,
            m.data['kind'] == 'call' ? 'Incoming call' : 'New message',
          );
        }
      }),
    );
    subs.add(FirebaseMessaging.onMessageOpenedApp.listen(deepLink));
    subs.add(
      FirebaseMessaging.instance.onTokenRefresh.listen((token) => sync(token)),
    );
    try {
      final initial = await FirebaseMessaging.instance.getInitialMessage();
      if (mounted && initial != null) deepLink(initial);
      await sync(null);
    } catch (_) {}
  }

  Future<void> sync(String? token) async {
    try {
      if ((await store.me.get()).data()?['push'] == true && mounted) {
        await Bridge.register(refresh: token);
      }
    } catch (_) {}
  }

  Future<void> deepLink(RemoteMessage m) async {
    final id = m.data['room'];
    if (!mounted || id is! String) return;
    if (m.data['kind'] == 'call') {
      setState(() => tab = 2);
      return;
    }
    await guard(context, () async {
      final d = await store.chat(id).get();
      if (mounted && d.exists) await open(Room(id, d.data()!));
    });
  }

  @override
  void dispose() {
    tasks?.cancel();
    for (final s in subs) {
      s.cancel();
    }
    super.dispose();
  }

  void failed(Object e) {
    if (mounted) setState(() => error = friendly(e));
  }

  void receive(QuerySnapshot<Data> s, {bool next = false}) {
    if (!mounted) return;
    if (next || cursor == null || rooms.length <= 35) {
      cursor = s.docs.lastOrNull;
      more = s.size == 35;
    }
    if (!next) {
      for (final change in s.docChanges) {
        if (change.type == DocumentChangeType.removed) {
          rooms.remove(change.doc.id);
          titles.remove(change.doc.id);
        }
      }
    }
    for (final doc in s.docs) {
      final room = Room(doc.id, doc.data());
      rooms[doc.id] = room;
      if (room.group) {
        titles[doc.id] = doc['title'];
      } else if (!titles.containsKey(doc.id)) {
        store
            .title(room)
            .then((n) {
              if (mounted) setState(() => titles[doc.id] = n);
            })
            .catchError((Object e) {
              if (mounted) {
                setState(() => titles[doc.id] = safeName(room.peer(store.uid)));
              }
            });
      }
    }
    setState(() {
      loading = false;
      paging = false;
      error = null;
    });
  }

  Future<void> older() async {
    if (cursor == null || paging) return;
    setState(() => paging = true);
    await guard(context, () async {
      receive(
        await store.inbox.startAfterDocument(cursor!).limit(35).get(),
        next: true,
      );
    });
    if (mounted) setState(() => paging = false);
  }

  Future<void> open(Room c) async {
    if (selected.isNotEmpty) {
      toggle(c.id);
      return;
    }
    final name = await store
        .title(c)
        .catchError((_) => titles[c.id] ?? 'Conversation');
    if (!mounted) return;
    if (wide) {
      setState(() {
        tab = 0;
        current = c;
        titles[c.id] = name;
      });
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ChatScreen(store, c, name)),
    );
  }

  void toggle(String id) {
    HapticFeedback.selectionClick();
    setState(() {
      if (!selected.add(id)) selected.remove(id);
    });
  }

  Future<void> action(String key, Iterable<String> ids) async {
    final keys = ids.toList();
    if (keys.isEmpty) return;
    String? folder;
    if (key == 'folder') {
      folder = await prompt(context, 'Folder name', limit: 24);
      if (folder == null) return;
    }
    if (!mounted) return;
    if (key == 'clear' &&
        !await confirm(
          context,
          'Clear for you?',
          'Earlier messages will be hidden only for you. New messages can return the chat to your inbox.',
        )) {
      return;
    }
    if (!mounted) return;
    final value = prefs[keys.first]?[key] != true;
    await guard(context, () async {
      final batch = store.db.batch();
      for (final id in keys) {
        batch.set(store.pref(id), switch (key) {
          'clear' => {'clear': FieldValue.serverTimestamp()},
          'folder' => {'folder': folder},
          _ => {key: value},
        }, SetOptions(merge: true));
      }
      await batch.commit();
      if (mounted) {
        setState(() {
          selected.clear();
          if (key == 'clear') current = null;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final labels = switch (widget.style.language) {
      'ml' => ['ചാറ്റുകൾ', 'അപ്ഡേറ്റുകൾ', 'കോളുകൾ', 'ക്രമീകരണം'],
      'hi' => ['चैट', 'अपडेट', 'कॉल', 'सेटिंग'],
      _ => ['Chats', 'Updates', 'Calls', 'Settings'],
    };
    final list = rooms.values.where((c) {
      final p = prefs[c.id] ?? {};
      return visible({'clear': p['clear']}, '', c.data['lastTimestamp']);
    }).toList();
    final unread = list
        .where((c) => prefs[c.id]?['mute'] != true)
        .fold<int>(0, (a, c) => a + c.unread(store.uid));
    wide = MediaQuery.sizeOf(context).width >= 840;
    final home = Scaffold(
      appBar: AppBar(
        toolbarHeight: 76,
        title: selected.isEmpty
            ? Text(
                labels[tab],
                style: Theme.of(context).textTheme.headlineLarge,
              )
            : Text('${selected.length} selected'),
        leading: selected.isEmpty
            ? null
            : IconButton(
                tooltip: 'Cancel selection',
                onPressed: () => setState(selected.clear),
                icon: const Icon(Icons.close),
              ),
        actions: [
          if (tab == 0 && selected.isEmpty)
            IconButton(
              tooltip: 'Scheduled & reminders',
              onPressed: () =>
                  guard(context, () => outbox.manage(context, open)),
              icon: const Icon(Icons.schedule_rounded),
            ),
          if (selected.isNotEmpty)
            PopupMenuButton<String>(
              onSelected: (k) => action(k, selected),
              itemBuilder: (_) => [
                for (final entry in const {
                  'pin': 'Toggle pin',
                  'archive': 'Toggle archive',
                  'favorite': 'Toggle favorite',
                  'mute': 'Toggle mute',
                  'folder': 'Move to folder',
                  'clear': 'Clear for me',
                }.entries)
                  PopupMenuItem(value: entry.key, child: Text(entry.value)),
              ],
            )
          else if (tab == 0)
            IconButton(
              tooltip: 'Private notes',
              onPressed: () => open(Room.direct(store.uid, store.uid)),
              icon: const Icon(Icons.bookmark_border_rounded),
            ),
          const SizedBox(width: 10),
        ],
      ),
      body: switch (tab) {
        1 => Updates(store, list, titles),
        2 => CallLog(store),
        3 => Settings(store, widget.style),
        _ => inbox(list),
      },
      floatingActionButton: tab != 0 || selected.isNotEmpty
          ? null
          : FloatingActionButton(
              tooltip: 'New chat',
              onPressed: () async {
                final c = await Navigator.push<Room>(
                  context,
                  MaterialPageRoute(builder: (_) => UserListScreen(store)),
                );
                if (mounted && c != null) await open(c);
              },
              child: const Icon(Icons.edit_square),
            ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() {
          tab = i;
          selected.clear();
        }),
        destinations: [
          for (int i = 0; i < 4; i++)
            NavigationDestination(
              label: labels[i],
              icon: Badge(
                isLabelVisible: i == 0 && unread > 0,
                label: Text(unread > 99 ? '99+' : '$unread'),
                child: Icon(
                  [
                    Icons.chat_bubble_outline_rounded,
                    Icons.auto_awesome_motion_outlined,
                    Icons.call_outlined,
                    Icons.tune_rounded,
                  ][i],
                ),
              ),
            ),
        ],
      ),
    );
    if (!wide || tab != 0) return home;
    return Row(
      children: [
        SizedBox(width: 370, child: home),
        const VerticalDivider(width: 1),
        Expanded(
          child: current == null
              ? const Scaffold(
                  body: Empty(
                    Icons.forum_outlined,
                    'ChatX',
                    'Select a conversation to start.',
                  ),
                )
              : ChatScreen(
                  store,
                  current!,
                  titles[current!.id] ?? 'Conversation',
                  key: ValueKey(current!.id),
                  close: () => setState(() => current = null),
                ),
        ),
      ],
    );
  }

  Widget inbox(List<Room> list) {
    if (error != null) {
      return Empty(Icons.cloud_off_outlined, 'Inbox unavailable', error!);
    }
    if (loading || !ready) {
      return ListView(
        children: [
          for (int i = 0; i < 5; i++)
            const ListTile(
              leading: CircleAvatar(),
              title: LinearProgressIndicator(minHeight: 6),
              subtitle: SizedBox(height: 16),
            ),
        ],
      );
    }
    final folders = {
      'All',
      'Unread',
      'Favorites',
      'Groups',
      'Archived',
      'Personal',
      'Work',
      'College',
      'Family',
      for (final p in prefs.values)
        if (p['folder'] != null) p['folder'] as String,
    };
    list.removeWhere((c) {
      final p = prefs[c.id] ?? {};
      final match = switch (filter) {
        'All' || 'Archived' => true,
        'Unread' => c.unread(store.uid) > 0,
        'Favorites' => p['favorite'] == true,
        'Groups' => c.group,
        _ => p['folder'] == filter,
      };
      return !match ||
          (p['archive'] == true) != (filter == 'Archived') ||
          ![
            titles[c.id] ?? '',
            c.preview(p),
          ].any((s) => s.toLowerCase().contains(search));
    });
    list.sort((a, b) {
      final pin =
          (prefs[b.id]?['pin'] == true ? 1 : 0) -
          (prefs[a.id]?['pin'] == true ? 1 : 0);
      return pin != 0
          ? pin
          : ((b.data['lastTimestamp'] as Timestamp?)?.seconds ?? 1 << 40)
                .compareTo(
                  (a.data['lastTimestamp'] as Timestamp?)?.seconds ?? 1 << 40,
                );
    });
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            onChanged: (v) => setState(() => search = v.trim().toLowerCase()),
            decoration: const InputDecoration(
              hintText: 'Search chats and latest messages',
              prefixIcon: Icon(Icons.search_rounded),
            ),
          ),
        ),
        SizedBox(
          height: 68,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              for (final f in folders)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    showCheckmark: false,
                    selected: filter == f,
                    label: Text(f),
                    onSelected: (_) => setState(() => filter = f),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: list.isEmpty && !more
              ? const Empty(
                  Icons.mark_chat_unread_outlined,
                  'Nothing here yet',
                  'Start a conversation or choose another filter.',
                )
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 100),
                  itemCount: list.length + (more ? 1 : 0),
                  itemBuilder: (_, i) {
                    if (i == list.length) {
                      return TextButton(
                        onPressed: paging ? null : older,
                        child: Text(paging ? 'Loading…' : 'Older chats'),
                      );
                    }
                    final c = list[i],
                        p = prefs[c.id] ?? {},
                        name = titles[c.id] ?? 'Conversation',
                        count = c.unread(store.uid),
                        dt = timeOf(c.data['lastTimestamp']);
                    return Dismissible(
                      key: ValueKey(c.id),
                      direction: DismissDirection.endToStart,
                      confirmDismiss: (_) async {
                        await action('archive', [c.id]);
                        return false;
                      },
                      background: const Align(
                        alignment: Alignment.centerRight,
                        child: Icon(Icons.archive_outlined),
                      ),
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 6,
                        ),
                        selected:
                            selected.contains(c.id) ||
                            wide && c.id == current?.id,
                        leading: Avatar(
                          name,
                          icon: selected.contains(c.id)
                              ? Icons.check
                              : c.notes
                              ? Icons.bookmark
                              : c.group
                              ? Icons.group_rounded
                              : null,
                        ),
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                            if (p['pin'] == true)
                              const Icon(Icons.push_pin, size: 15),
                            if (p['mute'] == true)
                              const Icon(
                                Icons.notifications_off_outlined,
                                size: 15,
                              ),
                          ],
                        ),
                        subtitle: Text(
                          c.preview(p),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            if (dt != null)
                              Text(
                                (DateUtils.isSameDay(dt, DateTime.now())
                                        ? DateFormat.Hm()
                                        : DateFormat.MMMd())
                                    .format(dt),
                                style: Theme.of(context).textTheme.labelSmall,
                              ),
                            if (count > 0)
                              Badge(
                                backgroundColor: Theme.of(
                                  context,
                                ).colorScheme.primary,
                                label: Text(count > 99 ? '99+' : '$count'),
                              ),
                          ],
                        ),
                        onLongPress: () => toggle(c.id),
                        onTap: () => open(c),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
