import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'data.dart';
import 'ui.dart';

const roles = [
  'Farmer',
  'Agricultural student',
  'Agricultural professional',
  'Other',
];
const interests = [
  'Crop health',
  'Irrigation',
  'Soil health',
  'Equipment',
  'Local markets',
  'Organic farming',
];
String preferenceLabel(BuildContext c, String v) => c.hindi
    ? const {
            'Farmer': 'किसान',
            'Agricultural student': 'कृषि विद्यार्थी',
            'Agricultural professional': 'कृषि विशेषज्ञ',
            'Other': 'अन्य',
            'Crop health': 'फ़सल स्वास्थ्य',
            'Irrigation': 'सिंचाई',
            'Soil health': 'मिट्टी का स्वास्थ्य',
            'Equipment': 'उपकरण',
            'Local markets': 'स्थानीय बाज़ार',
            'Organic farming': 'जैविक खेती',
          }[v] ??
          v
    : v;

class PreferenceCards extends StatelessWidget {
  final String? role;
  final Set<String>? selected;
  final ValueChanged<String> onTap;
  const PreferenceCards({
    super.key,
    this.role,
    this.selected,
    required this.onTap,
  });
  @override
  Widget build(BuildContext c) {
    final multi = selected != null;
    final items = multi ? interests : roles;
    final icons = multi
        ? [
            Icons.spa_outlined,
            Icons.water_drop_outlined,
            Icons.grass,
            Icons.agriculture_outlined,
            Icons.storefront,
            Icons.eco_outlined,
          ]
        : [
            Icons.agriculture_outlined,
            Icons.school_outlined,
            Icons.work_outline,
            Icons.person_outline,
          ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          multi
              ? c.tr('What interests you?', 'आपकी रुचि किन विषयों में है?')
              : c.tr('Which describes you best?', 'आपकी भूमिका क्या है?'),
          style: Theme.of(c).textTheme.titleMedium,
        ),
        small,
        LayoutBuilder(
          builder: (c, b) => Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (i, v) in items.indexed)
                Builder(
                  builder: (c) {
                    final active = multi ? selected!.contains(v) : role == v;
                    return InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => onTap(v),
                      child: AnimatedContainer(
                        duration: motion(c, 170),
                        width: (b.maxWidth - 8) / 2,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: active
                              ? forest
                              : Theme.of(c).colorScheme.surface,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: active ? forest : Theme.of(c).dividerColor,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  icons[i],
                                  color: active ? lime : primary(c),
                                ),
                                const Spacer(),
                                if (active)
                                  const Icon(
                                    Icons.check_circle,
                                    size: 18,
                                    color: lime,
                                  ),
                              ],
                            ),
                            small,
                            Text(
                              preferenceLabel(c, v),
                              style: TextStyle(
                                color: active ? Colors.white : null,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class EditPreferences extends StatefulWidget {
  const EditPreferences({super.key});
  @override
  State<EditPreferences> createState() => _EditPreferencesState();
}

class _EditPreferencesState extends State<EditPreferences> {
  late final user = context.read<FarmState>().user!;
  late String? role = user['role'];
  late final selected = Set<String>.from(user['interests'] ?? []);
  late String name = user['name'],
      region = user['region'] ?? '',
      crops = context.read<FarmState>().preferences.join(', ');
  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(title: Text(c.l.editProfile)),
    body: SafeArea(
      child: Frame(
        ListView(
          padding: const EdgeInsets.all(20),
          children: [
            TextFormField(
              initialValue: name,
              onChanged: (v) => name = v,
              maxLength: 80,
              decoration: InputDecoration(labelText: c.l.name),
            ),
            gap,
            PreferenceCards(role: role, onTap: (v) => setState(() => role = v)),
            gap,
            TextFormField(
              initialValue: region,
              onChanged: (v) => region = v,
              maxLength: 120,
              decoration: InputDecoration(labelText: c.tr('Region', 'क्षेत्र')),
            ),
            gap,
            TextFormField(
              initialValue: crops,
              onChanged: (v) => crops = v,
              decoration: InputDecoration(labelText: c.l.otherCrops),
            ),
            gap,
            PreferenceCards(
              selected: selected,
              onTap: (v) => setState(() {
                if (!selected.add(v)) selected.remove(v);
              }),
            ),
            gap,
            ActionButton(c.l.save, Icons.check, () async {
              if (name.trim().isEmpty) {
                throw c.tr('Enter your name.', 'अपना नाम दर्ज करें।');
              }
              await c.read<FarmState>().profile({
                'name': name.trim(),
                'role': ?role,
                'interests': selected.toList(),
                'region': region.trim(),
                'preferredCrops': crops
                    .split(',')
                    .map((v) => v.trim())
                    .where((v) => v.isNotEmpty)
                    .toSet()
                    .toList(),
              });
              if (c.mounted) Navigator.pop(c);
            }),
          ],
        ),
      ),
    ),
  );
}

void policy(BuildContext context, {bool privacy = false}) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 26),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              privacy
                  ? c.tr('Privacy policy', 'गोपनीयता नीति')
                  : c.tr('Terms of use', 'उपयोग की शर्तें'),
              style: Theme.of(c).textTheme.titleLarge,
            ),
            gap,
            for (final paragraph
                in privacy
                    ? [
                        c.tr(
                          'AgroSense stores your account, farms, scans, saved places, preferences and conversations on the selected server. A device cache supports offline work. Signing out clears this cache.',
                          'चुने हुए सर्वर पर आपका खाता, खेत, जाँच, स्थान, पसंद और बातचीत सहेजे जाते हैं। साइन आउट पर स्थानीय कैश हट जाता है।',
                        ),
                        c.tr(
                          'Questions, recent conversation and farm details are sent to an AI service. Map searches and weather requests share the relevant location with their providers. Photos may be stored by Cloudinary.',
                          'प्रश्न, हाल की बातचीत और खेत की जानकारी एआई सेवा से साझा होती है। नक्शा और मौसम सेवाओं को स्थान भेजा जाता है। फ़ोटो Cloudinary में रखी जा सकती हैं।',
                        ),
                        c.tr(
                          'Listings, business contacts, pins and reviews are visible to other signed-in members. Use Profile to delete your account and associated records.',
                          'विज्ञापन, संपर्क, पिन और समीक्षाएँ अन्य सदस्यों को दिखती हैं। प्रोफ़ाइल से खाता और रिकॉर्ड मिटा सकते हैं।',
                        ),
                      ]
                    : [
                        c.tr(
                          'Use AgroSense for agricultural information and record keeping. Check uncertain results and treatment decisions with a qualified local adviser.',
                          'AgroSense का उपयोग कृषि जानकारी और रिकॉर्ड के लिए करें। जाँच और उपचार की पुष्टि स्थानीय विशेषज्ञ से करें।',
                        ),
                        c.tr(
                          'Share only accurate listings and photos you have permission to publish. Confirm seller details, price, product suitability and delivery directly with the seller. AgroSense does not handle payments or guarantee a sale.',
                          'केवल सही जानकारी और अनुमति वाली तस्वीरें डालें। विक्रेता से कीमत और डिलीवरी की पुष्टि करें। AgroSense भुगतान नहीं लेता और बिक्री की गारंटी नहीं देता।',
                        ),
                      ]) ...[Text(paragraph), gap],
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: Text(c.tr('Close', 'बंद करें')),
            ),
          ],
        ),
      ),
    ),
  );
}
