import 'package:cloud_firestore/cloud_firestore.dart' show SetOptions;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../core/store.dart';
import '../../core/ui.dart';
import '../../screens/login_screen.dart';
import '../notifications/bridge.dart';

class Settings extends StatefulWidget {
  const Settings(this.store, this.style, {super.key});
  final Store store;
  final Style style;
  @override
  State<Settings> createState() => _SettingsState();
}

class _SettingsState extends State<Settings> {
  Store get store => widget.store;
  late Future<Doc> profile = store.profile.get();
  late final prefs = store.me.snapshots();
  late final user = FirebaseAuth.instance.currentUser!;
  Future<void> signOut() async {
    if (!await confirm(
      context,
      'Sign out?',
      'This closes the session on this device.',
    )) {
      return;
    }
    if (!mounted) return;
    await guard(context, () async {
      if (Bridge.pushSupported) {
        try {
          await Bridge.register(
            remove: true,
          ).timeout(const Duration(seconds: 6));
        } catch (_) {
          /* generic alerts contain no sender or text */
        }
      }
      await FirebaseAuth.instance.signOut();
    });
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.style, theme = Theme.of(context);
    final lockKey = 'lock.${store.uid}';
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
      children: [
        FutureBuilder(
          future: profile,
          builder: (_, s) {
            if (!s.hasData) return const LinearProgressIndicator();
            final data = s.data!.data();
            if (data == null) return const SizedBox.shrink();
            return Card(
              elevation: 0,
              color: theme.colorScheme.surface,
              child: ListTile(
                contentPadding: const EdgeInsets.all(16),
                leading: Avatar(data['name']),
                title: Text(data['name']),
                subtitle: Text('@${data["handle"]}\n${data["bio"]}'),
                isThreeLine: true,
                trailing: IconButton(
                  tooltip: 'Share username',
                  icon: const Icon(Icons.qr_code_rounded),
                  onPressed: () => showDialog(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: Text('@${data["handle"]}'),
                      content: SizedBox.square(
                        dimension: 210,
                        child: QrImageView(
                          data: '@${data["handle"]}',
                          backgroundColor: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
                onTap: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ProfileForm(store, existing: data),
                    ),
                  );
                  if (mounted) setState(() => profile = store.profile.get());
                },
              ),
            );
          },
        ),
        section('Appearance'),
        Wrap(
          spacing: 8,
          children: [
            for (final item in ['System', 'Light', 'Dark', 'AMOLED'].indexed)
              ChoiceChip(
                showCheckmark: false,
                selected: style.mode == item.$1,
                label: Text(item.$2),
                onSelected: (_) => style.set('mode', item.$1),
              ),
          ],
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final item in accents.indexed)
              IconButton(
                tooltip: ['Indigo', 'Teal', 'Berry', 'Blue'][item.$1],
                onPressed: () => style.set('accent', item.$1),
                icon: CircleAvatar(
                  backgroundColor: item.$2,
                  child: style.accent == item.$1
                      ? const Icon(Icons.check, color: Colors.white)
                      : null,
                ),
              ),
          ],
        ),
        ListTile(
          leading: const Icon(Icons.translate_rounded),
          title: const Text('Navigation language'),
          trailing: DropdownButton<String>(
            value: style.language,
            items: [
              for (final item in {
                'en': 'English',
                'hi': 'हिन्दी',
                'ml': 'മലയാളം',
              }.entries)
                DropdownMenuItem(value: item.key, child: Text(item.value)),
            ],
            onChanged: (v) => style.set('language', v!),
          ),
        ),
        section('Privacy & notifications'),
        SwitchListTile(
          value: style.storage.getInt(lockKey) == 1,
          title: const Text('App lock'),
          subtitle: const Text(
            'Use device authentication after leaving ChatX.',
          ),
          onChanged: (v) async {
            if (await verifyDevice()) {
              await style.set(lockKey, v ? 1 : 0);
            } else if (context.mounted) {
              toast(context, 'Device authentication unavailable or cancelled.');
            }
          },
        ),
        StreamBuilder(
          stream: prefs,
          builder: (_, s) {
            final data = s.data?.data() ?? {};
            if (!Bridge.pushSupported) {
              return const ListTile(
                leading: Icon(Icons.notifications_off_outlined),
                title: Text('Push notifications unavailable'),
                subtitle: Text(
                  'Requires Android and a configured ChatX server.',
                ),
              );
            }
            return Column(
              children: [
                SwitchListTile(
                  value: data['push'] == true,
                  title: const Text('Private notifications'),
                  subtitle: const Text('Hide sender and message content.'),
                  onChanged: (v) => guard(context, () async {
                    await Bridge.register(remove: !v);
                    await store.me.set({'push': v}, SetOptions(merge: true));
                  }),
                ),
                SwitchListTile(
                  value: data['focus'] == true,
                  title: const Text('Focus mode'),
                  subtitle: const Text('Only favorites can notify you.'),
                  onChanged: (v) => guard(
                    context,
                    () => store.me.set({'focus': v}, SetOptions(merge: true)),
                  ),
                ),
              ],
            );
          },
        ),
        ListTile(
          leading: const Icon(Icons.block),
          title: const Text('Blocked people'),
          onTap: () => showModalBottomSheet(
            context: context,
            builder: (ctx) => SafeArea(
              child: StreamBuilder(
                stream: store.me.collection('blocks').snapshots(),
                builder: (_, s) {
                  if (s.hasError) return Text(friendly(s.error!));
                  if (!s.hasData) return const LinearProgressIndicator();
                  if (s.data!.docs.isEmpty) {
                    return const Empty(
                      Icons.block,
                      'No blocked people',
                      'You can block someone from a direct chat.',
                    );
                  }
                  return ListView(
                    shrinkWrap: true,
                    children: [
                      for (final d in s.data!.docs)
                        ListTile(
                          title: Text(d['name']),
                          trailing: TextButton(
                            onPressed: () => guard(ctx, d.reference.delete),
                            child: const Text('Unblock'),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
        section('Account'),
        if (!user.emailVerified)
          ListTile(
            leading: const Icon(Icons.mark_email_unread_outlined),
            title: const Text('Send verification link'),
            subtitle: Text(user.email ?? ''),
            onTap: () => guard(context, () async {
              await user.sendEmailVerification();
              if (context.mounted) toast(context, 'Check your email.');
            }),
          ),
        ListTile(
          leading: const Icon(Icons.password),
          title: const Text('Change password'),
          onTap: () async {
            final next = await prompt(
              context,
              'New password',
              secret: true,
              limit: 128,
            );
            if (next == null || !context.mounted) return;
            if (next.length < 8) {
              toast(context, 'Use at least eight characters.');
              return;
            }
            if (await guard(context, () => user.updatePassword(next)) &&
                context.mounted) {
              toast(context, 'Password changed.');
            }
          },
        ),
        ListTile(
          leading: const Icon(Icons.info_outline),
          title: const Text('About ChatX'),
          subtitle: const Text('1.1.0 · Privacy and storage'),
          onTap: () => showAboutDialog(
            context: context,
            applicationIcon: const Mark(size: 40),
            applicationName: 'ChatX',
            applicationVersion: '1.1.0',
            children: const [
              Text(
                'Messages are stored in Firebase and are not end-to-end encrypted. Media is downloaded on demand. Clear for me hides history without deleting anyone else’s copy. Calls are peer-to-peer.',
              ),
            ],
          ),
        ),
        ListTile(
          leading: const Icon(Icons.logout_rounded),
          title: const Text('Sign out'),
          onTap: signOut,
        ),
      ],
    );
  }

  Widget section(String label) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 24, 12, 10),
    child: Text(
      label,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(
        color: Theme.of(context).colorScheme.primary,
      ),
    ),
  );
}

class SessionLock extends StatefulWidget {
  const SessionLock({super.key, required this.child, required this.enabled});
  final Widget child;
  final bool enabled;
  @override
  State<SessionLock> createState() => _LockState();
}

class _LockState extends State<SessionLock> with WidgetsBindingObserver {
  late bool locked = widget.enabled;
  bool verifying = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && widget.enabled && !verifying) {
      setState(() => locked = true);
    }
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Offstage(
        offstage: locked,
        child: ExcludeFocus(excluding: locked, child: widget.child),
      ),
      if (locked)
        Positioned.fill(
          child: Material(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Mark(),
                  const SizedBox(height: 28),
                  FilledButton.icon(
                    onPressed: () async {
                      if (verifying) return;
                      verifying = true;
                      final passed = await verifyDevice();
                      verifying = false;
                      if (mounted && passed) setState(() => locked = false);
                    },
                    icon: const Icon(Icons.lock_outline),
                    label: const Text('Unlock ChatX'),
                  ),
                ],
              ),
            ),
          ),
        ),
    ],
  );
}
