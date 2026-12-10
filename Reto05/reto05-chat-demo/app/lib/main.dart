import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

// Dirección del servidor. Se elige AL COMPILAR con --dart-define:
//   flutter run ... --dart-define=SERVIDOR=wss://udit-chat-demo.onrender.com
// Si no se indica, se usa el servidor publicado en Render.
// Para probar en local: --dart-define=SERVIDOR=ws://localhost:8080
const String servidor =
    String.fromEnvironment('SERVIDOR', defaultValue: 'wss://pichaque-udit-chat.onrender.com');

// La sala donde están todos.
const String general = 'con-general';

// ---------------------------------------------------------------------------
// Identidad visual de Chateando: colores, degradado y tema.
// Los logotipos están en assets/marca (PNG) y sus originales SVG en marca/.
// ---------------------------------------------------------------------------
const Color azul = Color(0xFF3478F6);
const Color violeta = Color(0xFF8055E8);
const Color cian = Color(0xFF36D9F5);
const Color negro = Color(0xFF0B0B12);
const Color superficie = Color(0xFF181824); // tarjetas, campos y mensajes ajenos
const Color textoSuave = Color(0xFF9A9AB0);

const LinearGradient degradado = LinearGradient(
  colors: [azul, violeta],
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
);

final ThemeData tema = ThemeData(
  useMaterial3: true,
  brightness: Brightness.dark,
  fontFamily: 'Nunito', // tipografía redondeada, incluida en la app (fonts/)
  scaffoldBackgroundColor: negro,
  colorScheme: const ColorScheme.dark(
    primary: azul,
    secondary: violeta,
    tertiary: cian,
    surface: negro,
  ),
  appBarTheme: const AppBarTheme(
    backgroundColor: negro,
    foregroundColor: Colors.white,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: superficie,
    hintStyle: const TextStyle(color: textoSuave),
    labelStyle: const TextStyle(color: textoSuave),
    contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(28),
      borderSide: const BorderSide(color: cian, width: 1.5),
    ),
  ),
  dividerColor: superficie,
);

void main() {
  runApp(MaterialApp(
    title: 'Chateando',
    theme: tema,
    debugShowCheckedModeBanner: false,
    home: const PantallaNombre(),
  ));
}

// ---------------------------------------------------------------------------
// La conexión con el servidor. UNA sola para toda la app: la comparten la
// lista de usuarios y cada chat. Cuando cambia algo, avisa (notifyListeners)
// y las pantallas que la escuchan se redibujan.
// ---------------------------------------------------------------------------
class Conexion extends ChangeNotifier {
  final String yo;
  late final WebSocketChannel canal;

  List<String> usuarios = [];                    // los demás conectados
  final Map<String, List<dynamic>> mensajes = {}; // conversacionId -> mensajes
  final Map<String, int> sinLeer = {};           // conversacionId -> nº sin leer
  final Set<String> unidas = {};                 // conversaciones a las que ya me uní
  String? abierta;                               // chat que estoy mirando ahora
  String? aviso;                                 // último error o problema

  Conexion(this.yo) {
    canal = WebSocketChannel.connect(Uri.parse(servidor));
    canal.stream.listen(
      recibir,
      onError: (_) => avisar('No se pudo conectar con $servidor'),
      onDone: () => avisar('Conexión cerrada'),
    );
    unirse(general); // todos entramos primero en la sala general
  }

  /// El chat privado entre dos personas tiene un id fijo: los dos nombres en
  /// orden alfabético. Así ana->luis y luis->ana acaban en la MISMA conversación.
  static String privada(String a, String b) {
    final dos = [a, b]..sort();
    return 'priv-${dos[0]}-${dos[1]}';
  }

  void unirse(String conversacionId) {
    if (unidas.add(conversacionId)) { // solo una vez por conversación
      mandar({'evento': 'UNIRSE', 'conversacionId': conversacionId, 'usuarioId': yo});
    }
  }

  void enviar(String conversacionId, String texto) {
    // El cliente NUNCA envía emisor, id ni fecha: los pone el servidor.
    mandar({'evento': 'ENVIAR', 'conversacionId': conversacionId, 'texto': texto});
  }

  void mandar(Map<String, dynamic> evento) => canal.sink.add(jsonEncode(evento));

  /// Mismo patrón que SesionCliente en el servidor: un switch sobre "evento".
  void recibir(dynamic json) {
    final datos = jsonDecode(json);
    switch (datos['evento']) {
      case 'HISTORIAL':
        mensajes[datos['conversacionId']] = List.of(datos['mensajes']);
      case 'MENSAJE':
        final m = datos['mensaje'];
        final id = m['conversacionId'];
        mensajes.putIfAbsent(id, () => []).add(m);
        if (m['emisorId'] != yo && id != abierta) {
          sinLeer[id] = (sinLeer[id] ?? 0) + 1;
        }
      case 'USUARIOS':
        usuarios = List<String>.from(datos['usuarios'])..remove(yo);
        // Nos unimos al chat privado con cada uno: así sus mensajes nos
        // llegan aunque todavía no hayamos abierto ese chat.
        for (final u in usuarios) {
          unirse(privada(yo, u));
        }
      case 'ERROR':
        aviso = datos['mensaje'];
    }
    notifyListeners();
  }

  void avisar(String texto) {
    aviso = texto;
    notifyListeners();
  }

  void cerrar() => canal.sink.close();
}

// ---------------------------------------------------------------------------
// Piezas de diseño reutilizables
// ---------------------------------------------------------------------------

/// Botón principal con el degradado de la marca.
class BotonDegradado extends StatelessWidget {
  final String texto;
  final VoidCallback onPressed;
  const BotonDegradado({super.key, required this.texto, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(gradient: degradado, borderRadius: BorderRadius.circular(28)),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(28),
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 15),
            child: Center(
              child: Text(texto,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Colors.white)),
            ),
          ),
        ),
      ),
    );
  }
}

/// Círculo con la inicial de la persona (o un icono), en el degradado de la marca.
class Avatar extends StatelessWidget {
  final String nombre;
  final IconData? icono;
  final double tamano;
  const Avatar({super.key, required this.nombre, this.icono, this.tamano = 42});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: tamano,
      height: tamano,
      decoration: const BoxDecoration(gradient: degradado, shape: BoxShape.circle),
      alignment: Alignment.center,
      child: icono != null
          ? Icon(icono, color: Colors.white, size: tamano * 0.5)
          : Text(nombre.isEmpty ? '?' : nombre.characters.first.toUpperCase(),
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: tamano * 0.42)),
    );
  }
}

/// Logotipo para la barra superior (símbolo + nombre en horizontal).
class LogoBarra extends StatelessWidget {
  const LogoBarra({super.key});

  @override
  Widget build(BuildContext context) {
    return Image.asset('assets/marca/logo-horizontal.png', height: 30, semanticLabel: 'Chateando');
  }
}

// ---------------------------------------------------------------------------
// Pantalla 1: pedir el nombre (con el logotipo completo)
// ---------------------------------------------------------------------------
class PantallaNombre extends StatefulWidget {
  const PantallaNombre({super.key});

  @override
  State<PantallaNombre> createState() => _PantallaNombreState();
}

class _PantallaNombreState extends State<PantallaNombre> {
  final TextEditingController nombre = TextEditingController();

  void entrar() {
    if (nombre.text.trim().isEmpty) return;
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PantallaUsuarios(nombre: nombre.text.trim())),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          // SingleChildScrollView: si sale el teclado o la pantalla es baja, se desplaza.
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            // En tablet u ordenador no se estira: máximo 400 de ancho.
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Image.asset(
                      'assets/marca/logo-vertical.png',
                      width: (MediaQuery.sizeOf(context).width * 0.62).clamp(160.0, 240.0),
                      semanticLabel: 'Chateando',
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text('Mensajería al instante',
                      textAlign: TextAlign.center, style: TextStyle(color: textoSuave, fontSize: 16)),
                  const SizedBox(height: 40),
                  TextField(
                    controller: nombre,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Tu nombre',
                      prefixIcon: Icon(Icons.person_outline, color: textoSuave),
                    ),
                    onSubmitted: (_) => entrar(),
                  ),
                  const SizedBox(height: 16),
                  BotonDegradado(texto: 'Entrar', onPressed: entrar),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Pantalla 2: con quién hablar (sala general + usuarios conectados)
// ---------------------------------------------------------------------------
class PantallaUsuarios extends StatefulWidget {
  final String nombre;
  const PantallaUsuarios({super.key, required this.nombre});

  @override
  State<PantallaUsuarios> createState() => _PantallaUsuariosState();
}

class _PantallaUsuariosState extends State<PantallaUsuarios> {
  late final Conexion conexion;

  // initState: al abrir la pantalla, abrimos la conexión.
  @override
  void initState() {
    super.initState();
    conexion = Conexion(widget.nombre);
  }

  // dispose: al salir (volver al nombre), la cerramos.
  @override
  void dispose() {
    conexion.cerrar();
    super.dispose();
  }

  void abrir(String conversacionId, String titulo) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PantallaChat(conexion: conexion, conversacionId: conversacionId, titulo: titulo),
      ),
    );
  }

  Widget fila(String conversacionId, String titulo, {IconData? icono, String? detalle}) {
    final n = conexion.sinLeer[conversacionId] ?? 0;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
      leading: Avatar(nombre: titulo, icono: icono),
      title: Text(titulo, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(n > 0 ? '$n sin leer' : (detalle ?? 'Toca para chatear'),
          style: TextStyle(color: n > 0 ? cian : textoSuave)),
      trailing: n > 0
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(color: cian, borderRadius: BorderRadius.circular(12)),
              child: Text('$n', style: const TextStyle(color: negro, fontWeight: FontWeight.w800)),
            )
          : null,
      onTap: () => abrir(conversacionId, titulo),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const LogoBarra(),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Avatar(nombre: widget.nombre, tamano: 34),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 700),
            // ListenableBuilder: se redibuja cada vez que la conexión avisa.
            child: ListenableBuilder(
              listenable: conexion,
              builder: (context, _) => ListView(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                    child: Text('Hola, ${widget.nombre}',
                        style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                  ),
                  fila(general, 'Chat general', icono: Icons.groups_rounded, detalle: 'Todos los conectados'),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(20, 16, 20, 4),
                    child: Text('CONECTADOS AHORA',
                        style: TextStyle(color: textoSuave, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1.2)),
                  ),
                  if (conexion.usuarios.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                      child: Text('Nadie más conectado todavía', style: TextStyle(color: textoSuave)),
                    ),
                  for (final u in conexion.usuarios) fila(Conexion.privada(widget.nombre, u), u),
                  if (conexion.aviso != null)
                    Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(conexion.aviso!, style: const TextStyle(color: Colors.redAccent)),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Pantalla 3: una conversación (la general o un chat privado)
// ---------------------------------------------------------------------------
class PantallaChat extends StatefulWidget {
  final Conexion conexion;
  final String conversacionId;
  final String titulo;
  const PantallaChat({
    super.key,
    required this.conexion,
    required this.conversacionId,
    required this.titulo,
  });

  @override
  State<PantallaChat> createState() => _PantallaChatState();
}

class _PantallaChatState extends State<PantallaChat> {
  final TextEditingController texto = TextEditingController();

  @override
  void initState() {
    super.initState();
    widget.conexion.abierta = widget.conversacionId;     // ya no cuentan como "sin leer"
    widget.conexion.sinLeer.remove(widget.conversacionId);
  }

  @override
  void dispose() {
    widget.conexion.abierta = null;
    texto.dispose();
    super.dispose();
  }

  void enviar() {
    if (texto.text.trim().isEmpty) return;
    widget.conexion.enviar(widget.conversacionId, texto.text);
    texto.clear();
  }

  /// Un mensaje como "bocadillo": los míos a la derecha con el degradado,
  /// los de los demás a la izquierda en gris oscuro.
  Widget burbuja(dynamic m, double anchoMax) {
    final mio = m['emisorId'] == widget.conexion.yo;
    final esGeneral = widget.conversacionId == general;
    return Align(
      alignment: mio ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: anchoMax),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            gradient: mio ? degradado : null,
            color: mio ? null : superficie,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(20),
              topRight: const Radius.circular(20),
              bottomLeft: Radius.circular(mio ? 20 : 6),
              bottomRight: Radius.circular(mio ? 6 : 20),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // En la sala general se ve quién habla; en un privado no hace falta.
              if (!mio && esGeneral)
                Text('${m['emisorId']}',
                    style: const TextStyle(color: cian, fontWeight: FontWeight.w800, fontSize: 13)),
              Text('${m['texto']}', style: const TextStyle(fontSize: 16, color: Colors.white)),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final esGeneral = widget.conversacionId == general;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            Avatar(nombre: widget.titulo, icono: esGeneral ? Icons.groups_rounded : null, tamano: 36),
            const SizedBox(width: 12),
            Expanded(
              child: Text(widget.titulo,
                  overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Image.asset('assets/marca/simbolo.png', height: 26, semanticLabel: 'Chateando'),
          ),
        ],
      ),
      // SafeArea: deja libre la barra de Android (atrás, inicio, multitarea)
      // para que la caja de escribir no quede debajo.
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 800),
            child: LayoutBuilder(
              builder: (context, caja) => Column(
                children: [
                  Expanded(
                    child: ListenableBuilder(
                      listenable: widget.conexion,
                      builder: (context, _) {
                        final lista = widget.conexion.mensajes[widget.conversacionId] ?? [];
                        if (lista.isEmpty) {
                          return const Center(
                            child: Text('Todavía no hay mensajes. ¡Saluda!',
                                style: TextStyle(color: textoSuave)),
                          );
                        }
                        // reverse: la lista empieza por abajo, como en cualquier chat.
                        return ListView.builder(
                          reverse: true,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          itemCount: lista.length,
                          itemBuilder: (_, i) => burbuja(lista[lista.length - 1 - i], caja.maxWidth * 0.78),
                        );
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 8, 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: texto,
                            textInputAction: TextInputAction.send,
                            textCapitalization: TextCapitalization.sentences,
                            decoration: const InputDecoration(hintText: 'Escribe un mensaje'),
                            onSubmitted: (_) => enviar(),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Material(
                          shape: const CircleBorder(),
                          clipBehavior: Clip.antiAlias,
                          child: Ink(
                            decoration: const BoxDecoration(gradient: degradado, shape: BoxShape.circle),
                            child: IconButton(
                              icon: const Icon(Icons.send_rounded, color: Colors.white),
                              tooltip: 'Enviar',
                              onPressed: enviar,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
