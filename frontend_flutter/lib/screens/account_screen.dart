import 'package:flutter/material.dart';
import '../services/project_service.dart';

class AccountScreen extends StatefulWidget {
  final VoidCallback onComplete;
  final Future<String?> Function(
      {required String action,
      required String email,
      required String password,
      String? displayName,
      String? recoveryCode})? authenticate;
  const AccountScreen({super.key, required this.onComplete, this.authenticate});
  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController(text: ProjectService.currentDisplayName);
  final _recovery = TextEditingController();
  String _mode = ProjectService.account == null ? 'register' : 'login';
  String? _error, _newCode;
  bool _busy = false, _obscure = true;
  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _name.dispose();
    _recovery.dispose();
    super.dispose();
  }

  void _complete() {
    widget.onComplete();
    ProjectService.identityRevision.value++;
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final code = await (widget.authenticate ?? ProjectService.authenticate)(
          action: _mode,
          email: _email.text.trim(),
          password: _password.text,
          displayName: _name.text.trim(),
          recoveryCode: _recovery.text);
      if (!mounted) return;
      if (code != null) {
        setState(() => _newCode = code);
      } else {
        _complete();
      }
    } catch (error) {
      if (mounted) {
        setState(
            () => _error = error.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Votre espace Hackit')),
        body: Center(
            child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: _newCode != null
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                              const Icon(Icons.key_outlined, size: 40),
                              const SizedBox(height: 20),
                              Text('Conservez votre code de récupération',
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineSmall),
                              const SizedBox(height: 12),
                              const Text(
                                  'Enregistrez-le dans votre gestionnaire de mots de passe. Il permet de définir un nouveau mot de passe si vous l’oubliez. Ce code ne sera plus affiché ; il est remplacé après chaque récupération.'),
                              const SizedBox(height: 20),
                              SelectableText(_newCode!,
                                  style: const TextStyle(
                                      fontFamily: 'monospace', fontSize: 18)),
                              const SizedBox(height: 24),
                              FilledButton(
                                  onPressed: _complete,
                                  child: const Text(
                                      'J’ai conservé mon code, continuer')),
                            ])
                      : Form(
                          key: _form,
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                    _mode == 'register'
                                        ? 'Retrouvez votre travail, partout.'
                                        : _mode == 'recover'
                                            ? 'Récupérer mon compte'
                                            : 'Heureux de vous retrouver.',
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineSmall),
                                const SizedBox(height: 12),
                                Text(_mode == 'register'
                                    ? 'Un compte conserve vos salons lorsque vous changez d’appareil. Vos salons invités actuels restent associés à votre identité.'
                                    : _mode == 'recover'
                                        ? 'Utilisez votre code personnel pour définir un nouveau mot de passe. Les autres sessions seront révoquées.'
                                        : 'Connectez-vous pour retrouver les salons de ce compte. Les espaces d’une autre identité ne sont pas fusionnés automatiquement.'),
                                const SizedBox(height: 24),
                                if (_mode == 'register') ...[
                                  TextFormField(
                                      controller: _name,
                                      decoration: const InputDecoration(
                                          labelText: 'Votre nom'),
                                      validator: (v) =>
                                          (v?.trim().length ?? 0) < 2
                                              ? 'Au moins 2 caractères'
                                              : null),
                                  const SizedBox(height: 16)
                                ],
                                TextFormField(
                                    controller: _email,
                                    keyboardType: TextInputType.emailAddress,
                                    autofillHints: const [AutofillHints.email],
                                    decoration: const InputDecoration(
                                        labelText: 'Adresse e-mail'),
                                    validator: (v) =>
                                        RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                                                .hasMatch(v?.trim() ?? '')
                                            ? null
                                            : 'Adresse invalide'),
                                const SizedBox(height: 16),
                                TextFormField(
                                    controller: _password,
                                    obscureText: _obscure,
                                    autofillHints: [
                                      _mode == 'login'
                                          ? AutofillHints.password
                                          : AutofillHints.newPassword
                                    ],
                                    decoration: InputDecoration(
                                        labelText: _mode == 'recover'
                                            ? 'Nouveau mot de passe'
                                            : 'Mot de passe',
                                        helperText: 'Au moins 12 caractères',
                                        suffixIcon: IconButton(
                                            tooltip: _obscure
                                                ? 'Afficher'
                                                : 'Masquer',
                                            onPressed: () => setState(
                                                () => _obscure = !_obscure),
                                            icon: Icon(_obscure
                                                ? Icons.visibility_outlined
                                                : Icons
                                                    .visibility_off_outlined))),
                                    validator: (v) => (v?.length ?? 0) < 12
                                        ? 'Au moins 12 caractères'
                                        : null),
                                const SizedBox(height: 16),
                                if (_mode == 'recover') ...[
                                  TextFormField(
                                      controller: _recovery,
                                      decoration: const InputDecoration(
                                          labelText: 'Code de récupération'),
                                      validator: (v) => (v
                                                      ?.replaceAll(
                                                          RegExp(r'[\s-]'), '')
                                                      .length ??
                                                  0) !=
                                              48
                                          ? 'Saisissez les 48 caractères du code'
                                          : null),
                                  const SizedBox(height: 16)
                                ],
                                if (_error != null)
                                  Padding(
                                      padding:
                                          const EdgeInsets.only(bottom: 16),
                                      child: Text(_error!,
                                          style: TextStyle(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .error))),
                                FilledButton(
                                    onPressed: _busy ? null : _submit,
                                    child: Text(_busy
                                        ? 'Connexion en cours…'
                                        : _mode == 'register'
                                            ? 'Créer mon compte'
                                            : _mode == 'recover'
                                                ? 'Définir mon nouveau mot de passe'
                                                : 'Me connecter')),
                                TextButton(
                                    onPressed: _busy
                                        ? null
                                        : () => setState(() {
                                              _mode = _mode == 'register'
                                                  ? 'login'
                                                  : 'register';
                                              _error = null;
                                            }),
                                    child: Text(_mode == 'register'
                                        ? 'J’ai déjà un compte'
                                        : 'Créer un compte')),
                                if (_mode == 'login')
                                  TextButton(
                                      onPressed: _busy
                                          ? null
                                          : () => setState(() {
                                                _mode = 'recover';
                                                _error = null;
                                              }),
                                      child: const Text('Mot de passe oublié')),
                              ])),
                ))),
      );
}
