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
  bool more = true;
  void bottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (scroll.hasClients) {
      scroll.animateTo(
        0,
        duration: motion(context, 250),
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
          if (MediaQuery.viewInsetsOf(c).bottom == 0)
            Row(
              children: [
                const AgroMark(),
                wide,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(c.l.askTitle, style: style.titleLarge),
                      Text(
                        'Gemini · ${c.hindi ? 'हिन्दी' : 'English'}',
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
                  const AnswerLoading(),
                  small,
                  _Bubble(waiting!, true),
                ],
                for (final turn in s.chat) ...[
                  _Bubble(turn['answer'], false),
                  _Bubble(turn['question'], true),
                ],
                if (s.chat.length >= 25 && more)
                  ActionButton(c.l.olderChats, Icons.expand_less, () async {
                    final hasMore = await s.olderChat();
                    if (mounted) setState(() => more = hasMore);
                  }, outlined: true),
                if (s.chat.isEmpty && waiting == null)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 24),
                      Text(c.l.askIntro, style: style.headlineMedium),
                      gap,
                      Text(c.l.prompts, style: style.titleMedium),
                      small,
                      for (final q in [
                        c.l.waterPrompt,
                        c.l.yellowPrompt,
                        c.l.soilPrompt,
                      ])
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Sheet(
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 4,
                                horizontal: 4,
                              ),
                              child: Row(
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
          Text(c.l.aiWarning, style: TextStyle(fontSize: 11, color: muted(c))),
          small,
          TextField(
            controller: input,
            enabled: waiting == null,
            minLines: 1,
            maxLines: 4,
            maxLength: 1600,
            decoration: InputDecoration(
              hintText: c.l.question,
              counterText: '',
              suffixIcon: Padding(
                padding: const EdgeInsets.all(5),
                child: IconButton.filled(
                  tooltip: c.l.send,
                  onPressed: waiting == null ? () => send() : null,
                  icon: waiting == null
                      ? const Icon(
                          Icons.arrow_upward_rounded,
                          color: Colors.white,
                        )
                      : const SyncLeaf(size: 18),
                  style: IconButton.styleFrom(backgroundColor: forest),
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
          color: mine ? forest : Theme.of(c).colorScheme.primaryContainer,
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
