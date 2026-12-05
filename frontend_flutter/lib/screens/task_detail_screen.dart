import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/room.dart';
import '../providers/room_provider.dart';
import '../services/api_service.dart';

class TaskDetailScreen extends StatefulWidget {
  final String roomId, taskId;
  final ApiService? api;
  const TaskDetailScreen(
      {super.key, required this.roomId, required this.taskId, this.api});
  @override
  State<TaskDetailScreen> createState() => _TaskDetailScreenState();
}

class _TaskDetailScreenState extends State<TaskDetailScreen> {
  late final ApiService _api;
  final _note = TextEditingController();
  bool _busy = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _api = widget.api ?? ApiService.create();
  }

  @override
  void dispose() {
    _note.dispose();
    if (widget.api == null) _api.dispose();
    super.dispose();
  }

  Future<void> _act(Map<String, dynamic> action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final provider = context.read<RoomProvider>();
    try {
      if (provider.currentRoom?.id != widget.roomId) {
        throw Exception(
            'Le salon actif a changé. Retrouvez cette tâche dans son salon.');
      }
      final response =
          await _api.executeTaskAction(widget.roomId, widget.taskId, action);
      if (!mounted) return;
      provider.applyTaskUpdate(
          widget.roomId,
          WorkspaceTask.fromJson(
              Map<String, dynamic>.from(response['result'] as Map)));
      if (action['type'] == 'add_note') _note.clear();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _patch(WorkspaceTask task, {String? status, String? ownerId, String? ownerName}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final provider = context.read<RoomProvider>();
    final result = await provider.updateTask(task, status: status, ownerId: ownerId, ownerName: ownerName);
    if (mounted) {
      setState(() {
        _busy = false;
        if (result == null) {
          _error = provider.actionError ?? 'Modification non enregistrée.';
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<RoomProvider>();
    final matches = provider.tasks.where((task) => task.id == widget.taskId);
    final task = provider.currentRoom?.id == widget.roomId && matches.isNotEmpty
        ? matches.first
        : null;
    final theme = Theme.of(context);
    return Scaffold(
        appBar: AppBar(title: const Text('Détail de l’action')),
        body: task == null
            ? const Center(
                child: Text(
                    'Cette action n’est pas disponible dans le salon actif.'))
            : Center(
                child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 850),
                    child:
                        ListView(padding: const EdgeInsets.all(24), children: [
                      Text(task.title, style: theme.textTheme.headlineSmall),
                      const SizedBox(height: 12),
                      if (task.description.isNotEmpty) ...[
                        SelectableText(task.description),
                        const SizedBox(height: 24)
                      ],
                      if (_busy) const LinearProgressIndicator(),
                      if (_error != null)
                        Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Text(_error!,
                                style:
                                    TextStyle(color: theme.colorScheme.error))),
                      DropdownButtonFormField<String>(
                          key: ValueKey('status:${task.status}'),
                          initialValue: task.status,
                          decoration:
                              const InputDecoration(labelText: 'Avancement'),
                          items: const [
                            DropdownMenuItem(
                                value: 'todo', child: Text('À faire')),
                            DropdownMenuItem(
                                value: 'in_progress', child: Text('En cours')),
                            DropdownMenuItem(
                                value: 'blocked', child: Text('Bloquée')),
                            DropdownMenuItem(
                                value: 'done', child: Text('Terminée'))
                          ],
                          onChanged: _busy
                              ? null
                              : (value) {
                                  if (value != null) _patch(task, status: value);
                                }),
                      const SizedBox(height: 16),
                      DropdownButtonFormField<String>(
                          key: ValueKey('priority:${task.priority}'),
                          initialValue: task.priority,
                          decoration:
                              const InputDecoration(labelText: 'Priorité'),
                          items: const [
                            DropdownMenuItem(
                                value: 'low', child: Text('Basse')),
                            DropdownMenuItem(
                                value: 'medium', child: Text('Normale')),
                            DropdownMenuItem(
                                value: 'high', child: Text('Haute')),
                            DropdownMenuItem(
                                value: 'urgent', child: Text('Urgente'))
                          ],
                          onChanged: _busy
                              ? null
                              : (value) {
                                  if (value != null) {
                                    _act({
                                      'type': 'update_priority',
                                      'priority': value
                                    });
                                  }
                                }),
                      const SizedBox(height: 16),
                      DropdownButtonFormField<String>(
                          key: ValueKey('owner:${task.ownerId}'),
                          initialValue: provider.currentRoom!.members.any(
                                  (member) => member.userId == task.ownerId)
                              ? task.ownerId
                              : '',
                          decoration:
                              const InputDecoration(labelText: 'Responsable'),
                          items: [
                            const DropdownMenuItem(
                                value: '', child: Text('Non attribuée')),
                            for (final member in provider.currentRoom!.members)
                              DropdownMenuItem(
                                  value: member.userId,
                                  child: Text(member.displayName))
                          ],
                          onChanged: _busy
                              ? null
                              : (value) {
                                  if (value == null) return;
                              if (value.isEmpty) { _patch(task, ownerId: '', ownerName: ''); return; }
                                  final member = provider.currentRoom!.members
                                      .firstWhere(
                                          (member) => member.userId == value);
                                  _act({
                                    'type': 'reassign',
                                    'newOwnerId': value,
                                    'newOwnerName': member.displayName
                                  });
                                }),
                      const SizedBox(height: 16),
                      OutlinedButton.icon(
                          onPressed: _busy
                              ? null
                              : () async {
                                  final date = await showDatePicker(
                                      context: context,
                                      firstDate: DateTime(2020),
                                      lastDate: DateTime(2100),
                                      initialDate:
                                          task.dueDate ?? DateTime.now());
                                  if (date != null) {
                                    await _act({
                                      'type': 'defer',
                                      'deferUntil': date.toIso8601String()
                                    });
                                  }
                                },
                          icon: const Icon(Icons.calendar_today_outlined),
                          label: Text(task.dueDate == null
                              ? 'Définir une échéance'
                              : 'Échéance : ${task.dueDate!.toIso8601String().substring(0, 10)}')),
                      const SizedBox(height: 28),
                      Text('Notes et suivi', style: theme.textTheme.titleLarge),
                      const SizedBox(height: 12),
                      if (task.notes.isEmpty)
                        const Text(
                            'Ajoutez un point d’avancement ou expliquez ce qui bloque.'),
                      for (final note in task.notes)
                        Card(
                            child: ListTile(
                                title: Text(note['text']?.toString() ?? ''),
                                subtitle: Text(note['authorName']?.toString() ??
                                    'Membre'))),
                      const SizedBox(height: 16),
                      TextField(
                          controller: _note,
                          enabled: !_busy,
                          minLines: 2,
                          maxLines: 6,
                          maxLength: 2000,
                          decoration: const InputDecoration(
                              labelText: 'Ajouter une note')),
                      Align(
                          alignment: Alignment.centerLeft,
                          child: FilledButton(
                              onPressed: _busy
                                  ? null
                                  : () {
                                      if (_note.text.trim().isNotEmpty) {
                                        _act({
                                          'type': 'add_note',
                                          'note': _note.text.trim()
                                        });
                                      }
                                    },
                              child: const Text('Enregistrer la note'))),
                    ]))));
  }
}
