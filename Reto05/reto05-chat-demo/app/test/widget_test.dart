// Comprueba que la primera pantalla se dibuja con su logo (sin conectar a nada).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:udit_chat/main.dart';

void main() {
  testWidgets('La pantalla inicial muestra el logo y pide el nombre', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: tema, home: const PantallaNombre()));
    expect(find.bySemanticsLabel('Chateando'), findsOneWidget);
    expect(find.text('Tu nombre'), findsOneWidget);
    expect(find.text('Entrar'), findsOneWidget);
  });
}
