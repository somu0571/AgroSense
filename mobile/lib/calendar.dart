import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'data.dart';
import 'ui.dart';

import 'field.dart';

List<Json> schedule(FarmState s, String crop) {
  final events = [...s.pending, ...s.activities]
      .where(
        (a) => a['farm'] == s.farmId && (crop.isEmpty || a['cropId'] == crop),
      )
      .toList();
  for (final plant in FarmState.rows(s.farm?['crops'])) {
    if (crop.isNotEmpty && plant['_id'] != crop) continue;
    for (final key in ['planted', 'harvest']) {
      if (plant[key] != null) {
        events.add({
          'date': plant[key],
          'cropId': plant['_id'],
          'kind': key == 'planted' ? 'planting' : 'harvest',
          'milestone': true,
          'text': plant['name'],
        });
      }
    }
  }
  return events..sort((a, b) => local(a['date']).compareTo(local(b['date'])));
}

class CropCalendar extends StatefulWidget {
  const CropCalendar({super.key});
  @override
  State<CropCalendar> createState() => _CropCalendarState();
}

class _CropCalendarState extends State<CropCalendar> {
  String crop = '';
  bool timeline = false;
  DateTime day = DateTime.now();
  @override
  Widget build(BuildContext c) {
    final s = c.watch<FarmState>();
    final events = schedule(s, crop)
        .where((a) => timeline || DateUtils.isSameDay(day, local(a['date'])))
        .toList();
    final names = cropOptions(c, s);
    return Scaffold(
      appBar: AppBar(
        title: Text(c.l.calendar),
        actions: [
          IconButton(
            tooltip: c.l.refresh,
            onPressed: s.busy ? null : s.sync,
            icon: const Icon(Icons.sync),
          ),
        ],
      ),
      floatingActionButton: s.farmId == null
          ? null
          : FloatingActionButton(
              tooltip: c.l.addTask,
              onPressed: () => editActivity(c, crop: crop, day: day),
              child: const Icon(Icons.add),
            ),
      body: Frame(
        ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 92),
          children: [
            FieldSelector(crop, (v) => setState(() => crop = v)),
            if (s.lastSync != null)
              Row(
                children: [
                  AnimatedSwitcher(
                    duration: motion(c),
                    child: s.busy
                        ? const SyncLeaf()
                        : Icon(
                            s.offline || s.conflicts.isNotEmpty
                                ? Icons.cloud_off_outlined
                                : Icons.cloud_done_outlined,
                            color: primary(c),
                          ),
                  ),
                  wide,
                  Expanded(
                    child: Text(
                      '${c.l.lastSync} · ${c.date(s.lastSync, time: true)}',
                    ),
                  ),
                ],
              ),
            for (final a in s.conflicts)
              ListTile(
                title: Text(a['text']),
                subtitle: Text(c.l.conflict),
                onTap: s.farm == null ? null : () => editActivity(c, task: a),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => removeTask(c, s, a),
                ),
              ),
            if (s.farm != null) ...[
              gap,
              Wrap(
                spacing: 8,
                children: [
                  for (final v in [false, true])
                    ChoiceChip(
                      label: Text(v ? c.l.timeline : c.l.calendar),
                      selected: timeline == v,
                      onSelected: (_) => setState(() => timeline = v),
                    ),
                ],
              ),
              AnimatedSize(
                duration: motion(c),
                child: timeline
                    ? const SizedBox.shrink()
                    : CalendarDatePicker(
                        initialDate: day,
                        firstDate: DateTime(1900),
                        lastDate: DateTime(2200),
                        onDateChanged: (v) => setState(() => day = v),
                      ),
              ),
              Section(timeline ? c.l.timeline : c.date(day.toIso8601String())),
              if (events.isEmpty) Text(c.l.noTasks),
              for (final t in events)
                Appear(
                  key: ValueKey(
                    t['_id'] ??
                        t['clientId'] ??
                        (t['date'], t['cropId'], t['kind']),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 9),
                    child: Sheet(
                      t['milestone'] == true
                          ? ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Mark(Icons.spa_outlined),
                              title: Text(
                                '${c.crop(t['text'])} · ${t['kind'] == 'planting' ? c.l.plantingDate : c.l.expected}',
                              ),
                              subtitle: Text(c.date(t['date'])),
                            )
                          : Row(
                              children: [
                                IconButton(
                                  tooltip: t['completed'] == true
                                      ? c.l.doneTask
                                      : c.l.dueTask,
                                  onPressed: () => runAction(
                                    c,
                                    () => s.changeTask(
                                      t,
                                      edits: {
                                        'completed': t['completed'] != true,
                                        if (t['completed'] != true) ...{
                                          'date': DateTime.now()
                                              .toUtc()
                                              .toIso8601String(),
                                          'remindAt': null,
                                        } else ...{
                                          'kg': null,
                                          'area': null,
                                        },
                                      },
                                    ),
                                  ),
                                  icon: AnimatedSwitcher(
                                    duration: motion(c),
                                    child: Icon(
                                      t['completed'] == true
                                          ? Icons.check_circle
                                          : Icons.radio_button_unchecked,
                                      key: ValueKey(t['completed']),
                                      color: primary(c),
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        t['text'],
                                        style: Theme.of(c).textTheme.titleSmall,
                                      ),
                                      Text(
                                        [
                                          fieldLabel(c, t['kind']),
                                          ?names[t['cropId']],
                                          c.date(t['date'], time: true),
                                          if (t['_id'] == null) c.l.waitingSync,
                                          if (t['remindAt'] != null)
                                            c.l.reminder,
                                        ].join(' · '),
                                        style: TextStyle(color: muted(c)),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: c.l.remove,
                                  onPressed: () => removeTask(c, s, t),
                                  icon: const Icon(Icons.delete_outline),
                                ),
                              ],
                            ),
                      onTap: t['milestone'] == true
                          ? null
                          : () => editActivity(c, task: t),
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

Future<void> removeTask(BuildContext c, FarmState s, Json t) async {
  if (await confirm(c, c.l.deleteTask, t['text']) && c.mounted) {
    await runAction(c, () => s.changeTask(t));
  }
}

Future<DateTime?> pickMoment(BuildContext c, DateTime value) async {
  final date = await showDatePicker(
    context: c,
    initialDate: value,
    firstDate: DateTime(1900),
    lastDate: DateTime(2200),
  );
  if (!c.mounted || date == null) return null;
  final time = await showTimePicker(
    context: c,
    initialTime: TimeOfDay.fromDateTime(value),
  );
  if (time == null) return null;
  return DateTime(date.year, date.month, date.day, time.hour, time.minute);
}

Future<void> editActivity(
  BuildContext c, {
  Json? task,
  String crop = '',
  String kind = 'note',
  DateTime? day,
}) async {
  final s = c.read<FarmState>();
  final farm = s.farmId;
  if (farm == null) return;
  final names = cropOptions(c, s);
  crop = task?['cropId'] ?? crop;
  if (!names.containsKey(crop)) crop = '';
  kind = task?['kind'] ?? kind;
  String text = task?['text'] ?? '',
      kg = task?['kg']?.toString() ?? '',
      area = task?['area']?.toString() ?? '';
  bool done = task?['completed'] == true;
  final now = DateTime.now();
  DateTime when = task != null
      ? local(task['date'])
      : day == null || DateUtils.isSameDay(day, now)
      ? now
      : DateTime(day.year, day.month, day.day, 9);
  DateTime? reminder = task?['remindAt'] == null
      ? null
      : local(task!['remindAt']);
  await showDialog<void>(
    context: c,
    builder: (d) => StatefulBuilder(
      builder: (d, change) => AlertDialog(
        title: Text(task == null ? c.l.addTask : c.l.activity),
        content: SingleChildScrollView(
          child: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                choices(
                  c.l.taskType,
                  {for (final k in kinds) k: fieldLabel(c, k)},
                  kind,
                  (v) => change(() => kind = v),
                ),
                small,
                choices(c.l.crops, names, crop, (v) => change(() => crop = v)),
                small,
                TextFormField(
                  initialValue: text,
                  maxLength: 500,
                  maxLines: 2,
                  decoration: InputDecoration(labelText: c.l.activityHint),
                  onChanged: (v) => text = v,
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(c.l.taskDate),
                  subtitle: Text(c.date(when.toIso8601String(), time: true)),
                  onTap: () async {
                    final v = await pickMoment(d, when);
                    if (v != null && d.mounted) change(() => when = v);
                  },
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(c.l.doneTask),
                  value: done,
                  onChanged: (v) => change(() => done = v!),
                ),
                if (!done)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(c.l.setReminder),
                    subtitle: reminder == null
                        ? null
                        : Text(c.date(reminder!.toIso8601String(), time: true)),
                    trailing: reminder == null
                        ? null
                        : IconButton(
                            onPressed: () => change(() => reminder = null),
                            icon: const Icon(Icons.close),
                          ),
                    onTap: () async {
                      final v = await pickMoment(d, reminder ?? when);
                      if (v != null && d.mounted) change(() => reminder = v);
                    },
                  ),
                if (done && kind == 'harvest') ...[
                  TextFormField(
                    initialValue: kg,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(labelText: c.l.production),
                    onChanged: (v) => kg = v,
                  ),
                  small,
                  TextFormField(
                    initialValue: area,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(labelText: c.l.harvestArea),
                    onChanged: (v) => area = v,
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d),
            child: Text(c.l.cancel),
          ),
          FilledButton(
            onPressed: s.saving
                ? null
                : () async {
                    final record =
                        done &&
                        kind == 'harvest' &&
                        (kg.isNotEmpty || area.isNotEmpty);
                    final weight = double.tryParse(kg),
                        acres = double.tryParse(area);
                    if (record &&
                            (crop.isEmpty ||
                                weight == null ||
                                !weight.isFinite ||
                                weight < 0 ||
                                acres == null ||
                                !acres.isFinite ||
                                acres <= 0 ||
                                acres > (s.farm?['acres'] ?? 1e7)) ||
                        done && when.isAfter(DateTime.now())) {
                      tell(c, c.l.invalidInput);
                      return;
                    }
                    if (!done &&
                        reminder != null &&
                        !reminder!.isAfter(DateTime.now())) {
                      tell(c, c.l.futureTime);
                      return;
                    }
                    if (text.trim().isEmpty) {
                      tell(c, c.l.requireActivity);
                      return;
                    }
                    final fields = {
                      'farm': farm,
                      'text': text.trim(),
                      'date': when.toUtc().toIso8601String(),
                      'cropId': crop.isEmpty ? null : crop,
                      'kind': kind,
                      'completed': done,
                      'remindAt': done
                          ? null
                          : reminder?.toUtc().toIso8601String(),
                      'kg': record ? weight : null,
                      'area': record ? acres : null,
                    };
                    Navigator.pop(d);
                    await runAction(
                      c,
                      () => task == null
                          ? s.log(text.trim(), null, fields: fields)
                          : s.changeTask(task, edits: fields),
                    );
                  },
            child: Text(c.l.save),
          ),
        ],
      ),
    ),
  );
}
