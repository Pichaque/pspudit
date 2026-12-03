import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

// Dirección del servidor. Se elige AL COMPILAR con --dart-define:
//   flutter run ... --dart-define=SERVIDOR=wss://udit-chat-demo.onrender.com
// Si no se indica, se usa el servidor local (para probar en el navegador).
const String servidor =
    String.fromEnvironment('SERVIDOR', defaultValue: 'ws://localhost:8080');

// Todos hablan en la misma conversación (igual que ClienteConsola).
const String conversacion = 'con-general';

void main() {
  runApp(const MaterialApp(
    title: 'UDIT Chat',
    home: PantallaNombre(),
  ));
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
      MaterialPageRoute(builder: (_) => PantallaChat(nombre: nombre.text.trim())),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('UDIT Chat')),
      body: Padding(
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
    );
  }
}

// ---------------------------------------------------------------------------
// Pantalla 2: el chat
// ---------------------------------------------------------------------------
class PantallaChat extends StatefulWidget {
  final String nombre;
  const PantallaChat({super.key, required this.nombre});

  @override
  State<PantallaChat> createState() => _PantallaChatState();
}

class _PantallaChatState extends State<PantallaChat> {
  late final WebSocketChannel canal;
  final TextEditingController texto = TextEditingController();
  final List<String> mensajes = []; // lo que se ve en pantalla

  // initState: al abrir la pantalla, abrimos la conexión.
  @override
  void initState() {
    super.initState();
    canal = WebSocketChannel.connect(Uri.parse(servidor));

    // Lo primero, unirse (igual que la página HTML y ClienteConsola).
    mandar({'evento': 'UNIRSE', 'conversacionId': conversacion, 'usuarioId': widget.nombre});

    // Escuchamos lo que manda el servidor. Es el mismo patrón que
    // SesionCliente, visto desde el otro lado: un switch sobre "evento".
    canal.stream.listen(
      (json) {
        final datos = jsonDecode(json);
        // setState: avisa a Flutter de que hay que redibujar la lista.
        setState(() {
          switch (datos['evento']) {
            case 'HISTORIAL':
              for (final m in datos['mensajes']) {
                mensajes.add('${m['emisorId']}: ${m['texto']}');
              }
            case 'MENSAJE':
              final m = datos['mensaje'];
              mensajes.add('${m['emisorId']}: ${m['texto']}');
            case 'ERROR':
              mensajes.add('ERROR: ${datos['mensaje']}');
          }
        });
      },
      onError: (_) => setState(() => mensajes.add('No se pudo conectar con $servidor')),
      onDone: () => setState(() => mensajes.add('Conexión cerrada')),
    );
  }

  void mandar(Map<String, dynamic> evento) {
    canal.sink.add(jsonEncode(evento)); // un evento = un mensaje JSON
  }

  void enviar() {
    // El cliente NUNCA envía emisor, id ni fecha: los pone el servidor.
    mandar({'evento': 'ENVIAR', 'conversacionId': conversacion, 'texto': texto.text});
    texto.clear();
  }

  // dispose: al salir de la pantalla, cerramos la conexión.
  @override
  void dispose() {
    canal.sink.close();
    texto.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Chat · ${widget.nombre}')),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              itemCount: mensajes.length,
              itemBuilder: (_, i) => ListTile(title: Text(mensajes[i])),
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
    );
  }
}
