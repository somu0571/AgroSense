import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'data.dart';
import 'ui.dart';

class Farms extends StatelessWidget {
  const Farms({super.key});
  @override
  Widget build(BuildContext c) {
    final s = c.watch<FarmState>();
    final farm = s.farm;
    final crops = FarmState.rows(farm?['crops']);
    final notes = [
      ...s.pending,
      ...s.activities,
    ].where((item) => item['farm'] == s.farmId).toList();
    final style = Theme.of(c).textTheme;
    return RefreshIndicator(
      onRefresh: s.sync,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(20),
        children: [
          Row(
            children: [
              Expanded(child: Text('My farms', style: style.headlineMedium)),
              IconButton.filled(
                tooltip: 'Add farm',
                onPressed: () => open(c, const FarmEditor()),
                icon: const Icon(Icons.add),
              ),
            ],
          ),
          gap,
          if (farm == null) ...[
            const FarmArt(),
            gap,
            const Empty(
              Icons.cottage_outlined,
              'Add your first farm',
              'Keep planting dates, reminders and notes together.',
            ),
            gap,
            ActionButton(
              'Add a farm',
              Icons.add,
              () => open<void>(c, const FarmEditor()),
            ),
          ] else ...[
            if (s.farms.length > 1) ...[
              Wrap(
                spacing: 8,
                children: [
                  for (final f in s.farms)
                    ChoiceChip(
                      label: Text(f['name']),
                      selected: f['_id'] == s.farmId,
                      onSelected: (_) => s.select(f['_id']),
                    ),
                ],
              ),
              gap,
            ],
            FarmArt(
              height: 155,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    farm['name'],
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 24,
                    ),
                  ),
                  Text(
                    [
                      if (farm['location'] != '') farm['location'],
                      if (farm['acres'] != null) '${farm['acres']} acres',
                    ].join(' · '),
                  ),
                  small,
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(60, 40),
                    ),
                    onPressed: () => open(c, FarmEditor(farm: farm)),
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('Edit farm'),
                  ),
                ],
              ),
            ),
            Section('Crops', action: 'Add crop', onTap: () => editCrop(c, s)),
            if (crops.isEmpty)
              const Empty(
                Icons.spa_outlined,
                'No crops yet',
                'Add a crop and its planting date.',
              ),
            for (final (i, crop) in crops.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: Sheet(
                  Row(
                    children: [
                      const Mark(Icons.grass),
                      wide,
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(crop['name'], style: style.titleMedium),
                            Text(
                              crop['planted'] == null
                                  ? 'Add planting date'
                                  : 'Planted ${dateLabel(crop['planted'])}',
                              style: TextStyle(color: muted(c)),
                            ),
                            if ((crop['notes'] ?? '').isNotEmpty)
                              Text(crop['notes']),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right),
                    ],
                  ),
                  onTap: () => editCrop(c, s, index: i),
                ),
              ),
            Section(
              'Farm journal',
              action: 'New note',
              onTap: () => addNote(c, s),
            ),
            if (notes.isEmpty)
              const Empty(
                Icons.edit_calendar_outlined,
                'No activity yet',
                'Record watering, harvests or set a reminder.',
              ),
            for (final note in notes)
              Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: Sheet(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(note['text'], style: style.titleMedium),
                      small,
                      Text(
                        '${dateLabel(note['date'], time: true)}${note['_id'] == null ? ' · Waiting to sync' : ''}',
                        style: TextStyle(color: muted(c)),
                      ),
                      if (note['remindAt'] != null)
                        Text(
                          '${note['reminded'] == true ? 'Reminder sent' : 'Reminder'} · ${dateLabel(note['remindAt'], time: true)}',
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class FarmEditor extends StatefulWidget {
  final Json? farm;
  const FarmEditor({super.key, this.farm});
  @override
  State<FarmEditor> createState() => _FarmEditorState();
}

class _FarmEditorState extends State<FarmEditor> {
  late final name = TextEditingController(text: widget.farm?['name']);
  late final town = TextEditingController(text: widget.farm?['location']);
  late final size = TextEditingController(
    text: widget.farm?['acres']?.toString(),
  );
  @override
  void dispose() {
    name.dispose();
    town.dispose();
    size.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final state = c.read<FarmState>();
    final id = widget.farm?['_id'];
    return Scaffold(
      appBar: AppBar(title: Text(id == null ? 'Add farm' : 'Edit farm')),
      body: Frame(
        ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const FarmArt(height: 140),
            gap,
            TextField(
              controller: name,
              maxLength: 80,
              decoration: const InputDecoration(labelText: 'Farm name'),
            ),
            small,
            TextField(
              controller: town,
              decoration: const InputDecoration(
                labelText: 'Town or city',
                helperText: 'Use a nearby town for your forecast.',
              ),
            ),
            gap,
            TextField(
              controller: size,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Farm size',
                suffixText: 'acres',
              ),
            ),
            gap,
            ActionButton('Save farm', Icons.check, () async {
              if (name.text.trim().isEmpty) throw 'Enter a farm name.';
              final acres = double.tryParse(size.text);
              if (size.text.trim().isNotEmpty &&
                  (acres == null || !acres.isFinite || acres <= 0)) {
                throw 'Enter a positive size in acres.';
              }
              await state.saveFarm({
                'name': name.text.trim(),
                'location': town.text.trim(),
                'acres': acres,
                'crops': widget.farm?['crops'] ?? [],
              }, id: id);
              if (c.mounted) Navigator.pop(c);
            }),
            if (id != null)
              TextButton(
                onPressed: () async {
                  if (await confirm(
                        c,
                        'Delete farm?',
                        'This also removes its crops, reminders and journal notes.',
                      ) &&
                      c.mounted) {
                    final ok = await runAction(c, () => state.deleteFarm(id));
                    if (ok && c.mounted) Navigator.pop(c);
                  }
                },
                child: Text(
                  'Delete farm',
                  style: TextStyle(color: Theme.of(c).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

Future<void> editCrop(BuildContext c, FarmState state, {int? index}) async {
  final farm = state.farm!;
  final crops = FarmState.rows(farm['crops']);
  final current = index == null ? null : crops[index];
  String name = current?['name'] ?? '', notes = current?['notes'] ?? '';
  DateTime? planted = DateTime.tryParse(current?['planted'] ?? '');
  final change = await showDialog<String>(
    context: c,
    builder: (d) => StatefulBuilder(
      builder: (d, update) => AlertDialog(
        title: Text(index == null ? 'Add crop' : 'Crop details'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                initialValue: name,
                decoration: const InputDecoration(labelText: 'Crop name'),
                onChanged: (v) => name = v,
              ),
              gap,
              TextFormField(
                initialValue: notes,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Variety or notes',
                ),
                onChanged: (v) => notes = v,
              ),
              small,
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Planting date'),
                subtitle: Text(
                  planted == null
                      ? 'Select date'
                      : dateLabel(planted!.toIso8601String()),
                ),
                trailing: const Icon(Icons.calendar_today_outlined),
                onTap: () async {
                  final date = await showDatePicker(
                    context: d,
                    firstDate: DateTime(1900),
                    lastDate: DateTime.now(),
                    initialDate: planted ?? DateTime.now(),
                  );
                  if (date != null && d.mounted) update(() => planted = date);
                },
              ),
            ],
          ),
        ),
        actions: [
          if (index != null)
            TextButton(
              onPressed: () => Navigator.pop(d, 'remove'),
              child: const Text('Remove'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(d),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, 'save'),
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );
  if (change == null || !c.mounted) return;
  if (change == 'remove') {
    if (!await confirm(
      c,
      'Remove crop?',
      'This crop and its notes will be removed.',
    )) {
      return;
    }
    crops.removeAt(index!);
  } else {
    if (name.trim().isEmpty) {
      tell(c, 'Enter a crop name.');
      return;
    }
    final crop = {
      'name': name.trim(),
      'notes': notes.trim(),
      if (planted != null)
        'planted': planted!.toIso8601String().split('T').first,
    };
    if (index == null) {
      crops.add(crop);
    } else {
      crops[index] = crop;
    }
  }
  if (c.mounted) {
    await runAction(
      c,
      () => state.saveFarm({...farm, 'crops': crops}, id: farm['_id']),
    );
  }
}

Future<void> addNote(BuildContext c, FarmState state) async {
  String text = '';
  DateTime? reminder;
  final save = await showDialog<bool>(
    context: c,
    builder: (d) => StatefulBuilder(
      builder: (d, update) => AlertDialog(
        title: const Text('New activity'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                maxLines: 4,
                maxLength: 500,
                decoration: const InputDecoration(
                  hintText: 'What happened on the farm?',
                ),
                onChanged: (v) => text = v,
              ),
              if (state.user?['notifications'] == true)
                TextButton.icon(
                  icon: const Icon(Icons.alarm_add),
                  label: Text(
                    reminder == null
                        ? 'Set a reminder'
                        : dateLabel(reminder!.toIso8601String(), time: true),
                  ),
                  onPressed: () async {
                    final date = await showDatePicker(
                      context: d,
                      firstDate: DateTime.now(),
                      lastDate: DateTime.now().add(const Duration(days: 3650)),
                    );
                    if (date == null || !d.mounted) return;
                    final time = await showTimePicker(
                      context: d,
                      initialTime: TimeOfDay.now(),
                    );
                    if (time != null && d.mounted) {
                      update(
                        () => reminder = DateTime(
                          date.year,
                          date.month,
                          date.day,
                          time.hour,
                          time.minute,
                        ),
                      );
                    }
                  },
                )
              else
                const Text('Turn on notifications to set reminders.'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );
  if (save != true || !c.mounted) return;
  if (text.trim().isEmpty) {
    tell(c, 'Enter an activity.');
    return;
  }
  if (reminder?.isBefore(DateTime.now()) == true) {
    tell(c, 'Choose a future time.');
    return;
  }
  await runAction(c, () => state.log(text.trim(), reminder));
}
