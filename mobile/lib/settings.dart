import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'auth.dart';
import 'data.dart';
import 'scan.dart';
import 'calendar.dart';
import 'weather.dart';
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
        Sheet(
          Row(
            children: [
              CircleAvatar(
                radius: 27,
                backgroundColor: lime,
                foregroundColor: forest,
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
                    Text(
                      u['name'],
                      style: style.titleLarge!.copyWith(color: Colors.white),
                    ),
                    Text(
                      u['email'],
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ],
                ),
              ),
              IconButton(
                color: Colors.white,
                tooltip: c.l.editName,
                onPressed: s.saving ? null : () => rename(c, s),
                icon: const Icon(Icons.edit_outlined),
              ),
            ],
          ),
          color: forest,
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
        Row(
          children: [
            const Icon(Icons.dns_outlined, size: 18),
            wide,
            Expanded(
              child: Text(
                Uri.parse(s.api.endpoint).authority,
                style: TextStyle(color: muted(c)),
              ),
            ),
          ],
        ),
        gap,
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
  bool? read;
  VoidCallback? destinationFor(FarmState s, Json notice) {
    switch (notice['kind']) {
      case 'scan':
        final scan = s.scans
            .where((a) => a['_id'] != null && a['_id'] == notice['key'])
            .firstOrNull;
        return () =>
            open(context, scan == null ? const History() : ResultPage(scan));
      case 'reminder':
        return () => open(context, const CropCalendar());
      case 'weather':
        final id = (notice['key'] as String?)?.split('-').elementAtOrNull(1);
        if (!s.farms.any((f) => f['_id'] == id) || id == null) return null;
        return () async {
          await s.select(id);
          if (mounted) open(context, const WeatherPage());
        };
      default:
        return null;
    }
  }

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
    final notices = s.notices
        .where((n) => read == null || n['read'] == read)
        .toList();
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
              Wrap(
                spacing: 6,
                children: [
                  for (final status in [null, false, true])
                    ChoiceChip(
                      selected: read == status,
                      showCheckmark: false,
                      label: Text(
                        status == null
                            ? c.l.allChecks
                            : status
                            ? c.l.allRead
                            : '${c.l.newAlerts} · ${s.unread}',
                      ),
                      onSelected: (_) => setState(() => read = status),
                    ),
                ],
              ),
              gap,
              if (s.busy && s.notices.isEmpty)
                const DashboardSkeleton()
              else if (notices.isEmpty)
                Empty(
                  Icons.inbox_outlined,
                  c.l.caughtUp,
                  s.notices.isEmpty ? c.l.emptyInbox : c.l.inboxEmpty,
                ),
              for (final notice in notices)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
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
                    color: notice['read'] == false
                        ? Theme.of(c).colorScheme.primaryContainer
                        : null,
                    onTap: destinationFor(s, notice),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
