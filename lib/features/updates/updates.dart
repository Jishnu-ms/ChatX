import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import '../../core/store.dart';
import '../../core/ui.dart';

class Updates extends StatefulWidget {
  const Updates(this.store, this.rooms, this.names, {super.key});
  final Store store;
  final List<Room> rooms;
  final Map<String, String> names;
  @override
  State<Updates> createState() => _UpdatesState();
}

class _UpdatesState extends State<Updates> {
  Store get store => widget.store;
  late Future<List<Doc>> entries = load();
  Timer? clock;
  @override
  void initState() {
    super.initState();
    clock = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    clock?.cancel();
    super.dispose();
  }

  Future<List<Doc>> load() async {
    final since = DateTime.now().subtract(
      const Duration(hours: 23, minutes: 59),
    );
    return (await store.db
            .collection('updates')
            .where('audience', arrayContains: store.uid)
            .where('created', isGreaterThan: Timestamp.fromDate(since))
            .orderBy('created', descending: true)
            .limit(40)
            .get())
        .docs;
  }

  Future<void> refresh() async {
    setState(() => entries = load());
    await entries;
  }

  Future<void> create() async {
    final selected = <String>{};
    int color = 0;
    final text = await prompt(context, 'Share an update', limit: 500);
    if (text == null || !mounted) return;
    final send = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (_, redraw) => SafeArea(
          child: FractionallySizedBox(
            heightFactor: .75,
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Container(
                  decoration: BoxDecoration(
                    color: accents[color],
                    borderRadius: BorderRadius.circular(20),
                  ),
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    text,
                    style: const TextStyle(color: Colors.white, fontSize: 20),
                  ),
                ),
                Wrap(
                  children: [
                    for (final e in accents.indexed)
                      IconButton(
                        tooltip: 'Color ${e.$1 + 1}',
                        onPressed: () => redraw(() => color = e.$1),
                        icon: Icon(Icons.circle, color: e.$2),
                      ),
                  ],
                ),
                const Text('Visible for 24 hours to selected people'),
                for (final r in widget.rooms.where((r) => !r.group && !r.notes))
                  CheckboxListTile(
                    value: selected.contains(r.peer(store.uid)),
                    title: Text(widget.names[r.id] ?? 'Member'),
                    onChanged: (v) => redraw(() {
                      if (v == true && selected.length < 15) {
                        selected.add(r.peer(store.uid));
                      } else {
                        selected.remove(r.peer(store.uid));
                      }
                    }),
                  ),
                FilledButton(
                  onPressed: selected.isEmpty
                      ? null
                      : () => Navigator.pop(ctx, true),
                  child: Text('Share with ${selected.length}'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (send != true || !mounted) return;
    await guard(context, () async {
      await store.db.collection('updates').add({
        'by': store.uid,
        'text': text,
        'color': color,
        'audience': [store.uid, ...selected],
        'created': FieldValue.serverTimestamp(),
      });
      if (mounted) await refresh();
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ListTile(
        leading: const Avatar('Update', icon: Icons.add),
        title: const Text('New text update'),
        subtitle: const Text('Choose who can see it'),
        onTap: create,
        trailing: IconButton(
          tooltip: 'Refresh',
          icon: const Icon(Icons.refresh),
          onPressed: () => guard(context, refresh),
        ),
      ),
      Expanded(
        child: FutureBuilder(
          future: entries,
          builder: (_, s) {
            if (s.hasError) {
              return Empty(
                Icons.cloud_off,
                'Couldn’t load updates',
                friendly(s.error!),
              );
            }
            if (!s.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final docs = s.data!
                .where(
                  (d) => timeOf(
                    d['created'],
                  )!.isAfter(DateTime.now().subtract(const Duration(days: 1))),
                )
                .toList();
            if (docs.isEmpty) {
              return const Empty(
                Icons.auto_awesome_motion_outlined,
                'All caught up',
                'Updates shared with you appear here for a day.',
              );
            }
            return ListView.builder(
              itemCount: docs.length,
              itemBuilder: (_, i) {
                final d = docs[i];
                return ListTile(
                  leading: CircleAvatar(
                    backgroundColor: accents[d['color']],
                    child: const Icon(Icons.notes, color: Colors.white),
                  ),
                  title: FutureBuilder(
                    future: store.name(d['by']),
                    builder: (_, s) => Text(s.data ?? 'Member'),
                  ),
                  subtitle: Text(DateFormat.Hm().format(timeOf(d['created'])!)),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => Stories(docs, i)),
                  ),
                  trailing: d['by'] == store.uid
                      ? IconButton(
                          tooltip: 'Delete update',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => guard(context, () async {
                            await d.reference.delete();
                            if (mounted) await refresh();
                          }),
                        )
                      : null,
                );
              },
            );
          },
        ),
      ),
    ],
  );
}

class Stories extends StatefulWidget {
  const Stories(this.docs, this.index, {super.key});
  final List<Doc> docs;
  final int index;
  @override
  State<Stories> createState() => _StoriesState();
}

class _StoriesState extends State<Stories> {
  late final controller = PageController(initialPage: widget.index);
  late int current = widget.index;
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: PageView.builder(
      controller: controller,
      onPageChanged: (i) => setState(() => current = i),
      itemCount: widget.docs.length,
      itemBuilder: (_, i) {
        final d = widget.docs[i];
        return ColoredBox(
          color: accents[d['color']],
          child: SafeArea(
            child: Column(
              children: [
                if (i == current)
                  TweenAnimationBuilder<double>(
                    key: ValueKey(i),
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(seconds: 9),
                    builder: (_, v, child) =>
                        LinearProgressIndicator(value: v, color: Colors.white),
                    onEnd: () {
                      if (current != i) return;
                      if (i == widget.docs.length - 1) {
                        Navigator.pop(context);
                      } else {
                        controller.nextPage(
                          duration: const Duration(milliseconds: 250),
                          curve: Curves.easeOut,
                        );
                      }
                    },
                  ),
                const Align(
                  alignment: Alignment.centerRight,
                  child: CloseButton(color: Colors.white),
                ),
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(28),
                      child: Text(
                        d['text'],
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 28,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
