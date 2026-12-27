import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'data.dart';
import 'ui.dart';

class Assistant extends StatefulWidget {
  final String? draft;
  const Assistant({super.key, this.draft});
  @override
  State<Assistant> createState() => _AssistantState();
}

class _AssistantState extends State<Assistant> {
  late final input = TextEditingController(text: widget.draft);
  final scroll = ScrollController();
  String? waiting;
  void bottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (scroll.hasClients) {
      scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  });
  Future<void> send([String? preset]) async {
    final text = (preset ?? input.text).trim();
    if (text.isEmpty || waiting != null) return;
    final state = context.read<FarmState>();
    input.clear();
    setState(() => waiting = text);
    bottom();
    final success = await runAction(context, () => state.ask(text));
    if (!mounted) return;
    if (!success) input.text = text;
    setState(() => waiting = null);
    bottom();
  }

  @override
  void dispose() {
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final s = c.watch<FarmState>();
    final style = Theme.of(c).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
      child: Column(
        children: [
          Row(
            children: [
              const Mark(Icons.auto_awesome_rounded),
              wide,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Ask AgroSense', style: style.titleLarge),
                    Text(
                      'Gemini · ${s.user?['language'] ?? 'English'}',
                      style: TextStyle(color: muted(c)),
                    ),
                  ],
                ),
              ),
            ],
          ),
          small,
          Expanded(
            child: ListView(
              reverse: s.chat.isNotEmpty || waiting != null,
              controller: scroll,
              padding: const EdgeInsets.symmetric(vertical: 12),
              children: [
                if (waiting != null) ...[
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: SizedBox(
                      width: 105,
                      child: LinearProgressIndicator(
                        borderRadius: curve,
                        color: fresh,
                      ),
                    ),
                  ),
                  small,
                  _Bubble(waiting!, true),
                ],
                for (final turn in s.chat) ...[
                  _Bubble(turn['answer'], false),
                  _Bubble(turn['question'], true),
                ],
                if (s.chat.isEmpty && waiting == null)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const FarmArt(
                        height: 150,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.auto_awesome, size: 28, color: lime),
                            small,
                            Text(
                              'What’s on your\nmind today?',
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -.7,
                              ),
                            ),
                          ],
                        ),
                      ),
                      gap,
                      Text('Try asking', style: style.titleMedium),
                      small,
                      for (final q in [
                        'How can I tell if my crops need water?',
                        'What causes yellow leaf edges?',
                        'How do I improve soil structure?',
                      ])
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Sheet(
                            Row(
                              children: [
                                Expanded(child: Text(q)),
                                wide,
                                Icon(
                                  Icons.north_east,
                                  size: 17,
                                  color: primary(c),
                                ),
                              ],
                            ),
                            padding: 14,
                            onTap: () => send(q),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
          Text(
            'AI can be wrong. Verify important advice locally.',
            style: TextStyle(fontSize: 11, color: muted(c)),
          ),
          small,
          TextField(
            controller: input,
            enabled: waiting == null,
            minLines: 1,
            maxLines: 4,
            maxLength: 1600,
            decoration: InputDecoration(
              hintText: 'Ask a farming question…',
              counterText: '',
              suffixIcon: Padding(
                padding: const EdgeInsets.all(5),
                child: IconButton.filled(
                  tooltip: 'Send',
                  onPressed: waiting == null ? () => send() : null,
                  icon: const Icon(Icons.arrow_upward_rounded),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  final bool mine;
  final String text;
  const _Bubble(this.text, this.mine);
  @override
  Widget build(BuildContext c) => Align(
    alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
    child: FractionallySizedBox(
      widthFactor: .89,
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: mine ? forest : Theme.of(c).colorScheme.surface,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(21),
            topRight: const Radius.circular(21),
            bottomRight: Radius.circular(mine ? 4 : 21),
            bottomLeft: Radius.circular(mine ? 21 : 4),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!mine) ...[
              Row(
                children: [
                  Icon(Icons.auto_awesome_rounded, size: 16, color: primary(c)),
                  const SizedBox(width: 6),
                  Text(
                    'AgroSense',
                    style: TextStyle(
                      color: primary(c),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              small,
            ],
            SelectableText(
              text,
              style: TextStyle(
                color: mine ? Colors.white : Theme.of(c).colorScheme.onSurface,
                height: 1.45,
                fontSize: 15,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
