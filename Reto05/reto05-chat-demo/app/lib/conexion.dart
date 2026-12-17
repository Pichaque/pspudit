import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

// Dirección del servidor. Se puede cambiar AL COMPILAR:
//   flutter run --dart-define=SERVIDOR=ws://localhost:8080
// Si no se indica, se usa el servidor publicado en Render.
const String servidor = String.fromEnvironment('SERVIDOR', defaultValue: 'wss://pichaque-udit-chat.onrender.com');

/// La sala pública donde están todos.
const String salaGeneral = 'con-general';

/// El id del chat privado entre dos personas: los dos motes en orden alfabético.
/// Así Ana->Luis y Luis->Ana acaban en la MISMA conversación: "priv-Ana-Luis".
String privada(String a, String b) {
  final dos = [a, b]..sort();
  return 'priv-${dos[0]}-${dos[1]}';
}

/// Un grupo (como un "servidor" de Discord), tal y como llega en el evento GRUPOS.
class Grupo {
  final String id;
  final String nombre;
  final String creador;
  final List<String> miembros;
  final List<String> canales;

  Grupo.desdeJson(Map<String, dynamic> j)
      : id = j['id'],
        nombre = j['nombre'],
        creador = j['creador'],
        miembros = List<String>.from(j['miembros']),
        canales = List<String>.from(j['canales']);

  /// El id de la conversación de un canal: "g-<grupo>-<canal>" (igual que en el servidor).
  String conversacion(String canal) => 'g-$id-$canal';
}

// -----------------------------------------------------------------------------
// Lo que la app RECUERDA entre una vez y otra (en el móvil, en sus preferencias;
// en la web, en el navegador). NUNCA se guarda la contraseña: solo el mote y el
// token de sesión, que sirve para entrar sin volver a escribirla.
// -----------------------------------------------------------------------------
Future<void> guardarSesion(String mote, String token) async {
  final p = await SharedPreferences.getInstance();
  await p.setString('mote', mote);
  await p.setString('token', token);
}

Future<void> olvidarSesion() async {
  final p = await SharedPreferences.getInstance();
  await p.remove('token'); // el mote se queda para rellenar el campo la próxima vez
}

/// [mote, token] guardados, o null si no hay sesión guardada.
Future<List<String>?> sesionGuardada() async {
  final p = await SharedPreferences.getInstance();
  final mote = p.getString('mote');
  final token = p.getString('token');
  return mote == null || token == null ? null : [mote, token];
}

Future<String> ultimoMote() async => (await SharedPreferences.getInstance()).getString('mote') ?? '';

// =============================================================================
// LA CONEXIÓN con el servidor y TODO el estado de la app.
//
// Hay UNA sola para toda la app y la comparten todas las pantallas. Es un
// ChangeNotifier: cuando cambia algo llama a notifyListeners(), y las pantallas
// que la escuchan (con ListenableBuilder) se vuelven a dibujar solas.
// =============================================================================
class Conexion extends ChangeNotifier {
  late final WebSocketChannel canal;

  String yo = '';                                 // mi mote (vacío hasta que el servidor dice SESION)
  bool conectado = false;
  List<String> usuarios = [];                     // los demás conectados ahora
  List<String> contactos = [];                    // con quien puedo hablar por privado
  List<String> recibidas = [];                    // solicitudes de mensaje que me han hecho
  List<String> enviadas = [];                     // solicitudes mías que esperan respuesta
  List<Grupo> grupos = [];                        // mis grupos
  final Map<String, List<dynamic>> mensajes = {}; // conversación -> sus mensajes
  final Map<String, int> sinLeer = {};            // conversación -> nº de mensajes sin leer
  final Set<String> unidas = {};                  // conversaciones que ya escucho
  String? abierta;                                // la conversación que estoy mirando
  String? aviso;                                  // el último error o aviso
  String? codigoAviso;                            // su código (CREDENCIALES_INVALIDAS...)
  int numeroAviso = 0;                            // cambia con cada aviso nuevo

  // Fotos y notas de voz: los mensajes solo traen el archivoId; los bytes se
  // piden aparte (PEDIR_ARCHIVO) cuando hacen falta y se guardan aquí.
  final Map<String, Uint8List> archivos = {};     // archivoId -> bytes
  final Map<String, String> tiposMime = {};       // archivoId -> image/jpeg, audio/mp4...
  final Set<String> pedidos = {};                 // ya pedidos al servidor
  final Set<String> caducados = {};               // ya no existen en el servidor
  int enviando = 0;                               // archivos que se están subiendo

  SharedPreferences? preferencias; // para recordar hasta dónde he leído cada chat

  bool get sesionIniciada => yo.isNotEmpty;

  /// Abre la conexión y manda REGISTRAR (cuenta nueva) o ENTRAR (con contraseña o con el token guardado).
  Conexion({required String mote, String? contrasena, String? token, bool registrar = false}) {
    SharedPreferences.getInstance().then<void>((p) => preferencias = p, onError: (Object _) {});
    canal = WebSocketChannel.connect(Uri.parse(servidor));
    canal.ready.then((_) {
      conectado = true;
      notifyListeners();
    }).catchError((_) => avisar('No se pudo conectar con el servidor'));
    canal.stream.listen(
      recibir, // cada mensaje que llega pasa por recibir()
      onError: (_) => avisar('Error de conexión con el servidor'),
      onDone: () {
        conectado = false;
        avisar('Conexión cerrada');
      },
    );
    mandar({
      'evento': registrar ? 'REGISTRAR' : 'ENTRAR',
      'mote': mote,
      if (contrasena != null) 'contrasena': contrasena,
      if (token != null) 'token': token,
    });
  }

  Grupo? grupo(String id) {
    for (final g in grupos) {
      if (g.id == id) return g;
    }
    return null;
  }

  bool enLinea(String usuario) => usuario == yo || usuarios.contains(usuario);

  /// Conectados con los que todavía no tengo nada (ni contacto ni solicitud).
  List<String> get desconocidosEnLinea =>
      usuarios.where((u) => !contactos.contains(u) && !recibidas.contains(u) && !enviadas.contains(u)).toList();

  /// Sin leer de todos los canales de un grupo (para la barra lateral).
  int sinLeerDeGrupo(Grupo g) => g.canales.fold(0, (total, c) => total + (sinLeer[g.conversacion(c)] ?? 0));

  /// Sin leer de la sala y los privados, más las solicitudes (para el botón de inicio).
  int sinLeerDeInicio() =>
      recibidas.length +
      sinLeer.entries
          .where((e) => e.key == salaGeneral || e.key.startsWith('priv-'))
          .fold(0, (total, e) => total + e.value);

  // ---------------------------------------------------------------------------
  // Lo que ENVÍA la app. Cada evento es un JSON con su campo "evento".
  // ---------------------------------------------------------------------------
  void mandar(Map<String, dynamic> evento) => canal.sink.add(jsonEncode(evento));

  /// Empezar a escuchar una conversación (solo una vez cada una).
  void unirse(String conversacion) {
    if (unidas.add(conversacion)) mandar({'evento': 'UNIRSE', 'conversacionId': conversacion});
  }

  /// Mandar un texto. El emisor, el id y la fecha los pone el SERVIDOR.
  void enviar(String conversacion, String texto) =>
      mandar({'evento': 'ENVIAR', 'conversacionId': conversacion, 'texto': texto});

  /// Mandar una foto ('imagen') o una nota de voz ('audio'). Los bytes viajan en Base64 dentro del JSON.
  void enviarArchivo(String conversacion, String tipo, Uint8List datos, {int? duracion}) {
    mandar({
      'evento': 'ENVIAR_ARCHIVO',
      'conversacionId': conversacion,
      'tipo': tipo,
      'datos': base64Encode(datos),
      if (duracion != null) 'duracion': duracion,
    });
    enviando++;
    notifyListeners();
  }

  /// Los bytes de un archivo si ya los tenemos; si no, los pide al servidor y devuelve null (llegarán luego).
  Uint8List? archivo(String id) {
    if (!archivos.containsKey(id) && !caducados.contains(id) && pedidos.add(id)) {
      mandar({'evento': 'PEDIR_ARCHIVO', 'archivoId': id});
    }
    return archivos[id];
  }

  void solicitar(String mote) => mandar({'evento': 'SOLICITAR', 'usuarioId': mote});

  void responder(String mote, bool aceptar) => mandar({'evento': 'RESPONDER', 'usuarioId': mote, 'aceptar': aceptar});

  void crearGrupo(String nombre) => mandar({'evento': 'CREAR_GRUPO', 'nombre': nombre});

  void invitar(String grupoId, String mote) => mandar({'evento': 'INVITAR', 'grupoId': grupoId, 'usuarioId': mote});

  void crearCanal(String grupoId, String nombre) => mandar({'evento': 'CREAR_CANAL', 'grupoId': grupoId, 'nombre': nombre});

  /// Cerrar sesión en este dispositivo: el token deja de valer y se olvida.
  Future<void> cerrarSesion() async {
    mandar({'evento': 'CERRAR_SESION'});
    await olvidarSesion();
    cerrar();
  }

  void cerrar() => canal.sink.close();

  /// Abrir una conversación: sus mensajes dejan de contar como "sin leer".
  void abrir(String? conversacion) {
    abierta = conversacion;
    if (conversacion != null) {
      sinLeer.remove(conversacion);
      marcarLeido(conversacion);
    }
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Lo que RECIBE la app: un switch sobre "evento" (igual que en el servidor).
  // ---------------------------------------------------------------------------
  void recibir(dynamic json) {
    final datos = jsonDecode(json);
    switch (datos['evento']) {
      case 'SESION': // ya estoy dentro
        yo = datos['usuario'];
        guardarSesion(yo, datos['token']); // la próxima vez se entra solo
        unirse(salaGeneral);
      case 'HISTORIAL': // los últimos mensajes de una conversación
        final id = datos['conversacionId'];
        mensajes[id] = List.of(datos['mensajes']);
        contarNoLeidos(id);
      case 'MENSAJE': // un mensaje nuevo
        final m = datos['mensaje'];
        final id = m['conversacionId'];
        mensajes.putIfAbsent(id, () => []).add(m);
        if (m['emisorId'] == yo && m['archivoId'] != null && enviando > 0) enviando--; // mi archivo ya llegó
        if (m['emisorId'] != yo && id != abierta) {
          sinLeer[id] = (sinLeer[id] ?? 0) + 1;
        } else {
          marcarLeido(id);
        }
      case 'ARCHIVO': // los bytes de una foto o nota de voz
        final id = datos['archivoId'];
        if (datos['caducado'] == true) {
          caducados.add(id);
        } else {
          archivos[id] = base64Decode(datos['datos']);
          tiposMime[id] = datos['mime'];
        }
      case 'USUARIOS': // quién está conectado
        usuarios = List<String>.from(datos['usuarios'])..remove(yo);
      case 'CONTACTOS': // mis contactos y solicitudes
        contactos = List<String>.from(datos['contactos']);
        recibidas = List<String>.from(datos['recibidas']);
        enviadas = List<String>.from(datos['enviadas']);
        // Escuchamos el privado con cada contacto, esté conectado o no: así llega
        // lo que nos escribió mientras no estábamos, y lo nuevo aunque no lo abramos.
        for (final c in contactos) {
          unirse(privada(yo, c));
        }
      case 'GRUPOS': // mis grupos: escuchamos todos sus canales
        grupos = [for (final g in datos['grupos']) Grupo.desdeJson(g)];
        for (final g in grupos) {
          for (final c in g.canales) {
            unirse(g.conversacion(c));
          }
        }
      case 'ERROR':
        if ('${datos['codigo']}'.contains('ARCHIVO')) enviando = 0; // el archivo que subía no ha llegado
        codigoAviso = datos['codigo'];
        aviso = datos['mensaje'];
        numeroAviso++;
    }
    notifyListeners(); // ¡que se redibujen las pantallas!
  }

  void avisar(String texto) {
    codigoAviso = null;
    aviso = texto;
    numeroAviso++;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // No leídos que sobreviven a cerrar la app: guardamos la fecha del último
  // mensaje visto de cada chat y, al llegar el historial, contamos los mensajes
  // de otros que son más nuevos.
  // ---------------------------------------------------------------------------
  void marcarLeido(String id) {
    final lista = mensajes[id];
    if (lista == null || lista.isEmpty) return;
    preferencias?.setString('leido:$yo:$id', '${lista.last['enviadoEn']}');
  }

  void contarNoLeidos(String id) {
    final visto = preferencias?.getString('leido:$yo:$id');
    // La primera vez en la sala o en un grupo, lo antiguo no cuenta como sin leer.
    if (id == abierta || (visto == null && !id.startsWith('priv-'))) {
      marcarLeido(id);
      return;
    }
    final n = mensajes[id]!
        .where((m) => m['emisorId'] != yo && (visto == null || '${m['enviadoEn']}'.compareTo(visto) > 0))
        .length;
    if (n > 0) sinLeer[id] = n;
  }
}
