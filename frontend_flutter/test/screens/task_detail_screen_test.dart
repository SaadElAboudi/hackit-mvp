import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:hackit_mvp_flutter/models/room.dart';
import 'package:hackit_mvp_flutter/providers/room_provider.dart';
import 'package:hackit_mvp_flutter/services/api_service.dart';
import 'package:hackit_mvp_flutter/screens/task_detail_screen.dart';

class FakeTaskApi extends ApiService {
  final calls = <Map<String, dynamic>>[];
  FakeTaskApi() : super(MockClient((_) async => http.Response('{}', 200)));
  @override
  Future<Map<String, dynamic>> executeTaskAction(
      String roomId, String taskId, Map<String, dynamic> action) async {
    calls.add(action);
    return {
      'result': {
        '_id': taskId,
        'title': 'Valider le brief',
        'status': 'todo',
        'priority': action['priority'] ?? 'medium',
        'notes': action['type'] == 'add_note'
            ? [
                {'text': action['note'], 'authorName': 'Alice'}
              ]
            : []
      }
    };
  }
}

void main() {
  testWidgets(
      'a saved note is persisted through the API and rendered in the action context',
      (tester) async {
    final provider = RoomProvider()
      ..currentRoom = Room.fromJson({'_id': 'room', 'name': 'Produit'})
      ..tasks = [
        WorkspaceTask.fromJson({'_id': 'task', 'title': 'Valider le brief'})
      ];
    final api = FakeTaskApi();
    await tester.pumpWidget(ChangeNotifierProvider.value(
        value: provider,
        child: MaterialApp(
            home: TaskDetailScreen(roomId: 'room', taskId: 'task', api: api))));
    await tester.scrollUntilVisible(
        find.widgetWithText(TextField, 'Ajouter une note'), 250, scrollable: find.byType(Scrollable).first);
    await tester.enterText(find.widgetWithText(TextField, 'Ajouter une note'),
        'Brief relu, validation finale attendue.');
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Enregistrer la note'), 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enregistrer la note'));
    await tester.pumpAndSettle();
    expect(api.calls.single['type'], 'add_note');
    expect(provider.tasks.single.notes.single['text'],
        'Brief relu, validation finale attendue.');
    expect(
        find.text('Brief relu, validation finale attendue.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    provider.dispose();
    api.dispose();
  });
}
