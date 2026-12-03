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

void main() {
  runApp(const MaterialApp(
    title: 'UDIT Chat',
    home: PantallaNombre(),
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
// Pantalla 1: pedir el nombre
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
      appBar: AppBar(title: const Text('UDIT Chat')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              TextField(
                controller: nombre,
                decoration: const InputDecoration(labelText: 'Tu nombre'),
                onSubmitted: (_) => entrar(),
              ),
              const SizedBox(height: 16),
              ElevatedButton(onPressed: entrar, child: const Text('Entrar')),
            ],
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

  Widget fila(String conversacionId, String titulo, IconData icono) {
    final n = conexion.sinLeer[conversacionId] ?? 0;
    return ListTile(
      leading: Icon(icono),
      title: Text(titulo),
      subtitle: n > 0 ? Text('$n sin leer') : null,
      onTap: () => abrir(conversacionId, titulo),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Hola, ${widget.nombre}')),
      body: SafeArea(
        // ListenableBuilder: se redibuja cada vez que la conexión avisa.
        child: ListenableBuilder(
          listenable: conexion,
          builder: (context, _) => ListView(
            children: [
              fila(general, 'Chat general (todos)', Icons.groups),
              const Divider(),
              if (conexion.usuarios.isEmpty)
                const ListTile(title: Text('Nadie más conectado todavía')),
              for (final u in conexion.usuarios)
                fila(Conexion.privada(widget.nombre, u), u, Icons.person),
              if (conexion.aviso != null)
                ListTile(title: Text(conexion.aviso!, style: const TextStyle(color: Colors.red))),
            ],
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

  @override
  Widget build(BuildContext context) {
    final yo = widget.conexion.yo;
    return Scaffold(
      appBar: AppBar(title: Text(widget.titulo)),
      // SafeArea: deja libre la barra de Android (atrás, inicio, multitarea)
      // para que la caja de escribir no quede debajo.
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListenableBuilder(
                listenable: widget.conexion,
                builder: (context, _) {
                  final lista = widget.conexion.mensajes[widget.conversacionId] ?? [];
                  // reverse: la lista empieza por abajo, como en cualquier chat.
                  return ListView.builder(
                    reverse: true,
                    itemCount: lista.length,
                    itemBuilder: (_, i) {
                      final m = lista[lista.length - 1 - i];
                      final mio = m['emisorId'] == yo;
                      return ListTile(
                        title: Text(
                          mio ? 'Tú: ${m['texto']}' : '${m['emisorId']}: ${m['texto']}',
                          textAlign: mio ? TextAlign.right : TextAlign.left,
                        ),
                      );
                    },
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: texto,
                      decoration: const InputDecoration(hintText: 'Mensaje'),
                      onSubmitted: (_) => enviar(),
                    ),
                  ),
                  IconButton(icon: const Icon(Icons.send), onPressed: enviar),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
