// Pruebas de la app sin conectarse a ningún servidor.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:udit_chat/chat.dart';
import 'package:udit_chat/conexion.dart';
import 'package:udit_chat/entrada.dart';
import 'package:udit_chat/main.dart';

void main() {
  testWidgets('La entrada pide mote y contraseña, y crear cuenta pide repetirla', (tester) async {
    SharedPreferences.setMockInitialValues({}); // sin sesión guardada: no se conecta sola
    await tester.pumpWidget(MaterialApp(theme: tema, home: const PantallaEntrada()));
    await tester.pump();
    expect(find.bySemanticsLabel('Chateando'), findsOneWidget);
    expect(find.text('MOTE'), findsOneWidget);
    expect(find.text('CONTRASEÑA'), findsOneWidget);
    expect(find.text('REPITE LA CONTRASEÑA'), findsNothing);

    await tester.ensureVisible(find.text('CREAR CUENTA').first);
    await tester.tap(find.text('CREAR CUENTA').first);
    await tester.pump();
    expect(find.text('REPITE LA CONTRASEÑA'), findsOneWidget);
  });

  test('Un chat privado tiene el mismo id lo abra quien lo abra', () {
    expect(privada('Lucia', 'Adrian'), 'priv-Adrian-Lucia');
    expect(privada('Adrian', 'Lucia'), 'priv-Adrian-Lucia');
  });

  test('Los canales de un grupo usan el mismo formato que el servidor', () {
    final g = Grupo.desdeJson({
      'id': 'k3x9qa', 'nombre': 'DAM 2', 'creador': 'Ana',
      'miembros': ['Ana'], 'canales': ['general'],
    });
    expect(g.conversacion('general'), 'g-k3x9qa-general');
  });

  test('El emoji se mete donde está el cursor', () {
    const antes = TextEditingValue(text: 'hola mundo', selection: TextSelection.collapsed(offset: 4));
    final despues = insertarEmoji(antes, '😀');
    expect(despues.text, 'hola😀 mundo');
    expect(despues.selection.baseOffset, 4 + '😀'.length);
  });

  test('La duración de las notas de voz se ve como en un reproductor', () {
    expect(minutos(7), '0:07');
    expect(minutos(75), '1:15');
  });
}
