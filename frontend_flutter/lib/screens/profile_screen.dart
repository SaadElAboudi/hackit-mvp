import 'package:flutter/material.dart';
import '../services/project_service.dart';
import 'account_screen.dart';

/// Profile & settings screen: update display name.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _nameCtrl = TextEditingController();
  bool _saving = false;
  String? _successMsg;

  @override
  void initState() {
    super.initState();
    _nameCtrl.text = ProjectService.currentDisplayName ?? '';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Le prénom ne peut pas être vide')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await ProjectService.setDisplayName(name);
      if (!mounted) return;
      setState(() => _successMsg = 'Profil mis à jour');
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(
        title: const Text('Profil & Paramètres'),
        backgroundColor: scheme.surface,
        elevation: 0,
        actions: [
          if (_successMsg != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Chip(
                label: Text(_successMsg!,
                    style: TextStyle(color: scheme.onPrimary, fontSize: 12)),
                backgroundColor: scheme.primary,
              ),
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Avatar
              Center(
                child: CircleAvatar(
                  radius: 40,
                  backgroundColor: scheme.primaryContainer,
                  child: Text(
                    (ProjectService.currentDisplayName ?? '?')[0].toUpperCase(),
                    style: TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.bold,
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 28),

              const _SectionTitle('Compte'),
              const SizedBox(height: 12),
              Text(ProjectService.account?['email']?.toString() ??
                  'Session invitée sur cet appareil'),
              const SizedBox(height: 12),
              if (ProjectService.account == null)
                OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => AccountScreen(onComplete: () {}))),
                    icon: const Icon(Icons.person_add_outlined),
                    label: const Text('Conserver mon travail avec un compte')),
              if (ProjectService.account != null)
                TextButton(
                    onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => AccountScreen(onComplete: () {}))),
                    child: const Text('Me reconnecter ou changer de compte')),
              if (ProjectService.account != null)
                TextButton(
                    onPressed: () => ProjectService.signOut(),
                    child: const Text('Déconnecter cet appareil')),
              if (ProjectService.account != null)
                OutlinedButton(
                    onPressed: () async {
                      final confirmed = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                                  title: const Text(
                                      'Déconnecter tous les appareils ?'),
                                  content: const Text(
                                      'Vous pourrez vous reconnecter avec votre adresse e-mail et votre mot de passe. Les données de vos salons sont conservées.'),
                                  actions: [
                                    TextButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, false),
                                        child: const Text('Annuler')),
                                    FilledButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, true),
                                        child: const Text('Déconnecter'))
                                  ]));
                      if (confirmed != true) return;
                      try {
                        await ProjectService.signOut(allDevices: true);
                      } catch (error) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context)
                              .showSnackBar(SnackBar(content: Text('$error')));
                        }
                      }
                    },
                    child: const Text('Déconnecter tous mes appareils')),
              const SizedBox(height: 24),
              const _SectionTitle('Identité'),
              const SizedBox(height: 12),
              const Text('Identifiant de cet appareil',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              SelectableText(
                  ProjectService.currentUserId ?? 'Session non initialisée'),
              const SizedBox(height: 8),
              const Text(
                  'Conservez cet identifiant pour demander une invitation ou un transfert d’accès au responsable de votre salon.'),
              const SizedBox(height: 12),
              TextField(
                controller: _nameCtrl,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Prénom / pseudo',
                  prefixIcon: Icon(Icons.person_outline_rounded),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 32),

              SizedBox(
                width: double.infinity,
                height: 50,
                child: FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.save_outlined),
                  label: Text(_saving ? 'Enregistrement…' : 'Enregistrer'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Text(
      text,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: scheme.primary,
        letterSpacing: 0.8,
      ),
    );
  }
}
