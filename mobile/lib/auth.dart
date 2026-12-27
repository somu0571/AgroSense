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
  bool hidden = true;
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
      AuthMode.login => 'Welcome back',
      AuthMode.signup => 'Grow with us',
      AuthMode.forgot => 'Forgot password?',
      AuthMode.reset => 'Reset password',
    };
    final action = switch (mode) {
      AuthMode.login => 'Sign in',
      AuthMode.signup => 'Create account',
      AuthMode.forgot => 'Send reset code',
      AuthMode.reset => 'Save new password',
    };
    return Scaffold(
      body: SafeArea(
        child: Frame(
          ListView(
            padding: const EdgeInsets.all(22),
            children: [
              const FarmArt(
                height: 164,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.eco_rounded, size: 40, color: lime),
                    small,
                    Text(
                      'AgroSense AI',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1,
                      ),
                    ),
                    Text('Your field companion'),
                  ],
                ),
              ),
              const SizedBox(height: 26),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 260),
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
                    ? (login
                          ? 'Sign in to check your crops and farm journal.'
                          : 'Keep your scans, weather and farm notes in one place.')
                    : mode == AuthMode.forgot
                    ? 'We’ll email you a single-use code.'
                    : 'Enter the code from your email within 15 minutes.',
                style: TextStyle(color: muted(c)),
              ),
              if (state.problem != null)
                Text(
                  state.problem!,
                  style: TextStyle(color: Theme.of(c).colorScheme.error),
                ),
              const SizedBox(height: 22),
              TextField(
                controller: email,
                autofillHints: const [AutofillHints.email],
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Email',
                  prefixIcon: Icon(Icons.alternate_email_rounded),
                ),
              ),
              if (mode == AuthMode.reset) ...[
                gap,
                TextField(
                  controller: code,
                  decoration: const InputDecoration(labelText: 'Reset code'),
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
                    labelText: login ? 'Password' : 'Password · 8+ characters',
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      tooltip: 'Show or hide password',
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
                    onPressed: () => change(AuthMode.forgot),
                    child: const Text('Forgot password?'),
                  ),
                )
              else
                gap,
              ActionButton(action, Icons.arrow_forward_rounded, submit),
              if (auth) ...[
                gap,
                OutlinedButton.icon(
                  onPressed: () => runAction(c, state.google),
                  icon: const Icon(Icons.account_circle_outlined),
                  label: const Text('Continue with Google'),
                ),
              ],
              small,
              TextButton(
                onPressed: () =>
                    change(login ? AuthMode.signup : AuthMode.login),
                child: Text(
                  login
                      ? 'New to AgroSense? Create account'
                      : 'Back to sign in',
                ),
              ),
              if (mode == AuthMode.forgot)
                TextButton(
                  onPressed: () => change(AuthMode.reset),
                  child: const Text('I already have a code'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class LanguagePicker extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChange;
  const LanguagePicker(this.value, this.onChange, {super.key});
  @override
  Widget build(BuildContext c) => DropdownButtonFormField<String>(
    initialValue: value,
    decoration: const InputDecoration(
      labelText: 'Assistant language',
      prefixIcon: Icon(Icons.translate_rounded),
    ),
    items: [
      for (final lang in languages)
        DropdownMenuItem(value: lang, child: Text(lang)),
    ],
    onChanged: (v) => onChange(v!),
  );
}

class Welcome extends StatefulWidget {
  const Welcome({super.key});
  @override
  State<Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends State<Welcome> {
  int step = 0;
  String language = 'English';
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
          'name': 'My farm',
          'location': location.text.trim(),
          'acres': acres,
          'crops': [
            for (final n in names) {'name': n},
          ],
        });
      }
    }
    await s.profile({
      'name': name.text.trim().isEmpty ? 'Farmer' : name.text.trim(),
      'language': language,
      'onboarded': true,
    });
  }

  @override
  Widget build(BuildContext c) {
    final text = Theme.of(c).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Frame(
          ListView(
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
                      'Your farm  /  ${step + 1} of 3',
                      style: text.titleMedium,
                    ),
                  ),
                  TextButton(
                    onPressed: () => runAction(c, () => finish(skip: true)),
                    child: const Text('Skip setup'),
                  ),
                ],
              ),
              small,
              TweenAnimationBuilder<double>(
                duration: const Duration(milliseconds: 340),
                tween: Tween(end: (step + 1) / 3),
                builder: (_, v, child) => LinearProgressIndicator(
                  value: v,
                  borderRadius: curve,
                  minHeight: 6,
                  color: fresh,
                ),
              ),
              gap,
              const FarmArt(height: 160),
              const SizedBox(height: 26),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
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
                      [
                        'Let’s get acquainted',
                        'Where do you grow?',
                        'What’s growing?',
                      ][step],
                      style: text.headlineMedium,
                    ),
                    small,
                    Text(
                      [
                        'Choose a name and the language for AI replies.',
                        'A nearby town helps us find your local forecast.',
                        'Select your crops. You can add planting dates later.',
                      ][step],
                      style: TextStyle(color: muted(c)),
                    ),
                    gap,
                    if (step == 0) ...[
                      TextField(
                        controller: name,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Your name',
                        ),
                      ),
                      gap,
                      LanguagePicker(
                        language,
                        (v) => setState(() => language = v),
                      ),
                    ],
                    if (step == 1) ...[
                      TextField(
                        controller: location,
                        decoration: const InputDecoration(
                          labelText: 'Town or city',
                          prefixIcon: Icon(Icons.place_outlined),
                        ),
                      ),
                      gap,
                      TextField(
                        controller: size,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Farm size',
                          suffixText: 'acres',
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
                              label: Text(name),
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
                        decoration: const InputDecoration(
                          labelText: 'Other crops, separated by commas',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 26),
              ActionButton(
                step == 2 ? 'Open my dashboard' : 'Continue',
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
                child: Text(
                  'All details are optional',
                  style: TextStyle(color: muted(c)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
