import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'data.dart';
import 'ui.dart';

class PrivateImage extends StatefulWidget {
  final String path;
  final bool large;
  const PrivateImage(this.path, {super.key, this.large = false});
  @override
  State<PrivateImage> createState() => _PrivateImageState();
}

class _PrivateImageState extends State<PrivateImage> {
  late Future<Uint8List> bytes = load();
  Future<Uint8List> load() async {
    final s = context.read<FarmState>();
    return widget.large
        ? await s.api.call(widget.path) as Uint8List
        : s.media(widget.path);
  }

  @override
  void didUpdateWidget(PrivateImage old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path) bytes = load();
  }

  @override
  Widget build(BuildContext c) => FutureBuilder<Uint8List>(
    future: bytes,
    builder: (c, s) {
      if (s.hasError) {
        return Center(
          child: IconButton(
            tooltip: c.l.retry,
            onPressed: () => setState(() => bytes = load()),
            icon: const Icon(Icons.refresh),
          ),
        );
      }
      if (!s.hasData) return const Center(child: SyncLeaf());
      return Image.memory(
        s.data!,
        fit: widget.large ? BoxFit.contain : BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        cacheWidth: widget.large ? null : 256,
        errorBuilder: (_, _, _) =>
            const Icon(Icons.image_not_supported_outlined),
        frameBuilder: (c, w, frame, sync) => AnimatedOpacity(
          duration: motion(c, 200),
          opacity: frame != null || sync ? 1 : 0,
          child: w,
        ),
      );
    },
  );
}

class ProfilePhoto extends StatelessWidget {
  final Json user;
  final double size;
  const ProfilePhoto(this.user, {super.key, this.size = 44});
  @override
  Widget build(BuildContext c) => CircleAvatar(
    radius: size / 2,
    backgroundColor: lime,
    foregroundColor: forest,
    child: user['avatarVersion'] != null
        ? ClipOval(
            child: PrivateImage(
              '/me/image',
              key: ValueKey(user['avatarVersion']),
            ),
          )
        : Text(
            (user['name'] as String? ?? '')
                    .trim()
                    .characters
                    .firstOrNull
                    ?.toUpperCase() ??
                'A',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: size * .42),
          ),
  );
}
