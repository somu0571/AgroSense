import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'data.dart';
import 'preferences.dart';

import 'dart:convert';

import 'ui.dart';

enum AuthMode { login, signup, forgot, reset }

class AuthPage extends StatefulWidget {
  const AuthPage({super.key});
  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final fullName = TextEditingController(), repeat = TextEditingController();
  bool accepted = false,
      hideRepeat = true,
      remember = true,
      googleEnabled = googleId.isNotEmpty;
  @override
  void initState() {
    super.initState();
    googleConfig();
  }

  Future<void> googleConfig() async {
    if (kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        googleId.isNotEmpty) {
      return;
    }
    final api = context.read<FarmState>().api;
    final url = api.endpoint;
    try {
      final config = await api.call('/auth/config');
      if (mounted && api.endpoint == url) {
        setState(() => googleEnabled = config['googleWebClientId'] != null);
      }
    } catch (_) {
      if (mounted && api.endpoint == url) setState(() => googleEnabled = false);
    }
  }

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
      repeat.clear();
      fullName.clear();
      accepted = false;
      googleConfig();
      tell(context, context.l.serverSaved);
    }
  }

  @override
  void dispose() {
    fullName.dispose();
    repeat.dispose();
    email.dispose();
    password.dispose();
    code.dispose();
    super.dispose();
  }

  void change(AuthMode next) => setState(() {
    mode = next;
    accepted = false;
    repeat.clear();
    hideRepeat = true;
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
    if (mode != AuthMode.forgot && utf8.encode(password.text).length > 72) {
      throw context.tr(
        'Use a password of at most 72 bytes.',
        'पासवर्ड 72 बाइट तक रखें।',
      );
    }
    if (mode == AuthMode.signup) {
      if (fullName.text.trim().isEmpty) {
        throw context.tr('Enter your full name.', 'अपना पूरा नाम दर्ज करें।');
      }
      if (password.text != repeat.text) {
        throw context.tr('Passwords do not match.', 'पासवर्ड मेल नहीं खाते।');
      }
      if (!accepted) {
        throw context.tr(
          'Please accept the terms to continue.',
          'आगे बढ़ने के लिए शर्तें स्वीकार करें।',
        );
      }
    }
    state.remember = mode != AuthMode.login || remember;
    final body = {
      'email': address,
      'password': password.text,
      if (mode == AuthMode.signup) 'name': fullName.text.trim(),
    };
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
                  TextButton.icon(
                    onPressed: () => policy(c, privacy: true),
                    icon: const Icon(Icons.shield_outlined, size: 18),
                    label: Text(c.tr('Privacy', 'गोपनीयता')),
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
              AnimatedSize(
                duration: motion(c, 270),
                child: FarmArt(
                  height: login
                      ? (MediaQuery.sizeOf(c).height * .265).clamp(140, 236)
                      : 112,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AgroMark(size: login ? 50 : 32, tile: false),
                      small,
                      Text(
                        'AgroSense AI',
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -1,
                        ),
                      ),
                      if (login) Text(c.l.tagline),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 26),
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
              if (state.api.endpoint.isEmpty && serverSelectable)
                FilledButton.icon(
                  onPressed: serverSettings,
                  icon: const Icon(Icons.dns_outlined),
                  label: Text(c.l.selectServer),
                ),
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
              if (mode == AuthMode.signup) ...[
                TextField(
                  controller: fullName,
                  autofillHints: const [AutofillHints.name],
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  maxLength: 80,
                  decoration: InputDecoration(
                    counterText: '',
                    prefixIcon: const Icon(Icons.person_outline),
                    labelText: c.tr('Full name', 'पूरा नाम'),
                  ),
                ),
                gap,
              ],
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
              if (mode == AuthMode.signup) ...[
                small,
                ValueListenableBuilder(
                  valueListenable: password,
                  builder: (c, value, _) {
                    final v = value.text;
                    final level = [
                      v.length >= 8,
                      v.length >= 12,
                      RegExp(r'[0-9]').hasMatch(v),
                      RegExp(r'[^A-Za-z0-9]').hasMatch(v),
                    ].where((v) => v).length;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        LinearProgressIndicator(
                          value: v.length < 8
                              ? (v.isEmpty ? 0 : .12)
                              : level / 4,
                          borderRadius: curve,
                          color: v.length < 8 ? Colors.orange : fresh,
                        ),
                        if (v.isNotEmpty)
                          Text(
                            v.length < 8
                                ? c.l.shortPassword
                                : level < 3
                                ? c.tr(
                                    'Fair · Try a longer passphrase',
                                    'मध्यम · लंबा पासवर्ड रखें',
                                  )
                                : c.tr('Strong password', 'मज़बूत पासवर्ड'),
                            style: Theme.of(c).textTheme.bodySmall,
                          ),
                      ],
                    );
                  },
                ),
                gap,
                TextField(
                  controller: repeat,
                  obscureText: hideRepeat,
                  autofillHints: const [AutofillHints.newPassword],
                  decoration: InputDecoration(
                    labelText: c.tr('Confirm password', 'पासवर्ड दोहराएँ'),
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      tooltip: c.l.visibility,
                      onPressed: () => setState(() => hideRepeat = !hideRepeat),
                      icon: Icon(
                        hideRepeat
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Checkbox(
                      value: accepted,
                      onChanged: (v) => setState(() => accepted = v!),
                    ),
                    Expanded(
                      child: TextButton(
                        onPressed: () => policy(c),
                        child: Text(
                          c.tr(
                            'I agree to the terms of use',
                            'मैं उपयोग की शर्तें स्वीकार करता हूँ',
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => policy(c, privacy: true),
                      tooltip: c.tr('Privacy policy', 'गोपनीयता नीति'),
                      icon: const Icon(Icons.privacy_tip_outlined),
                    ),
                  ],
                ),
              ],
              if (login)
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    InkWell(
                      onTap: () => setState(() => remember = !remember),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Checkbox(
                            value: remember,
                            onChanged: (v) => setState(() => remember = v!),
                          ),
                          Text(c.tr('Remember me', 'याद रखें')),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: working ? null : () => change(AuthMode.forgot),
                      child: Text(c.l.forgot),
                    ),
                  ],
                )
              else
                small,
              ActionButton(
                action,
                Icons.arrow_forward_rounded,
                working ? null : () => authenticate(submit),
              ),
              if (auth &&
                  googleEnabled &&
                  !kIsWeb &&
                  defaultTargetPlatform == TargetPlatform.android) ...[
                gap,
                ActionButton(
                  c.l.google,
                  Icons.account_circle_outlined,
                  working
                      ? null
                      : () => authenticate(() async {
                          if (!login && !accepted) {
                            throw c.tr(
                              'Please accept the terms to continue.',
                              'शर्तें स्वीकार करें।',
                            );
                          }
                          state.remember = !login || remember;
                          await state.google();
                        }),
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
              if (serverSelectable && state.api.endpoint.isNotEmpty)
                TextButton.icon(
                  onPressed: working ? null : serverSettings,
                  icon: const Icon(Icons.dns_outlined, size: 16),
                  label: Text(
                    c.l.selectServer,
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
  late final input = TextEditingController(
    text: widget.state.api.endpoint.isEmpty
        ? usbApiUrl
        : widget.state.api.endpoint,
  );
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
            onPressed: busy
                ? null
                : () => input.text = apiUrl.isEmpty ? usbApiUrl : apiUrl,
            child: Text(apiUrl.isEmpty ? 'USB (ADB)' : c.l.otherServer),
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

  String? role;
  final selectedInterests = <String>{};
  late final name = TextEditingController(
        text: context.read<FarmState>().user?['name'],
      ),
      location = TextEditingController();
  final size = TextEditingController(), other = TextEditingController();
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
    final preferences = <String>{
      ...crops,
      ...other.text.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty),
    };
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
      if (!skip) ...{
        'preferredCrops': preferences.toList(),
        'region': location.text.trim(),
        'role': ?role,
        'interests': selectedInterests.toList(),
      },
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
        bottomNavigationBar: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 8, 22, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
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
                Text(c.l.optional, style: TextStyle(color: muted(c))),
              ],
            ),
          ),
        ),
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
                  height: step == 0 ? 112 : 92,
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
                        PreferenceCards(
                          role: role,
                          onTap: (v) => setState(() => role = v),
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
                        gap,
                        PreferenceCards(
                          selected: selectedInterests,
                          onTap: (v) => setState(() {
                            if (!selectedInterests.add(v)) {
                              selectedInterests.remove(v);
                            }
                          }),
                        ),
                      ],
                    ],
                  ),
                ),
                gap,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
