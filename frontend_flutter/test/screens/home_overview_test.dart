import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:hackit_mvp_flutter/models/room.dart';
import 'package:hackit_mvp_flutter/providers/room_provider.dart';
import 'package:hackit_mvp_flutter/screens/home_overview_screen.dart';
import 'package:hackit_mvp_flutter/theme/app_theme.dart';

void main() {
  for (final width in [390.0, 1280.0]) {
    testWidgets('overview shows actionable work without overflow at $width', (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final provider = RoomProvider();
      provider.currentRoom = Room.fromJson({'_id': 'demo', 'name': 'Lancement produit'});
      provider.tasks = [WorkspaceTask.fromJson({'_id': 'task', 'title': 'Valider le brief de lancement', 'status': 'blocked', 'ownerName': 'Alice'})];
      int opened = 0;
      final capture = GlobalKey();
      await tester.pumpWidget(ChangeNotifierProvider.value(value: provider, child: MaterialApp(theme: AppTheme.lightTheme, home: RepaintBoundary(key: capture, child: HomeOverviewScreen(onOpenPriorities: () => opened++, onOpenSalons: () {})))));
      await tester.pumpAndSettle();
      expect(find.text('Lancement produit'), findsOneWidget);
      expect(find.text('Actions ouvertes'), findsOneWidget);
      await tester.ensureVisible(find.text('Organiser ma journée'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Organiser ma journée'));
      expect(opened, 1);
      expect(tester.takeException(), isNull);
      if (const bool.fromEnvironment('CAPTURE_PREVIEW') && width == 1280) {
        final boundary = capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 1);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          await File('/private/tmp/hackit-overview.png').writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
      }
      await tester.pumpWidget(const SizedBox.shrink());
      provider.dispose();
    });
  }
  testWidgets('backend failure has a retry action and never presents fake empty metrics', (tester) async {
    final provider = RoomProvider()..roomsError = 'Connexion interrompue';
    await tester.pumpWidget(ChangeNotifierProvider.value(value: provider, child: MaterialApp(home: HomeOverviewScreen(onOpenPriorities: () {}, onOpenSalons: () {}))));
    expect(find.text('Réessayer'), findsOneWidget);
    expect(find.text('Actions ouvertes'), findsNothing);
    expect(find.text('Créer ou rejoindre un salon'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    provider.dispose();
  });
}
