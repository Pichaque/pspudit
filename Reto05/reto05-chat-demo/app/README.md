# Chateando · App Flutter

Cliente de **Chateando**, una app de mensajería instantánea que se conecta por **WebSocket** al servidor del proyecto. Versión **3.1**.

- **Código fuente:** https://github.com/Pichaque/pspudit/tree/main/Reto05/reto05-chat-demo/app
- **APK:** https://chateando.onrender.com/Chateando.apk
- **Demo web:** https://chateando.onrender.com/web/
- **Servidor por defecto:** `wss://pichaque-udit-chat.onrender.com`

## Requisitos

- Flutter 3 (Dart ≥ 3.5)
- Android SDK para generar el APK (Android 7 o superior en el móvil)
- En Windows, el **Modo de desarrollador** activado (los plugins lo necesitan para compilar)

## Ejecutar

```bash
flutter pub get
flutter test                                              # 5 pruebas
flutter run                                               # contra el servidor de Render
flutter run --dart-define=SERVIDOR=ws://localhost:8080    # contra un servidor local
```

## Generar el APK y la web

```bash
flutter build apk --release
# Resultado: build/app/outputs/flutter-apk/app-release.apk
flutter build web --release --base-href /web/
```

La web arranca **sin service worker** (`web/flutter_bootstrap.js`), así el navegador nunca se queda con una versión antigua.

## Organización de `lib/` (5 archivos)

| Archivo | Qué hay |
|---|---|
| `main.dart` | Arranque, colores, tema y las **piezas de diseño como funciones**: `biselado` (la forma de esquinas cortadas), `botonNeon`, `botonCuadrado`, `avatar`, `etiqueta`, `contador` y `avisar`. |
| `conexion.dart` | **Una sola conexión WebSocket** para toda la app (`Conexion`, un `ChangeNotifier`). Envía y recibe todos los eventos y guarda el estado: mensajes, conectados, contactos, solicitudes, grupos, archivos y no leídos. También guarda la sesión: el mote y el token, nunca la contraseña. |
| `entrada.dart` | Pantalla 1: logo y pestañas **ENTRAR / CREAR CUENTA**. Si hay sesión guardada, entra sola. |
| `principal.dart` | Pantalla 2, estilo Discord: barra de grupos, canales o mensajes directos, solicitudes, conectados, tarjeta del usuario, y las ventanas para crear grupo o canal, invitar y pedir chat. |
| `chat.dart` | Una conversación: mensajes y caja con carita (emojis), clip (fotos) y micrófono (notas de voz). `NotaDeVoz` es el reproductor de cada audio. |

Solo hay **4 widgets con estado** (`PantallaEntrada`, `PantallaPrincipal`, `VistaChat` y `NotaDeVoz`) y **2 clases de datos** (`Conexion` y `Grupo`). Las pantallas se redibujan con `ListenableBuilder` cuando cambia la `Conexion`, así que listas, contadores y mensajes se actualizan solos.

## Paquetes

| Paquete | Para qué |
|---|---|
| `web_socket_channel` | La conexión WebSocket (igual en Android y en web). |
| `shared_preferences` | Recordar la sesión y hasta dónde has leído cada chat. |
| `image_picker` | Elegir o hacer la foto, ya reducida a 1600 px como máximo. |
| `record` | Grabar notas de voz: AAC en Android, Opus en el navegador. |
| `audioplayers` | Reproducir las notas de voz. |
| `path_provider` | Carpeta temporal donde Android graba el audio. |

## Identidad visual

- `marca/`: originales en **SVG** (símbolo, logos horizontal y vertical, versiones monocromas, iconos).
- `assets/marca/`: los logos que usa la app, en 1x, 2x y 3x.
- `android/.../res/mipmap-*`: icono clásico, **icono adaptativo** y versión monocroma para los iconos temáticos de Android 13 o posterior.
- `web/` y `windows/`: favicon e iconos.
- `fonts/`: **Orbitron** (títulos), **Rajdhani** (interfaz) y **Share Tech Mono** (detalles de terminal), todas con licencia SIL OFL.

## Permisos

- `android.permission.INTERNET`: para el WebSocket.
- `android.permission.RECORD_AUDIO`: para las notas de voz. Se pide la primera vez que pulsas el micrófono.
- La galería usa el selector de fotos del sistema y la cámara la app de cámara del móvil, así que no hacen falta más permisos.
