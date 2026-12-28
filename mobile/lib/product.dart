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
                    stock(c, v),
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
  final ImagePicker? picker;
  const ListingEditor({super.key, this.value, this.picker});
  @override
  State<ListingEditor> createState() => _ListingEditorState();
}

class _ListingEditorState extends State<ListingEditor> {
  final form = GlobalKey<FormState>();
  final photoField = GlobalKey<FormFieldState<List<ProductPhoto>>>();
  final pages = PageController();
  final moreDetails = ExpansibleController();
  late final address = TextEditingController(text: widget.value?['location']);
  late final data = <String, dynamic>{
    for (final key in [
      'name',
      'price',
      'quantity',
      'original',
      'brand',
      'description',
      'delivery',
      'contact',
      'location',
      'specifications',
      'point',
    ])
      key: widget.value?[key],
    'seller':
        widget.value?['seller'] ?? context.read<FarmState>().user?['name'],
    'crops': (widget.value?['crops'] as List? ?? []).join(', '),
    'category': widget.value?['category'],
    'condition': widget.value?['condition'] ?? 'New',
    'available': widget.value?['available'] ?? true,
    'unit': widget.value?['unit'] ?? 'piece',
  };
  final photos = <ProductPhoto>[];
  final clientId = submissionId();
  bool saving = false, picking = false;
  int active = 0;
  String? error;
  bool get creating => widget.value == null;
  int get existing => widget.value?['images'] ?? 0;

  @override
  void dispose() {
    pages.dispose();
    moreDetails.dispose();
    address.dispose();
    super.dispose();
  }

  List<String> crops(String text) =>
      text.split(',').map((v) => v.trim()).where((v) => v.isNotEmpty).toList();

  Future<void> save() async {
    if (saving || picking) return;
    final invalid = form.currentState!.validateGranularly();
    if (invalid.isNotEmpty) {
      if (invalid.any(
        (field) => const [
          ValueKey('original'),
          ValueKey('crops'),
        ].contains(field.widget.key),
      )) {
        moreDetails.expand();
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted) return;
      }
      await Scrollable.ensureVisible(
        invalid.first.context,
        alignment: .16,
        duration: motion(context),
      );
      return;
    }
    final api = context.read<FarmState>().api;
    final id = widget.value?['_id'];
    final value = <String, dynamic>{
      ...data,
      if (creating) 'clientId': clientId,
      'price': double.parse('${data['price']}'),
      'quantity': double.parse('${data['quantity']}'),
      'original': double.tryParse('${data['original']}'),
      'location': address.text.trim(),
      'crops': crops(data['crops'] as String),
    }..removeWhere((_, v) => v == null);
    setState(() {
      saving = true;
      error = null;
    });
    try {
      if (creating) {
        final result = await api.call('/products', body: value, photos: photos);
        if (!mounted) return;
        if (result is! Json ||
            result['_id'] == null ||
            result['mine'] != true) {
          throw ApiError('Unexpected server response.', 502);
        }
        setState(() => saving = false);
        await showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
            scrollable: true,
            icon: Icon(Icons.check_circle, color: primary(c), size: 56),
            title: Text(c.tr('Product published', 'उत्पाद प्रकाशित हुआ')),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ClipRRect(
                  borderRadius: curve,
                  child: Image.memory(
                    photos.first.bytes,
                    height: 128,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    cacheWidth: 512,
                  ),
                ),
                gap,
                Text(result['name'], style: Theme.of(c).textTheme.titleMedium),
                Text(
                  '${rupees(result['price'])} · ${result['location']}',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(c),
                child: Text(c.tr('See listing', 'उत्पाद देखें')),
              ),
            ],
          ),
        );
      } else {
        await api.call('/products/$id', method: 'PUT', body: value);
        if (photos.isNotEmpty) {
          await api.call('/products/$id/images', photos: photos);
        }
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is ApiError
              ? context.message(e.message)
              : context.l.generic,
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> pick({bool replace = false}) async {
    if (picking || saving) return;
    final limit = replace || !creating ? 1 : 5 - photos.length;
    setState(() => picking = true);
    try {
      final files = await (widget.picker ?? ImagePicker()).pickMultiImage(
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 86,
        limit: limit,
        requestFullMetadata: false,
      );
      if (!mounted || files.isEmpty) return;
      if (files.length > limit) {
        throw context.tr(
          'Select up to $limit photos.',
          'अधिकतम $limit फ़ोटो चुनें।',
        );
      }
      final selected = <ProductPhoto>[];
      for (final file in files) {
        selected.add(await ProductPhoto.read(file));
      }
      if (!mounted) return;
      setState(() {
        if (replace) {
          photos[active] = selected.single;
        } else {
          active = photos.length;
          photos.addAll(selected);
        }
        photoField.currentState!.didChange(photos);
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && pages.hasClients) pages.jumpToPage(active);
      });
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  void removePhoto() {
    setState(() {
      photos.removeAt(active);
      if (active > 0 && active == photos.length) active--;
      photoField.currentState!.didChange(photos);
    });
  }

  Widget photoCard(BuildContext c) => FormField<List<ProductPhoto>>(
    key: photoField,
    validator: (_) => creating && photos.isEmpty
        ? c.tr('Add a product photograph.', 'उत्पाद की फ़ोटो जोड़ें।')
        : null,
    builder: (field) => Sheet(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  c.tr('Product photos', 'उत्पाद की फ़ोटो'),
                  style: Theme.of(c).textTheme.titleMedium,
                ),
              ),
              Text('${existing + photos.length} / 5'),
            ],
          ),
          small,
          if (existing > 0) ...[
            SizedBox(
              height: 68,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: existing,
                separatorBuilder: (_, _) => wide,
                itemBuilder: (_, index) => ClipRRect(
                  borderRadius: curve,
                  child: SizedBox.square(
                    dimension: 68,
                    child: PrivateImage(
                      '/products/${widget.value!['_id']}/images/$index?thumbnail=1',
                    ),
                  ),
                ),
              ),
            ),
            small,
          ],
          if (photos.isNotEmpty) ...[
            ClipRRect(
              borderRadius: curve,
              child: SizedBox(
                height: 200,
                child: PageView.builder(
                  controller: pages,
                  itemCount: photos.length,
                  onPageChanged: (i) => setState(() => active = i),
                  itemBuilder: (_, i) => Image.memory(
                    photos[i].bytes,
                    fit: BoxFit.cover,
                    cacheWidth: 720,
                    errorBuilder: (_, _, _) =>
                        const Icon(Icons.broken_image_outlined),
                  ),
                ),
              ),
            ),
            Row(
              children: [
                Expanded(child: Text('${active + 1} / ${photos.length}')),
                IconButton(
                  tooltip: c.tr('Replace photo', 'फ़ोटो बदलें'),
                  icon: const Icon(Icons.swap_horiz),
                  onPressed: () => runAction(c, () => pick(replace: true)),
                ),
                IconButton(
                  tooltip: c.l.clearPhoto,
                  icon: const Icon(Icons.delete_outline),
                  onPressed: removePhoto,
                ),
              ],
            ),
          ],
          if (existing + photos.length < 5 && (creating || photos.isEmpty))
            ActionButton(
              c.tr('Add photos', 'फ़ोटो जोड़ें'),
              Icons.add_photo_alternate_outlined,
              pick,
              outlined: true,
            ),
          small,
          Text(
            'JPEG, PNG, WebP · 6 MB ${c.tr('per photo', 'प्रति फ़ोटो')}',
            style: Theme.of(c).textTheme.bodySmall,
          ),
          if (field.hasError)
            Text(
              field.errorText!,
              style: TextStyle(color: Theme.of(c).colorScheme.error),
            ),
        ],
      ),
    ),
  );

  Widget categoriesField(BuildContext c) => FormField<String>(
    initialValue: data['category'],
    validator: (v) =>
        v == null ? c.tr('Select a category', 'श्रेणी चुनें') : null,
    builder: (field) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          c.tr('Category', 'श्रेणी'),
          style: Theme.of(c).textTheme.titleMedium,
        ),
        small,
        Wrap(
          spacing: 7,
          runSpacing: 4,
          children: [
            for (final e in categories.entries)
              ChoiceChip(
                showCheckmark: false,
                avatar: Icon(
                  field.value == e.key ? Icons.check_circle : e.value,
                  size: 20,
                ),
                label: Text(categoryName(c, e.key), softWrap: true),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                selected: field.value == e.key,
                onSelected: (_) {
                  field.didChange(e.key);
                  data['category'] = e.key;
                },
              ),
          ],
        ),
        if (field.hasError)
          Text(
            field.errorText!,
            style: TextStyle(color: Theme.of(c).colorScheme.error),
          ),
        gap,
      ],
    ),
  );

  Widget field(
    String key,
    String title, {
    int lines = 1,
    bool optional = false,
  }) {
    final c = context;
    final price = key == 'price' || key == 'original';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        key: ValueKey(key),
        controller: key == 'location' ? address : null,
        initialValue: key == 'location' ? null : data[key]?.toString(),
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
              'crops': 2400,
            }[key] ??
            80,
        keyboardType: price || key == 'quantity'
            ? const TextInputType.numberWithOptions(decimal: true)
            : key == 'contact'
            ? TextInputType.phone
            : null,
        decoration: InputDecoration(
          labelText: title,
          counterText: '',
          errorMaxLines: 3,
          prefixText: price ? '₹  ' : null,
          prefixIcon: key == 'location'
              ? const Icon(Icons.place_outlined)
              : null,
        ),
        onChanged: (v) => data[key] = v.trim(),
        validator: (input) {
          final v = input?.trim() ?? '';
          if (optional && v.isEmpty) return null;
          if (v.isEmpty) return c.tr('Required', 'आवश्यक');
          if (key == 'contact' && !RegExp(r'^\+?[0-9]{7,15}$').hasMatch(v)) {
            return c.tr('Use 7–15 digits', '7–15 अंक लिखें');
          }
          if (price || key == 'quantity') {
            final number = double.tryParse(v);
            if (number == null ||
                !number.isFinite ||
                number <= 0 ||
                number > 1e9 ||
                price &&
                    !RegExp(r'^(?:\d+\.?\d{0,2}|\.\d{1,2})$').hasMatch(v)) {
              return price
                  ? c.tr(
                      'Enter a positive price with up to two decimals',
                      'सही कीमत लिखें (दो दशमलव तक)',
                    )
                  : c.tr('Enter a positive quantity', 'सही मात्रा लिखें');
            }
            if (key == 'original' &&
                number <= (double.tryParse('${data['price']}') ?? 0)) {
              return c.tr(
                'Original price must exceed the sale price.',
                'मूल कीमत अधिक होनी चाहिए।',
              );
            }
          }
          if (key == 'crops' &&
              (crops(v).length > 30 ||
                  crops(v).any((crop) => crop.length > 80))) {
            return c.tr(
              'Up to 30 crops, 80 characters each',
              'अधिकतम 30 फ़सलें, प्रत्येक 80 अक्षर',
            );
          }
          return null;
        },
      ),
    );
  }

  Future<void> selectLocation() async {
    FocusScope.of(context).unfocus();
    String? label;
    final selected = await open<String>(
      context,
      FarmMap(
        picker: true,
        initial: data['point'] == null ? null : productPoint(data),
        label: data['point'] == null ? null : address.text,
        onAddress: (name) => label = name,
      ),
    );
    final p = coordinates(selected);
    if (!mounted || p == null) return;
    setState(() {
      data['point'] = [p.longitude, p.latitude];
      address.text = (label?.isNotEmpty == true ? label! : pointText(p))
          .characters
          .take(180)
          .toString();
    });
  }

  @override
  Widget build(BuildContext c) {
    final title = Theme.of(c).textTheme.titleMedium;
    return PopScope(
      canPop: !saving,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            creating
                ? c.tr('Sell product', 'उत्पाद बेचें')
                : c.tr('Edit listing', 'उत्पाद बदलें'),
          ),
        ),
        body: SafeArea(
          child: Frame(
            AbsorbPointer(
              absorbing: saving || picking,
              child: Form(
                key: form,
                autovalidateMode: AutovalidateMode.onUserInteractionIfError,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      photoCard(c),
                      gap,
                      Sheet(
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            field(
                              'name',
                              c.tr('Product name', 'उत्पाद का नाम'),
                            ),
                            categoriesField(c),
                            field(
                              'description',
                              c.tr('Description', 'विवरण'),
                              lines: 3,
                            ),
                            field('price', c.tr('Price ₹', 'कीमत ₹')),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: field(
                                    'quantity',
                                    c.tr('Quantity', 'मात्रा'),
                                  ),
                                ),
                                wide,
                                SizedBox(
                                  width: 106,
                                  child: DropdownButtonFormField<String>(
                                    isExpanded: true,
                                    initialValue: data['unit'],
                                    decoration: InputDecoration(
                                      labelText: c.tr('Unit', 'इकाई'),
                                    ),
                                    items: [
                                      for (final unit in units.keys)
                                        DropdownMenuItem(
                                          value: unit,
                                          child: Text(
                                            c.hindi ? units[unit]! : unit,
                                          ),
                                        ),
                                    ],
                                    onChanged: (value) => data['unit'] = value,
                                  ),
                                ),
                              ],
                            ),
                            Wrap(
                              spacing: 8,
                              children: [
                                for (final condition in ['New', 'Used'])
                                  ChoiceChip(
                                    label: Text(
                                      condition == 'New'
                                          ? c.tr('New', 'नया')
                                          : c.tr('Used', 'पुराना'),
                                    ),
                                    selected: data['condition'] == condition,
                                    onSelected: (_) => setState(
                                      () => data['condition'] = condition,
                                    ),
                                  ),
                              ],
                            ),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(c.tr('In stock', 'उपलब्ध')),
                              value: data['available'],
                              onChanged: (v) =>
                                  setState(() => data['available'] = v),
                            ),
                            ExpansionTile(
                              controller: moreDetails,
                              tilePadding: EdgeInsets.zero,
                              maintainState: true,
                              initiallyExpanded: !creating,
                              title: Text(c.tr('More details', 'अधिक जानकारी')),
                              children: [
                                small,
                                field(
                                  'brand',
                                  c.tr('Brand (optional)', 'ब्रांड (वैकल्पिक)'),
                                  optional: true,
                                ),
                                field(
                                  'original',
                                  c.tr(
                                    'Original price ₹ (optional)',
                                    'मूल कीमत ₹ (वैकल्पिक)',
                                  ),
                                  optional: true,
                                ),
                                field(
                                  'specifications',
                                  c.tr(
                                    'Specifications (optional)',
                                    'विशेषताएँ (वैकल्पिक)',
                                  ),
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
                                  c.tr(
                                    'Delivery or pickup (optional)',
                                    'डिलीवरी (वैकल्पिक)',
                                  ),
                                  optional: true,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      gap,
                      Sheet(
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              c.tr('Seller & pickup', 'विक्रेता और स्थान'),
                              style: title,
                            ),
                            small,
                            Text(
                              c.tr(
                                'Members can see your business phone and location.',
                                'सदस्य आपका व्यापार नंबर और स्थान देख सकेंगे।',
                              ),
                            ),
                            gap,
                            field(
                              'seller',
                              c.tr('Seller or shop name', 'दुकान का नाम'),
                            ),
                            field(
                              'contact',
                              c.tr('Business phone', 'व्यापार का नंबर'),
                            ),
                            field(
                              'location',
                              c.tr('Shop address', 'दुकान का पता'),
                            ),
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Mark(Icons.map_outlined),
                              title: Text(
                                c.tr('Choose on map', 'नक्शे पर चुनें'),
                              ),
                              subtitle: data['point'] == null
                                  ? null
                                  : Text(productPoint(data)),
                              trailing: data['point'] == null
                                  ? const Icon(Icons.chevron_right)
                                  : IconButton(
                                      tooltip: c.l.remove,
                                      onPressed: () =>
                                          setState(() => data['point'] = null),
                                      icon: const Icon(Icons.close),
                                    ),
                              onTap: selectLocation,
                            ),
                          ],
                        ),
                      ),
                      gap,
                      if (error != null) ...[
                        Text(
                          error!,
                          style: TextStyle(
                            color: Theme.of(c).colorScheme.error,
                          ),
                        ),
                        small,
                      ],
                      if (saving) ...[const LinearProgressIndicator(), small],
                      ActionButton(
                        saving
                            ? c.tr('Saving listing…', 'उत्पाद सहेज रहे हैं…')
                            : creating
                            ? c.tr('Publish product', 'प्रकाशित करें')
                            : c.l.save,
                        Icons.check,
                        save,
                      ),
                      if (!creating)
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
        ),
      ),
    );
  }
}
