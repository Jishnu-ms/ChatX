import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'store.dart';
import 'ui.dart';

/// One encrypted entry per task, only processed in the owner's foreground
/// session. A reused document ID makes retries safe across process restarts.
class Outbox {
  Outbox(this.store);
  final Store store;
  static const vault = FlutterSecureStorage();
  String get prefix => 'queue.${store.uid}.';
  static final pending = <String>{};
  Future<Map<String, Data>> entries() async {
    final all = await vault.readAll();
    return {
      for (final e in all.entries)
        if (e.key.startsWith(prefix)) e.key: jsonDecode(e.value) as Data,
    };
  }

  Future<void> add(
    Room room,
    DateTime when, {
    String? text,
    String? reminder,
  }) async {
    final id = store.message(room.id).id;
    await vault.write(
      key: '$prefix$id',
      value: jsonEncode({
        'room': room.id,
        'id': id,
        'when': when.millisecondsSinceEpoch,
        'text': text,
        'reminder': reminder,
        if (!room.group) 'users': room.users,
      }),
    );
  }

  Future<void> process(BuildContext context) async {
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    final tasks = await entries();
    for (final entry in tasks.entries) {
      if (!context.mounted) return;
      final task = entry.value, key = entry.key;
      if (task['failed'] == true ||
          task['when'] > DateTime.now().millisecondsSinceEpoch ||
          !pending.add(key)) {
        continue;
      }
      try {
        if (task['reminder'] != null) {
          toast(
            context,
            'A message reminder is due. Open Scheduled & reminders to review it.',
          );
          await vault.write(
            key: key,
            value: jsonEncode({...task, 'failed': true}),
          );
          continue;
        }
        final parent = store.chat(task['room']);
        final snapshot = await parent.get(
          const GetOptions(source: Source.server),
        );
        final ref = parent.collection('messages').doc(task['id']);
        if (!snapshot.exists && task['users'] == null) {
          throw StateError('Group unavailable');
        }
        final room = Room(
          parent.id,
          snapshot.data() ?? {'users': task['users']},
        );
        final exists =
            snapshot.exists &&
            (await ref.get(const GetOptions(source: Source.server))).exists;
        if (!context.mounted) return;
        if (!exists) await store.send(room, ref, task['text']);
        await vault.delete(key: key);
      } catch (_) {
        await vault.write(
          key: key,
          value: jsonEncode({...task, 'failed': true}),
        );
        if (context.mounted) {
          toast(
            context,
            'Scheduled send failed. Retry from Scheduled & reminders.',
          );
        }
      } finally {
        pending.remove(key);
      }
    }
  }

  Future<void> manage(
    BuildContext context,
    Future<void> Function(Room) open,
  ) async {
    final tasks = await entries();
    if (!context.mounted) return;
    final chosen = await showModalBottomSheet<(String, String)>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(
              title: Text('Scheduled & reminders'),
              subtitle: Text(
                'Local to this device. Due tasks run while ChatX is open and online.',
              ),
            ),
            if (tasks.isEmpty)
              const Empty(
                Icons.schedule,
                'Nothing scheduled',
                'Use the chat menu to schedule a message or hold a message to add a reminder.',
              ),
            for (final e in tasks.entries)
              ListTile(
                title: Text(
                  e.value['reminder'] != null
                      ? 'Message reminder'
                      : e.value['failed'] == true
                      ? 'Send failed'
                      : 'Scheduled message',
                ),
                subtitle: Text(
                  DateFormat.yMMMd().add_jm().format(
                    DateTime.fromMillisecondsSinceEpoch(e.value['when']),
                  ),
                ),
                onTap: () => Navigator.pop(ctx, ('open', e.key)),
                trailing: pending.contains(e.key)
                    ? const CircularProgressIndicator()
                    : Wrap(
                        children: [
                          if (e.value['failed'] == true &&
                              e.value['reminder'] == null)
                            IconButton(
                              tooltip: 'Retry',
                              icon: const Icon(Icons.refresh),
                              onPressed: () =>
                                  Navigator.pop(ctx, ('retry', e.key)),
                            ),
                          IconButton(
                            tooltip: 'Remove',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () =>
                                Navigator.pop(ctx, ('remove', e.key)),
                          ),
                        ],
                      ),
              ),
          ],
        ),
      ),
    );
    if (chosen == null || !context.mounted) return;
    final task = tasks[chosen.$2]!;
    if (chosen.$1 == 'open') {
      final doc = await store.chat(task['room']).get();
      if (context.mounted && doc.exists) {
        await open(Room(doc.id, doc.data()!));
      } else if (context.mounted) {
        toast(context, 'This conversation is unavailable.');
      }
    } else if (!pending.contains(chosen.$2)) {
      if (chosen.$1 == 'remove') {
        await vault.delete(key: chosen.$2);
      } else {
        await vault.write(
          key: chosen.$2,
          value: jsonEncode({...task, 'failed': false}),
        );
        if (context.mounted) await process(context);
      }
    }
  }
}

Future<DateTime?> pickTime(BuildContext context) async {
  final today = DateTime.now();
  final date = await showDatePicker(
    context: context,
    firstDate: today,
    initialDate: today,
    lastDate: today.add(const Duration(days: 365)),
  );
  if (date == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(today.add(const Duration(minutes: 5))),
  );
  if (time == null) return null;
  final picked = DateTime(
    date.year,
    date.month,
    date.day,
    time.hour,
    time.minute,
  );
  if (!picked.isAfter(DateTime.now())) {
    throw const Notice('Choose a time in the future.');
  }
  return picked;
}
