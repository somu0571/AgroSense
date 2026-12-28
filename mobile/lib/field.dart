import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'data.dart';
import 'ui.dart';

Duration motion(BuildContext c, [int ms = 320]) =>
    Duration(milliseconds: MediaQuery.disableAnimationsOf(c) ? 0 : ms);
String dayKey(DateTime date) =>
    date.toLocal().toIso8601String().split('T').first;
DateTime local(String value) => DateTime.parse(value).toLocal();
const stages = ['seedling', 'vegetative', 'flowering', 'fruiting', 'maturity'];
const kinds = [
  'planting',
  'harvest',
  'irrigation',
  'fertilizer',
  'inspection',
  'treatment',
  'note',
  'custom',
];
String fieldLabel(BuildContext c, String? code) => switch (code) {
  'planting' => c.l.planting,
  'harvest' => c.l.harvest,
  'irrigation' => c.l.irrigation,
  'fertilizer' => c.l.fertilizer,
  'inspection' => c.l.inspection,
  'treatment' => c.l.treatment,
  'custom' => c.l.custom,
  'seedling' => c.l.seedling,
  'vegetative' => c.l.vegetative,
  'flowering' => c.l.flowering,
  'fruiting' => c.l.fruiting,
  'maturity' => c.l.maturity,
  'better' => c.l.better,
  'same' => c.l.same,
  'worse' => c.l.worse,
  'unknown' => c.l.unknownEvidence,
  _ => c.l.note,
};
Map<String, String> cropOptions(BuildContext c, FarmState s) => {
  '': c.l.allCrops,
  for (final crop in FarmState.rows(s.farm?['crops']))
    if (crop['_id'] != null) crop['_id']: c.crop(crop['name']),
};
Widget choices(
  String title,
  Map<String, String> values,
  String? current,
  ValueChanged<String> action,
) => DropdownButtonFormField<String>(
  key: ValueKey((title, current, values.keys.join('|'))),
  isExpanded: true,
  initialValue: values.containsKey(current) ? current : null,
  decoration: InputDecoration(labelText: title),
  items: [
    for (final e in values.entries)
      DropdownMenuItem(
        value: e.key,
        child: Text(e.value, overflow: TextOverflow.ellipsis),
      ),
  ],
  onChanged: (v) {
    if (v != null) action(v);
  },
);

class FieldSelector extends StatelessWidget {
  final String crop;
  final ValueChanged<String> select;
  const FieldSelector(this.crop, this.select, {super.key});
  @override
  Widget build(BuildContext c) {
    final s = c.watch<FarmState>();
    if (s.farm == null) {
      return Empty(Icons.grass, c.l.firstFarm, c.l.firstFarmHint);
    }
    return Column(
      children: [
        choices(
          c.l.myFarms,
          {for (final f in s.farms) f['_id']: f['name']},
          s.farmId,
          (id) {
            select('');
            s.select(id);
          },
        ),
        small,
        choices(c.l.crops, cropOptions(c, s), crop, select),
        gap,
      ],
    );
  }
}

class Appear extends StatelessWidget {
  final Widget child;
  const Appear(this.child, {super.key});
  @override
  Widget build(BuildContext c) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: motion(c),
    curve: Curves.easeOut,
    child: child,
    builder: (c, t, w) => Transform.translate(
      offset: Offset(0, 8 * (1 - t)),
      child: Opacity(opacity: t, child: w),
    ),
  );
}

class Bars extends StatelessWidget {
  final List<(String, num)> rows;
  final num? ceiling;
  const Bars(this.rows, {this.ceiling, super.key});
  @override
  Widget build(BuildContext c) {
    if (rows.isEmpty) return Text(c.l.noTasks);
    final max = ceiling ?? rows.fold<num>(1, (v, r) => v > r.$2 ? v : r.$2);
    return Column(
      children: [
        for (final (label, value) in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(label)),
                    wide,
                    Text(
                      value.toStringAsFixed(value % 1 == 0 ? 0 : 1),
                      style: Theme.of(c).textTheme.titleSmall,
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: value / max),
                  duration: motion(c, 460),
                  builder: (c, v, _) => LinearProgressIndicator(
                    value: v.clamp(0.0, 1.0),
                    borderRadius: curve,
                    color: fresh,
                    minHeight: 7,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
