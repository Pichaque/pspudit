import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import 'conexion.dart';
import 'main.dart';

// Límites de los archivos (los mismos que comprueba el servidor).
const int maxFoto = 2 * 1024 * 1024;
const int maxAudio = 1024 * 1024;
const int maxSegundosAudio = 120;

/// "75" -> "1:15"
String minutos(int segundos) => '${segundos ~/ 60}:${(segundos % 60).toString().padLeft(2, '0')}';

/// "2026-12-10T18:05:10Z" -> "19:05" (en la hora del móvil).
String hora(String? iso) {
  final fecha = iso == null ? null : DateTime.tryParse(iso)?.toLocal();
  if (fecha == null) return '';
  return '${fecha.hour.toString().padLeft(2, '0')}:${fecha.minute.toString().padLeft(2, '0')}';
}

/// En el móvil, cada conversación se abre en su propia pantalla (con flecha para volver).
Widget pantallaChat(Conexion conexion, String conversacion, String titulo) {
  return Scaffold(
    appBar: AppBar(
      titleSpacing: 0,
      shape: const Border(bottom: BorderSide(color: borde)),
      title: Text(titulo,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontFamily: fuenteTitulos, fontWeight: FontWeight.w900, fontSize: 15, letterSpacing: 1.2)),
    ),
    // SafeArea: la caja de escribir no queda debajo de la barra de Android.
    body: SafeArea(child: VistaChat(conexion: conexion, conversacion: conversacion, titulo: titulo, conCabecera: false)),
  );
}

// =============================================================================
// UNA CONVERSACIÓN (sala, privado o canal de grupo): la lista de mensajes y,
// abajo, la caja para escribir con la carita de emojis, el clip de fotos y el
// micrófono de las notas de voz.
// =============================================================================
class VistaChat extends StatefulWidget {
  final Conexion conexion;
  final String conversacion;
  final String titulo;     // "# general", "@ Lucia"...
  final bool conCabecera;  // en el móvil el título ya está en la barra de arriba
  const VistaChat(
      {super.key, required this.conexion, required this.conversacion, required this.titulo, this.conCabecera = true});

  @override
  State<VistaChat> createState() => _VistaChatState();
}

class _VistaChatState extends State<VistaChat> {
  final TextEditingController texto = TextEditingController();
  final FocusNode foco = FocusNode();
  bool emojis = false;    // ¿está abierto el panel de emojis?

  // Notas de voz
  final AudioRecorder grabador = AudioRecorder();
  final Stopwatch cronometro = Stopwatch();
  bool grabando = false;
  Timer? tic;             // redibuja los segundos mientras se graba

  Conexion get conexion => widget.conexion;

  @override
  void initState() {
    super.initState();
    // Al abrir el chat, sus mensajes dejan de contar como "sin leer". Se hace
    // tras el primer dibujo porque avisar a otras pantallas durante un build no está permitido.
    WidgetsBinding.instance.addPostFrameCallback((_) => conexion.abrir(widget.conversacion));
  }

  @override
  void dispose() {
    if (conexion.abierta == widget.conversacion) conexion.abierta = null; // ya no lo estoy mirando
    tic?.cancel();
    if (grabando) grabador.cancel();
    grabador.dispose();
    texto.dispose();
    foco.dispose();
    super.dispose();
  }

  void enviarTexto() {
    if (texto.text.trim().isEmpty) return;
    conexion.enviar(widget.conversacion, texto.text);
    texto.clear();
  }

  // ---------------------------------------------------------------------------
  // EMOJIS: la carita abre el panel (y esconde el teclado); el teclado lo cierra.
  // ---------------------------------------------------------------------------
  void alternarEmojis() {
    if (emojis) {
      setState(() => emojis = false);
      foco.requestFocus();
    } else {
      foco.unfocus();
      setState(() => emojis = true);
    }
  }

  Widget panelEmojis() {
    return DefaultTabController(
      length: emojisPorCategoria.length,
      child: Container(
        height: 280,
        decoration: const BoxDecoration(color: panel, border: Border(top: BorderSide(color: borde))),
        child: Column(
          children: [
            // Una pestaña por categoría, con su emoji como icono.
            TabBar(
              indicatorColor: amarillo,
              dividerColor: borde,
              labelPadding: EdgeInsets.zero,
              tabs: [
                for (final icono in emojisPorCategoria.keys)
                  Tab(height: 42, child: Text(icono, style: const TextStyle(fontSize: 22))),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  for (final lista in emojisPorCategoria.values)
                    GridView.extent(
                      maxCrossAxisExtent: 46,
                      padding: const EdgeInsets.all(8),
                      children: [
                        for (final e in lista.split(' '))
                          InkWell(
                            onTap: () => texto.value = insertarEmoji(texto.value, e),
                            child: Center(child: Text(e, style: const TextStyle(fontSize: 26))),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // FOTOS: el clip abre la galería o la cámara. La foto llega ya reducida
  // (máximo 1600 px y calidad 75 %), así ocupa poco.
  // ---------------------------------------------------------------------------
  Future<void> enviarFoto() async {
    try {
      ImageSource? origen = ImageSource.gallery;
      if (!kIsWeb) {
        // En el móvil se elige entre galería y cámara.
        origen = await showModalBottomSheet<ImageSource>(
          context: context,
          backgroundColor: panel,
          builder: (context) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.photo_library_outlined, color: cian),
                  title: const Text('Galería', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 17)),
                  onTap: () => Navigator.pop(context, ImageSource.gallery),
                ),
                ListTile(
                  leading: const Icon(Icons.photo_camera_outlined, color: amarillo),
                  title: const Text('Cámara', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 17)),
                  onTap: () => Navigator.pop(context, ImageSource.camera),
                ),
              ],
            ),
          ),
        );
      }
      if (origen == null) return;
      final foto = await ImagePicker().pickImage(source: origen, maxWidth: 1600, maxHeight: 1600, imageQuality: 75);
      if (foto == null) return;
      final bytes = await foto.readAsBytes();
      if (!mounted) return;
      if (bytes.length > maxFoto) {
        avisar(context, 'La foto ocupa más de 2 MB');
        return;
      }
      conexion.enviarArchivo(widget.conversacion, 'imagen', bytes);
    } catch (_) {
      if (mounted) avisar(context, 'No se pudo abrir la foto');
    }
  }

  /// Cómo se ve una foto en el chat. Al tocarla, se abre a pantalla completa con zoom.
  Widget foto(String archivoId) {
    final bytes = conexion.archivo(archivoId); // si no la tenemos, la pide y llegará luego
    return Container(
      margin: const EdgeInsets.only(top: 4),
      constraints: const BoxConstraints(maxWidth: 260, maxHeight: 320),
      decoration: ShapeDecoration(shape: biselado(10, color: borde)),
      clipBehavior: Clip.antiAlias,
      child: bytes != null
          ? GestureDetector(
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => Scaffold(
                    backgroundColor: Colors.black,
                    appBar: AppBar(backgroundColor: Colors.black),
                    body: Center(child: InteractiveViewer(maxScale: 5, child: Image.memory(bytes))),
                  ),
                ),
              ),
              child: Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true),
            )
          : Container(
              width: 220,
              height: 160,
              color: panel2,
              alignment: Alignment.center,
              child: conexion.caducados.contains(archivoId)
                  ? const Text('FOTO CADUCADA', style: TextStyle(color: textoSuave, fontFamily: fuenteMono))
                  : const CircularProgressIndicator(color: cian, strokeWidth: 2.5),
            ),
    );
  }

  // ---------------------------------------------------------------------------
  // NOTAS DE VOZ: el micrófono empieza a grabar; la papelera descarta y la
  // flecha envía. Android graba AAC (.m4a); el navegador, Opus (Chrome).
  // ---------------------------------------------------------------------------
  Future<void> empezarGrabacion() async {
    try {
      if (!await grabador.hasPermission()) {
        if (mounted) avisar(context, 'Chateando necesita permiso para usar el micrófono');
        return;
      }
      var formato = AudioEncoder.aacLc;
      var ruta = ''; // en la web no hace falta: el navegador lo guarda en memoria
      if (kIsWeb) {
        for (final f in [AudioEncoder.opus, AudioEncoder.aacLc, AudioEncoder.wav]) {
          if (await grabador.isEncoderSupported(f)) {
            formato = f;
            break;
          }
        }
      } else {
        final carpeta = await getTemporaryDirectory();
        ruta = '${carpeta.path}/nota-${DateTime.now().millisecondsSinceEpoch}.m4a';
      }
      await grabador.start(RecordConfig(encoder: formato, bitRate: 32000, sampleRate: 22050, numChannels: 1), path: ruta);
    } catch (_) {
      if (mounted) avisar(context, 'No se pudo usar el micrófono');
      return;
    }
    cronometro
      ..reset()
      ..start();
    setState(() {
      grabando = true;
      emojis = false;
    });
    tic = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!mounted) return;
      setState(() {}); // para que se vean pasar los segundos
      if (cronometro.elapsed.inSeconds >= maxSegundosAudio) terminarGrabacion();
    });
  }

  Future<void> terminarGrabacion() async {
    tic?.cancel();
    cronometro.stop();
    final segundos = cronometro.elapsed.inSeconds;
    setState(() => grabando = false);
    try {
      final ruta = await grabador.stop();
      if (ruta == null) return;
      final bytes = await XFile(ruta).readAsBytes(); // en la web, ruta es una URL "blob:" y XFile también la lee
      if (!mounted) return;
      if (segundos < 1) {
        avisar(context, 'Graba al menos un segundo');
      } else if (bytes.length > maxAudio) {
        avisar(context, 'La nota de voz es demasiado larga');
      } else {
        conexion.enviarArchivo(widget.conversacion, 'audio', bytes, duracion: segundos);
      }
    } catch (_) {
      if (mounted) avisar(context, 'No se pudo guardar la nota de voz');
    }
  }

  Future<void> cancelarGrabacion() async {
    tic?.cancel();
    cronometro.stop();
    setState(() => grabando = false);
    await grabador.cancel();
  }

  // ---------------------------------------------------------------------------
  // CÓMO SE VE CADA MENSAJE (estilo Discord)
  // ---------------------------------------------------------------------------

  /// Si el mismo autor escribe seguido (menos de 5 minutos), no repetimos su avatar ni su nombre.
  static bool seguido(dynamic anterior, dynamic actual) {
    if (anterior == null || anterior['emisorId'] != actual['emisorId']) return false;
    final a = DateTime.tryParse(anterior['enviadoEn'] ?? '');
    final b = DateTime.tryParse(actual['enviadoEn'] ?? '');
    return a != null && b != null && b.difference(a).inMinutes < 5;
  }

  Widget mensaje(dynamic m, dynamic anterior) {
    final autor = '${m['emisorId']}';
    final compacto = seguido(anterior, m);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, compacto ? 2 : 14, 16, 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 40, child: compacto ? null : avatar(autor, 40)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!compacto) // nombre (de su color) y hora
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Flexible(
                        child: Text(autor == conexion.yo ? '$autor (tú)' : autor,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: colorDe(autor), fontWeight: FontWeight.w700, fontSize: 17)),
                      ),
                      const SizedBox(width: 8),
                      Text(hora(m['enviadoEn']), style: const TextStyle(color: textoSuave, fontFamily: fuenteMono, fontSize: 12)),
                    ],
                  ),
                // El contenido: foto, nota de voz o texto.
                if (m['tipo'] == 'imagen' && m['archivoId'] != null)
                  foto(m['archivoId'])
                else if (m['tipo'] == 'audio' && m['archivoId'] != null)
                  NotaDeVoz(
                      key: ValueKey(m['archivoId']),
                      conexion: conexion,
                      archivoId: m['archivoId'],
                      duracion: (m['duracion'] as num?)?.toInt() ?? 0)
                else
                  SelectableText('${m['texto']}', style: const TextStyle(fontSize: 17, height: 1.3)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // LA PANTALLA
  // ---------------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        if (widget.conCabecera)
          Container(
            height: 56,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            decoration: const BoxDecoration(color: negro, border: Border(bottom: BorderSide(color: borde))),
            alignment: Alignment.centerLeft,
            child: Text(widget.titulo,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontFamily: fuenteTitulos, fontWeight: FontWeight.w900, fontSize: 15, letterSpacing: 1.2)),
          ),
        // Los mensajes. ListenableBuilder: se redibuja cada vez que la conexión avisa de un cambio.
        Expanded(
          child: ListenableBuilder(
            listenable: conexion,
            builder: (context, _) {
              final lista = conexion.mensajes[widget.conversacion] ?? [];
              if (lista.isEmpty) {
                return Center(
                  child: Text('> CANAL VACÍO. INICIA LA TRANSMISIÓN_',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: cian.withValues(alpha: 0.7), fontFamily: fuenteMono, letterSpacing: 1.2)),
                );
              }
              // reverse: la lista empieza por abajo, como en cualquier chat.
              return ListView.builder(
                reverse: true,
                padding: const EdgeInsets.only(bottom: 12),
                itemCount: lista.length,
                itemBuilder: (_, i) {
                  final pos = lista.length - 1 - i;
                  return mensaje(lista[pos], pos > 0 ? lista[pos - 1] : null);
                },
              );
            },
          ),
        ),
        // Mientras se sube una foto o nota de voz, una línea cian encima de la caja.
        ListenableBuilder(
          listenable: conexion,
          builder: (context, _) => conexion.enviando > 0
              ? const LinearProgressIndicator(color: cian, backgroundColor: Colors.transparent, minHeight: 2)
              : const SizedBox(height: 2),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 12, 12),
          child: grabando ? barraGrabacion() : cajaTexto(),
        ),
        if (emojis) panelEmojis(),
      ],
    );
  }

  /// Carita · texto · clip · micrófono (o enviar, si hay texto escrito).
  Widget cajaTexto() {
    return Row(
      children: [
        IconButton(
          tooltip: emojis ? 'Teclado' : 'Emojis',
          icon: Icon(emojis ? Icons.keyboard_alt_outlined : Icons.emoji_emotions_outlined,
              color: emojis ? amarillo : cian, size: 28),
          onPressed: alternarEmojis,
        ),
        Expanded(
          child: TextField(
            controller: texto,
            focusNode: foco,
            onTap: () {
              if (emojis) setState(() => emojis = false); // al tocar el texto vuelve el teclado
            },
            textInputAction: TextInputAction.send,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(hintText: 'Mensaje en ${widget.titulo}'),
            onSubmitted: (_) => enviarTexto(),
          ),
        ),
        IconButton(
          tooltip: 'Enviar foto',
          icon: const Icon(Icons.attach_file_rounded, color: cian, size: 26),
          onPressed: enviarFoto,
        ),
        // Como en WhatsApp: sin texto, micrófono; con texto, enviar.
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: texto,
          builder: (context, valor, _) => valor.text.trim().isEmpty
              ? botonCuadrado(Icons.mic_rounded, 'Grabar nota de voz', empezarGrabacion)
              : botonCuadrado(Icons.send_rounded, 'Enviar', enviarTexto),
        ),
      ],
    );
  }

  /// Mientras se graba: papelera · "GRABANDO 0:07 / 2:00" · enviar.
  Widget barraGrabacion() {
    return Row(
      children: [
        IconButton(
          tooltip: 'Descartar',
          icon: const Icon(Icons.delete_outline_rounded, color: magenta, size: 28),
          onPressed: cancelarGrabacion,
        ),
        const Icon(Icons.fiber_manual_record, color: magenta, size: 16),
        const SizedBox(width: 8),
        Expanded(
          child: Text('GRABANDO  ${minutos(cronometro.elapsed.inSeconds)} / ${minutos(maxSegundosAudio)}',
              style: const TextStyle(fontFamily: fuenteMono, color: Colors.white, fontSize: 15, letterSpacing: 1.2)),
        ),
        botonCuadrado(Icons.send_rounded, 'Enviar nota de voz', terminarGrabacion),
      ],
    );
  }
}

// =============================================================================
// UNA NOTA DE VOZ dentro del chat: play/pausa, barra de progreso y duración.
// Es un StatefulWidget porque cada nota tiene su propio reproductor.
// =============================================================================
class NotaDeVoz extends StatefulWidget {
  final Conexion conexion;
  final String archivoId;
  final int duracion; // segundos
  const NotaDeVoz({super.key, required this.conexion, required this.archivoId, required this.duracion});

  @override
  State<NotaDeVoz> createState() => _NotaDeVozState();
}

class _NotaDeVozState extends State<NotaDeVoz> {
  final AudioPlayer reproductor = AudioPlayer();
  final List<StreamSubscription> escuchas = [];
  bool sonando = false;
  Duration posicion = Duration.zero;
  Duration? total;

  @override
  void initState() {
    super.initState();
    // El reproductor nos va contando por dónde va, cuánto dura y cuándo acaba.
    escuchas.add(reproductor.onPositionChanged.listen((p) => setState(() => posicion = p)));
    escuchas.add(reproductor.onDurationChanged.listen((d) => setState(() => total = d)));
    escuchas.add(reproductor.onPlayerComplete.listen((_) => setState(() {
          sonando = false;
          posicion = Duration.zero;
        })));
  }

  @override
  void dispose() {
    for (final e in escuchas) {
      e.cancel();
    }
    reproductor.dispose();
    super.dispose();
  }

  Future<void> playPausa(Uint8List bytes) async {
    if (sonando) {
      await reproductor.pause();
      setState(() => sonando = false);
      return;
    }
    setState(() => sonando = true);
    try {
      if (posicion > Duration.zero) {
        await reproductor.resume(); // seguir por donde iba
      } else {
        await reproductor.play(BytesSource(bytes, mimeType: widget.conexion.tiposMime[widget.archivoId]));
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => sonando = false);
      avisar(context, 'Este dispositivo no puede reproducir esa nota de voz');
    }
  }

  @override
  Widget build(BuildContext context) {
    final bytes = widget.conexion.archivo(widget.archivoId); // si no está, la pide
    final caducada = widget.conexion.caducados.contains(widget.archivoId);
    final largo = total ?? Duration(seconds: widget.duracion);
    final avance = largo.inMilliseconds == 0 ? 0.0 : (posicion.inMilliseconds / largo.inMilliseconds).clamp(0.0, 1.0);
    return Container(
      margin: const EdgeInsets.only(top: 4),
      width: 260,
      padding: const EdgeInsets.fromLTRB(4, 4, 14, 4),
      decoration: ShapeDecoration(color: panel2, shape: biselado(10, color: borde)),
      child: Row(
        children: [
          IconButton(
            tooltip: sonando ? 'Pausa' : 'Escuchar',
            onPressed: bytes == null ? null : () => playPausa(bytes),
            icon: bytes == null && !caducada
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: cian, strokeWidth: 2))
                : Icon(sonando ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    color: caducada ? textoSuave : amarillo, size: 30),
          ),
          Expanded(
            child: caducada
                ? const Text('NOTA CADUCADA', style: TextStyle(color: textoSuave, fontFamily: fuenteMono, fontSize: 12))
                : LinearProgressIndicator(value: avance, color: cian, backgroundColor: borde, minHeight: 4),
          ),
          const SizedBox(width: 10),
          Text(minutos(sonando || posicion > Duration.zero ? posicion.inSeconds : largo.inSeconds),
              style: const TextStyle(color: textoSuave, fontFamily: fuenteMono, fontSize: 12)),
        ],
      ),
    );
  }
}

// =============================================================================
// EMOJIS: icono de cada pestaña -> sus emojis (separados por espacios)
// =============================================================================
const Map<String, String> emojisPorCategoria = {
  '😀': '😀 😃 😄 😁 😆 😅 🤣 😂 🙂 🙃 😉 😊 😇 🥰 😍 🤩 😘 😗 😚 😋 😛 😜 🤪 😝 🤑 🤗 🤭 🤫 🤔 🤐 🤨 😐 '
      '😑 😶 😏 😒 🙄 😬 😌 😔 😪 🤤 😴 😷 🤒 🤕 🤢 🤮 🥵 🥶 🥴 😵 🤯 🤠 🥳 😎 🤓 🧐 😕 😟 🙁 😮 '
      '😯 😲 😳 🥺 😦 😧 😨 😰 😥 😢 😭 😱 😖 😣 😞 😓 😩 😫 🥱 😤 😡 😠 🤬 😈 👿 💀 💩 🤡 👻 👽 🤖',
  '👍': '👍 👎 👌 🤌 ✌️ 🤞 🤟 🤘 🤙 👈 👉 👆 👇 ☝️ ✋ 🤚 🖐️ 🖖 👋 👏 🙌 👐 🤲 🤝 🙏 ✍️ 💪 🦾 '
      '🫶 👀 👁️ 🧠 🫡 🤷 🤦 🙋 🙆 🙅 💁 🕺 💃 🏃 🚶 🧍 🧑‍💻 👨‍💻 👩‍💻 🧑‍🎓',
  '❤️': '❤️ 🧡 💛 💚 💙 💜 🖤 🤍 🤎 💔 ❣️ 💕 💞 💓 💗 💖 💘 💝 💯 💢 💥 💫 💦 💨 🔥 ✨ ⭐ 🌟 '
      '⚡ 💤 💬 💭 🗯️ ✅ ❌ ❗ ❓ ⚠️ 🚫 🔞 🆗 🆒 🆕 🆙',
  '🐱': '🐶 🐱 🐭 🐹 🐰 🦊 🐻 🐼 🐨 🐯 🦁 🐮 🐷 🐸 🐵 🙈 🙉 🙊 🐔 🐧 🐦 🦆 🦉 🐺 🐗 🐴 🦄 🐝 '
      '🐛 🦋 🐌 🐞 🐢 🐍 🦎 🐙 🦑 🦀 🐠 🐟 🐬 🐳 🦈 🐊 🦖 🌵 🌲 🌴 🍀 🌸 🌹 🌻 🌈 ☀️ 🌙 ❄️ ☔',
  '🍕': '🍏 🍎 🍐 🍊 🍋 🍌 🍉 🍇 🍓 🍒 🍑 🥭 🍍 🥥 🥑 🍆 🌶️ 🌽 🥕 🥔 🥐 🥖 🧀 🥚 🍳 🥓 🥩 🍗 '
      '🍔 🍟 🍕 🌭 🥪 🌮 🌯 🥗 🍝 🍜 🍣 🍱 🥟 🍦 🍩 🍪 🎂 🍰 🍫 🍬 🍿 ☕ 🍵 🧃 🥤 🍺 🍻 🥂 🍷',
  '⚽': '⚽ 🏀 🏈 ⚾ 🎾 🏐 🏉 🎱 🏓 🏸 🥊 🥋 ⛳ 🛹 🏆 🥇 🥈 🥉 🎮 🕹️ 🎲 ♟️ 🎯 🎳 🎸 🎹 🎧 🎤 '
      '🎬 🎨 🚗 🏍️ 🚲 ✈️ 🚀 🛸 🏠 🏫 🏖️ 🎉 🎊 🎁 🎈 📱 💻 ⌨️ 🖥️ 📷 📚 ✏️ 📌 📎 🔒 🔑 💡 💰 ⏰ 📅',
};

/// Mete el emoji donde está el cursor (o en lugar de lo seleccionado) y deja el cursor detrás.
TextEditingValue insertarEmoji(TextEditingValue valor, String emoji) {
  var inicio = valor.selection.start;
  var fin = valor.selection.end;
  if (inicio < 0 || fin < 0) inicio = fin = valor.text.length; // sin cursor: al final
  final nuevo = valor.text.replaceRange(inicio, fin, emoji);
  return TextEditingValue(text: nuevo, selection: TextSelection.collapsed(offset: inicio + emoji.length));
}
