import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hackit_mvp_flutter/screens/account_screen.dart';
import 'package:hackit_mvp_flutter/services/project_service.dart';

void main() {
  testWidgets(
      'registration displays recovery code and requires explicit acknowledgement before opening the workspace',
      (tester) async {
    ProjectService.account = null;
    int completed = 0, calls = 0;
    await tester.pumpWidget(MaterialApp(
        home: AccountScreen(
            onComplete: () => completed++,
            authenticate: (
                {required action,
                required email,
                required password,
                displayName,
                recoveryCode}) async {
              calls++;
              expect(action, 'register');
              expect(email, 'alice@example.com');
              expect(password, 'a long enough password');
              return '1234567890abcdef1234567890abcdef1234567890abcdef';
            })));
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Alice');
    await tester.enterText(fields.at(1), 'alice@example.com');
    await tester.enterText(fields.at(2), 'a long enough password');
    await tester.ensureVisible(find.text('Créer mon compte'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Créer mon compte'));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(completed, 0);
    expect(find.text('Conservez votre code de récupération'), findsOneWidget);
    await tester.tap(find.text('J’ai conservé mon code, continuer'));
    await tester.pumpAndSettle();
    expect(completed, 1);
  });
  testWidgets('invalid credentials stay in the form and show a useful error',
      (tester) async {
    ProjectService.account = null;
    await tester.pumpWidget(MaterialApp(
        home: AccountScreen(
            onComplete: () => fail('Should not complete'),
            authenticate: (
                    {required action,
                    required email,
                    required password,
                    displayName,
                    recoveryCode}) async =>
                throw Exception('Adresse ou mot de passe incorrect.'))));
    await tester.tap(find.text('J’ai déjà un compte'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'alice@example.com');
    await tester.enterText(fields.at(1), 'a long enough password');
    await tester.tap(find.text('Me connecter'));
    await tester.pumpAndSettle();
    expect(find.text('Adresse ou mot de passe incorrect.'), findsOneWidget);
    expect(find.text('Me connecter'), findsOneWidget);
  });
}
