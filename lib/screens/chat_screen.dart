import '../core/outbox.dart';
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/store.dart';
import '../core/ui.dart';
import '../features/media/media.dart';
import '../features/notifications/bridge.dart';
import '../features/calls/calls.dart';
import 'user_list_screen.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen(this.store, this.room, this.title, {super.key, this.close});
  final Store store;
  final Room room;
  final String title;
  final VoidCallback? close;
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  Store get store => widget.store;
  late Room room = widget.room;
  final input = TextEditingController(),
      scroll = ScrollController(),
      focus = FocusNode();
  final subscriptions = <StreamSubscription>[];
  final messages = <String, Doc>{};
  final keys = <String, GlobalKey>{};
  static const vault = FlutterSecureStorage();
  String get draft => 'draft.${store.uid}.${room.id}';
  String query = '', category = 'All';
  String? error;
  bool searching = false,
      loading = true,
      older = false,
      more = false,
      uploading = false,
      away = false,
      active = true;
  Data prefs = {};
  bool gotPrefs = false, unlocked = false, unlocking = false;
  Doc? reply, cursor;
  StreamSubscription? history;
  Timer? readTimer, draftTimer;
  int acknowledged = -1;
  final failed = <({Ref ref, String text, Doc? quote, Data? media})>[];
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    scroll.addListener(() {
      final far = scroll.offset > 120;
      if (far != away) setState(() => away = far);
      if (!far) scheduleRead();
    });
    subscriptions.add(
      store.pref(room.id).snapshots().listen((s) {
        if (mounted) {
          setState(() {
            prefs = s.data() ?? {};
            gotPrefs = true;
          });
        }
      }, onError: onError),
    );
    subscriptions.add(
      store.chat(room.id).snapshots(includeMetadataChanges: true).listen((s) {
        if (!mounted) return;
        if (!s.exists) {
          setState(() => loading = false);
          return;
        }
        setState(() => room = Room(s.id, s.data()!));
        history ??= store
            .history(room.id)
            .limit(40)
            .snapshots(includeMetadataChanges: true)
            .listen(receive, onError: onError);
        scheduleRead();
      }, onError: onError),
    );
    restore();
  }

  Future<void> restore() async {
    try {
      final saved = await vault.read(key: draft);
      if (saved != null && mounted && input.text.isEmpty) input.text = saved;
    } catch (_) {}
  }

  void saveDraft() {
    final value = input.text;
    final key = draft;
    unawaited(
      (value.isEmpty
              ? vault.delete(key: key)
              : vault.write(key: key, value: value))
          .catchError((_) {}),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    readTimer?.cancel();
    draftTimer?.cancel();
    saveDraft();
    for (final sub in subscriptions) {
      sub.cancel();
    }
    history?.cancel();
    input.dispose();
    scroll.dispose();
    focus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    active = state == AppLifecycleState.resumed;
    if (!unlocking &&
        state == AppLifecycleState.paused &&
        prefs['lock'] == true) {
      setState(() => unlocked = false);
    }
    if (active) {
      scheduleRead();
    } else {
      saveDraft();
    }
  }

  void onError(Object e) {
    if (mounted) {
      setState(() {
        error = friendly(e);
        messages.clear();
      });
    }
  }

  void receive(QuerySnapshot<Data> s, {bool page = false}) {
    if (!mounted) return;
    if (page || cursor == null || messages.length <= 40) {
      cursor = s.docs.lastOrNull;
      more = s.size == 40;
    }
    for (final d in s.docs) {
      messages[d.id] = d;
    }
    setState(() {
      loading = false;
      older = false;
    });
    scheduleRead();
  }

  void scheduleRead() {
    if (!mounted ||
        room.notes ||
        room.seq == 0 ||
        room.seq <= acknowledged ||
        room.read(store.uid) >= room.seq ||
        readTimer?.isActive == true) {
      return;
    }
    readTimer = Timer(const Duration(milliseconds: 450), () {
      if (!mounted ||
          !active ||
          !gotPrefs ||
          (prefs["lock"] == true && !unlocked) ||
          away ||
          searching ||
          ModalRoute.of(context)?.isCurrent != true ||
          !messages.containsKey(room.data['lastId'])) {
        return;
      }
      final seq = room.seq;
      acknowledged = seq;
      store
          .chat(room.id)
          .update({
            'read.${store.uid}': seq,
            'own.${store.uid}': 0,
            'seenAt.${store.uid}': room.data['lastTimestamp'],
          })
          .catchError((_) {
            acknowledged = -1;
          });
    });
  }

  Future<void> load() async {
    if (older || cursor == null) return;
    setState(() => older = true);
    await guard(context, () async {
      receive(
        await store
            .history(room.id)
            .startAfterDocument(cursor!)
            .limit(40)
            .get(),
        page: true,
      );
    });
    if (mounted) setState(() => older = false);
  }

  void bottom() {
    if (scroll.hasClients) {
      scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOut,
      );
    }
  }

  Future<void> deliver(Ref ref, String text, Doc? quote, Data? media) async {
    try {
      await store.send(room, ref, text, reply: quote, media: media);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        messages.remove(ref.id);
        failed.add((ref: ref, text: text, quote: quote, media: media));
      });
      toast(context, friendly(e));
    }
  }

  void send() {
    final text = input.text.trim();
    if (text.isEmpty) return;
    final quote = reply;
    input.clear();
    saveDraft();
    setState(() => reply = null);
    HapticFeedback.lightImpact();
    bottom();
    unawaited(deliver(store.message(room.id), text, quote, null));
  }

  Future<void> attach() async {
    if (uploading) return;
    setState(() => uploading = true);
    await guard(context, () async {
      if (room.data['lastTimestamp'] == null &&
          !(await store.chat(room.id).get()).exists) {
        throw const Notice('Send a text first to start this conversation.');
      }
      if (!mounted) return;
      final files = await pickMedia(context);
      if (!mounted || files.isEmpty) return;
      final caption = input.text.trim();
      for (final file in files) {
        final ref = store.message(room.id);
        await Bridge.request(
          'upload',
          room: room.id,
          id: ref.id,
          kind: file.kind,
          body: file.bytes,
        );
        if (!mounted) return;
        unawaited(
          deliver(ref, caption.isEmpty ? file.label : caption, reply, {
            'kind': file.kind,
            'size': file.bytes.length,
            'object': '${room.id}/${store.uid}/${ref.id}',
          }),
        );
      }
      if (input.text.trim() == caption) input.clear();
      saveDraft();
      setState(() => reply = null);
    });
    if (mounted) setState(() => uploading = false);
  }

  void respond(Doc d) {
    setState(() => reply = d);
    focus.requestFocus();
  }

  bool starred(Doc d) => (prefs['stars'] as List? ?? []).contains(d.id);
  Future<void> options(Doc d) async {
    final data = d.data()!,
        mine = data['sender'] == store.uid,
        gone = data['isDeleted'] == true;
    final link = RegExp(r'https://[^\s]+').firstMatch(data['text'])?.group(0);
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!gone)
                Wrap(
                  children: [
                    for (final e in ['❤️', '👍', '😂', '😮', '😢', '🙏'])
                      IconButton(
                        onPressed: () => Navigator.pop(ctx, e),
                        icon: Text(e, style: const TextStyle(fontSize: 24)),
                      ),
                  ],
                ),
              for (final item in [
                if (!gone) ...[
                  ('Reply', Icons.reply_rounded),
                  ('Copy', Icons.copy_rounded),
                  ('Remind me', Icons.alarm_add_outlined),
                  (
                    prefs['pinMessage'] == d.id ? 'Unpin for me' : 'Pin for me',
                    Icons.push_pin_outlined,
                  ),
                  ('Forward text', Icons.forward_outlined),
                  (starred(d) ? 'Unstar' : 'Star', Icons.star_outline),
                  if (link != null) ('Open link', Icons.open_in_new),
                  if (mine && data['kind'] != 'poll')
                    ('Edit', Icons.edit_outlined),
                  if (mine)
                    ('Delete for everyone', Icons.delete_forever_outlined),
                ],
                ('Delete for me', Icons.delete_outline),
              ])
                ListTile(
                  leading: Icon(item.$2),
                  title: Text(item.$1),
                  onTap: () => Navigator.pop(ctx, item.$1),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || action == null) return;
    await guard(context, () async {
      switch (action) {
        case 'Reply':
          respond(d);
        case 'Remind me':
          final when = await pickTime(context);
          if (when == null) return;
          await Outbox(store).add(room, when, reminder: d.id);
          if (mounted) {
            toast(
              context,
              'Reminder saved. Keep ChatX open to receive it on time.',
            );
          }
        case 'Pin for me':
        case 'Unpin for me':
          await store.preference(room.id, {
            'pinMessage': prefs['pinMessage'] == d.id
                ? FieldValue.delete()
                : d.id,
          });
        case 'Copy':
          await Clipboard.setData(ClipboardData(text: data['text']));
        case 'Open link':
          final uri = Uri.parse(link!);
          if (uri.scheme == 'https' &&
              uri.host.isNotEmpty &&
              uri.userInfo.isEmpty &&
              await confirm(
                context,
                'Open ${uri.host}?',
                'This link opens outside ChatX.',
              )) {
            await launchUrl(uri, mode: LaunchMode.externalApplication);
          }
        case 'Forward text':
          final target = await Navigator.push<Room>(
            context,
            MaterialPageRoute(builder: (_) => UserListScreen(store)),
          );
          if (target != null) {
            await store.send(target, store.message(target.id), data['text']);
          }
        case 'Star':
        case 'Unstar':
          await store.preference(room.id, {
            'stars': starred(d)
                ? FieldValue.arrayRemove([d.id])
                : FieldValue.arrayUnion([d.id]),
          });
        case 'Delete for me':
          await store.hide(room.id, d.id);
        case 'Delete for everyone':
          if (await confirm(
            context,
            'Delete for everyone?',
            'Copies and quoted replies may remain.',
          )) {
            await store.edit(d.reference, null);
          }
        case 'Edit':
          final text = await prompt(
            context,
            'Edit message',
            initial: data['text'],
            limit: 4000,
          );
          if (text != null) await store.edit(d.reference, text);
        default:
          await d.reference.update({
            'reactions.${store.uid}': data['reactions']?[store.uid] == action
                ? FieldValue.delete()
                : action,
          });
      }
    });
  }

  Future<void> vote(Doc d) async {
    final votes = d.data()?['votes'] as Map? ?? {};
    final value = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(d['text']),
              subtitle: const Text('Votes are visible to members.'),
            ),
            for (final option in ['Yes', 'No'])
              ListTile(
                leading: Icon(
                  votes[store.uid] == option
                      ? Icons.check_circle
                      : Icons.circle_outlined,
                ),
                title: Text(option),
                trailing: Text(
                  votes.values.where((v) => v == option).length.toString(),
                ),
                onTap: () => Navigator.pop(ctx, option),
              ),
          ],
        ),
      ),
    );
    if (value != null && mounted) {
      await guard(
        context,
        () => d.reference.update({'votes.${store.uid}': value}),
      );
    }
  }

  Future<void> settings(String action) async {
    final ref = store.chat(room.id);
    await guard(context, () async {
      switch (action) {
        case 'search':
          setState(() {
            searching = true;
            query = '';
          });
        case 'block':
          if (await confirm(
            context,
            'Block this person?',
            'Direct messages and calls will be blocked. You can unblock in Settings.',
          )) {
            await store.me.collection('blocks').doc(room.peer(store.uid)).set({
              'name': widget.title,
            });
          }
        case 'report':
          final reason = await prompt(
            context,
            'Reason for reporting',
            limit: 400,
          );
          if (reason != null) {
            await store.db.collection('reports').add({
              'by': store.uid,
              'target': room.peer(store.uid),
              'reason': reason,
              'created': FieldValue.serverTimestamp(),
            });
          }
        case 'lock':
          if (await verifyDevice()) {
            if (!mounted) return;
            setState(() => unlocked = true);
            await store.preference(room.id, {'lock': prefs['lock'] != true});
          } else if (mounted) {
            toast(context, 'Device authentication unavailable or cancelled.');
          }
        case 'schedule':
          final text = input.text.trim();
          if (text.isEmpty) throw const Notice('Type a message first.');
          if (!await confirm(
            context,
            'Schedule this text?',
            'Only the text will be sent. This device must have ChatX open and online. If closed, it sends on your next visit.',
          )) {
            return;
          }
          if (!mounted) return;
          final when = await pickTime(context);
          if (when == null) return;
          await Outbox(store).add(room, when, text: text);
          if (mounted) {
            if (input.text.trim() == text) input.clear();
            saveDraft();
            toast(context, 'Saved to Scheduled & reminders.');
          }
        case 'poll':
          final question = await prompt(
            context,
            'Ask a yes or no question',
            limit: 200,
          );
          if (question != null && mounted) {
            await deliver(store.message(room.id), question, null, {
              'kind': 'poll',
            });
          }
        case 'font':
          await store.preference(room.id, {'large': prefs['large'] != true});
        case 'accent':
          await store.preference(room.id, {
            'color': ((prefs['color'] ?? 0) + 1) % accents.length,
          });
        case 'rename':
          final name = await prompt(
            context,
            'Group name',
            initial: room.data['title'],
          );
          if (name != null) await ref.update({'title': name});
        case 'announce':
          await ref.update({'announce': !room.data['announce']});
        case 'add':
          final peer = await Navigator.push<String>(
            context,
            MaterialPageRoute(
              builder: (_) => UserListScreen(store, pick: true),
            ),
          );
          if (peer != null) {
            await ref.update({
              'users': FieldValue.arrayUnion([peer]),
            });
          }
        case 'remove':
        case 'transfer':
          final who = await showModalBottomSheet<String>(
            context: context,
            builder: (ctx) => SafeArea(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final id in room.users.where((s) => s != store.uid))
                    ListTile(
                      title: FutureBuilder(
                        future: store.name(id),
                        builder: (_, s) => Text(s.data ?? safeName(id)),
                      ),
                      onTap: () => Navigator.pop(ctx, id),
                    ),
                ],
              ),
            ),
          );
          if (who != null &&
              mounted &&
              await confirm(
                context,
                'Confirm $action?',
                'This changes group permissions.',
              )) {
            await ref.update(
              action == 'remove'
                  ? {
                      'users': FieldValue.arrayRemove([who]),
                    }
                  : {'owner': who},
            );
          }
        case 'leave':
          if (await confirm(
            context,
            'Leave group?',
            'You will lose access to this group.',
          )) {
            await ref.update({
              'users': FieldValue.arrayRemove([store.uid]),
            });
            if (mounted) close();
          }
      }
    });
  }

  void close() {
    if (widget.close != null) {
      widget.close!();
    } else {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!gotPrefs && error == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (prefs['lock'] == true && !unlocked) {
      return Scaffold(
        appBar: AppBar(leading: BackButton(onPressed: close)),
        body: Center(
          child: FilledButton.icon(
            icon: const Icon(Icons.lock_open),
            label: const Text('Unlock conversation'),
            onPressed: () async {
              if (unlocking) return;
              unlocking = true;
              final ok = await verifyDevice();
              unlocking = false;
              if (mounted && ok) {
                setState(() => unlocked = true);
                scheduleRead();
              }
            },
          ),
        ),
      );
    }
    final theme = Theme.of(context);
    final owner = room.data['owner'] == store.uid;
    final allowed = room.data['announce'] != true || owner;
    final accent = prefs['color'] != null
        ? accents[prefs['color']]
        : theme.colorScheme.brightness == Brightness.dark
        ? accents.first
        : theme.colorScheme.primary;
    final title = room.data['title'] ?? widget.title;
    final items =
        messages.values.where((d) {
          final m = d.data()!;
          if (!visible(prefs, d.id, m['timestamp']) ||
              (m['hiddenBy'] as List? ?? []).contains(store.uid)) {
            return false;
          }
          if (!searching) return true;
          if (!(m['text'] as String).toLowerCase().contains(query)) {
            return false;
          }
          return switch (category) {
            'Starred' => starred(d),
            'Files' => m['kind'] == 'pdf',
            'Media' => ['image', 'video', 'voice'].contains(m['kind']),
            'Links' => m['text'].toString().contains('https://'),
            'Mine' => m['sender'] == store.uid,
            _ => true,
          };
        }).toList()..sort((a, b) {
          final x = a.data()?['timestamp'] as Timestamp?,
              y = b.data()?['timestamp'] as Timestamp?;
          final cmp = x == null
              ? (y == null ? 0 : -1)
              : y == null
              ? 1
              : y.compareTo(x);
          return cmp == 0 ? b.id.compareTo(a.id) : cmp;
        });
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: close),
        titleSpacing: 0,
        title: Row(
          children: [
            Avatar(
              title,
              radius: 18,
              icon: room.group
                  ? Icons.group
                  : room.notes
                  ? Icons.bookmark
                  : null,
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium,
              ),
            ),
          ],
        ),
        actions: [
          if (!room.group && !room.notes) ...[
            IconButton(
              tooltip: 'Voice call',
              icon: const Icon(Icons.call_outlined),
              onPressed: () =>
                  dial(context, store, room.peer(store.uid), false),
            ),
            IconButton(
              tooltip: 'Video call',
              icon: const Icon(Icons.videocam_outlined),
              onPressed: () => dial(context, store, room.peer(store.uid), true),
            ),
          ],
          if (searching || room.group || room.notes)
            IconButton(
              tooltip: 'Search',
              icon: Icon(searching ? Icons.close : Icons.search),
              onPressed: () => setState(() {
                searching = !searching;
                query = '';
              }),
            ),
          PopupMenuButton<String>(
            onSelected: settings,
            itemBuilder: (_) => [
              for (final e in {
                if (allowed) 'schedule': 'Schedule typed text',
                if (allowed && !room.notes) 'poll': 'New yes / no poll',
                'lock': prefs['lock'] == true
                    ? 'Remove chat lock'
                    : 'Lock chat',
                'font': 'Toggle large text',
                'accent': 'Next bubble color',
                if (!room.notes && !room.group) ...{
                  if (!searching) 'search': 'Search messages',
                  'block': 'Block',
                  'report': 'Report',
                },
                if (owner) ...{
                  'rename': 'Rename group',
                  'announce': room.data['announce']
                      ? 'Allow all members'
                      : 'Only owner can post',
                  'add': 'Add member',
                  'remove': 'Remove member',
                  'transfer': 'Transfer ownership',
                },
                if (room.group && !owner) 'leave': 'Leave group',
              }.entries)
                PopupMenuItem(value: e.key, child: Text(e.value)),
            ],
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            if (prefs['pinMessage'] != null &&
                !searching &&
                items.any(
                  (d) =>
                      d.id == prefs['pinMessage'] &&
                      d.data()?['isDeleted'] != true,
                ))
              ListTile(
                leading: const Icon(Icons.push_pin_outlined),
                title: Text(
                  messages[prefs['pinMessage']]!['text'],
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: IconButton(
                  tooltip: 'Unpin',
                  icon: const Icon(Icons.close),
                  onPressed: () => guard(
                    context,
                    () => store.preference(room.id, {
                      'pinMessage': FieldValue.delete(),
                    }),
                  ),
                ),
              ),
            if (searching) ...[
              TextField(
                autofocus: true,
                onChanged: (s) => setState(() => query = s.toLowerCase()),
                decoration: const InputDecoration(
                  hintText: 'Search loaded messages',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
              SizedBox(
                height: 54,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final c in [
                      'All',
                      'Starred',
                      'Media',
                      'Files',
                      'Links',
                      'Mine',
                    ])
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: ChoiceChip(
                          label: Text(c),
                          selected: category == c,
                          onSelected: (_) => setState(() => category = c),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            Expanded(
              child: error != null
                  ? Empty(Icons.lock_outline, 'Chat unavailable', error!)
                  : loading
                  ? const Center(child: CircularProgressIndicator())
                  : items.isEmpty && !more
                  ? Empty(
                      Icons.waving_hand_outlined,
                      searching ? 'No matches' : 'Say hello',
                      searching
                          ? 'Try another filter.'
                          : 'Send a message to begin.',
                    )
                  : Stack(
                      children: [
                        ListView.builder(
                          reverse: true,
                          controller: scroll,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          itemCount: items.length + (more ? 1 : 0),
                          itemBuilder: (_, i) {
                            if (i == items.length) {
                              return TextButton(
                                onPressed: older ? null : load,
                                child: Text(
                                  older ? 'Loading…' : 'Earlier messages',
                                ),
                              );
                            }
                            final d = items[i],
                                m = d.data()!,
                                dt = timeOf(m['timestamp']),
                                mine = m['sender'] == store.uid;
                            final showDate =
                                dt != null &&
                                (i == items.length - 1 ||
                                    !DateUtils.isSameDay(
                                      dt,
                                      timeOf(items[i + 1].data()?['timestamp']),
                                    ));
                            final read =
                                !room.group &&
                                !room.notes &&
                                (m['isSeen'] == true ||
                                    dt != null &&
                                        (timeOf(
                                              room.data['seenAt']?[room.peer(
                                                store.uid,
                                              )],
                                            )?.isBefore(dt) ==
                                            false));
                            return Column(
                              key: keys.putIfAbsent(d.id, GlobalKey.new),
                              children: [
                                if (showDate)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 12,
                                    ),
                                    child: Text(
                                      DateFormat.yMMMd().format(dt),
                                      style: theme.textTheme.labelMedium,
                                    ),
                                  ),
                                GestureDetector(
                                  onHorizontalDragEnd: (e) {
                                    if ((e.primaryVelocity ?? 0) > 150 &&
                                        m['isDeleted'] != true) {
                                      respond(d);
                                    }
                                  },
                                  onLongPress: () => options(d),
                                  onTap: () {
                                    if (m['kind'] == 'poll') {
                                      vote(d);
                                    } else if (m['object'] != null) {
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => Viewer(d),
                                        ),
                                      );
                                    } else if (m['replyId'] != null) {
                                      final target =
                                          keys[m['replyId']]?.currentContext;
                                      if (target != null) {
                                        Scrollable.ensureVisible(
                                          target,
                                          alignment: .5,
                                        );
                                      } else {
                                        toast(
                                          context,
                                          'Original outside visible history.',
                                        );
                                      }
                                    }
                                  },
                                  child: Bubble(
                                    m,
                                    mine: mine,
                                    color: accent,
                                    time: dt == null
                                        ? 'Sending'
                                        : DateFormat.Hm().format(dt),
                                    pending: d.metadata.hasPendingWrites,
                                    read: read,
                                    star: starred(d),
                                    large: prefs['large'] == true,
                                    sender: room.group && !mine
                                        ? store.name(m['sender'])
                                        : null,
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                        if (away)
                          Positioned(
                            right: 12,
                            bottom: 10,
                            child: FloatingActionButton.small(
                              heroTag: null,
                              tooltip: 'Latest message',
                              onPressed: bottom,
                              child: const Icon(Icons.keyboard_arrow_down),
                            ),
                          ),
                      ],
                    ),
            ),
            if (failed.isNotEmpty)
              ListTile(
                title: Text(
                  'Not sent · ${failed.first.text}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                leading: IconButton(
                  tooltip: 'Dismiss',
                  onPressed: () => setState(() => failed.removeAt(0)),
                  icon: const Icon(Icons.close),
                ),
                trailing: TextButton(
                  onPressed: () {
                    final f = failed.removeAt(0);
                    setState(() {});
                    deliver(f.ref, f.text, f.quote, f.media);
                  },
                  child: const Text('Retry'),
                ),
              ),
            if (reply != null)
              ListTile(
                leading: const Icon(Icons.reply),
                title: Text(
                  reply!['text'],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: IconButton(
                  tooltip: 'Cancel reply',
                  onPressed: () => setState(() => reply = null),
                  icon: const Icon(Icons.close),
                ),
              ),
            if (uploading) const LinearProgressIndicator(),
            if (allowed && error == null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: input,
                        focusNode: focus,
                        minLines: 1,
                        maxLines: 5,
                        maxLength: 4000,
                        onChanged: (_) {
                          draftTimer?.cancel();
                          draftTimer = Timer(
                            const Duration(milliseconds: 700),
                            saveDraft,
                          );
                        },
                        textCapitalization: TextCapitalization.sentences,
                        decoration: InputDecoration(
                          counterText: '',
                          hintText: room.notes ? 'Save a note' : 'Message',
                          prefixIcon: Bridge.ready
                              ? IconButton(
                                  tooltip: 'Attach media',
                                  onPressed: uploading ? null : attach,
                                  icon: const Icon(Icons.add_circle_outline),
                                )
                              : null,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      style: IconButton.styleFrom(
                        backgroundColor: accent,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.square(50),
                      ),
                      tooltip: 'Send',
                      onPressed: send,
                      icon: const Icon(Icons.arrow_upward_rounded),
                    ),
                  ],
                ),
              )
            else if (!allowed)
              const Padding(
                padding: EdgeInsets.all(20),
                child: Text('Only the group owner can post.'),
              ),
          ],
        ),
      ),
    );
  }
}

class Bubble extends StatelessWidget {
  const Bubble(
    this.data, {
    super.key,
    required this.mine,
    required this.color,
    required this.time,
    this.pending = false,
    this.read = false,
    this.star = false,
    this.large = false,
    this.sender,
  });
  final Data data;
  final bool mine, pending, read, star, large;
  final Color color;
  final String time;
  final Future<String>? sender;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context),
        ink = mine ? Colors.white : Theme.of(context).colorScheme.onSurface;
    final deleted = data['isDeleted'] == true;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: .84,
        child: Align(
          alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 3),
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
            decoration: BoxDecoration(
              color: mine ? color : theme.colorScheme.surface,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(21),
                topRight: const Radius.circular(21),
                bottomLeft: Radius.circular(mine ? 21 : 5),
                bottomRight: Radius.circular(mine ? 5 : 21),
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x080c1333),
                  offset: Offset(0, 2),
                  blurRadius: 6,
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (sender != null)
                  FutureBuilder(
                    future: sender,
                    builder: (_, s) => Text(
                      s.data ?? 'Member',
                      style: TextStyle(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                if (data['replyTo'] != null && !deleted)
                  Container(
                    margin: const EdgeInsets.only(bottom: 7),
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: ink.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      data['replyTo'],
                      style: TextStyle(color: ink, fontSize: 13),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                if (data['kind'] == 'poll')
                  Text(
                    'POLL  ·  Tap to vote',
                    style: TextStyle(
                      color: ink,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                if (data['object'] != null)
                  Icon(switch (data['kind']) {
                    'voice' => Icons.graphic_eq,
                    'pdf' => Icons.picture_as_pdf,
                    'video' => Icons.play_circle,
                    _ => Icons.photo_outlined,
                  }, color: ink),
                Text(
                  deleted ? 'Message deleted' : data['text'],
                  style: TextStyle(
                    color: ink,
                    fontSize: large ? 19 : 16,
                    height: 1.35,
                    fontStyle: deleted ? FontStyle.italic : null,
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 4,
                  children: [
                    if (star) Icon(Icons.star, size: 14, color: ink),
                    Text(
                      '${data["edited"] != null ? "Edited · " : ""}$time',
                      style: TextStyle(
                        color: ink.withValues(alpha: .85),
                        fontSize: 11,
                      ),
                    ),
                    if (mine && !deleted)
                      Icon(
                        pending
                            ? Icons.schedule
                            : read
                            ? Icons.done_all
                            : Icons.check,
                        size: 15,
                        color: ink,
                        semanticLabel: pending
                            ? 'Queued'
                            : read
                            ? 'Read'
                            : 'Sent',
                      ),
                  ],
                ),
                if (data['reactions'] != null)
                  Text((data['reactions'] as Map).values.join(' ')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
