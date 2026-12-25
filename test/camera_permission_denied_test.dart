import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libresco/ui/components/camera_permission_denied.dart';

void main() {
  testWidgets('affiche les actions et déclenche les callbacks',
      (tester) async {
    var settings = 0;
    var retry = 0;
    var back = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CameraPermissionDenied(
            onOpenSettings: () => settings++,
            onRetry: () => retry++,
            onBack: () => back++,
          ),
        ),
      ),
    );

    expect(find.text('Accès à la caméra requis'), findsOneWidget);
    expect(find.text('Ouvrir les Réglages'), findsOneWidget);
    expect(find.text('Réessayer'), findsOneWidget);
    expect(find.text('Retour à la connexion'), findsOneWidget);

    await tester.tap(find.text('Ouvrir les Réglages'));
    await tester.tap(find.text('Réessayer'));
    await tester.tap(find.text('Retour à la connexion'));
    await tester.pump();

    expect(settings, 1);
    expect(retry, 1);
    expect(back, 1);
  });
}
