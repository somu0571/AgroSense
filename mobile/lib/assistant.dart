import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

import 'data.dart';
import 'canopy.dart';
import 'field.dart';
import 'ui.dart';

String _clean(String text) => text.replaceAll(
  RegExp(r'\bgemini(?:[-_][\w.-]+)?\b', caseSensitive: false),
  'AgroSense AI Assistant',
);
String _group(Json turn) => turn['thread'] ?? 'legacy';

class Assistant extends StatefulWidget {
  final String? draft;
  const Assistant({super.key, this.draft});
  @override
  State<Assistant> createState() => _AssistantState();
}

class _AssistantState extends State<Assistant> {
  late final input = TextEditingController(text: widget.draft);
  final scroll = ScrollController();
  final focus = FocusNode();
  String? waiting, thread;
  List<Json> messages = [];
  bool showJump = false, more = false;
  int page = 1;
  @override
  void initState() {
    super.initState();
    scroll.addListener(() {
      final next = scroll.offset > 250;
      if (next != showJump) setState(() => showJump = next);
    });
  }

  @override
  void dispose() {
    scroll.dispose();
    input.dispose();
    focus.dispose();
    super.dispose();
  }

  void bottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted || !scroll.hasClients) return;
    if (motion(context) == Duration.zero) {
      scroll.jumpTo(0);
      return;
    }
    scroll.animateTo(0, duration: motion(context, 240), curve: Curves.easeOut);
  });
  void start() {
    setState(() {
      messages = [];
      thread = null;
      more = false;
      input.clear();
    });
    bottom();
    focus.requestFocus();
  }

  Future<void> history(String key, {bool older = false}) async {
    final s = context.read<FarmState>();
    final p = older ? page + 1 : 1;
    final cached = s.chat.where((r) => _group(r) == key).toList();
    final rows = s.offline
        ? cached
        : FarmState.rows(await s.api.call('/chat?thread=$key&page=$p'));
    if (!mounted || waiting != null || older && thread != key) return;
    setState(() {
      thread = key;
      page = p;
      if (!older) messages = [];
      final ids = messages.map((r) => r['_id']).toSet();
      messages.addAll(rows.where((r) => ids.add(r['_id'])));
      more = !s.offline && rows.length == 25;
    });
    if (!older) bottom();
  }

  Future<void> send([String? preset]) async {
    final text = (preset ?? input.text).trim();
    if (text.isEmpty || waiting != null) return;
    final s = context.read<FarmState>();
    s.activeThread = thread ?? s.newThread();
    input.clear();
    setState(() => waiting = text);
    bottom();
    final ok = await runAction(context, () => s.ask(text));
    if (!mounted) return;
    if (!ok) input.text = text;
    setState(() {
      if (ok && s.chat.isNotEmpty) {
        thread = s.activeThread;
        messages.insert(0, s.chat.first);
      }
      waiting = null;
    });
    bottom();
  }

  Future<void> clear() async {
    final id = thread;
    final s = context.read<FarmState>();
    if (id == null ||
        !await confirm(
          context,
          context.tr('Clear conversation?', 'बातचीत मिटाएँ?'),
          context.tr(
            'All messages in this chat will be deleted.',
            'इस बातचीत के सभी संदेश मिट जाएँगे।',
          ),
        )) {
      return;
    }
    await s.clearThread(id);
    if (mounted) start();
  }

  Widget landing(BuildContext c, FarmState s) {
    final crop = c.crop(s.preferences.firstOrNull ?? 'Tomato');
    final name = (s.user?['name'] as String? ?? '').trim().split(' ').first;
    final recent = <String, Json>{};
    for (final turn in s.chat) {
      recent.putIfAbsent(_group(turn), () => turn);
    }
    final prompts = [
      (
        Icons.eco_outlined,
        c.tr(
          'How do I spot disease in $crop plants?',
          '$crop में रोग कैसे पहचानूँ?',
        ),
      ),
      (
        Icons.grass,
        c.tr(
          'What fertilizer suits wheat?',
          'गेहूँ के लिए कौन सी खाद उपयुक्त है?',
        ),
      ),
      (Icons.compost_outlined, c.l.soilPrompt),
      (
        Icons.bug_report_outlined,
        c.tr(
          'How can I control pests naturally?',
          'कीटों को प्राकृतिक तरीके से कैसे रोकें?',
        ),
      ),
      (Icons.spa_outlined, c.l.yellowPrompt),
      (
        Icons.shield_outlined,
        c.tr(
          'How can I prevent common crop diseases?',
          'फ़सल के आम रोगों से बचाव कैसे करें?',
        ),
      ),
      (Icons.water_drop_outlined, c.l.waterPrompt),
    ];
    return ListView(
      key: const ValueKey('landing'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        Appear(
          Canopy(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.auto_awesome_rounded, color: lime, size: 24),
                small,
                Text(
                  c.tr(
                    'Hello, ${name.isEmpty ? c.l.farmer : name}',
                    'नमस्ते, ${name.isEmpty ? c.l.farmer : name}',
                  ),
                  style: const TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  c.tr(
                    'Ask about plant health, soil, feeding or water.',
                    'पौधों, मिट्टी, खाद या सिंचाई के बारे में पूछें।',
                  ),
                ),
              ],
            ),
          ),
        ),
        if (recent.isNotEmpty) ...[
          Section(c.tr('Recent conversations', 'पिछली बातचीत')),
          for (final e in recent.entries.take(3))
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.history),
              title: Text(
                _clean(e.value['question']),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => runAction(c, () => history(e.key)),
            ),
          if (s.chat.length >= 25 || recent.length > 3)
            TextButton(
              onPressed: () => showHistory(c),
              child: Text(c.l.olderChats),
            ),
        ],
        Section(c.l.prompts),
        for (final (icon, text) in prompts)
          Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: Sheet(
              Row(
                children: [
                  Mark(icon, size: 36),
                  wide,
                  Expanded(
                    child: Text(
                      text,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  wide,
                  Icon(Icons.north_east, size: 16, color: primary(c)),
                ],
              ),
              padding: 12,
              onTap: () {
                input.text = text;
                input.selection = TextSelection.collapsed(offset: text.length);
                focus.requestFocus();
              },
            ),
          ),
      ],
    );
  }

  Future<void> showHistory(BuildContext c) async {
    bool hasMore = true;
    final key = await showModalBottomSheet<String>(
      context: c,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(
        builder: (c, refresh) {
          final s = c.watch<FarmState>();
          final groups = <String, Json>{};
          for (final row in s.chat) {
            groups.putIfAbsent(_group(row), () => row);
          }
          return SafeArea(
            child: FractionallySizedBox(
              heightFactor: .72,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Section(c.tr('Conversations', 'बातचीत')),
                  for (final e in groups.entries)
                    ListTile(
                      leading: const Icon(Icons.forum_outlined),
                      title: Text(
                        _clean(e.value['question']),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(c.date(e.value['createdAt'])),
                      onTap: () => Navigator.pop(c, e.key),
                    ),
                  if (s.chat.length >= 25 && hasMore)
                    ActionButton(c.l.olderChats, Icons.expand_more, () async {
                      final value = await s.olderChat();
                      if (c.mounted) refresh(() => hasMore = value);
                    }, outlined: true),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (key != null && mounted) await runAction(context, () => history(key));
  }

  @override
  Widget build(BuildContext c) {
    final s = c.watch<FarmState>();
    final inChat = messages.isNotEmpty || waiting != null;
    final compact = MediaQuery.viewInsetsOf(c).bottom > 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
      child: Column(
        children: [
          if (!compact)
            Row(
              children: [
                const AgroMark(size: 36),
                wide,
                Expanded(
                  child: Text(
                    c.l.askTitle,
                    style: Theme.of(c).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: c.tr('New chat', 'नई बातचीत'),
                  onPressed: waiting == null ? start : null,
                  icon: const Icon(Icons.edit_square),
                ),
                if (s.chat.isNotEmpty)
                  IconButton(
                    tooltip: c.l.olderChats,
                    onPressed: waiting == null ? () => showHistory(c) : null,
                    icon: const Icon(Icons.history),
                  ),
                if (thread != null)
                  IconButton(
                    tooltip: c.tr('Clear conversation', 'बातचीत मिटाएँ'),
                    onPressed: waiting == null
                        ? () => runAction(c, clear)
                        : null,
                    icon: const Icon(Icons.delete_outline),
                  ),
              ],
            ),
          small,
          Expanded(
            child: !inChat
                ? landing(c, s)
                : Stack(
                    children: [
                      ListView.builder(
                        key: const ValueKey('conversation'),
                        controller: scroll,
                        reverse: true,
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        itemCount:
                            messages.length +
                            (waiting == null ? 0 : 1) +
                            (more ? 1 : 0),
                        itemBuilder: (c, index) {
                          if (waiting != null && index == 0) {
                            return Column(
                              children: [
                                _Bubble(waiting!, true),
                                const AnswerLoading(),
                                gap,
                              ],
                            );
                          }
                          final i = index - (waiting == null ? 0 : 1);
                          if (i == messages.length) {
                            return ActionButton(
                              c.l.olderChats,
                              Icons.expand_less,
                              () => history(thread!, older: true),
                              outlined: true,
                            );
                          }
                          final row = messages[i];
                          return Appear(
                            Column(
                              children: [
                                _Bubble(row['question'], true),
                                _Bubble(
                                  row['answer'],
                                  false,
                                  repeat: i == 0 && waiting == null
                                      ? () => send(row['question'])
                                      : null,
                                ),
                              ],
                            ),
                            key: ValueKey(row['_id'] ?? i),
                          );
                        },
                      ),
                      if (showJump)
                        Positioned(
                          bottom: 8,
                          right: 0,
                          child: IconButton.filledTonal(
                            onPressed: bottom,
                            tooltip: c.tr('Latest message', 'नया संदेश'),
                            icon: const Icon(Icons.arrow_downward),
                          ),
                        ),
                    ],
                  ),
          ),
          if (!compact) ...[
            small,
            Text(
              c.l.aiWarning,
              style: TextStyle(fontSize: 11, color: muted(c)),
            ),
            small,
          ],
          TextField(
            controller: input,
            focusNode: focus,
            enabled: waiting == null,
            minLines: 1,
            maxLines: compact ? 2 : 4,
            maxLength: 1600,
            keyboardType: TextInputType.multiline,
            decoration: InputDecoration(
              hintText: c.l.question,
              counterText: '',
              suffixIcon: Padding(
                padding: const EdgeInsets.all(5),
                child: IconButton.filled(
                  tooltip: c.l.send,
                  style: IconButton.styleFrom(
                    backgroundColor: forest,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: waiting == null ? () => send() : null,
                  icon: waiting == null
                      ? const Icon(Icons.arrow_upward, color: Colors.white)
                      : const SyncLeaf(size: 18),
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
  final String text;
  final bool mine;
  final VoidCallback? repeat;
  const _Bubble(this.text, this.mine, {this.repeat});
  @override
  Widget build(BuildContext c) {
    final content = _clean(text);
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: mine ? .86 : .98,
        child: Container(
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: mine ? forest : Theme.of(c).colorScheme.surface,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(20),
              topRight: const Radius.circular(20),
              bottomLeft: Radius.circular(mine ? 20 : 5),
              bottomRight: Radius.circular(mine ? 5 : 20),
            ),
          ),
          child: mine
              ? SelectableText(
                  content,
                  style: const TextStyle(color: Colors.white, height: 1.42),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.auto_awesome, size: 17, color: primary(c)),
                        wide,
                        Expanded(
                          child: Text(
                            c.l.askTitle,
                            style: TextStyle(
                              color: primary(c),
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    small,
                    MarkdownBody(
                      data: content,
                      selectable: true,
                      softLineBreak: true,
                      imageBuilder: (_, _, alt) => Text(alt ?? ''),
                      styleSheet: MarkdownStyleSheet(
                        p: Theme.of(c).textTheme.bodyMedium!
                            .copyWith(height: 1.5, fontSize: 15),
                        listBullet: Theme.of(c).textTheme.bodyMedium,
                        code: TextStyle(
                          color: primary(c),
                          fontFamily: 'monospace',
                        ),
                        codeblockDecoration: BoxDecoration(
                          color: Theme.of(c).colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        h1: Theme.of(c).textTheme.titleLarge,
                        h2: Theme.of(c).textTheme.titleMedium,
                        h3: Theme.of(c).textTheme.titleMedium,
                        blockSpacing: 12,
                      ),
                    ),
                    Row(
                      children: [
                        IconButton(
                          tooltip: c.tr('Copy', 'कॉपी करें'),
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: content),
                            );
                            if (c.mounted) tell(c, c.tr('Copied', 'कॉपी किया'));
                          },
                          icon: const Icon(Icons.copy_rounded, size: 19),
                        ),
                        if (repeat != null)
                          IconButton(
                            tooltip: c.tr(
                              'Regenerate response',
                              'जवाब फिर पाएँ',
                            ),
                            onPressed: repeat,
                            icon: const Icon(Icons.refresh_rounded),
                          ),
                      ],
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
