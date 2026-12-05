import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:hackit_mvp_flutter/models/room.dart';
import 'package:hackit_mvp_flutter/providers/room_provider.dart';
import 'package:hackit_mvp_flutter/screens/meetings_screen.dart';

void main() {
  testWidgets(
      'generation is a draft and cannot create work without a separate publish action',
      (tester) async {
    final provider = RoomProvider()
      ..currentRoom = Room.fromJson({
        '_id': 'room',
        'name': 'Produit',
        'members': [
          {'userId': 'alice', 'displayName': 'Alice', 'role': 'owner'}
        ]
      });
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.method == 'GET')
        return http.Response(jsonEncode({'meetings': []}), 200);
      return http.Response(
          jsonEncode({
            'meeting': {
              '_id': 'meeting',
              'title': 'Point produit',
              'summary': 'Un brief à préparer.',
              'status': 'draft',
              'revision': 0,
              'decisions': [],
              'tasks': [
                {
                  'title': 'Préparer le brief',
                  'ownerId': '',
                  'dueDate': null,
                  'decisionIndex': -1
                }
              ]
            }
          }),
          201);
    });
    await tester.pumpWidget(ChangeNotifierProvider.value(
        value: provider,
        child: MaterialApp(
            home:
                MeetingsScreen(client: client, prepareSession: () async {}))));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'Point produit');
    await tester.enterText(
        find.byType(TextField).at(1), 'Préparer un brief pour le lancement.');
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Préparer le compte rendu'), 250, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Préparer le compte rendu'));
    await tester.pumpAndSettle();
    expect(find.text('Vérifier avant de publier'), findsOneWidget);
    expect(requests.where((request) => request.url.path.endsWith('/publish')),
        isEmpty);
    expect(requests.where((request) => request.method == 'POST').length, 1);
    await tester.scrollUntilVisible(
        find.text('Publier et créer les actions'), 250, scrollable: find.byType(Scrollable).first);
    expect(find.text('Publier et créer les actions'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    provider.dispose();
  });
}
