part of 'shop.dart';

class ProductDetails extends StatefulWidget {
  final Json product;
  const ProductDetails(this.product, {super.key});
  @override
  State<ProductDetails> createState() => _ProductDetailsState();
}

class _ProductDetailsState extends State<ProductDetails> {
  late Json v = widget.product;
  String get path => '/products/${v['_id']}';
  List<Json> reviews = [], related = [];
  bool loading = true, more = false;
  String? error;
  int active = 0;
  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    final api = context.read<FarmState>().api;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await Future.wait([
        api.call(path),
        api.call('$path/reviews'),
        api.call(
          shopPath({'category': v['category'], 'exclude': v['_id'], 'size': 6}),
        ),
      ]);
      if (!mounted) return;
      v = result[0];
      reviews = FarmState.rows(result[1]);
      more = reviews.length == 16;
      related = FarmState.rows(result[2]['items']);
    } catch (e) {
      if (mounted) error = e is ApiError ? e.message : context.l.generic;
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> manage() async {
    final edited = await open<bool>(context, ListingEditor(value: v));
    if (!mounted) return;
    if (edited == false) {
      Navigator.pop(context);
      return;
    }
    await refresh();
  }

  Future<void> review() async {
    int rating = 0;
    String comment = '';
    final data = await showDialog<Json>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) => AlertDialog(
          scrollable: true,
          title: Text(c.tr('Review this product', 'समीक्षा लिखें')),
          content: Column(
            children: [
              FittedBox(
                child: Row(
                  children: [
                    for (int i = 1; i <= 5; i++)
                      IconButton(
                        icon: Icon(
                          rating >= i ? Icons.star : Icons.star_border,
                        ),
                        onPressed: () => update(() => rating = i),
                      ),
                  ],
                ),
              ),
              TextField(
                maxLength: 500,
                maxLines: 3,
                onChanged: (v) => update(() => comment = v.trim()),
                decoration: InputDecoration(
                  hintText: c.tr('Share your experience', 'अपना अनुभव लिखें'),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: Text(c.l.cancel),
            ),
            FilledButton(
              onPressed: rating == 0 || comment.isEmpty
                  ? null
                  : () => Navigator.pop(c, {
                      'rating': rating,
                      'comment': comment,
                    }),
              child: Text(c.l.save),
            ),
          ],
        ),
      ),
    );
    if (data == null || !mounted) return;
    await context.read<FarmState>().api.call(
      '$path/reviews',
      method: 'PUT',
      body: data,
    );
    if (mounted) await refresh();
  }

  @override
  Widget build(BuildContext c) {
    final s = c.watch<FarmState>(), style = Theme.of(c).textTheme;
    bool contains(String key) => (s.user?[key] ?? []).contains(v['_id']);
    final wish = contains('wishlist'), cart = contains('cart');
    return Scaffold(
      appBar: AppBar(
        title: Text(categoryName(c, v['category'])),
        actions: [
          IconButton(
            tooltip: sectionName(c, 'wishlist'),
            icon: Icon(wish ? Icons.favorite : Icons.favorite_border),
            onPressed: () =>
                runAction(c, () => s.setProduct(v['_id'], 'wishlist', !wish)),
          ),
          if (v['mine'] == true)
            IconButton(
              tooltip: c.tr('Edit listing', 'उत्पाद बदलें'),
              onPressed: manage,
              icon: const Icon(Icons.edit_outlined),
            ),
        ],
      ),
      body: SafeArea(
        child: Frame(
          RefreshIndicator(
            onRefresh: refresh,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 32),
              children: [
                ClipRRect(
                  borderRadius: curve,
                  child: SizedBox(
                    height: 275,
                    child: PageView.builder(
                      onPageChanged: (i) => setState(() => active = i),
                      itemCount: v['images'],
                      itemBuilder: (_, i) => InteractiveViewer(
                        child: PrivateImage('$path/images/$i', large: true),
                      ),
                    ),
                  ),
                ),
                if (v['images'] > 1)
                  Center(child: Text('${active + 1} / ${v['images']}')),
                gap,
                Text(v['name'], style: style.headlineMedium),
                small,
                Wrap(
                  spacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      rupees(v['price']),
                      style: style.titleLarge!.copyWith(color: primary(c)),
                    ),
                    if (v['original'] != null) ...[
                      Text(
                        rupees(v['original']),
                        style: const TextStyle(
                          decoration: TextDecoration.lineThrough,
                        ),
                      ),
                      Chip(label: Text('−${v['discount']}%')),
                    ],
                    if (v['rating'] != null) Text(stars(v)),
                  ],
                ),
                Text(
                  [
                    if (v['brand'] != '') v['brand'],
                    v['condition'],
                    v['available']
                        ? c.tr('In stock', 'उपलब्ध')
                        : c.tr('Out of stock', 'अनुपलब्ध'),
                  ].join(' · '),
                ),
                gap,
                if (loading) const Center(child: SyncLeaf()),
                if (error != null)
                  ListTile(
                    title: Text(c.message(error!)),
                    trailing: TextButton(
                      onPressed: refresh,
                      child: Text(c.l.retry),
                    ),
                  ),
                Sheet(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Mark(Icons.storefront),
                        title: Text(v['seller']),
                        subtitle: Text(
                          [
                            v['location'],
                            v['contact'],
                            if (v['sellerRating'] != null)
                              '★ ${v['sellerRating'].toStringAsFixed(1)}',
                          ].join(' · '),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => open(c, Shop(section: 'all', seller: v)),
                      ),
                      if (v['point'] != null)
                        TextButton.icon(
                          onPressed: () => open(
                            c,
                            FarmMap(
                              initial: productPoint(v),
                              label: v['seller'],
                            ),
                          ),
                          icon: const Icon(Icons.map_outlined),
                          label: Text(c.tr('View on map', 'नक्शे पर देखें')),
                        ),
                      if (v['mine'] != true) ...[
                        ActionButton(
                          c.tr('Contact seller', 'विक्रेता से संपर्क करें'),
                          Icons.call_outlined,
                          () async {
                            if (!await launchUrl(
                              Uri(scheme: 'tel', path: v['contact']),
                            )) {
                              throw 'Cannot open reference.';
                            }
                          },
                        ),
                        small,
                        ActionButton(
                          cart
                              ? c.tr('Remove from cart', 'कार्ट से हटाएँ')
                              : c.tr('Add to cart', 'कार्ट में डालें'),
                          Icons.shopping_bag_outlined,
                          cart || v['available']
                              ? () => s.setProduct(v['_id'], 'cart', !cart)
                              : null,
                          outlined: true,
                        ),
                      ] else
                        ActionButton(
                          c.tr('Manage listing', 'उत्पाद प्रबंधन'),
                          Icons.edit_outlined,
                          manage,
                        ),
                    ],
                  ),
                ),
                Section(c.tr('Product details', 'उत्पाद विवरण')),
                Text(v['description']),
                for (final (key, title) in [
                  ('specifications', c.tr('Specifications', 'विशेषताएँ')),
                  ('delivery', c.tr('Delivery or pickup', 'डिलीवरी')),
                ])
                  if ((v[key] ?? '').isNotEmpty) ...[
                    small,
                    Text(title, style: style.titleMedium),
                    Text(v[key]),
                  ],
                Wrap(
                  spacing: 6,
                  children: [
                    for (final crop in v['crops'])
                      Chip(label: Text(c.crop(crop))),
                  ],
                ),
                Section(c.tr('Reviews', 'समीक्षाएँ')),
                if (!loading && reviews.isEmpty && error == null)
                  Text(c.tr('No reviews yet.', 'अभी कोई समीक्षा नहीं।')),
                for (final r in reviews)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('★ ${r['rating']} · ${c.date(r['createdAt'])}'),
                    subtitle: Text(r['comment']),
                  ),
                if (more)
                  ActionButton(
                    c.tr('More reviews', 'और समीक्षाएँ'),
                    Icons.expand_more,
                    () async {
                      final moreRows = FarmState.rows(
                        await s.api.call(
                          '$path/reviews?page=${reviews.length ~/ 16 + 1}',
                        ),
                      );
                      if (mounted) {
                        setState(() {
                          reviews.addAll(moreRows);
                          more = moreRows.length == 16;
                        });
                      }
                    },
                    outlined: true,
                  ),
                if (v['mine'] != true)
                  TextButton(
                    onPressed: () => runAction(c, review),
                    child: Text(c.tr('Write a review', 'समीक्षा लिखें')),
                  ),
                if (related.isNotEmpty)
                  Section(c.tr('Related products', 'मिलते-जुलते उत्पाद')),
                for (final p in related)
                  ListTile(
                    leading: SizedBox.square(
                      dimension: 52,
                      child: PrivateImage(
                        '/products/${p['_id']}/images/0?thumbnail=1',
                      ),
                    ),
                    title: Text(p['name']),
                    subtitle: Text(rupees(p['price'])),
                    onTap: () => open(c, ProductDetails(p)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ListingEditor extends StatefulWidget {
  final Json? value;
  const ListingEditor({super.key, this.value});
  @override
  State<ListingEditor> createState() => _ListingEditorState();
}

class _ListingEditorState extends State<ListingEditor> {
  final form = GlobalKey<FormState>();
  late final data = <String, dynamic>{
    for (final key in [
      'name',
      'price',
      'original',
      'brand',
      'category',
      'condition',
      'available',
      'description',
      'delivery',
      'seller',
      'contact',
      'location',
      'specifications',
      'point',
    ])
      key: widget.value?[key],
    'crops': (widget.value?['crops'] ?? []).join(', '),
    'category': widget.value?['category'] ?? categories.keys.first,
    'condition': widget.value?['condition'] ?? 'New',
    'available': widget.value?['available'] ?? true,
  };
  XFile? file;
  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    final api = context.read<FarmState>().api;
    final id = widget.value?['_id'];
    final value = {
      ...data,
      'price': double.tryParse('${data['price']}'),
      'original': double.tryParse('${data['original']}'),
      'crops': data['crops']
          .split(',')
          .map((v) => v.trim())
          .where((v) => v.isNotEmpty)
          .toList(),
    };
    value.removeWhere((_, v) => v == null);
    if (value['original'] != null && value['original'] <= value['price']) {
      throw context.tr(
        'Original price must exceed the sale price.',
        'मूल कीमत अधिक होनी चाहिए।',
      );
    }
    if (id == null) {
      if (file == null) {
        throw context.tr(
          'Add a product photograph.',
          'उत्पाद की फ़ोटो जोड़ें।',
        );
      }
      await api.call(
        '/products',
        body: {'listing': jsonEncode(value)},
        photo: file,
      );
    } else {
      await api.call('/products/$id', method: 'PUT', body: value);
      if (file != null) await api.call('/products/$id/images', photo: file);
    }
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext c) {
    Widget field(
      String key,
      String title, {
      int lines = 1,
      bool optional = false,
      bool number = false,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        initialValue: data[key]?.toString(),
        maxLines: lines,
        maxLength:
            const {
              'name': 120,
              'description': 1800,
              'location': 180,
              'seller': 100,
              'contact': 16,
              'specifications': 800,
              'delivery': 300,
            }[key] ??
            80,
        keyboardType: number
            ? const TextInputType.numberWithOptions(decimal: true)
            : key == 'contact'
            ? TextInputType.phone
            : null,
        decoration: InputDecoration(labelText: title, counterText: ''),
        onChanged: (v) => data[key] = v.trim(),
        validator: (input) {
          final v = input?.trim() ?? '';
          if (optional && v.isEmpty) return null;
          if (key == 'contact' && !RegExp(r'^\+?[0-9]{7,15}$').hasMatch(v)) {
            return c.tr('Use 7–15 digits', '7–15 अंक लिखें');
          }
          if (v.isEmpty ||
              number &&
                  ((double.tryParse(v) ?? 0) <= 0 ||
                      !double.parse(v).isFinite)) {
            return c.tr('Check this field', 'जानकारी जाँचें');
          }
          return null;
        },
      ),
    );
    final initial = data['point'] == null ? null : productPoint(data);
    return Scaffold(
      appBar: AppBar(title: Text(c.tr('Product listing', 'उत्पाद विवरण'))),
      body: SafeArea(
        child: Frame(
          Form(
            key: form,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    c.tr(
                      'Other members can see this information, including your business phone and location.',
                      'दूसरे सदस्य व्यापार का नंबर और स्थान सहित यह जानकारी देख सकेंगे।',
                    ),
                  ),
                  gap,
                  if ((widget.value?['images'] ?? 0) < 5)
                    ActionButton(
                      file?.name ?? c.tr('Add product photo', 'फ़ोटो जोड़ें'),
                      Icons.add_photo_alternate_outlined,
                      () async {
                        final picked = await ImagePicker().pickImage(
                          source: ImageSource.gallery,
                          maxWidth: 1400,
                          maxHeight: 1400,
                          imageQuality: 89,
                        );
                        if (mounted && picked != null) {
                          setState(() => file = picked);
                        }
                      },
                      outlined: true,
                    ),
                  gap,
                  field('name', c.tr('Product name', 'उत्पाद का नाम')),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: data['category'],
                    items: [
                      for (final key in categories.keys)
                        DropdownMenuItem(
                          value: key,
                          child: Text(categoryName(c, key)),
                        ),
                    ],
                    onChanged: (v) => data['category'] = v,
                  ),
                  gap,
                  field(
                    'brand',
                    c.tr('Brand (optional)', 'ब्रांड (वैकल्पिक)'),
                    optional: true,
                  ),
                  field('price', c.tr('Price ₹', 'कीमत ₹'), number: true),
                  field(
                    'original',
                    c.tr(
                      'Original price ₹ (optional)',
                      'मूल कीमत ₹ (वैकल्पिक)',
                    ),
                    optional: true,
                    number: true,
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final condition in ['New', 'Used'])
                        ChoiceChip(
                          label: Text(condition),
                          selected: data['condition'] == condition,
                          onSelected: (_) =>
                              setState(() => data['condition'] = condition),
                        ),
                    ],
                  ),
                  SwitchListTile(
                    title: Text(c.tr('In stock', 'उपलब्ध')),
                    value: data['available'],
                    onChanged: (v) => setState(() => data['available'] = v),
                  ),
                  field('description', c.tr('Description', 'विवरण'), lines: 3),
                  field(
                    'specifications',
                    c.tr('Specifications (optional)', 'विशेषताएँ (वैकल्पिक)'),
                    optional: true,
                    lines: 2,
                  ),
                  field(
                    'crops',
                    c.tr(
                      'Crops separated by commas',
                      'फ़सलें अल्पविराम से अलग करें',
                    ),
                    optional: true,
                  ),
                  field(
                    'delivery',
                    c.tr('Delivery or pickup (optional)', 'डिलीवरी (वैकल्पिक)'),
                    optional: true,
                  ),
                  field('seller', c.tr('Seller or shop name', 'दुकान का नाम')),
                  field('contact', c.tr('Business phone', 'व्यापार का नंबर')),
                  field('location', c.tr('Shop address', 'दुकान का पता')),
                  ListTile(
                    leading: const Icon(Icons.map_outlined),
                    title: Text(
                      initial ?? c.tr('Add a map pin', 'नक्शे पर पिन लगाएँ'),
                    ),
                    trailing: initial == null
                        ? null
                        : IconButton(
                            onPressed: () =>
                                setState(() => data['point'] = null),
                            icon: const Icon(Icons.close),
                          ),
                    onTap: () async {
                      final p = coordinates(
                        await open<String>(
                          c,
                          FarmMap(picker: true, initial: initial),
                        ),
                      );
                      if (mounted && p != null) {
                        setState(
                          () => data['point'] = [p.longitude, p.latitude],
                        );
                      }
                    },
                  ),
                  gap,
                  ActionButton(
                    widget.value == null
                        ? c.tr('Publish product', 'प्रकाशित करें')
                        : c.l.save,
                    Icons.check,
                    save,
                  ),
                  if (widget.value != null)
                    TextButton(
                      onPressed: () => runAction(c, () async {
                        final api = c.read<FarmState>().api;
                        if (!await confirm(
                          c,
                          c.l.remove,
                          widget.value!['name'],
                        )) {
                          return;
                        }
                        await api.call(
                          '/products/${widget.value!['_id']}',
                          method: 'DELETE',
                        );
                        if (c.mounted) Navigator.pop(c, false);
                      }),
                      child: Text(c.l.remove),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
