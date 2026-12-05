import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/room_provider.dart';
import '../services/project_service.dart';
import 'salon_chat_screen.dart';

class CopilotActionsScreen extends StatefulWidget {
  const CopilotActionsScreen({super.key});
  @override
  State<CopilotActionsScreen> createState() => _CopilotActionsScreenState();
}

class _CopilotActionsScreenState extends State<CopilotActionsScreen> {
  bool _busy = false;
  static const actions = [
    (
      'Préparer un brief',
      'Objectif, contexte, contraintes et points à valider.',
      Icons.description_outlined,
      'Rédige un brief structuré : objectif, contexte factuel, livrable attendu, contraintes, questions à résoudre.'
    ),
    (
      'Résumer pour un décideur',
      'L’essentiel pour arbitrer, avec les incertitudes.',
      Icons.summarize_outlined,
      'Rédige une synthèse exécutive : faits, options, arbitrages nécessaires, risques et prochaines actions.'
    ),
    (
      'Informer un client',
      'Un point d’avancement clair, à relire avant envoi.',
      Icons.mail_outline,
      'Prépare un brouillon de point client : réalisé, en cours, blocages, prochaines étapes. Aucun envoi externe ; ne promets pas de date non confirmée.'
    ),
    (
      'Préparer une passation',
      'Contexte, décisions et travail restant pour le relais.',
      Icons.swap_horiz,
      'Prépare une passation : contexte, décisions actées, livrables disponibles, tâches restantes, dépendances et questions ouvertes.'
    ),
    (
      'Préparer un point d’équipe',
      'Avancement, blocages et priorités de la journée.',
      Icons.groups_outlined,
      'Prépare un point d’équipe concis : avancées confirmées, tâches ouvertes, blocages, décisions nécessaires et trois priorités proposées.'
    ),
  ];
  Future<void> _launch((String, String, IconData, String) action) async {
    if (_busy) return;
    final input = TextEditingController();
    final contextText = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: Text(action.$1),
                content: SizedBox(
                    width: 520,
                    child: TextField(
                        controller: input,
                        autofocus: true,
                        minLines: 5,
                        maxLines: 12,
                        maxLength: 6000,
                        decoration: const InputDecoration(
                            labelText: 'Contexte et éléments à utiliser',
                            hintText:
                                'Ajoutez les faits, le destinataire et ce qui compte pour ce livrable.',
                            alignLabelWithHint: true))),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Annuler')),
                  FilledButton(
                      onPressed: () {
                        if (input.text.trim().isNotEmpty) {
                          Navigator.pop(ctx, input.text.trim());
                        }
                      },
                      child: const Text('Préparer le document'))
                ]));
    // Dialog animations can still hold the controller for this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => input.dispose());
    if (contextText == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final provider = context.read<RoomProvider>();
      if (!await provider.ensureCurrentRoom()) {
        throw Exception('Choisissez un salon pour partager ce livrable.');
      }
      final room = provider.currentRoom!;
      final sent = await provider.sendMessage(
          '/doc ${action.$4}\nUtilise aussi le contexte du salon. Sépare les faits établis des suggestions. N’invente ni engagement ni source.\nÉléments fournis par l’utilisateur :\n$contextText',
          displayName: ProjectService.currentDisplayName);
      if (!sent) {
        throw Exception(
            provider.sendError ?? 'La demande n’a pas été envoyée.');
      }
      if (mounted) {
        await Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => SalonChatScreen(room: room)));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', ''))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Préparer un livrable')),
      body: Center(
          child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1000),
              child: ListView(padding: const EdgeInsets.all(24), children: [
                Text('Du contexte à un document utile.',
                    style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 12),
                const Text(
                    'Choisissez un résultat, ajoutez les faits importants et retrouvez un document partagé dans votre salon. Vous pourrez le réviser et le valider avant de l’exporter.'),
                const SizedBox(height: 24),
                if (_busy) const LinearProgressIndicator(),
                for (final action in actions)
                  Card(
                      child: ListTile(
                          contentPadding: const EdgeInsets.all(20),
                          leading: Icon(action.$3),
                          title: Text(action.$1),
                          subtitle: Text(action.$2),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: _busy ? null : () => _launch(action))),
              ]))));
}
