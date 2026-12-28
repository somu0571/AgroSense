import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import 'data.dart';
import 'media.dart';
import 'settings.dart';
import 'farm_map.dart';
import 'markets.dart';
import 'ui.dart';
part 'product.dart';

const categories = {
  'Vegetables': Icons.grass_outlined,
  'Fruits': Icons.apple_outlined,
  'Grains and cereals': Icons.grain,
  'Seeds': Icons.grass_rounded,
  'Fertilizers': Icons.compost_rounded,
  'Pesticides': Icons.bug_report_outlined,
  'Farming equipment': Icons.agriculture_outlined,
  'Irrigation systems': Icons.water_drop_outlined,
  'Organic products': Icons.eco_outlined,
  'Tools and machinery': Icons.handyman_outlined,
  'Plant protection': Icons.shield_outlined,
  'Other agricultural products': Icons.more_horiz,
};
String categoryName(BuildContext c, String key) => c.hindi
    ? const {
            'Vegetables': 'सब्ज़ियाँ',
            'Fruits': 'फल',
            'Grains and cereals': 'अनाज',
            'Other agricultural products': 'अन्य कृषि उत्पाद',
            'Seeds': 'बीज',
            'Fertilizers': 'खाद',
            'Pesticides': 'कीटनाशक',
            'Farming equipment': 'कृषि उपकरण',
            'Irrigation systems': 'सिंचाई',
            'Organic products': 'जैविक उत्पाद',
            'Tools and machinery': 'औज़ार और मशीनें',
            'Plant protection': 'पौध सुरक्षा',
          }[key] ??
          key
    : key;
String sectionName(BuildContext c, String key) => switch (key) {
  'featured' => c.tr('Featured products', 'चुनिंदा उत्पाद'),
  'popular' => c.tr('Popular products', 'लोकप्रिय उत्पाद'),
  'recommended' => c.tr('Recommended for you', 'आपके लिए'),
  'deals' => c.tr('Best deals', 'बढ़िया ऑफ़र'),
  'new' => c.tr('Recently added', 'नए उत्पाद'),
  'near' => c.tr('Products near you', 'आस-पास के उत्पाद'),
  'wishlist' => c.tr('Wishlist', 'पसंदीदा'),
  'cart' => c.tr('Cart', 'कार्ट'),
  'mine' => c.tr('My listings', 'मेरे उत्पाद'),
  _ => c.tr('Marketplace', 'बाज़ार'),
};
String rupees(num price) => '₹${price.toStringAsFixed(price % 1 == 0 ? 0 : 2)}';
const units = {
  'kg': 'किग्रा',
  'g': 'ग्राम',
  'tonne': 'टन',
  'litre': 'लीटर',
  'piece': 'नग',
  'pack': 'पैक',
  'bag': 'बोरी',
};
String stock(BuildContext c, Json item) {
  if (item['available'] != true) return c.tr('Out of stock', 'अनुपलब्ध');
  final unit = item['unit'] ?? 'piece';
  final quantity = item['quantity'];
  return [
    if (quantity != null) '$quantity ${c.hindi ? units[unit] ?? unit : unit}',
    c.tr('In stock', 'उपलब्ध'),
  ].join(' · ');
}

String productPoint(Json v) =>
    '${v['point'][1].toStringAsFixed(6)}, ${v['point'][0].toStringAsFixed(6)}';
String stars(Json row) =>
    '★ ${(row['rating'] as num).toStringAsFixed(1)} (${row['reviews']})';
String shopPath(Json params) =>
    '/products?${Uri(queryParameters: {for (final e in params.entries)
      if (e.value != null && e.value.toString().trim().isNotEmpty) e.key: e.value.toString().trim()}).query}';

class Highlights extends StatefulWidget {
  const Highlights({super.key});
  @override
  State<Highlights> createState() => _HighlightsState();
}

class _HighlightsState extends State<Highlights> {
  late final future = context.read<FarmState>().api.call(
    '/products?section=featured&size=4',
  );
  @override
  Widget build(BuildContext c) => FutureBuilder<dynamic>(
    future: future,
    builder: (c, s) {
      final items = s.data is Json ? FarmState.rows(s.data['items']) : <Json>[];
      if (items.isEmpty) return const SizedBox.shrink();
      return Column(
        children: [
          Section(
            sectionName(c, 'featured'),
            action: sectionName(c, 'all'),
            onTap: () => open(c, const Shop()),
          ),
          SizedBox(
            height: 98,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: items.length,
              separatorBuilder: (_, _) => wide,
              itemBuilder: (c, i) {
                final v = items[i];
                return SizedBox(
                  width: 243,
                  child: Sheet(
                    Row(
                      children: [
                        ClipRRect(
                          borderRadius: curve,
                          child: SizedBox.square(
                            dimension: 72,
                            child: PrivateImage(
                              '/products/${v['_id']}/images/0?thumbnail=1',
                            ),
                          ),
                        ),
                        wide,
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                v['name'],
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                rupees(v['price']),
                                style: Theme.of(c).textTheme.titleMedium,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    padding: 10,
                    onTap: () => open(c, ProductDetails(v)),
                  ),
                );
              },
            ),
          ),
        ],
      );
    },
  );
}

class Shop extends StatefulWidget {
  final String section;
  final Json? seller;
  const Shop({super.key, this.section = 'featured', this.seller});
  @override
  State<Shop> createState() => _ShopState();
}

class _ShopState extends State<Shop> {
  final query = TextEditingController(),
      scroll = ScrollController(),
      focus = FocusNode();
  final items = <Json>[];
  late String section = widget.section;
  final filters = <String, String>{};
  String? category, error;
  bool loading = false, more = true;
  int epoch = 0, page = 0;
  Timer? debounce;
  bool get special =>
      ['cart', 'wishlist', 'mine'].contains(widget.section) ||
      widget.seller != null;
  @override
  void initState() {
    super.initState();
    focus.addListener(changed);
    scroll.addListener(() {
      if (scroll.position.extentAfter < 320 &&
          more &&
          !loading &&
          error == null) {
        load(append: true);
      }
    });
    load();
  }

  void changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    debounce?.cancel();
    scroll.dispose();
    query.dispose();
    focus.dispose();
    super.dispose();
  }

  Future<void> load({bool append = false}) async {
    debounce?.cancel();
    final s = context.read<FarmState>();
    final id = ++epoch;
    loading = true;
    if (!append) {
      items.clear();
      page = 0;
      if (scroll.hasClients) scroll.jumpTo(0);
    }
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final coords = coordinates(s.farm?['location']);
      final Json result = await s.api.call(
        shopPath({
          'section': section,
          'sellerId': widget.seller?['sellerId'],
          'q': query.text,
          'category': category,
          'page': page + 1,
          ...filters,
          if (section == 'near' &&
              filters['location'] == null &&
              coords != null) ...{
            'lat': coords.latitude,
            'lon': coords.longitude,
          },
        }),
      );
      if (!mounted || id != epoch) return;
      final ids = items.map((p) => p['_id']).toSet();
      items.addAll(
        FarmState.rows(result['items']).where((p) => ids.add(p['_id'])),
      );
      more = result['more'] == true;
      page++;
    } catch (e) {
      if (mounted && id == epoch) {
        error = e is ApiError ? e.message : context.l.generic;
      }
    } finally {
      if (mounted && id == epoch) setState(() => loading = false);
    }
  }

  void search(String text) {
    focus.unfocus();
    query.text = text;
    if (text.trim().isNotEmpty) {
      unawaited(context.read<FarmState>().rememberSearch('shop', text));
    }
    load();
  }

  Future<void> filter() async {
    final next = await showModalBottomSheet<Map<String, String>>(
      context: context,
      isScrollControlled: true,
      builder: (c) => _Filters(filters),
    );
    if (next != null && mounted) {
      filters
        ..clear()
        ..addAll(next);
      load();
    }
  }

  Future<void> visit(Widget child) async {
    focus.unfocus();
    final result = await open(context, child);
    if (!mounted) return;
    if (child is ListingEditor && result == true) {
      query.clear();
      filters.clear();
      category = null;
      section = special ? 'mine' : 'new';
    }
    await load();
  }

  @override
  Widget build(BuildContext c) {
    final s = c.watch<FarmState>();
    final width = MediaQuery.sizeOf(c).width;
    final suggestions =
        {
              ...?s.recent['shop'],
              ...categories.keys,
              for (final row in items) ...[
                row['name'] as String,
                row['seller'] as String,
              ],
            }
            .where(
              (v) => v.toLowerCase().contains(query.text.trim().toLowerCase()),
            )
            .take(4);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.seller?['seller'] ?? sectionName(c, special ? section : 'all'),
          style: width < 365 ? Theme.of(c).textTheme.titleMedium : null,
        ),
        actions: [
          if (!special) ...[
            IconButton(
              tooltip: c.l.notifications,
              onPressed: () => open(c, const Inbox()),
              icon: Badge(
                isLabelVisible: s.unread > 0,
                child: const Icon(Icons.notifications_none),
              ),
            ),
            IconButton(
              tooltip: sectionName(c, 'cart'),
              onPressed: () => visit(const Shop(section: 'cart')),
              icon: Badge(
                isLabelVisible: (s.user?['cart'] ?? []).isNotEmpty,
                child: const Icon(Icons.shopping_bag_outlined),
              ),
            ),
            PopupMenuButton<String>(
              onSelected: (key) => visit(
                key == 'prices'
                    ? const MarketsPage()
                    : key == 'add'
                    ? const ListingEditor()
                    : Shop(section: key),
              ),
              itemBuilder: (c) => [
                for (final key in ['wishlist', 'mine'])
                  PopupMenuItem(value: key, child: Text(sectionName(c, key))),
                PopupMenuItem(
                  value: 'add',
                  child: Text(c.tr('Sell a product', 'उत्पाद बेचें')),
                ),
                PopupMenuItem(value: 'prices', child: Text(c.l.marketTitle)),
              ],
            ),
          ] else if (section == 'mine')
            IconButton(
              onPressed: () => visit(const ListingEditor()),
              icon: const Icon(Icons.add),
            ),
        ],
      ),
      body: SafeArea(
        child: Frame(
          RefreshIndicator(
            onRefresh: load,
            child: CustomScrollView(
              controller: scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  sliver: SliverList.list(
                    children: [
                      if (widget.seller != null) ...[
                        Text(widget.seller!['location']),
                        Text(widget.seller!['contact']),
                        if (widget.seller!['sellerRating'] != null)
                          Text(
                            '★ ${widget.seller!['sellerRating'].toStringAsFixed(1)}',
                          ),
                        gap,
                      ],
                      if (section == 'cart') ...[
                        Text(
                          c.tr(
                            'Confirm price and arrange pickup or delivery directly with each seller.',
                            'कीमत और डिलीवरी की पुष्टि सीधे विक्रेता से करें।',
                          ),
                        ),
                        gap,
                      ],
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              focusNode: focus,
                              controller: query,
                              textInputAction: TextInputAction.search,
                              onSubmitted: search,
                              onChanged: (_) {
                                debounce?.cancel();
                                debounce = Timer(
                                  const Duration(milliseconds: 420),
                                  load,
                                );
                                changed();
                              },
                              decoration: InputDecoration(
                                hintText: c.tr(
                                  'Products, brands, sellers',
                                  'उत्पाद या विक्रेता',
                                ),
                                prefixIcon: const Icon(Icons.search),
                                suffixIcon: query.text.isEmpty
                                    ? null
                                    : IconButton(
                                        onPressed: () => search(''),
                                        icon: const Icon(Icons.close),
                                      ),
                              ),
                            ),
                          ),
                          small,
                          IconButton.filledTonal(
                            tooltip: c.tr('Filter and sort', 'फ़िल्टर और क्रम'),
                            onPressed: filter,
                            icon: Badge(
                              isLabelVisible: filters.isNotEmpty,
                              child: const Icon(Icons.tune),
                            ),
                          ),
                        ],
                      ),
                      if (focus.hasFocus)
                        for (final v in suggestions)
                          ListTile(
                            dense: true,
                            leading: Icon(
                              (s.recent['shop'] ?? []).contains(v)
                                  ? Icons.history
                                  : Icons.search,
                            ),
                            title: Text(
                              v,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () => search(v),
                          ),
                      Row(
                        children: [
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                onPressed: filter,
                                icon: const Icon(
                                  Icons.location_on_outlined,
                                  size: 18,
                                ),
                                label: Text(
                                  filters['location'] ??
                                      (section == 'near' &&
                                              s.user?['region'] != null
                                          ? s.user!['region']
                                          : c.tr('All locations', 'सभी स्थान')),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ),
                          if (!special)
                            Flexible(
                              child: FilledButton.tonalIcon(
                                style: FilledButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                ),
                                onPressed: () => visit(const ListingEditor()),
                                icon: const Icon(Icons.add, size: 18),
                                label: Text(
                                  c.tr('Sell product', 'उत्पाद बेचें'),
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (!special) ...[
                        SizedBox(
                          height: 96,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            children: [
                              for (final e in categories.entries)
                                Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: InkWell(
                                    onTap: () {
                                      category = category == e.key
                                          ? null
                                          : e.key;
                                      load();
                                    },
                                    child: AnimatedContainer(
                                      duration: motion(c, 180),
                                      width: 96,
                                      padding: const EdgeInsets.all(7),
                                      decoration: BoxDecoration(
                                        color: category == e.key
                                            ? forest
                                            : Theme.of(c).colorScheme.surface,
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Icon(
                                            e.value,
                                            size: 27,
                                            color: category == e.key
                                                ? lime
                                                : primary(c),
                                          ),
                                          small,
                                          Flexible(
                                            child: Text(
                                              categoryName(c, e.key),
                                              textAlign: TextAlign.center,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: category == e.key
                                                    ? Colors.white
                                                    : null,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        small,
                        SizedBox(
                          height: 50,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            children: [
                              for (final key in [
                                'featured',
                                'popular',
                                'recommended',
                                'new',
                                'deals',
                                'near',
                              ])
                                Padding(
                                  padding: const EdgeInsets.only(right: 7),
                                  child: ChoiceChip(
                                    label: Text(sectionName(c, key)),
                                    selected: section == key,
                                    onSelected: (_) {
                                      section = key;
                                      load();
                                    },
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (items.isNotEmpty || loading)
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    sliver: SliverGrid.builder(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: width < 300 ? 1 : 2,
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 12,
                        mainAxisExtent:
                            166 + MediaQuery.textScalerOf(c).scale(190),
                      ),
                      itemCount: items.length + (loading ? 2 : 0),
                      itemBuilder: (c, i) {
                        if (i == items.length - 1 &&
                            more &&
                            !loading &&
                            error == null) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted && more && !loading && error == null) {
                              load(append: true);
                            }
                          });
                        }
                        if (i >= items.length) {
                          return const Sheet(
                            Center(child: DashboardSkeleton(compact: true)),
                            padding: 8,
                          );
                        }
                        final row = items[i];
                        return _ProductCard(
                          row,
                          onOpen: () => visit(ProductDetails(row)),
                          changed: () => special ? load() : null,
                        );
                      },
                    ),
                  ),
                if (error != null || (!loading && items.isEmpty))
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Sheet(
                        Column(
                          children: [
                            Mark(
                              error != null
                                  ? Icons.cloud_off_outlined
                                  : Icons.storefront_outlined,
                            ),
                            small,
                            Text(
                              error != null
                                  ? c.message(error!)
                                  : c.tr(
                                      'No products here yet',
                                      'अभी कोई उत्पाद नहीं है',
                                    ),
                              textAlign: TextAlign.center,
                              style: Theme.of(c).textTheme.titleMedium,
                            ),
                            small,
                            if (error != null)
                              TextButton(
                                onPressed: load,
                                child: Text(c.l.retry),
                              )
                            else ...[
                              if (section == 'near')
                                TextButton(
                                  onPressed: filter,
                                  child: Text(
                                    c.tr(
                                      'Select a town or region',
                                      'शहर या क्षेत्र चुनें',
                                    ),
                                  ),
                                ),
                              if (query.text.isNotEmpty ||
                                  filters.isNotEmpty ||
                                  category != null)
                                TextButton(
                                  onPressed: () {
                                    filters.clear();
                                    category = null;
                                    search('');
                                  },
                                  child: Text(
                                    c.tr('Clear filters', 'फ़िल्टर हटाएँ'),
                                  ),
                                ),
                              if (!special || section == 'mine')
                                FilledButton.icon(
                                  onPressed: () => visit(const ListingEditor()),
                                  icon: const Icon(Icons.add),
                                  label: Text(
                                    c.tr('List a product', 'उत्पाद जोड़ें'),
                                  ),
                                ),
                              if (!special)
                                TextButton(
                                  onPressed: () => open(c, const MarketsPage()),
                                  child: Text(c.l.marketTitle),
                                ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                const SliverToBoxAdapter(child: gap),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProductCard extends StatelessWidget {
  final Json row;
  final VoidCallback onOpen, changed;
  const _ProductCard(this.row, {required this.onOpen, required this.changed});
  @override
  Widget build(BuildContext c) {
    final s = c.watch<FarmState>(), v = row, id = v['_id'];
    final wished = (s.user?['wishlist'] ?? []).contains(id);
    final style = Theme.of(c).textTheme;
    Widget line(String text) => Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style.bodySmall,
    );
    return Sheet(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 132,
            child: Stack(
              fit: StackFit.expand,
              children: [
                PrivateImage('/products/$id/images/0?thumbnail=1'),
                Positioned(
                  right: 4,
                  top: 4,
                  child: IconButton.filledTonal(
                    tooltip: sectionName(c, 'wishlist'),
                    onPressed: () => runAction(c, () async {
                      await s.setProduct(id, 'wishlist', !wished);
                      if (c.mounted) changed();
                    }),
                    icon: Icon(
                      wished ? Icons.favorite : Icons.favorite_border,
                      size: 19,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 9, 10, 7),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  line(categoryName(c, v['category'])),
                  Text(
                    v['name'],
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: style.titleSmall,
                  ),
                  const Spacer(),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      children: [
                        Text(rupees(v['price']), style: style.titleMedium),
                        if (v['original'] != null) ...[
                          const SizedBox(width: 5),
                          Text(
                            rupees(v['original']),
                            style: const TextStyle(
                              decoration: TextDecoration.lineThrough,
                              fontSize: 12,
                            ),
                          ),
                          Text(
                            ' −${v['discount']}%',
                            style: TextStyle(color: primary(c), fontSize: 12),
                          ),
                        ],
                      ],
                    ),
                  ),
                  line(v['seller']),
                  line(v['location']),
                  if (v['rating'] != null) line(stars(v)),
                  line(stock(c, v)),
                  const Spacer(),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          c.tr('View details', 'विवरण देखें'),
                          style: style.labelMedium!.copyWith(color: primary(c)),
                        ),
                      ),
                      Icon(
                        Icons.arrow_forward_rounded,
                        size: 16,
                        color: primary(c),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      padding: 0,
      onTap: onOpen,
    );
  }
}

class _Filters extends StatefulWidget {
  final Map<String, String> current;
  const _Filters(this.current);
  @override
  State<_Filters> createState() => _FiltersState();
}

class _FiltersState extends State<_Filters> {
  late final values = {...widget.current};
  @override
  Widget build(BuildContext c) {
    Widget choice(String key, String title, Map<String, String> options) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            small,
            Text(title, style: Theme.of(c).textTheme.titleMedium),
            Wrap(
              spacing: 7,
              children: [
                for (final e in options.entries)
                  ChoiceChip(
                    label: Text(e.value),
                    selected: values[key] == e.key,
                    onSelected: (on) => setState(() {
                      if (on) {
                        values[key] = e.key;
                      } else {
                        values.remove(key);
                      }
                    }),
                  ),
              ],
            ),
          ],
        );
    Widget input(String key, String label, {bool number = false}) =>
        TextFormField(
          initialValue: values[key],
          maxLength: number ? 12 : 120,
          keyboardType: number
              ? const TextInputType.numberWithOptions(decimal: true)
              : null,
          decoration: InputDecoration(labelText: label, counterText: ''),
          onChanged: (v) => values[key] = v.trim(),
        );
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          18,
          0,
          18,
          MediaQuery.viewInsetsOf(c).bottom + 20,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    c.tr('Filter and sort', 'फ़िल्टर और क्रम'),
                    style: Theme.of(c).textTheme.titleLarge,
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(c, <String, String>{}),
                  child: Text(c.tr('Reset', 'रीसेट')),
                ),
              ],
            ),
            gap,
            input('location', c.l.location),
            small,
            Row(
              children: [
                Expanded(
                  child: input('min', c.tr('Min ₹', 'न्यूनतम ₹'), number: true),
                ),
                wide,
                Expanded(
                  child: input('max', c.tr('Max ₹', 'अधिकतम ₹'), number: true),
                ),
              ],
            ),
            choice('sort', c.tr('Sort by', 'क्रम'), {
              'low': c.tr('Price ↑', 'कीमत ↑'),
              'high': c.tr('Price ↓', 'कीमत ↓'),
              'popular': c.tr('Most popular', 'लोकप्रिय'),
              'new': c.tr('Newest first', 'नए पहले'),
              'rating': c.tr('Highest rated', 'ऊँची रेटिंग'),
            }),
            choice('rating', c.tr('Minimum rating', 'न्यूनतम रेटिंग'), {
              for (final i in [1, 2, 3, 4, 5]) '$i': '$i ★',
            }),
            choice('condition', c.tr('Condition', 'स्थिति'), {
              'New': c.tr('New', 'नया'),
              'Used': c.tr('Used', 'पुराना'),
            }),
            choice('available', c.tr('Availability', 'उपलब्धता'), {
              'true': c.tr('In stock', 'उपलब्ध'),
              'false': c.tr('Out of stock', 'अनुपलब्ध'),
            }),
            gap,
            ActionButton(
              c.tr('Show products', 'उत्पाद देखें'),
              Icons.check,
              () async {
                values.removeWhere((_, v) => v.isEmpty);
                for (final k in ['min', 'max']) {
                  if (values[k] != null &&
                      (double.tryParse(values[k]!) ?? -1) < 0) {
                    throw c.tr('Check the price range.', 'कीमत जाँचें।');
                  }
                }
                if (double.parse(values['min'] ?? '0') >
                    double.parse(values['max'] ?? '1e9')) {
                  throw c.tr('Check the price range.', 'कीमत जाँचें।');
                }
                Navigator.pop(c, values);
              },
            ),
          ],
        ),
      ),
    );
  }
}
