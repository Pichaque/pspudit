import 'package:flutter/material.dart';

import 'chat.dart';
import 'conexion.dart';
import 'entrada.dart';
import 'main.dart';

/// PANTALLA 2, estilo Discord:
///   [barra de grupos] [canales o mensajes directos] [chat]
/// En pantallas anchas (tablet, ordenador) se ven las tres columnas a la vez.
/// En el móvil se ven las dos primeras y cada chat se abre en otra pantalla.
class PantallaPrincipal extends StatefulWidget {
  /// La conexión ya con la sesión iniciada (la abre PantallaEntrada).
  final Conexion conexion;
  const PantallaPrincipal({super.key, required this.conexion});

  @override
  State<PantallaPrincipal> createState() => _PantallaPrincipalState();
}

class _PantallaPrincipalState extends State<PantallaPrincipal> {
  static const double anchoMinimoEscritorio = 860;

  late final Conexion conexion;
  String? grupoId; // null = "Inicio" (sala general y mensajes directos)
  String conversacion = salaGeneral; // la abierta en modo escritorio
  String titulo = '# sala-general';
  int avisosVistos = 0;

  String get yo => conexion.yo;

  @override
  void initState() {
    super.initState();
    conexion = widget.conexion;
    avisosVistos = conexion.numeroAviso;
    conexion.addListener(mostrarAvisos);
  }

  // Al salir de esta pantalla, se cierra la conexión.
  @override
  void dispose() {
    conexion.removeListener(mostrarAvisos);
    conexion.cerrar();
    super.dispose();
  }

  /// Los errores del servidor (nombre inválido, sin permiso...) salen abajo.
  void mostrarAvisos() {
    if (conexion.numeroAviso != avisosVistos && conexion.aviso != null && mounted) {
      avisosVistos = conexion.numeroAviso;
      avisar(context, '${conexion.aviso}');
    }
  }

  void abrir(String id, String nuevoTitulo, bool escritorio) {
    if (escritorio) {
      setState(() {
        conversacion = id;
        titulo = nuevoTitulo;
      });
      conexion.abrir(id);
    } else {
      Navigator.push(context, MaterialPageRoute(builder: (_) => pantallaChat(conexion, id, nuevoTitulo)));
    }
  }

  void elegirGrupo(String? id, bool escritorio) {
    setState(() => grupoId = id);
    // En escritorio, al cambiar de grupo se abre su primer canal.
    if (escritorio) {
      final g = id == null ? null : conexion.grupo(id);
      if (g == null) {
        abrir(salaGeneral, '# sala-general', true);
      } else {
        abrir(g.conversacion(g.canales.first), '# ${g.canales.first}', true);
      }
    }
  }

  Future<void> crearGrupo() async {
    final nombre = await pedirTexto(context,
        titulo: 'NUEVO GRUPO', etiqueta: 'NOMBRE DEL GRUPO', boton: 'CREAR',
        ayuda: 'Se creará con el canal #general. Luego podrás invitar a gente.');
    if (nombre != null) conexion.crearGrupo(nombre);
  }

  Future<void> crearCanal(Grupo g) async {
    final nombre = await pedirTexto(context,
        titulo: 'NUEVO CANAL', etiqueta: 'NOMBRE DEL CANAL', boton: 'CREAR',
        ayuda: 'Minúsculas, números y guiones: "deberes psp" -> #deberes-psp');
    if (nombre != null) conexion.crearCanal(g.id, nombre);
  }

  Future<void> invitar(Grupo g) async {
    // Mis contactos y la gente conectada que aún no está en el grupo.
    final candidatos = {...conexion.contactos, ...conexion.usuarios}.where((u) => !g.miembros.contains(u)).toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final elegido = await elegirUsuario(context, candidatos);
    if (elegido != null) conexion.invitar(g.id, elegido);
  }

  /// Pide el mote de alguien y le manda una solicitud de mensaje.
  Future<void> nuevoChat() async {
    final mote = await pedirTexto(context,
        titulo: 'NUEVO CHAT PRIVADO', etiqueta: 'MOTE DE LA PERSONA', boton: 'ENVIAR',
        ayuda: 'Le llegará una solicitud. Cuando la acepte, podréis hablar aunque no estéis conectados a la vez.');
    if (mote != null) pedirChat(mote);
  }

  void pedirChat(String mote) {
    conexion.solicitar(mote);
    avisar(context, 'Solicitud enviada a $mote');
  }

  /// Cierra la sesión en este dispositivo y vuelve a la entrada.
  Future<void> salir() async {
    await conexion.cerrarSesion();
    if (!mounted) return;
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const PantallaEntrada()));
  }

  /// Si se cae la conexión, se vuelve a entrar con la sesión guardada.
  void reconectar() {
    conexion.cerrar();
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const PantallaEntrada()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, caja) {
            final escritorio = caja.maxWidth >= anchoMinimoEscritorio;
            return ListenableBuilder(
              listenable: conexion,
              builder: (context, _) {
                // Si el grupo elegido ya no está (raro), volvemos a Inicio.
                final grupo = grupoId == null ? null : conexion.grupo(grupoId!);
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    barraGrupos(escritorio, grupo),
                    if (escritorio)
                      SizedBox(width: 270, child: panelCanales(escritorio, grupo))
                    else
                      Expanded(child: panelCanales(escritorio, grupo)),
                    if (escritorio)
                      Expanded(
                        child: Container(
                          decoration: const BoxDecoration(color: negro, border: Border(left: BorderSide(color: borde))),
                          child: VistaChat(
                            key: ValueKey(conversacion), // al cambiar de chat, empieza de cero
                            conexion: conexion,
                            conversacion: conversacion,
                            titulo: titulo,
                          ),
                        ),
                      ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Columna 1: barra de grupos (como los servidores de Discord)
  // ---------------------------------------------------------------------------
  Widget barraGrupos(bool escritorio, Grupo? grupo) {
    return Container(
      width: 72,
      color: negro,
      child: Column(
        children: [
          const SizedBox(height: 12),
          botonBarra(
            seleccionado: grupo == null,
            pendientes: conexion.sinLeerDeInicio(),
            consejo: 'Inicio',
            alPulsar: () => elegirGrupo(null, escritorio),
            child: Image.asset('assets/marca/simbolo.png', width: 30, semanticLabel: 'Inicio'),
          ),
          Container(margin: const EdgeInsets.symmetric(vertical: 10), width: 32, height: 2, color: borde),
          Expanded(
            child: ListView(
              children: [
                for (final g in conexion.grupos)
                  botonBarra(
                    seleccionado: grupo?.id == g.id,
                    pendientes: conexion.sinLeerDeGrupo(g),
                    consejo: g.nombre,
                    alPulsar: () => elegirGrupo(g.id, escritorio),
                    child: Text(iniciales(g.nombre),
                        style: TextStyle(
                            fontFamily: fuenteTitulos, fontWeight: FontWeight.w900, fontSize: 14,
                            color: grupo?.id == g.id ? negro : colorDe(g.nombre))),
                    relleno: grupo?.id == g.id ? colorDe(g.nombre) : panel2,
                  ),
              ],
            ),
          ),
          botonBarra(
            seleccionado: false,
            consejo: 'Crear grupo',
            alPulsar: crearGrupo,
            child: const Icon(Icons.add, color: verde, size: 26),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  static String iniciales(String nombre) {
    final palabras = nombre.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (palabras.isEmpty) return '?';
    if (palabras.length == 1) return palabras.first.characters.take(2).toString().toUpperCase();
    return (palabras[0].characters.first + palabras[1].characters.first).toUpperCase();
  }

  Widget botonBarra({
    required bool seleccionado,
    required String consejo,
    required VoidCallback alPulsar,
    required Widget child,
    int pendientes = 0,
    Color relleno = panel2,
  }) {
    return Tooltip(
      message: consejo,
      child: SizedBox(
        height: 60,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Indicador a la izquierda (como la "píldora" de Discord).
            Positioned(
              left: 0,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 4,
                height: seleccionado ? 40 : (pendientes > 0 ? 10 : 0),
                color: seleccionado ? amarillo : Colors.white,
              ),
            ),
            Material(
              color: relleno,
              shape: biselado(12, color: seleccionado ? amarillo : borde, grosor: seleccionado ? 2 : 1),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: alPulsar,
                child: SizedBox(width: 48, height: 48, child: Center(child: child)),
              ),
            ),
            if (pendientes > 0)
              Positioned(right: 6, bottom: 4, child: contador(pendientes)),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Columna 2: canales del grupo, o sala general + mensajes directos
  // ---------------------------------------------------------------------------
  Widget panelCanales(bool escritorio, Grupo? grupo) {
    return Container(
      color: panel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Cabecera: logo en Inicio, nombre del grupo dentro de un grupo.
          Container(
            height: 56,
            padding: const EdgeInsets.only(left: 16, right: 4),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: borde))),
            child: Row(
              children: [
                Expanded(
                  child: grupo == null
                      ? Align(alignment: Alignment.centerLeft, child: Image.asset('assets/marca/logo-horizontal.png', height: 22))
                      : Text(grupo.nombre.toUpperCase(),
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontFamily: fuenteTitulos, fontWeight: FontWeight.w900, fontSize: 14, letterSpacing: 1.2)),
                ),
                if (grupo != null)
                  IconButton(
                    tooltip: 'Invitar',
                    icon: const Icon(Icons.person_add_alt_1, color: cian),
                    onPressed: () => invitar(grupo),
                  ),
              ],
            ),
          ),
          Expanded(child: ListView(children: grupo == null ? listaInicio(escritorio) : listaGrupo(escritorio, grupo))),
          tarjetaUsuario(),
        ],
      ),
    );
  }

  List<Widget> listaInicio(bool escritorio) => [
        etiqueta('SALA PÚBLICA'),
        filaConversacion(salaGeneral, 'sala-general', '# sala-general', escritorio,
            icono: const Icon(Icons.tag, color: textoSuave, size: 20)),
        // Solicitudes que me han hecho: aceptar o rechazar.
        if (conexion.recibidas.isNotEmpty) ...[
          etiqueta('SOLICITUDES — ${conexion.recibidas.length}'),
          for (final u in conexion.recibidas)
            ListTile(
              dense: true,
              leading: avatar(u, 30),
              title: Text(u, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              subtitle: const Text('QUIERE HABLAR CONTIGO',
                  style: TextStyle(fontFamily: fuenteMono, fontSize: 11, color: amarillo)),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Aceptar',
                    icon: const Icon(Icons.check, color: verde),
                    onPressed: () => conexion.responder(u, true),
                  ),
                  IconButton(
                    tooltip: 'Rechazar',
                    icon: const Icon(Icons.close, color: magenta),
                    onPressed: () => conexion.responder(u, false),
                  ),
                ],
              ),
            ),
        ],
        etiqueta('MENSAJES DIRECTOS',
            accion: IconButton(
              tooltip: 'Nuevo chat privado',
              icon: const Icon(Icons.add_comment_outlined, color: verde, size: 20),
              onPressed: nuevoChat,
            )),
        if (conexion.contactos.isEmpty && conexion.enviadas.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text('Pulsa + y escribe el mote de alguien para pedirle chatear.',
                style: TextStyle(color: textoSuave)),
          ),
        for (final u in contactosOrdenados())
          filaConversacion(privada(yo, u), u, '@ $u', escritorio,
              icono: avatar(u, 30), estado: conexion.enLinea(u) ? 'EN LÍNEA' : 'DESCONECTADO'),
        for (final u in conexion.enviadas)
          ListTile(
            dense: true,
            enabled: false,
            leading: Opacity(opacity: 0.5, child: avatar(u, 30)),
            title: Text(u, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, color: textoSuave)),
            subtitle: const Text('SOLICITUD ENVIADA', style: TextStyle(fontFamily: fuenteMono, fontSize: 11, color: textoSuave)),
          ),
        // Gente conectada con la que aún no tengo chat.
        if (conexion.desconocidosEnLinea.isNotEmpty) ...[
          etiqueta('CONECTADOS AHORA'),
          for (final u in conexion.desconocidosEnLinea)
            ListTile(
              dense: true,
              leading: avatar(u, 30),
              title: Text(u, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
              trailing: IconButton(
                tooltip: 'Pedir chatear',
                icon: const Icon(Icons.person_add_alt_1, color: cian, size: 20),
                onPressed: () => pedirChat(u),
              ),
            ),
        ],
      ];

  /// Primero los contactos con mensajes sin leer, luego los conectados, luego el resto.
  List<String> contactosOrdenados() {
    int peso(String u) =>
        ((conexion.sinLeer[privada(yo, u)] ?? 0) > 0 ? 0 : 2) + (conexion.enLinea(u) ? 0 : 1);
    return [...conexion.contactos]..sort((a, b) {
        final p = peso(a).compareTo(peso(b));
        return p != 0 ? p : a.toLowerCase().compareTo(b.toLowerCase());
      });
  }

  List<Widget> listaGrupo(bool escritorio, Grupo g) => [
        etiqueta('CANALES',
            accion: IconButton(
              tooltip: 'Crear canal',
              icon: const Icon(Icons.add, color: verde, size: 20),
              onPressed: () => crearCanal(g),
            )),
        for (final c in g.canales)
          filaConversacion(g.conversacion(c), c, '# $c', escritorio,
              icono: const Icon(Icons.tag, color: textoSuave, size: 20)),
        etiqueta('MIEMBROS — ${g.miembros.length}',
            accion: IconButton(
              tooltip: 'Invitar',
              icon: const Icon(Icons.person_add_alt_1, color: cian, size: 20),
              onPressed: () => invitar(g),
            )),
        for (final m in g.miembros)
          ListTile(
            dense: true,
            leading: avatar(m, 30),
            title: Text(m == yo ? '$m (tú)' : m,
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
            subtitle: Text(
                conexion.enLinea(m) ? 'EN LÍNEA' : 'DESCONECTADO',
                style: TextStyle(
                    fontFamily: fuenteMono, fontSize: 11,
                    color: conexion.enLinea(m) ? cian : textoSuave)),
            trailing: m == g.creador ? const Tooltip(message: 'Creador', child: Icon(Icons.star, color: amarillo, size: 18)) : null,
          ),
      ];

  Widget filaConversacion(String id, String nombre, String tituloChat, bool escritorio,
      {required Widget icono, String? estado}) {
    final pendientes = conexion.sinLeer[id] ?? 0;
    final elegida = escritorio && conversacion == id;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      decoration: ShapeDecoration(
        color: elegida ? panel2 : Colors.transparent,
        shape: biselado(8, color: elegida ? cian.withValues(alpha: 0.6) : null),
      ),
      child: ListTile(
        dense: true,
        visualDensity: VisualDensity.compact,
        leading: icono,
        title: Text(nombre,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: 17,
                fontWeight: pendientes > 0 || elegida ? FontWeight.w700 : FontWeight.w500,
                color: pendientes > 0 || elegida ? Colors.white : const Color(0xFFC4C4D4))),
        subtitle: estado == null
            ? null
            : Text(estado,
                style: TextStyle(fontFamily: fuenteMono, fontSize: 11, color: estado == 'EN LÍNEA' ? cian : textoSuave)),
        trailing: pendientes > 0 ? contador(pendientes) : null,
        onTap: () => abrir(id, tituloChat, escritorio),
      ),
    );
  }

  /// Abajo del todo: quién eres y si estás conectado (como en Discord).
  Widget tarjetaUsuario() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      decoration: const BoxDecoration(color: negro, border: Border(top: BorderSide(color: borde))),
      child: Row(
        children: [
          avatar(yo, 36),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(yo, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(conexion.conectado ? '● EN LÍNEA' : '● SIN CONEXIÓN',
                    style: TextStyle(fontFamily: fuenteMono, fontSize: 11, color: conexion.conectado ? cian : magenta)),
              ],
            ),
          ),
          if (!conexion.conectado)
            IconButton(
              tooltip: 'Reconectar',
              icon: const Icon(Icons.refresh, color: amarillo),
              onPressed: reconectar,
            ),
          IconButton(
            tooltip: 'Cerrar sesión',
            icon: const Icon(Icons.logout, color: textoSuave),
            onPressed: salir,
          ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Ventanas (diálogos): crear grupo, crear canal, nuevo chat e invitar.
// -----------------------------------------------------------------------------

/// Ventana con el estilo de la app: esquinas cortadas y borde amarillo.
Widget ventana(String titulo, Widget contenido, List<Widget> acciones) {
  return Dialog(
    backgroundColor: panel,
    shape: biselado(18, color: amarillo),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(titulo,
                style: const TextStyle(
                    fontFamily: fuenteTitulos, fontWeight: FontWeight.w900, fontSize: 16, letterSpacing: 1.5, color: amarillo)),
            const SizedBox(height: 16),
            contenido,
            const SizedBox(height: 20),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: acciones),
          ],
        ),
      ),
    ),
  );
}

/// Pide un texto (nombre del grupo o del canal). Devuelve null si se cancela.
Future<String?> pedirTexto(BuildContext context,
    {required String titulo, required String etiqueta, required String boton, String? ayuda}) {
  final controlador = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (context) {
      void aceptar() {
        final texto = controlador.text.trim();
        if (texto.isNotEmpty) Navigator.pop(context, texto);
      }

      return ventana(
        titulo,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: controlador,
              autofocus: true,
              maxLength: 30,
              decoration: InputDecoration(labelText: etiqueta),
              onSubmitted: (_) => aceptar(),
            ),
            if (ayuda != null)
              Text(ayuda, style: const TextStyle(color: textoSuave, fontFamily: fuenteMono, fontSize: 12)),
          ],
        ),
        [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('CANCELAR', style: TextStyle(color: textoSuave))),
          const SizedBox(width: 8),
          SizedBox(width: 150, child: botonNeon(boton, aceptar)),
        ],
      );
    },
  );
}

/// Elige a quién invitar (contactos y conectados que aún no están en el grupo).
Future<String?> elegirUsuario(BuildContext context, List<String> candidatos) {
  return showDialog<String>(
    context: context,
    builder: (context) => ventana(
      'INVITAR AL GRUPO',
      candidatos.isEmpty
          ? const Text('No hay nadie más a quien invitar: haz contactos o espera a que se conecten.',
              style: TextStyle(color: textoSuave))
          : ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final u in candidatos)
                    ListTile(
                      leading: avatar(u, 34),
                      title: Text(u, style: const TextStyle(fontWeight: FontWeight.w700)),
                      trailing: const Icon(Icons.person_add_alt_1, color: cian),
                      onTap: () => Navigator.pop(context, u),
                    ),
                ],
              ),
            ),
      [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('CERRAR', style: TextStyle(color: textoSuave))),
      ],
    ),
  );
}
