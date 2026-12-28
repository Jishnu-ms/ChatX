import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import '../core/store.dart';
import '../core/ui.dart';

class UserListScreen extends StatefulWidget {
  const UserListScreen(this.store, {super.key, this.pick = false});
  final Store store;
  final bool pick;
  @override
  State<UserListScreen> createState() => _UserListScreenState();
}

class _UserListScreenState extends State<UserListScreen> {
  final search = TextEditingController();
  final found = <Doc>[], selected = <String, String>{};
  bool group = false, busy = false, more = false, started = false;
  String last = '';
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> find({bool next = false}) async {
    final q = search.text.trim().toLowerCase().replaceFirst('@', '');
    if (q.length < 3 || busy) return;
    setState(() {
      busy = true;
      if (!next || last != q) found.clear();
      last = q;
    });
    await guard(context, () async {
      Query<Data> query = widget.store.db
          .collection('profiles')
          .orderBy('handle')
          .startAt([q])
          .endAt(['$q\uf8ff'])
          .limit(15);
      if (found.isNotEmpty) query = query.startAfterDocument(found.last);
      final result = await query.get();
      if (!mounted) return;
      setState(() {
        found.addAll(result.docs);
        more = result.size == 15;
        started = true;
      });
    });
    if (mounted) setState(() => busy = false);
  }

  Future<void> create() async {
    final title = await prompt(context, 'Group name');
    if (title == null || !mounted) return;
    setState(() => busy = true);
    await guard(context, () async {
      final room = await widget.store.createGroup(
        title,
        selected.keys.toList(),
      );
      if (mounted) Navigator.pop(context, room);
    });
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store,
        people = found.where((d) => d.id != store.uid).toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.pick
              ? 'Select member'
              : group
              ? 'New group'
              : 'New chat',
        ),
      ),
      floatingActionButton: group && selected.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: busy ? null : create,
              label: Text('Create · ${selected.length + 1}'),
              icon: const Icon(Icons.arrow_forward),
            )
          : null,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 110),
        children: [
          TextField(
            controller: search,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => find(),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.alternate_email),
              hintText: 'Search username',
              suffixIcon: IconButton(
                tooltip: 'Search',
                onPressed: () => find(),
                icon: const Icon(Icons.search),
              ),
            ),
          ),
          if (!widget.pick) ...[
            ListTile(
              leading: const Avatar('Group', icon: Icons.group_add_outlined),
              title: Text(group ? 'Return to individual chats' : 'New group'),
              onTap: () => setState(() {
                group = !group;
                selected.clear();
              }),
            ),
            if (!group)
              ListTile(
                leading: const Avatar('Notes', icon: Icons.bookmark_outline),
                title: const Text('Private notes'),
                subtitle: const Text('Keep ideas and files for yourself'),
                onTap: () =>
                    Navigator.pop(context, Room.direct(store.uid, store.uid)),
              ),
          ],
          if (group)
            Wrap(
              spacing: 6,
              children: [
                for (final item in selected.entries)
                  InputChip(
                    label: Text(item.value),
                    onDeleted: () => setState(() => selected.remove(item.key)),
                  ),
              ],
            ),
          const Divider(height: 32),
          if (busy) const LinearProgressIndicator(),
          if (people.isEmpty && !busy)
            Empty(
              Icons.person_search_outlined,
              started ? 'No matches' : 'Find someone',
              'Enter at least three characters of their ChatX username and tap search.',
            ),
          for (final doc in people)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Avatar(doc['name']),
              title: Text(doc['name']),
              subtitle: Text(
                '@${doc["handle"]}  ·  ${doc["bio"]}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: group
                  ? Icon(
                      selected.containsKey(doc.id)
                          ? Icons.check_circle
                          : Icons.circle_outlined,
                    )
                  : const Icon(Icons.chevron_right),
              onTap: () {
                if (group) {
                  setState(() {
                    if (selected.containsKey(doc.id)) {
                      selected.remove(doc.id);
                    } else if (selected.length < 15) {
                      selected[doc.id] = doc['name'];
                    }
                  });
                  return;
                }
                store.names[doc.id] = Future.value(doc['name']);
                Navigator.pop(
                  context,
                  widget.pick ? doc.id : Room.direct(store.uid, doc.id),
                );
              },
            ),
          if (more)
            TextButton(
              onPressed: () => find(next: true),
              child: const Text('Load more'),
            ),
        ],
      ),
    );
  }
}
