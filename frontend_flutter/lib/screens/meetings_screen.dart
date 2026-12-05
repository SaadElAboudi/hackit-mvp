import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import '../providers/room_provider.dart';
import '../services/api_service.dart';
import '../services/project_service.dart';
import 'execution_board_screen.dart';
import 'salon_chat_screen.dart';

class MeetingsScreen extends StatefulWidget {
  final http.Client? client;
  final Future<void> Function()? prepareSession;
  const MeetingsScreen({super.key, this.client, this.prepareSession});
  @override
  State<MeetingsScreen> createState() => _MeetingsScreenState();
}

class _MeetingsScreenState extends State<MeetingsScreen> {
  late final http.Client _client;
  final _scroll = ScrollController();
  final _title = TextEditingController();
  final _notes = TextEditingController();
  final _summary = TextEditingController();
  List<Map<String, dynamic>> _meetings = [];
  Map<String, dynamic>? _meeting;
  String? _roomId, _error;
  bool _busy = false, _dirty = false;
  @override
  void initState() {
    super.initState();
    _client = widget.client ?? http.Client();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _client.close();
    _scroll.dispose();
    _title.dispose();
    _notes.dispose();
    _summary.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> _request(String path,
      {String method = 'GET', Map<String, dynamic>? body}) async {
    await (widget.prepareSession ?? ProjectService.ensureSession)();
    final request = http.Request(method,
        Uri.parse('${ApiService.baseUrl}/api/rooms/$_roomId/meetings$path'));
    request.headers.addAll({
      'Content-Type': 'application/json',
      'Authorization': 'Bearer ${ProjectService.sessionToken}',
      'x-display-name': ProjectService.currentDisplayName ?? 'Utilisateur'
    });
    if (body != null) request.body = jsonEncode(body);
    final response = await http.Response.fromStream(
        await _client.send(request).timeout(const Duration(seconds: 90)));
    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode >= 400) {
      throw Exception(
          decoded['message'] ?? decoded['error'] ?? 'Opération impossible.');
    }
    return decoded;
  }

  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await work();
    } catch (error) {
      if (mounted) {
        setState(
            () => _error = error.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _load() => _run(() async {
        final provider = context.read<RoomProvider>();
        if (!await provider.ensureCurrentRoom()) {
          throw Exception('Choisissez un salon avant de préparer une réunion.');
        }
        _roomId = provider.currentRoom!.id;
        final response = await _request('');
        if (mounted) {
          setState(() => _meetings = (response['meetings'] as List)
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList());
        }
      });
  void _showMeeting(Map<String, dynamic> meeting) {
    final resetScroll = _meeting?['_id'] != meeting['_id'] || _meeting?['status'] != meeting['status'];
    _meeting = meeting;
    if (resetScroll) WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && _scroll.hasClients) _scroll.jumpTo(0); });
    _summary.text = meeting['summary'] as String? ?? '';
    _dirty = false;
  }

  Future<bool> _canDiscard() async {
    if (!_dirty) return true;
    return await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
                    title: const Text('Quitter sans enregistrer ?'),
                    content: const Text(
                        'Les dernières modifications de ce formulaire seront perdues.'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('Continuer à modifier')),
                      FilledButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('Quitter'))
                    ])) ??
        false;
  }

  Future<void> _generate() => _run(() async {
        if (_title.text.trim().isEmpty || _notes.text.trim().isEmpty) {
          throw Exception(
              'Ajoutez un titre et les notes ou la transcription de la réunion.');
        }
        final response = await _request('',
            method: 'POST',
            body: {'title': _title.text.trim(), 'notes': _notes.text.trim()});
        if (mounted) {
          setState(() => _showMeeting(
              Map<String, dynamic>.from(response['meeting'] as Map)));
        }
      });
  Future<void> _save({bool publish = false}) => _run(() async {
        final current = _meeting!;
        final id = current['_id'];
        final saved = await _request('/$id', method: 'PATCH', body: {
          'revision': current['revision'],
          'summary': _summary.text,
          'decisions': current['decisions'],
          'tasks': current['tasks']
        });
        if (!mounted) return;
        setState(() =>
            _showMeeting(Map<String, dynamic>.from(saved['meeting'] as Map)));
        if (publish) {
          final published = await _request('/$id/publish',
              method: 'POST', body: {'revision': _meeting!['revision']});
          if (!mounted) return;
          setState(() => _showMeeting(
              Map<String, dynamic>.from(published['meeting'] as Map)));
          final provider = context.read<RoomProvider>();
          if (provider.currentRoom?.id == _roomId) {
            await provider.openRoom(provider.currentRoom!);
          }
        }
      });
  Future<void> _open(Map<String, dynamic> item) async {
    if (!await _canDiscard()) return;
    await _run(() async {
      final response = await _request('/${item['_id']}');
      if (mounted) {
        setState(() => _showMeeting(
            Map<String, dynamic>.from(response['meeting'] as Map)));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final meeting = _meeting;
    final published = meeting?['status'] == 'published';
    final decisions = (meeting?['decisions'] as List? ?? []).cast<Map>();
    final tasks = (meeting?['tasks'] as List? ?? []).cast<Map>();
    final members = context.watch<RoomProvider>().currentRoom?.members ?? [];
    return PopScope(
        canPop: !_dirty && !_busy,
        onPopInvokedWithResult: (didPop, result) async {
          if (didPop || _busy) return;
          if (await _canDiscard() && context.mounted) {
            setState(() => _dirty = false);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (context.mounted) Navigator.pop(context);
            });
          }
        },
        child: Scaffold(
          appBar: AppBar(
              title: Text(meeting == null
                  ? 'Réunions et comptes rendus'
                  : meeting['title'].toString()),
              actions: [
                if (meeting != null)
                  TextButton(
                      onPressed: _busy
                          ? null
                          : () async {
                              if (await _canDiscard() && mounted) {
                                setState(() {
                                  _meeting = null;
                                  _dirty = false;
                                });
                                await _load();
                              }
                            },
                      child: const Text('Toutes les réunions'))
              ]),
          body: Center(
              child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1000),
                  child: ListView(controller: _scroll, padding: const EdgeInsets.all(24), children: [
                    if (_busy) ...[
                      const LinearProgressIndicator(),
                      const SizedBox(height: 16),
                      Text(meeting == null
                          ? 'Préparation du compte rendu… Vos notes restent dans le formulaire.'
                          : 'Enregistrement en cours…'),
                      const SizedBox(height: 16)
                    ],
                    if (_error != null) ...[
                      Text(_error!,
                          style: TextStyle(color: theme.colorScheme.error)),
                      const SizedBox(height: 20)
                    ],
                    if (meeting == null) ...[
                      Text('Une réunion utile continue après la discussion.',
                          style: theme.textTheme.headlineSmall),
                      const SizedBox(height: 12),
                      const Text(
                          'Collez vos notes. Vérifiez le compte rendu, retirez les propositions incorrectes, puis attribuez chaque action avant de publier. Aucune tâche n’est créée sans votre confirmation.'),
                      const SizedBox(height: 24),
                      TextField(
                          controller: _title,
                          enabled: !_busy,
                          maxLength: 180,
                          decoration: const InputDecoration(
                              labelText: 'Titre de la réunion'),
                          onChanged: (_) => setState(() => _dirty = true)),
                      const SizedBox(height: 12),
                      TextField(
                          controller: _notes,
                          enabled: !_busy,
                          minLines: 8,
                          maxLines: 18,
                          maxLength: 60000,
                          decoration: const InputDecoration(
                              labelText: 'Notes ou transcription',
                              alignLabelWithHint: true),
                          onChanged: (_) => setState(() => _dirty = true)),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                          onPressed: _busy ? null : _generate,
                          icon: const Icon(Icons.auto_awesome_outlined),
                          label: const Text('Préparer le compte rendu')),
                      const SizedBox(height: 32),
                      Text('Retrouver un compte rendu',
                          style: theme.textTheme.titleLarge),
                      const SizedBox(height: 12),
                      if (_meetings.isEmpty && !_busy)
                        const Text(
                            'Vos brouillons et comptes rendus publiés apparaîtront ici.'),
                      for (final item in _meetings)
                        Card(
                            child: ListTile(
                                title: Text(item['title'].toString()),
                                subtitle: Text(item['status'] == 'published'
                                    ? 'Publié · actions suivies dans le tableau'
                                    : 'Brouillon · à vérifier'),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: _busy ? null : () => _open(item))),
                    ] else ...[
                      if (published) ...[
                        Icon(Icons.check_circle_outline,
                            size: 40, color: theme.colorScheme.primary),
                        const SizedBox(height: 12),
                        Text('Compte rendu publié',
                            style: theme.textTheme.headlineSmall),
                        Text(
                            '${(meeting['publishedDecisionIds'] as List).length} décision(s) et ${(meeting['publishedTaskIds'] as List).length} action(s) créées. Une nouvelle ouverture ne les dupliquera pas.'),
                        const SizedBox(height: 16),
                        FilledButton(
                            onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                    builder: (_) =>
                                        const ExecutionBoardScreen())),
                            child: const Text('Suivre les actions')),
                        OutlinedButton.icon(onPressed: () { final room = context.read<RoomProvider>().currentRoom; if (room != null) Navigator.of(context).push(MaterialPageRoute(builder: (_) => SalonChatScreen(room: room))); }, icon: const Icon(Icons.description_outlined), label: const Text('Retrouver le document partagé')),
                      ] else
                        Text('Vérifier avant de publier',
                            style: theme.textTheme.headlineSmall),
                      const SizedBox(height: 20),
                      TextFormField(
                          controller: _summary,
                          readOnly: published || _busy,
                          minLines: 4,
                          maxLines: 12,
                          maxLength: 6000,
                          decoration:
                              const InputDecoration(labelText: 'Compte rendu'),
                          onChanged: (_) => setState(() => _dirty = true)),
                      const SizedBox(height: 24),
                      Text('Décisions', style: theme.textTheme.titleLarge),
                      for (final decision in decisions)
                        Card(
                            key: ObjectKey(decision),
                            child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      TextFormField(
                                          initialValue:
                                              decision['title']?.toString(),
                                          readOnly: published || _busy,
                                          decoration: const InputDecoration(
                                              labelText: 'Décision'),
                                          maxLength: 180,
                                          onChanged: (value) {
                                            decision['title'] = value;
                                            setState(() => _dirty = true);
                                          }),
                                      TextFormField(
                                          initialValue:
                                              decision['summary']?.toString(),
                                          readOnly: published || _busy,
                                          minLines: 1,
                                          maxLines: 5,
                                          maxLength: 2000,
                                          decoration: const InputDecoration(
                                              labelText: 'Contexte'),
                                          onChanged: (value) {
                                            decision['summary'] = value;
                                            setState(() => _dirty = true);
                                          }),
                                      Text(
                                          'Certitude de l’extraction : ${decision['confidence'] == 'high' ? 'élevée' : decision['confidence'] == 'low' ? 'à confirmer' : 'moyenne'}'),
                                      if (!published)
                                        TextButton.icon(
                                            onPressed: _busy
                                                ? null
                                                : () => setState(() {
                                                      final index = decisions
                                                          .indexOf(decision);
                                                      (meeting['decisions']
                                                              as List)
                                                          .removeAt(index);
                                                      for (final task
                                                          in tasks) {
                                                        final link =
                                                            task['decisionIndex']
                                                                    as int? ??
                                                                -1;
                                                        task['decisionIndex'] =
                                                            link == index
                                                                ? -1
                                                                : link > index
                                                                    ? link - 1
                                                                    : link;
                                                      }
                                                      _dirty = true;
                                                    }),
                                            icon: const Icon(
                                                Icons.delete_outline),
                                            label: const Text(
                                                'Retirer cette proposition')),
                                    ]))),
                      if (!published)
                        TextButton.icon(
                            onPressed: _busy
                                ? null
                                : () => setState(() {
                                      (meeting['decisions'] as List).add({
                                        'title': '',
                                        'summary': '',
                                        'confidence': 'high'
                                      });
                                      _dirty = true;
                                    }),
                            icon: const Icon(Icons.add),
                            label: const Text('Ajouter une décision')),
                      const SizedBox(height: 24),
                      Text('Actions à suivre',
                          style: theme.textTheme.titleLarge),
                      const SizedBox(height: 8),
                      const Text(
                          'Chaque action doit avoir un responsable du salon et une échéance avant publication.'),
                      for (final task in tasks)
                        Card(
                            key: ObjectKey(task),
                            child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      TextFormField(
                                          initialValue:
                                              task['title']?.toString(),
                                          readOnly: published || _busy,
                                          decoration: const InputDecoration(
                                              labelText: 'Action'),
                                          maxLength: 180,
                                          onChanged: (value) {
                                            task['title'] = value;
                                            setState(() => _dirty = true);
                                          }),
                                      DropdownButtonFormField<String>(
                                          initialValue: members.any((m) =>
                                                  m.userId == task['ownerId'])
                                              ? task['ownerId'] as String
                                              : '',
                                          isExpanded: true,
                                          decoration: const InputDecoration(
                                              labelText: 'Responsable'),
                                          items: [
                                            const DropdownMenuItem(
                                                value: '',
                                                child: Text('À attribuer')),
                                            for (final member in members)
                                              DropdownMenuItem(
                                                  value: member.userId,
                                                  child:
                                                      Text(member.displayName))
                                          ],
                                          onChanged: published || _busy
                                              ? null
                                              : (value) => setState(() {
                                                    task['ownerId'] = value;
                                                    _dirty = true;
                                                  })),
                                      const SizedBox(height: 12),
                                      OutlinedButton.icon(
                                          onPressed: published || _busy
                                              ? null
                                              : () async {
                                                  final date = await showDatePicker(
                                                      context: context,
                                                      firstDate: DateTime(2020),
                                                      lastDate: DateTime(2100),
                                                      initialDate: DateTime
                                                              .tryParse(task[
                                                                          'dueDate']
                                                                      ?.toString() ??
                                                                  '') ??
                                                          DateTime.now());
                                                  if (date != null && mounted) {
                                                    setState(() {
                                                      task['dueDate'] = date
                                                          .toIso8601String();
                                                      _dirty = true;
                                                    });
                                                  }
                                                },
                                          icon: const Icon(
                                              Icons.calendar_today_outlined),
                                          label: Text(task['dueDate'] == null
                                              ? 'Définir l’échéance'
                                              : task['dueDate']
                                                  .toString()
                                                  .substring(0, 10))),
                                      if (!published)
                                        TextButton.icon(
                                            onPressed: _busy
                                                ? null
                                                : () => setState(() {
                                                      (meeting['tasks'] as List)
                                                          .remove(task);
                                                      _dirty = true;
                                                    }),
                                            icon: const Icon(
                                                Icons.delete_outline),
                                            label: const Text(
                                                'Retirer cette action')),
                                    ]))),
                      if (!published) ...[
                        TextButton.icon(
                            onPressed: _busy
                                ? null
                                : () => setState(() {
                                      (meeting['tasks'] as List).add({
                                        'title': '',
                                        'description': '',
                                        'ownerId': '',
                                        'dueDate': null,
                                        'decisionIndex': -1
                                      });
                                      _dirty = true;
                                    }),
                            icon: const Icon(Icons.add),
                            label: const Text('Ajouter une action')),
                        const SizedBox(height: 24),
                        Wrap(spacing: 12, runSpacing: 12, children: [
                          OutlinedButton(
                              onPressed: _busy ? null : () => _save(),
                              child: const Text('Enregistrer le brouillon')),
                          FilledButton.icon(
                              onPressed:
                                  _busy ? null : () => _save(publish: true),
                              icon: const Icon(Icons.publish_outlined),
                              label: const Text('Publier et créer les actions'))
                        ]),
                      ],
                    ],
                  ]))),
        ));
  }
}
