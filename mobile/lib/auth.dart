import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'data.dart';
import 'ui.dart';

enum AuthMode { login, signup, forgot, reset }

class AuthPage extends StatefulWidget {
  const AuthPage({super.key});
  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final email = TextEditingController(),
      password = TextEditingController(),
      code = TextEditingController();
  AuthMode mode = AuthMode.login;
  bool hidden = true, working = false;
  Future<void> authenticate(Future<void> Function() operation) async {
    if (working) return;
    setState(() => working = true);
    try {
      await operation();
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> serverSettings() async {
    final state = context.read<FarmState>();
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ServerSettings(state),
    );
    if (saved == true && mounted) {
      password.clear();
      code.clear();
      email.clear();
      tell(context, context.l.serverSaved);
    }
  }

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    code.dispose();
    super.dispose();
  }

  void change(AuthMode next) => setState(() {
    mode = next;
    password.clear();
    hidden = true;
  });
  Future<void> submit() async {
    final state = context.read<FarmState>();
    final address = email.text.trim().toLowerCase();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(address)) {
      throw 'Enter a valid email address.';
    }
    if (mode != AuthMode.forgot && password.text.length < 8) {
      throw 'Use at least 8 characters for your password.';
    }
    final body = {'email': address, 'password': password.text};
    if (mode == AuthMode.login || mode == AuthMode.signup) {
      await state.signIn(mode.name, body);
      return;
    }
    final forgot = mode == AuthMode.forgot;
    await state.api.call(
      '/auth/${mode.name}',
      method: 'POST',
      body: forgot ? {'email': address} : {...body, 'code': code.text.trim()},
    );
    if (!mounted) return;
    change(forgot ? AuthMode.reset : AuthMode.login);
    tell(
      context,
      forgot
          ? 'If your account exists, a code is on its way.'
          : 'Password updated. Sign in with your new password.',
    );
  }

  @override
  Widget build(BuildContext c) {
    final state = c.watch<FarmState>();
    final auth = mode == AuthMode.login || mode == AuthMode.signup;
    final login = mode == AuthMode.login;
    final heading = switch (mode) {
      AuthMode.login => c.l.welcome,
      AuthMode.signup => c.l.join,
      AuthMode.forgot => c.l.forgot,
      AuthMode.reset => c.l.reset,
    };
    final action = switch (mode) {
      AuthMode.login => c.l.signIn,
      AuthMode.signup => c.l.signUp,
      AuthMode.forgot => c.l.sendCode,
      AuthMode.reset => c.l.savePassword,
    };
    return Scaffold(
      body: SafeArea(
        child: Frame(
          ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(22, 8, 22, 26),
            children: [
              Row(
                children: [
                  if (serverSelectable)
                    IconButton(
                      tooltip: c.l.selectServer,
                      icon: const Icon(Icons.tune_rounded),
                      onPressed: working ? null : serverSettings,
                    ),
                  const Spacer(),
                  TextButton.icon(
                    icon: const Icon(Icons.translate, size: 18),
                    label: Text(c.hindi ? 'English' : 'हिन्दी'),
                    onPressed: working
                        ? null
                        : () => runAction(
                            c,
                            () => state.chooseLanguage(
                              c.hindi ? 'English' : 'Hindi',
                            ),
                          ),
                  ),
                ],
              ),
              FarmArt(
                height: 160,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const AgroMark(size: 52, tile: false),
                    small,
                    Text(
                      'AgroSense AI',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1,
                      ),
                    ),
                    Text(c.l.tagline),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              AnimatedSwitcher(
                duration: motion(c, 260),
                child: Align(
                  key: ValueKey(mode),
                  alignment: Alignment.centerLeft,
                  child: Text(
                    heading,
                    style: Theme.of(c).textTheme.headlineMedium,
                  ),
                ),
              ),
              small,
              Text(
                auth
                    ? (login ? c.l.loginHint : c.l.signupHint)
                    : mode == AuthMode.forgot
                    ? c.l.forgotHint
                    : c.l.resetHint,
                style: TextStyle(color: muted(c)),
              ),
              if (state.problem != null)
                Text(
                  c.message(state.problem!),
                  style: TextStyle(color: Theme.of(c).colorScheme.error),
                ),
              const SizedBox(height: 22),
              TextField(
                controller: email,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.email],
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(
                  labelText: c.l.email,
                  prefixIcon: Icon(Icons.alternate_email_rounded),
                ),
              ),
              if (mode == AuthMode.reset) ...[
                gap,
                TextField(
                  controller: code,
                  decoration: InputDecoration(labelText: c.l.resetCode),
                ),
              ],
              if (mode != AuthMode.forgot) ...[
                gap,
                TextField(
                  controller: password,
                  obscureText: hidden,
                  autofillHints: [
                    login ? AutofillHints.password : AutofillHints.newPassword,
                  ],
                  decoration: InputDecoration(
                    labelText: login ? c.l.password : c.l.passwordHint,
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      tooltip: c.l.visibility,
                      onPressed: () => setState(() => hidden = !hidden),
                      icon: Icon(
                        hidden
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                ),
              ],
              if (login)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: working ? null : () => change(AuthMode.forgot),
                    child: Text(c.l.forgot),
                  ),
                )
              else
                gap,
              ActionButton(
                action,
                Icons.arrow_forward_rounded,
                working ? null : () => authenticate(submit),
              ),
              if (auth &&
                  !kIsWeb &&
                  defaultTargetPlatform == TargetPlatform.android) ...[
                gap,
                ActionButton(
                  c.l.google,
                  Icons.account_circle_outlined,
                  working ? null : () => authenticate(state.google),
                  outlined: true,
                ),
              ],
              small,
              TextButton(
                onPressed: working
                    ? null
                    : () => change(login ? AuthMode.signup : AuthMode.login),
                child: Text(login ? c.l.newUser : c.l.backLogin),
              ),
              if (serverSelectable)
                TextButton.icon(
                  onPressed: working ? null : serverSettings,
                  icon: const Icon(Icons.dns_outlined, size: 16),
                  label: Text(
                    Uri.parse(state.api.endpoint).authority,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              if (mode == AuthMode.forgot)
                TextButton(
                  onPressed: working ? null : () => change(AuthMode.reset),
                  child: Text(c.l.haveCode),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ServerSettings extends StatefulWidget {
  final FarmState state;
  const _ServerSettings(this.state);
  @override
  State<_ServerSettings> createState() => _ServerSettingsState();
}

class _ServerSettingsState extends State<_ServerSettings> {
  late final input = TextEditingController(text: widget.state.api.endpoint);
  String? error;
  bool busy = false;
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      scrollable: true,
      title: Text(c.l.selectServer),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(c.l.serverHint),
          gap,
          TextField(
            controller: input,
            enabled: !busy,
            autocorrect: false,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(
              labelText: c.l.serverUrl,
              errorText: error,
              errorMaxLines: 5,
            ),
          ),
          TextButton(
            onPressed: busy ? null : () => input.text = apiUrl,
            child: Text(c.l.otherServer),
          ),
          ActionButton(c.l.checkServer, Icons.link_rounded, () async {
            setState(() {
              busy = true;
              error = null;
            });
            try {
              await widget.state.configureServer(input.text);
              if (c.mounted) Navigator.pop(c, true);
            } on ApiError catch (e) {
              if (c.mounted) setState(() => error = c.message(e.message));
            } finally {
              if (mounted) setState(() => busy = false);
            }
          }),
        ],
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(c),
          child: Text(c.l.cancel),
        ),
      ],
    ),
  );
}

class LanguagePicker extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChange;
  const LanguagePicker(this.value, this.onChange, {super.key});
  @override
  Widget build(BuildContext c) => DropdownButtonFormField<String>(
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(
      labelText: c.l.language,
      prefixIcon: Icon(Icons.translate_rounded),
    ),
    items: [
      for (final lang in languages)
        DropdownMenuItem(
          value: lang,
          child: Text(lang == 'Hindi' ? 'हिन्दी' : lang),
        ),
    ],
    onChanged: c.watch<FarmState>().saving ? null : (v) => onChange(v!),
  );
}

class Welcome extends StatefulWidget {
  const Welcome({super.key});
  @override
  State<Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends State<Welcome> {
  int step = 0;

  final name = TextEditingController(),
      location = TextEditingController(),
      size = TextEditingController(),
      other = TextEditingController();
  final crops = <String>{};
  @override
  void dispose() {
    for (final control in [name, location, size, other]) {
      control.dispose();
    }
    super.dispose();
  }

  Future<void> finish({bool skip = false}) async {
    final s = context.read<FarmState>();
    final fallbackName = context.l.farmer;
    if (!skip) {
      final acres = double.tryParse(size.text);
      if (size.text.isNotEmpty &&
          (acres == null || !acres.isFinite || acres <= 0)) {
        throw 'Enter a positive farm size in acres.';
      }
      final names = {
        ...crops,
        ...other.text
            .split(',')
            .map((v) => v.trim())
            .where((v) => v.isNotEmpty),
      };
      if ((location.text.trim().isNotEmpty ||
              names.isNotEmpty ||
              acres != null) &&
          s.farms.isEmpty) {
        await s.saveFarm({
          'name': context.l.myFarm,
          'location': location.text.trim(),
          'acres': acres,
          'crops': [
            for (final n in names) {'name': n},
          ],
        });
      }
    }
    await s.profile({
      'name': name.text.trim().isEmpty ? fallbackName : name.text.trim(),
      'language': s.language,
      'onboarded': true,
    });
  }

  @override
  Widget build(BuildContext c) {
    final text = Theme.of(c).textTheme;
    final state = c.watch<FarmState>();
    return PopScope(
      canPop: step == 0,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && step > 0 && !state.saving) setState(() => step--);
      },
      child: Scaffold(
        body: SafeArea(
          child: Frame(
            ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.all(22),
              children: [
                Row(
                  children: [
                    if (step > 0)
                      IconButton(
                        onPressed: () => setState(() => step--),
                        icon: const Icon(Icons.arrow_back_rounded),
                      ),
                    Expanded(
                      child: Text(
                        c.l.setupStep(step + 1),
                        style: text.titleMedium,
                      ),
                    ),
                    TextButton(
                      onPressed: state.saving
                          ? null
                          : () => runAction(c, () => finish(skip: true)),
                      child: Text(c.l.skipSetup),
                    ),
                  ],
                ),
                small,
                TweenAnimationBuilder<double>(
                  duration: motion(c, 340),
                  tween: Tween(end: (step + 1) / 3),
                  builder: (_, v, child) => LinearProgressIndicator(
                    value: v,
                    borderRadius: curve,
                    minHeight: 6,
                    color: fresh,
                  ),
                ),
                gap,
                FarmArt(
                  height: 134,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: AnimatedSwitcher(
                      duration: motion(c),
                      child: Icon(
                        [
                          Icons.waving_hand_rounded,
                          Icons.location_on_rounded,
                          Icons.eco_rounded,
                        ][step],
                        key: ValueKey(step),
                        color: lime,
                        size: 58,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                AnimatedSwitcher(
                  duration: motion(c, 300),
                  transitionBuilder: (child, a) => SlideTransition(
                    position: Tween(
                      begin: const Offset(.08, 0),
                      end: Offset.zero,
                    ).animate(a),
                    child: FadeTransition(opacity: a, child: child),
                  ),
                  child: Column(
                    key: ValueKey(step),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        [c.l.intro, c.l.where, c.l.growing][step],
                        style: text.headlineMedium,
                      ),
                      small,
                      Text(
                        [c.l.introHint, c.l.whereHint, c.l.growingHint][step],
                        style: TextStyle(color: muted(c)),
                      ),
                      gap,
                      if (step == 0) ...[
                        TextField(
                          controller: name,
                          textCapitalization: TextCapitalization.words,
                          decoration: InputDecoration(labelText: c.l.yourName),
                        ),
                        gap,
                        LanguagePicker(
                          state.language,
                          (v) => runAction(c, () => state.chooseLanguage(v)),
                        ),
                      ],
                      if (step == 1) ...[
                        TextField(
                          controller: location,
                          decoration: InputDecoration(
                            labelText: c.l.location,
                            helperText: c.l.townHint,
                            helperMaxLines: 3,
                            prefixIcon: Icon(Icons.place_outlined),
                          ),
                        ),
                        gap,
                        TextField(
                          controller: size,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: InputDecoration(
                            labelText: c.l.farmSize,
                            suffixText: c.l.acres,
                          ),
                        ),
                      ],
                      if (step == 2) ...[
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            for (final name in [
                              'Tomato',
                              'Potato',
                              'Bell pepper',
                              'Rice',
                              'Wheat',
                              'Maize',
                              'Beans',
                            ])
                              FilterChip(
                                label: Text(c.crop(name)),
                                selected: crops.contains(name),
                                onSelected: (value) => setState(() {
                                  if (value) {
                                    crops.add(name);
                                  } else {
                                    crops.remove(name);
                                  }
                                }),
                              ),
                          ],
                        ),
                        gap,
                        TextField(
                          controller: other,
                          decoration: InputDecoration(
                            labelText: c.l.otherCrops,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                ActionButton(
                  step == 2 ? c.l.openDashboard : c.l.nextStep,
                  Icons.arrow_forward,
                  () async {
                    if (step < 2) {
                      setState(() => step++);
                    } else {
                      await finish();
                    }
                  },
                ),
                small,
                Center(
                  child: Text(c.l.optional, style: TextStyle(color: muted(c))),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
