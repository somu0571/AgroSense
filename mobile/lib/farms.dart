import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'data.dart';
import 'ui.dart';
import 'field.dart';
import 'farm_map.dart';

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
              Expanded(child: Text(c.l.myFarms, style: style.headlineMedium)),
              IconButton(
                tooltip: c.l.farmMap,
                icon: const Icon(Icons.map_outlined),
                onPressed: () => open(c, const FarmMap()),
              ),
              IconButton.filled(
                tooltip: c.l.addFarm,
                onPressed: () => open(c, const FarmEditor()),
                icon: const Icon(Icons.add),
              ),
            ],
          ),
          gap,
          if (farm == null) ...[
            FarmArt(),
            gap,
            Empty(Icons.cottage_outlined, c.l.firstFarm, c.l.firstFarmHint),
            gap,
            ActionButton(
              c.l.addFirst,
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
                      if (farm['acres'] != null) c.l.acreCount(farm['acres']),
                    ].join(' · '),
                  ),
                  small,
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(60, 40),
                    ),
                    onPressed: () => open(c, FarmEditor(farm: farm)),
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: Text(c.l.editFarm),
                  ),
                ],
              ),
            ),
            Section(
              c.l.crops,
              action: c.l.addCrop,
              onTap: () => editCrop(c, s),
            ),
            if (crops.isEmpty)
              Empty(Icons.spa_outlined, c.l.emptyCrops, c.l.addDateHint),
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
                            Text(
                              c.crop(crop['name']),
                              style: style.titleMedium,
                            ),
                            Text(
                              crop['planted'] == null
                                  ? c.l.addDate
                                  : c.l.planted(c.date(crop['planted'])),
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
              c.l.journal,
              action: c.l.newNote,
              onTap: () => addNote(c, s),
            ),
            if (notes.isEmpty)
              Empty(
                Icons.edit_calendar_outlined,
                c.l.emptyJournal,
                c.l.journalHint,
              ),
            for (final note in notes)
              DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(
                    left: BorderSide(
                      color: note['remindAt'] == null
                          ? Theme.of(c).colorScheme.outlineVariant
                          : fresh,
                      width: 3,
                    ),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 6, 4, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(note['text'], style: style.titleMedium),
                      small,
                      Text(
                        '${c.date(note['date'], time: true)}${note['_id'] == null ? ' · ${c.l.waitingSync}' : ''}',
                        style: TextStyle(color: muted(c)),
                      ),
                      if (note['remindAt'] != null)
                        Text(
                          '${note['reminded'] == true ? c.l.reminded : c.l.reminder} · ${c.date(note['remindAt'], time: true)}',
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
  final String? point;
  const FarmEditor({super.key, this.farm, this.point});
  @override
  State<FarmEditor> createState() => _FarmEditorState();
}

class _FarmEditorState extends State<FarmEditor> {
  late final name = TextEditingController(text: widget.farm?['name']);
  late final town = TextEditingController(
    text: widget.point ?? widget.farm?['location'],
  );
  late final soil = TextEditingController(text: widget.farm?['soil']);
  late final size = TextEditingController(
    text: widget.farm?['acres']?.toString(),
  );
  @override
  void dispose() {
    name.dispose();
    town.dispose();
    soil.dispose();
    size.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final state = c.read<FarmState>();
    final id = widget.farm?['_id'];
    return Scaffold(
      appBar: AppBar(title: Text(id == null ? c.l.addFarm : c.l.editFarm)),
      body: Frame(
        ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Align(
              alignment: Alignment.centerLeft,
              child: AgroMark(size: 58),
            ),
            gap,
            TextField(
              controller: name,
              maxLength: 80,
              decoration: InputDecoration(labelText: c.l.farmName),
            ),
            small,
            TextField(
              controller: town,
              decoration: InputDecoration(
                labelText: c.l.location,
                helperText: c.l.townHint,
                helperMaxLines: 3,
                prefixIcon: const Icon(Icons.place_outlined),
              ),
            ),
            TextButton.icon(
              icon: const Icon(Icons.map_outlined),
              label: Text(c.l.farmMap),
              onPressed: () async {
                final result = await open<String>(
                  c,
                  FarmMap(picker: true, initial: town.text),
                );
                if (result != null && mounted) town.text = result;
              },
            ),
            TextField(
              controller: soil,
              maxLength: 80,
              decoration: InputDecoration(labelText: c.l.soil),
            ),
            gap,
            TextField(
              controller: size,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: c.l.farmSize,
                suffixText: c.l.acres,
              ),
            ),
            gap,
            ActionButton(c.l.saveFarm, Icons.check, () async {
              if (name.text.trim().isEmpty) throw 'Enter a farm name.';
              final acres = double.tryParse(size.text);
              if (size.text.trim().isNotEmpty &&
                  (acres == null || !acres.isFinite || acres <= 0)) {
                throw 'Enter a positive size in acres.';
              }
              await state.saveFarm({
                'name': name.text.trim(),
                'location': town.text.trim(),
                'soil': soil.text.trim(),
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
                        c.l.deleteFarmTitle,
                        c.l.deleteFarmDetail,
                      ) &&
                      c.mounted) {
                    final ok = await runAction(c, () => state.deleteFarm(id));
                    if (ok && c.mounted) Navigator.pop(c);
                  }
                },
                child: Text(
                  c.l.deleteFarm,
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
  String area = current?['area']?.toString() ?? '',
      stage = current?['stage'] ?? '';
  DateTime? harvest = DateTime.tryParse(current?['harvest'] ?? '');
  DateTime? planted = DateTime.tryParse(current?['planted'] ?? '');
  final change = await showDialog<String>(
    context: c,
    builder: (d) => StatefulBuilder(
      builder: (d, update) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
        title: Row(
          children: [
            const Mark(Icons.grass, size: 38),
            wide,
            Expanded(
              child: Text(index == null ? c.l.addCrop : c.l.cropDetails),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(farm['name'], style: Theme.of(c).textTheme.titleMedium),
              if (planted != null && !planted!.isAfter(DateTime.now()))
                Text(c.l.dayRange(DateTime.now().difference(planted!).inDays))
              else
                Text(c.l.cropHint),
              gap,
              TextFormField(
                initialValue: name,
                maxLength: 80,
                decoration: InputDecoration(labelText: c.l.cropName),
                onChanged: (v) => name = v,
              ),
              gap,
              TextFormField(
                maxLength: 500,
                initialValue: notes,
                maxLines: 3,
                decoration: InputDecoration(labelText: c.l.variety),
                onChanged: (v) => notes = v,
              ),
              small,
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(c.l.plantingDate),
                subtitle: Text(
                  planted == null
                      ? c.l.selectDate
                      : c.date(planted!.toIso8601String()),
                ),
                trailing: const Icon(Icons.calendar_today_outlined),
                onTap: () async {
                  final date = await showDatePicker(
                    context: d,
                    firstDate: DateTime(1900),
                    lastDate: DateTime(2200),
                    initialDate: planted ?? DateTime.now(),
                  );
                  if (date != null && d.mounted) update(() => planted = date);
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(c.l.expected),
                subtitle: Text(
                  harvest == null ? c.l.selectDate : c.date(dayKey(harvest!)),
                ),
                trailing: harvest == null
                    ? null
                    : IconButton(
                        onPressed: () => update(() => harvest = null),
                        icon: const Icon(Icons.clear),
                      ),
                onTap: () async {
                  final v = await showDatePicker(
                    context: d,
                    initialDate: harvest ?? planted ?? DateTime.now(),
                    firstDate: DateTime(1900),
                    lastDate: DateTime(2200),
                  );
                  if (v != null && d.mounted) update(() => harvest = v);
                },
              ),
              choices(
                c.l.stage,
                {'': c.l.optional, for (final v in stages) v: fieldLabel(c, v)},
                stage,
                (v) => update(() => stage = v),
              ),
              gap,
              TextFormField(
                initialValue: area,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(labelText: c.l.cropArea),
                onChanged: (v) => area = v,
              ),
            ],
          ),
        ),
        actions: [
          if (index != null)
            TextButton(
              onPressed: () => Navigator.pop(d, 'remove'),
              child: Text(c.l.remove),
            ),
          TextButton(
            onPressed: () => Navigator.pop(d),
            child: Text(c.l.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, 'save'),
            child: Text(c.l.save),
          ),
        ],
      ),
    ),
  );
  if (change == null || !c.mounted) return;
  if (change == 'remove') {
    if (!await confirm(c, c.l.removeCrop, c.l.removeCropDetail)) {
      return;
    }
    crops.removeAt(index!);
  } else {
    if (name.trim().isEmpty) {
      tell(c, 'Enter a crop name.');
      return;
    }
    final acres = double.tryParse(area);
    if (area.isNotEmpty &&
            (acres == null ||
                !acres.isFinite ||
                acres <= 0 ||
                acres > (farm['acres'] ?? 1e7)) ||
        harvest != null && planted != null && harvest!.isBefore(planted!)) {
      tell(c, c.l.invalidInput);
      return;
    }
    final crop = {
      ...?current,
      'stage': stage.isEmpty ? null : stage,
      'area': acres,
      'harvest': harvest == null ? null : dayKey(harvest!),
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
        title: Text(c.l.activity),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                maxLines: 4,
                maxLength: 500,
                decoration: InputDecoration(hintText: c.l.activityHint),
                onChanged: (v) => text = v,
              ),
              if (state.user?['notifications'] == true)
                TextButton.icon(
                  icon: const Icon(Icons.alarm_add),
                  label: Text(
                    reminder == null
                        ? c.l.setReminder
                        : c.date(reminder!.toIso8601String(), time: true),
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
                Text(c.l.enableReminder),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d),
            child: Text(c.l.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: Text(c.l.save),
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
