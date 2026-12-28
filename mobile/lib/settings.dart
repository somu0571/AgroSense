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
        title: Text(c.l.editProfile),
        content: TextFormField(
          initialValue: name,
          maxLength: 80,
          decoration: InputDecoration(labelText: c.l.name),
          onChanged: (v) => name = v,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d),
            child: Text(c.l.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, name.trim()),
            child: Text(c.l.save),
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
        Text(c.l.yourProfile, style: style.headlineMedium),
        gap,
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              CircleAvatar(
                radius: 27,
                backgroundColor: forest,
                foregroundColor: lime,
                child: Text(
                  (u['name'] as String)
                          .trim()
                          .characters
                          .firstOrNull
                          ?.toUpperCase() ??
                      'A',
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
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
                tooltip: c.l.editName,
                onPressed: s.saving ? null : () => rename(c, s),
                icon: const Icon(Icons.edit_outlined),
              ),
            ],
          ),
        ),
        Section(c.l.preferences),
        Sheet(
          Column(
            children: [
              LanguagePicker(
                s.language,
                (v) => runAction(c, () => s.chooseLanguage(v)),
                key: ValueKey(s.language),
              ),
              small,
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.notifications_outlined),
                title: Text(c.l.notifications),
                subtitle: Text(c.l.notificationKinds),
                value: u['notifications'],
                onChanged: s.saving
                    ? null
                    : (v) =>
                          runAction(c, () => s.profile({'notifications': v})),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.dark_mode_outlined),
                title: Text(c.l.darkMode),
                value: s.dark,
                onChanged: s.theme,
              ),
            ],
          ),
        ),
        Section(c.l.yourData),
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
                      c.l.cropCount(farm['crops'].length),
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
                title: Text(c.l.scanHistory),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => open(c, const History()),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.inbox_outlined),
                title: Text(c.l.notifications),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => open(c, const Inbox()),
              ),
            ],
          ),
        ),
        Section(c.l.accountDetails),
        ActionButton(c.l.signOut, Icons.logout, () async {
          if (s.pending.isNotEmpty &&
              !await confirm(
                c,
                c.l.discard,
                c.l.discardDetail,
                action: c.l.signOut,
              )) {
            return;
          }
          await s.signOut();
        }),
        TextButton(
          onPressed: () async {
            if (await confirm(
                  c,
                  c.l.deleteAccountTitle,
                  c.l.deleteAccountDetail,
                ) &&
                c.mounted) {
              await runAction(c, () => s.signOut(delete: true));
            }
          },
          child: Text(
            c.l.deleteAccount,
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
        title: Text(c.l.notifications),
        actions: [
          TextButton(
            onPressed: s.unread == 0 ? null : () => runAction(c, s.markRead),
            child: Text(c.l.markRead),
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
                Empty(Icons.inbox_outlined, c.l.caughtUp, c.l.emptyInbox),
              for (final notice in s.notices)
                InkWell(
                  onTap: notice['kind'] == 'scan'
                      ? () => open(c, const History())
                      : null,
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: Theme.of(c).dividerColor),
                      ),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Row(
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
                                c.noticeTitle(notice),
                                style: Theme.of(c).textTheme.titleMedium,
                              ),
                              Text(c.noticeBody(notice)),
                              small,
                              Text(
                                c.date(notice['createdAt'], time: true),
                                style: TextStyle(color: muted(c), fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
