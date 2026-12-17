import 'package:flutter/material.dart';

import 'entrada.dart';

// =============================================================================
// CHATEANDO · app Flutter del chat en tiempo real
//
// El código está repartido en 5 archivos:
//   main.dart       arranque, colores, tema y piezas de diseño (este archivo)
//   conexion.dart   la conexión WebSocket con el servidor y TODO el estado
//   entrada.dart    pantalla 1: entrar o crear cuenta (mote + contraseña)
//   principal.dart  pantalla 2, estilo Discord: grupos, canales y privados
//   chat.dart       una conversación: mensajes, emojis, fotos y notas de voz
// =============================================================================

void main() {
  runApp(MaterialApp(
    title: 'Chateando',
    theme: tema,
    debugShowCheckedModeBanner: false,
    home: const PantallaEntrada(),
  ));
}

// -----------------------------------------------------------------------------
// Colores: estética ciberpunk (negro, amarillo neón y cian)
// -----------------------------------------------------------------------------
const Color amarillo = Color(0xFFF7E600);
const Color cian = Color(0xFF00F0FF);
const Color magenta = Color(0xFFFF2A6D);
const Color verde = Color(0xFF3DFF8A);
const Color naranja = Color(0xFFFF8A00);
const Color negro = Color(0xFF07070C);
const Color panel = Color(0xFF0E0E16);   // columnas laterales
const Color panel2 = Color(0xFF15151F);  // campos de texto y tarjetas
const Color borde = Color(0xFF2A2A3A);
const Color textoSuave = Color(0xFF8A8AA0);

// Tipografías incluidas en la app (carpeta fonts/, licencia SIL OFL).
const String fuenteTitulos = 'Orbitron';
const String fuenteMono = 'ShareTechMono';

/// El tema: lo que tienen por defecto todos los textos, campos, barras...
final ThemeData tema = ThemeData(
  useMaterial3: true,
  brightness: Brightness.dark,
  fontFamily: 'Rajdhani',
  scaffoldBackgroundColor: negro,
  colorScheme: const ColorScheme.dark(
    primary: amarillo,
    onPrimary: negro,
    secondary: cian,
    onSecondary: negro,
    error: magenta,
    surface: panel,
  ),
  textTheme: const TextTheme(
    bodyMedium: TextStyle(fontSize: 17, fontWeight: FontWeight.w500),
    bodyLarge: TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
    titleMedium: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
  ),
  appBarTheme: const AppBarTheme(
    backgroundColor: panel,
    foregroundColor: Colors.white,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
  ),
  inputDecorationTheme: const InputDecorationTheme(
    filled: true,
    fillColor: panel2,
    hintStyle: TextStyle(color: textoSuave),
    labelStyle: TextStyle(color: textoSuave, fontFamily: fuenteMono, letterSpacing: 1.5),
    contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    border: OutlineInputBorder(borderRadius: BorderRadius.zero, borderSide: BorderSide(color: borde)),
    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.zero, borderSide: BorderSide(color: borde)),
    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.zero, borderSide: BorderSide(color: cian, width: 1.5)),
  ),
  snackBarTheme: const SnackBarThemeData(
    backgroundColor: panel2,
    contentTextStyle: TextStyle(color: magenta, fontFamily: fuenteMono),
    behavior: SnackBarBehavior.floating,
  ),
  dividerColor: borde,
);

// -----------------------------------------------------------------------------
// Piezas de diseño. Son FUNCIONES que devuelven widgets: así no hace falta
// una clase para cada una.
// -----------------------------------------------------------------------------

/// La forma de la app: dos esquinas cortadas en diagonal (arriba-izquierda y abajo-derecha).
ShapeBorder biselado(double corte, {Color? color, double grosor = 1}) => BeveledRectangleBorder(
      borderRadius: BorderRadius.only(topLeft: Radius.circular(corte), bottomRight: Radius.circular(corte)),
      side: color == null ? BorderSide.none : BorderSide(color: color, width: grosor),
    );

/// Un color fijo para cada persona (siempre el mismo para el mismo mote).
Color colorDe(String nombre) {
  const paleta = [amarillo, cian, magenta, verde, naranja];
  final suma = nombre.codeUnits.fold<int>(0, (a, b) => a + b);
  return paleta[suma % paleta.length];
}

/// Botón grande amarillo neón (ENTRAR, CREAR...).
Widget botonNeon(String texto, VoidCallback alPulsar, {IconData? icono}) {
  return Material(
    color: amarillo,
    shape: biselado(14),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: alPulsar,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 20),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icono != null) ...[Icon(icono, color: negro, size: 20), const SizedBox(width: 8)],
            Text(texto,
                style: const TextStyle(
                    fontFamily: fuenteTitulos, fontWeight: FontWeight.w900, fontSize: 15, letterSpacing: 2, color: negro)),
          ],
        ),
      ),
    ),
  );
}

/// Botón cuadrado amarillo con un icono (enviar, micrófono).
Widget botonCuadrado(IconData icono, String consejo, VoidCallback alPulsar) {
  return Material(
    color: amarillo,
    shape: biselado(10),
    clipBehavior: Clip.antiAlias,
    child: IconButton(icon: Icon(icono, color: negro), tooltip: consejo, onPressed: alPulsar),
  );
}

/// Avatar: cuadrado del color de la persona con su inicial.
Widget avatar(String nombre, double tamano) {
  return Container(
    width: tamano,
    height: tamano,
    decoration: ShapeDecoration(color: colorDe(nombre), shape: biselado(tamano * 0.22)),
    alignment: Alignment.center,
    child: Text(nombre.isEmpty ? '?' : nombre.characters.first.toUpperCase(),
        style: TextStyle(color: negro, fontFamily: fuenteTitulos, fontWeight: FontWeight.w900, fontSize: tamano * 0.42)),
  );
}

/// Título de sección estilo terminal: "// CANALES", con un botón opcional a la derecha.
Widget etiqueta(String texto, {Widget? accion}) {
  return Padding(
    padding: const EdgeInsets.fromLTRB(16, 18, 8, 6),
    child: Row(
      children: [
        Expanded(
          child: Text('// $texto',
              style: const TextStyle(color: cian, fontFamily: fuenteMono, fontSize: 13, letterSpacing: 1.6)),
        ),
        if (accion != null) accion,
      ],
    ),
  );
}

/// Burbuja magenta con el número de mensajes sin leer.
Widget contador(int n) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
    decoration: ShapeDecoration(color: magenta, shape: biselado(5)),
    child: Text(n > 99 ? '99+' : '$n', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
  );
}

/// Muestra un aviso abajo de la pantalla.
void avisar(BuildContext context, String texto) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('> $texto')));
}
