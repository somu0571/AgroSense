import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'auth.dart';
import 'data.dart';
import 'scan.dart';
import 'ui.dart';

class Settings extends StatelessWidget {
  const Settings({super.key});
  Future<void> rename(BuildContext c, FarmState s) async {
    String name = s.user!['name'];
    final result = await showDialog<String>(
      context: c,
      builder: (d) => AlertDialog(
        title: const Text('Edit profile'),
        content: TextFormField(
          initialValue: name,
          maxLength: 80,
          decoration: const InputDecoration(labelText: 'Name'),
          onChanged: (v) => name = v,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, name.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (result != null && c.mounted) {
      await runAction(c, () => s.profile({'name': result}));
    }
  }

  @override
  Widget build(BuildContext c) {
    final s = c.watch<FarmState>();
    final u = s.user;
    if (u == null) return const SizedBox.shrink();
    final style = Theme.of(c).textTheme;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text('Your profile', style: style.headlineMedium),
        gap,
        Sheet(
          Row(
            children: [
              const Mark(Icons.person_outline_rounded, size: 54),
              wide,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(u['name'], style: style.titleLarge),
                    Text(u['email'], style: TextStyle(color: muted(c))),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Edit name',
                onPressed: () => rename(c, s),
                icon: const Icon(Icons.edit_outlined),
              ),
            ],
          ),
        ),
        const Section('Preferences'),
        Sheet(
          Column(
            children: [
              LanguagePicker(
                u['language'],
                (v) => runAction(c, () => s.profile({'language': v})),
                key: ValueKey(u['language']),
              ),
              small,
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.notifications_outlined),
                title: const Text('Notifications'),
                subtitle: const Text('Weather, scans and reminders'),
                value: u['notifications'],
                onChanged: (v) =>
                    runAction(c, () => s.profile({'notifications': v})),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.dark_mode_outlined),
                title: const Text('Dark mode'),
                value: s.dark,
                onChanged: s.theme,
              ),
            ],
          ),
        ),
        const Section('Your data'),
        Sheet(
          Column(
            children: [
              for (final farm in s.farms)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.cottage_outlined),
                  title: Text(farm['name']),
                  subtitle: Text(
                    [
                      if (farm['location'] != '') farm['location'],
                      counted(farm['crops'].length, 'crop'),
                    ].join(' · '),
                  ),
                  trailing: Icon(
                    s.farmId == farm['_id']
                        ? Icons.check_circle
                        : Icons.circle_outlined,
                  ),
                  onTap: () => s.select(farm['_id']),
                ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.history),
                title: const Text('Scan history'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => open(c, const History()),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.inbox_outlined),
                title: const Text('Notifications'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => open(c, const Inbox()),
              ),
            ],
          ),
        ),
        gap,
        ActionButton('Sign out', Icons.logout, () async {
          if (s.pending.isNotEmpty &&
              !await confirm(
                c,
                'Discard pending notes?',
                'Signing out clears this device’s offline data.',
                action: 'Sign out',
              )) {
            return;
          }
          await s.signOut();
        }),
        TextButton(
          onPressed: () async {
            if (await confirm(
                  c,
                  'Delete account?',
                  'This permanently deletes your farms, history, messages and saved images.',
                ) &&
                c.mounted) {
              await runAction(c, () => s.signOut(delete: true));
            }
          },
          child: Text(
            'Delete account',
            style: TextStyle(color: Theme.of(c).colorScheme.error),
          ),
        ),
      ],
    );
  }
}

class Inbox extends StatefulWidget {
  const Inbox({super.key});
  @override
  State<Inbox> createState() => _InboxState();
}

class _InboxState extends State<Inbox> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<FarmState>().sync();
    });
  }

  @override
  Widget build(BuildContext c) {
    final s = c.watch<FarmState>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          TextButton(
            onPressed: s.unread == 0 ? null : () => runAction(c, s.markRead),
            child: const Text('Mark all read'),
          ),
        ],
      ),
      body: Frame(
        RefreshIndicator(
          onRefresh: s.sync,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(20),
            children: [
              if (s.notices.isEmpty)
                const Empty(
                  Icons.inbox_outlined,
                  'All caught up',
                  'Alerts and reminders will appear here.',
                ),
              for (final notice in s.notices)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Sheet(
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Badge(
                          isLabelVisible: !notice['read'],
                          backgroundColor: fresh,
                          child: Mark(switch (notice['kind']) {
                            'weather' => Icons.wb_cloudy_outlined,
                            'reminder' => Icons.alarm,
                            'scan' => Icons.eco_outlined,
                            _ => Icons.notifications_outlined,
                          }),
                        ),
                        wide,
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                notice['title'],
                                style: Theme.of(c).textTheme.titleMedium,
                              ),
                              Text(notice['body']),
                              small,
                              Text(
                                dateLabel(notice['createdAt'], time: true),
                                style: TextStyle(color: muted(c), fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    onTap: notice['kind'] == 'scan'
                        ? () => open(c, const History())
                        : null,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
