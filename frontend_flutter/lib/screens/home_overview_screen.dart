import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/room_provider.dart';
import '../services/project_service.dart';
import 'execution_board_screen.dart';
import 'task_detail_screen.dart';
import 'inbox_screen.dart';
import 'meetings_screen.dart';
import 'copilot_actions_screen.dart';
import 'ops_hub_screen.dart';

class HomeOverviewScreen extends StatefulWidget {
  final VoidCallback onOpenPriorities, onOpenSalons;
  const HomeOverviewScreen(
      {super.key, required this.onOpenPriorities, required this.onOpenSalons});
  @override
  State<HomeOverviewScreen> createState() => _HomeOverviewScreenState();
}

class _HomeOverviewScreenState extends State<HomeOverviewScreen> {
  bool _refreshing = false;
  Future<void> _refresh() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      final prov = context.read<RoomProvider>();
      await prov.loadRooms(force: true);
      if (prov.roomsError != null) return;
      if (prov.currentRoom != null) await prov.openRoom(prov.currentRoom!);
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  void _open(Widget screen) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
  @override
  Widget build(BuildContext context) {
    final prov = context.watch<RoomProvider>();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final active = prov.currentRoom;
    final open = prov.tasks.where((t) => t.status != 'done').toList();
    final blocked = open.where((t) => t.status == 'blocked').length;
    final overdue = open
        .where((t) => t.dueDate != null && t.dueDate!.isBefore(DateTime.now()))
        .length;
    final name = ProjectService.currentDisplayName ?? '';
    final error = prov.roomsError ?? prov.messagesError;
    return Scaffold(
      appBar: AppBar(title: const Text('Vue d’ensemble'), actions: [
        IconButton(
            tooltip: 'Actualiser',
            onPressed: _refreshing ? null : _refresh,
            icon: _refreshing
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.refresh_rounded)),
        const SizedBox(width: 12),
      ]),
      body: RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(24),
            children: [
              Center(
                  child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1120),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                                name.isEmpty
                                    ? 'Votre travail, au clair.'
                                    : 'Bonjour $name.',
                                style: theme.textTheme.headlineMedium
                                    ?.copyWith(fontWeight: FontWeight.w800)),
                            const SizedBox(height: 8),
                            Text(
                                'Un contexte partagé. Des décisions claires. Des actions suivies.',
                                style: theme.textTheme.bodyLarge
                                    ?.copyWith(color: scheme.onSurfaceVariant)),
                            const SizedBox(height: 28),
                            if (prov.loadingRooms || prov.loadingMessages)
                              const LinearProgressIndicator(),
                            if (error != null) ...[
                              _Panel(
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                    Icon(Icons.cloud_off_outlined,
                                        color: scheme.error),
                                    const SizedBox(height: 12),
                                    Text(
                                        'Votre espace est momentanément indisponible',
                                        style: theme.textTheme.titleMedium),
                                    const SizedBox(height: 8),
                                    const Text(
                                        'Vérifiez votre connexion, puis réessayez. Vos données restent conservées.'),
                                    const SizedBox(height: 12),
                                    OutlinedButton.icon(
                                        onPressed:
                                            _refreshing ? null : _refresh,
                                        icon: const Icon(Icons.refresh),
                                        label: const Text('Réessayer')),
                                    ExpansionTile(
                                        title:
                                            const Text('Détails de l’erreur'),
                                        children: [SelectableText(error)]),
                                  ])),
                              const SizedBox(height: 20),
                            ],
                            if (active == null &&
                                !prov.loadingRooms &&
                                error == null)
                              _Panel(
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                    Icon(Icons.forum_outlined,
                                        color: scheme.primary, size: 36),
                                    const SizedBox(height: 16),
                                    Text('Commencez par un salon d’équipe',
                                        style: theme.textTheme.headlineSmall),
                                    const SizedBox(height: 8),
                                    const Text(
                                        'Créez un salon pour votre projet, invitez un collègue et transformez votre échange en un premier document partagé.'),
                                    const SizedBox(height: 20),
                                    FilledButton.icon(
                                        onPressed: widget.onOpenSalons,
                                        icon: const Icon(Icons.add),
                                        label: const Text(
                                            'Créer ou rejoindre un salon')),
                                  ])),
                            if (active != null) ...[
                              _Panel(
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                    Text('ESPACE ACTIF',
                                        style: theme.textTheme.labelLarge
                                            ?.copyWith(
                                                color: scheme.primary,
                                                letterSpacing: 1.2)),
                                    const SizedBox(height: 8),
                                    Wrap(
                                        spacing: 20,
                                        runSpacing: 12,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Text(active.name,
                                              style: theme
                                                  .textTheme.headlineSmall
                                                  ?.copyWith(
                                                      fontWeight:
                                                          FontWeight.w700)),
                                          TextButton.icon(
                                              onPressed: widget.onOpenSalons,
                                              icon:
                                                  const Icon(Icons.swap_horiz),
                                              label: const Text(
                                                  'Changer de salon')),
                                        ]),
                                    const SizedBox(height: 16),
                                    Wrap(
                                        spacing: 12,
                                        runSpacing: 12,
                                        children: [
                                          _Metric(
                                              label: 'Actions ouvertes',
                                              value: '${open.length}',
                                              color: scheme.primary),
                                          _Metric(
                                              label: 'Bloquées',
                                              value: '$blocked',
                                              color: blocked > 0
                                                  ? scheme.error
                                                  : scheme.onSurfaceVariant),
                                          _Metric(
                                              label: 'En retard',
                                              value: '$overdue',
                                              color: overdue > 0
                                                  ? scheme.error
                                                  : scheme.onSurfaceVariant),
                                          _Metric(
                                              label: 'Décisions',
                                              value: '${prov.decisions.length}',
                                              color: scheme.tertiary),
                                        ]),
                                    const SizedBox(height: 24),
                                    Wrap(
                                        spacing: 12,
                                        runSpacing: 12,
                                        children: [
                                          FilledButton.icon(
                                              onPressed:
                                                  widget.onOpenPriorities,
                                              icon: const Icon(
                                                  Icons.today_outlined),
                                              label: const Text(
                                                  'Organiser ma journée')),
                                          OutlinedButton.icon(
                                              onPressed: () => _open(
                                                  const ExecutionBoardScreen()),
                                              icon: const Icon(
                                                  Icons.view_kanban_outlined),
                                              label: const Text(
                                                  'Voir les actions')),
                                        ]),
                                  ])),
                              const SizedBox(height: 28),
                              Text('À faire avancer',
                                  style: theme.textTheme.titleLarge
                                      ?.copyWith(fontWeight: FontWeight.w700)),
                              const SizedBox(height: 12),
                              if (open.isEmpty)
                                _Panel(
                                    child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                      const Text(
                                          'Aucune action ouverte dans ce salon.'),
                                      const SizedBox(height: 8),
                                      const Text(
                                          'Dans la conversation, utilisez /decide pour extraire les décisions, puis attribuez les actions et leurs échéances.'),
                                      const SizedBox(height: 12),
                                      TextButton(
                                          onPressed: widget.onOpenSalons,
                                          child: const Text(
                                              'Retrouver la conversation')),
                                    ])),
                              for (final task in open.take(5))
                                Card(
                                    child: ListTile(
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 20, vertical: 8),
                                  leading: Icon(
                                      task.status == 'blocked'
                                          ? Icons.block_outlined
                                          : Icons.radio_button_unchecked,
                                      color: task.status == 'blocked'
                                          ? scheme.error
                                          : scheme.primary),
                                  title: Text(task.title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis),
                                  subtitle: Text(task.ownerName.isEmpty
                                      ? 'Responsable à définir'
                                      : task.ownerName),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: () => _open(TaskDetailScreen(
                                      roomId: active.id, taskId: task.id)),
                                )),
                              const SizedBox(height: 24),
                              _Entry(
                                  icon: Icons.auto_awesome_outlined,
                                  title: 'Préparer un livrable',
                                  subtitle:
                                      'Brief, synthèse, point client ou passation.',
                                  onTap: () =>
                                      _open(const CopilotActionsScreen())),
                              _Entry(
                                  icon: Icons.groups_outlined,
                                  title: 'Transformer une réunion en actions',
                                  subtitle:
                                      'Vérifier le compte rendu, attribuer et publier.',
                                  onTap: () => _open(const MeetingsScreen())),
                              _Entry(
                                  icon: Icons.inbox_outlined,
                                  title: 'Demandes à traiter',
                                  subtitle:
                                      'Attribuer, convertir en tâche ou reporter.',
                                  onTap: () => _open(const InboxScreen())),
                              _Entry(
                                  icon: Icons.insights_outlined,
                                  title: 'Pilotage de l’équipe',
                                  subtitle:
                                      'Blocages, qualité des réponses et exports.',
                                  onTap: () => _open(const OpsHubScreen())),
                            ],
                          ])))
            ],
          )),
    );
  }
}

class _Panel extends StatelessWidget {
  final Widget child;
  const _Panel({required this.child});
  @override
  Widget build(BuildContext context) => Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          border:
              Border.all(color: Theme.of(context).colorScheme.outlineVariant),
          borderRadius: BorderRadius.circular(20)),
      child: child);
}

class _Metric extends StatelessWidget {
  final String label, value;
  final Color color;
  const _Metric(
      {required this.label, required this.value, required this.color});
  @override
  Widget build(BuildContext context) => Container(
      constraints: const BoxConstraints(minWidth: 132),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: color.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(value,
            style: TextStyle(
                fontSize: 28, fontWeight: FontWeight.w800, color: color)),
        const SizedBox(height: 4),
        Text(label)
      ]));
}

class _Entry extends StatelessWidget {
  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;
  const _Entry(
      {required this.icon,
      required this.title,
      required this.subtitle,
      required this.onTap});
  @override
  Widget build(BuildContext context) => Card(
      child: ListTile(
          contentPadding: const EdgeInsets.all(20),
          leading: Icon(icon),
          title: Text(title),
          subtitle: Text(subtitle),
          onTap: onTap));
}
