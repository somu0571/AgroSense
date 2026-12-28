import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'data.dart';
import 'ui.dart';

import 'field.dart';

String marketId(Json r) => [r['state'], r['district'], r['market']].join(' · ');
String quoteId(Json r) => [
  marketId(r),
  r['commodity'],
  r['variety'],
  r['grade'],
  r['day'],
].join(' · ');

class MarketSummary extends StatelessWidget {
  const MarketSummary({super.key});
  @override
  Widget build(BuildContext c) {
    final price = FarmState.rows(c.watch<FarmState>().market?['prices'])
        .firstOrNull;
    return Sheet(
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Mark(Icons.storefront_outlined),
        title: Text(c.l.marketTitle),
        subtitle: Text(
          price == null
              ? c.l.priceHint
              : '${price['commodity']} · ${price['market']}\n${price['modal']} ${c.l.priceUnit} · ${c.date(price['day'])} · ${c.l.priceCache}',
        ),
        trailing: const Icon(Icons.chevron_right),
      ),
      onTap: () => open(c, const MarketsPage()),
    );
  }
}

class MarketsPage extends StatefulWidget {
  const MarketsPage({super.key});
  @override
  State<MarketsPage> createState() => _MarketsState();
}

class _MarketsState extends State<MarketsPage> {
  final fields = {
    for (final key in ['commodity', 'state', 'district', 'market'])
      key: TextEditingController(),
  };
  final compare = <String, Json>{};
  bool loading = false,
      failed = false,
      ascending = false,
      filters = false,
      onlyStars = false,
      fromDisk = true;
  Json? result;
  @override
  void initState() {
    super.initState();
    result = context.read<FarmState>().market;
    for (final pair in fields.entries) {
      pair.value.text = result?['query']?[pair.key] ?? '';
    }
  }

  @override
  void dispose() {
    for (final text in fields.values) {
      text.dispose();
    }
    super.dispose();
  }

  Future<void> load({int page = 1}) async {
    if (loading) return;
    final params = {
      for (final p in fields.entries)
        if (p.value.text.trim().isNotEmpty) p.key: p.value.text.trim(),
      'page': '$page',
    };
    if (!params.containsKey('commodity')) {
      tell(context, context.l.requireCrop);
      return;
    }
    if (page == 1) compare.clear();
    setState(() {
      failed = false;
      loading = true;
    });
    try {
      final v = await context.read<FarmState>().prices(params);
      if (!mounted) return;
      if (page > 1 && result != null) {
        final previous = FarmState.rows(result?['prices']);
        final prices = FarmState.rows(v['prices']);
        result = {
          ...v,
          'prices': {
            for (final row in [...previous, ...prices]) quoteId(row): row,
          }.values.toList(),
          'cached':
              v['cached'] == true || result?['cached'] == true || fromDisk,
        };
      } else {
        result = v;
      }
      fromDisk = false;
    } catch (_) {
      failed = true;
      fromDisk = true;
      final cached = result?['query'];
      if (cached == null ||
          cached.length != params.length ||
          params.entries.any((e) => cached[e.key] != e.value)) {
        result = null;
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final s = c.watch<FarmState>();
    final favorites = List<String>.from(s.user?['favorites'] ?? []);
    final items =
        FarmState.rows(result?['prices'])
            .where((r) => !onlyStars || favorites.contains(marketId(r)))
            .toList()
          ..sort(
            (a, b) => ascending
                ? a['modal'].compareTo(b['modal'])
                : b['modal'].compareTo(a['modal']),
          );
    final labels = {
      'commodity': c.l.cropName,
      'state': c.l.region,
      'district': c.l.district,
      'market': c.l.marketName,
    };
    return Scaffold(
      appBar: AppBar(
        title: Text(c.l.marketTitle),
        actions: [
          IconButton(
            tooltip: c.l.priceSort,
            onPressed: () => setState(() => ascending = !ascending),
            icon: Icon(ascending ? Icons.arrow_upward : Icons.arrow_downward),
          ),
          IconButton(
            tooltip: c.l.favorite,
            onPressed: () => setState(() => onlyStars = !onlyStars),
            icon: Icon(onlyStars ? Icons.star : Icons.star_outline),
          ),
        ],
      ),
      body: Frame(
        ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Text(c.l.priceHint),
            gap,
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: fields['commodity'],
                    onSubmitted: (_) => load(),
                    decoration: InputDecoration(
                      labelText: c.l.cropName,
                      suffixIcon: IconButton(
                        tooltip: c.l.marketTitle,
                        onPressed: loading ? null : load,
                        icon: const Icon(Icons.search),
                      ),
                    ),
                  ),
                ),
                wide,
                IconButton.filledTonal(
                  tooltip: c.l.region,
                  onPressed: () => setState(() => filters = !filters),
                  icon: const Icon(Icons.tune),
                ),
              ],
            ),
            if (filters) ...[
              for (final k in fields.keys.skip(1))
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: TextField(
                    controller: fields[k],
                    decoration: InputDecoration(labelText: labels[k]),
                  ),
                ),
              small,
              FilledButton(
                onPressed: loading ? null : load,
                child: Text(MaterialLocalizations.of(c).searchFieldLabel),
              ),
            ],
            if (onlyStars) ...[
              Section(c.l.favorite),
              for (final id in favorites)
                ListTile(
                  title: Text(id),
                  trailing: IconButton(
                    icon: const Icon(Icons.star),
                    onPressed: () => runAction(
                      c,
                      () => s.profile({'favorites': favorites..remove(id)}),
                    ),
                  ),
                  onTap: () {
                    final parts = id.split(' · ');
                    if (parts.length != 3) return;
                    fields['state']!.text = parts[0];
                    fields['district']!.text = parts[1];
                    fields['market']!.text = parts[2];
                    setState(() => filters = true);
                    load();
                  },
                ),
            ],
            if (loading)
              const DashboardSkeleton()
            else ...[
              if (failed || s.offline) ...[gap, Text(c.l.priceDown)],
              if (result != null) ...[
                Section(result!['source']),
                Text(
                  [
                    fromDisk || result!['cached'] == true
                        ? c.l.priceCache
                        : c.l.priceReported,
                    c.l.priceUnit,
                  ].join(' · '),
                ),
                gap,
                if (compare.isNotEmpty) ...[
                  Section(c.l.compare),
                  Sheet(
                    Bars([
                      for (final v in compare.values)
                        (
                          '${v['market']} · ${v['variety']} · ${c.date(v['day'])}',
                          v['modal'] as num,
                        ),
                    ]),
                  ),
                  gap,
                ],
                if (items.isEmpty) Text(c.l.noPrices),
                for (final r in items) priceCard(c, s, r, favorites),
                if (result!['more'] == true)
                  TextButton(
                    onPressed: () => load(page: result!['page'] + 1),
                    child: Text(c.l.nextPage),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget priceCard(BuildContext c, FarmState s, Json row, List<String> stars) {
    final id = marketId(row);
    final starred = stars.contains(id);
    final history = FarmState.rows(row['trend']);
    final key = quoteId(row);
    final selected = compare.containsKey(key);
    return Appear(
      key: ValueKey(key),
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Sheet(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${row['commodity']} · ${row['market']}',
                      style: Theme.of(c).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: c.l.favorite,
                    onPressed: s.saving
                        ? null
                        : () => runAction(
                            c,
                            () => s.profile({
                              'favorites': starred
                                  ? (List.of(stars)..remove(id))
                                  : [...stars, id],
                            }),
                          ),
                    icon: Icon(
                      starred ? Icons.star : Icons.star_border,
                      color: primary(c),
                    ),
                  ),
                ],
              ),
              Text(
                [
                  row['district'],
                  row['state'],
                  row['variety'],
                  row['grade'],
                ].where((v) => v != '').join(' · '),
              ),
              small,
              Text(
                '${c.l.modalPrice} · ${row['modal']} ${c.l.priceUnit}',
                style: Theme.of(c).textTheme.titleMedium
                    ?.copyWith(color: primary(c)),
              ),
              Text(
                '${c.l.minPrice} ${row['min']}  ·  ${c.l.maxPrice} ${row['max']}',
              ),
              small,
              Text(
                [
                  if (row['day'] != dayKey(DateTime.now())) c.l.priceOld,
                  c.date(row['day']),
                  c.l.checked,
                  c.date(row['checked'], time: true),
                ].join(' · '),
                style: Theme.of(c).textTheme.bodySmall,
              ),
              if (history.length > 1)
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text(c.l.modalPrice),
                  children: [
                    Bars([
                      for (final v in history)
                        (c.date(v['day']), v['modal'] as num),
                    ]),
                  ],
                ),
              FilterChip(
                selected: selected,
                label: Text(c.l.compare),
                onSelected: (v) => setState(() {
                  if (v) {
                    compare[key] = row;
                  } else {
                    compare.remove(key);
                  }
                }),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
