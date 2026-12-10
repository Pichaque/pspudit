# Chateando · App Flutter

Cliente de **Chateando**, una app de mensajería instantánea que se conecta por **WebSocket** al servidor del proyecto.

- **Código fuente:** https://github.com/Pichaque/pspudit/tree/main/Reto05/reto05-chat-demo/app
- **APK:** https://chateando.onrender.com/Chateando.apk
- **Demo web:** https://chateando.onrender.com/web/
- **Servidor por defecto:** `wss://pichaque-udit-chat.onrender.com`

## Requisitos

- Flutter 3 (Dart ≥ 3.5)
- Android SDK para generar el APK

## Ejecutar

```bash
flutter pub get
flutter test                                              # prueba de la pantalla inicial
flutter run                                               # contra el servidor de Render
flutter run --dart-define=SERVIDOR=ws://localhost:8080    # contra un servidor local
```

## Generar el APK

```bash
flutter build apk --release
# Resultado: build/app/outputs/flutter-apk/app-release.apk
```

La versión web se genera con `flutter build web --release`.

## Cómo está organizado `lib/main.dart`

| Parte | Qué hace |
|---|---|
| `servidor` | Dirección del servidor; se puede cambiar al compilar con `--dart-define=SERVIDOR=...`. |
| Colores, `degradado` y `tema` | Identidad visual: negro `#0B0B12`, degradado `#3478F6 → #8055E8` y detalles en cian `#36D9F5`. |
| `Conexion` (`ChangeNotifier`) | **Una sola conexión WebSocket** para toda la app. Envía `UNIRSE` y `ENVIAR`; recibe `HISTORIAL`, `MENSAJE`, `USUARIOS` y `ERROR`. Guarda el estado (mensajes por conversación, usuarios conectados y no leídos) y avisa con `notifyListeners()`. |
| `PantallaNombre` | Logo completo y campo para el nombre. |
| `PantallaUsuarios` | Abre la conexión; muestra el chat general y los conectados, con su contador de no leídos. |
| `PantallaChat` | Mensajes en bocadillos (los tuyos a la derecha) y caja para escribir dentro de `SafeArea`. |
| `BotonDegradado`, `Avatar`, `LogoBarra` | Piezas de diseño reutilizables. |

Las pantallas se redibujan con `ListenableBuilder` cuando cambia la `Conexion`, así que la lista de usuarios, los contadores y los mensajes se actualizan solos.

## Protocolo

| Evento | Sentido | Campos |
|---|---|---|
| `UNIRSE` | app → servidor | `conversacionId`, `usuarioId` |
| `ENVIAR` | app → servidor | `conversacionId`, `texto` |
| `HISTORIAL` | servidor → app | `conversacionId`, `mensajes[]` |
| `MENSAJE` | servidor → app | `mensaje` |
| `USUARIOS` | servidor → app | `usuarios[]` |
| `ERROR` | servidor → app | `codigo`, `mensaje` |

Los chats privados usan como `conversacionId` los dos nombres en orden alfabético (`priv-Ana-Luis`).

## Identidad visual

- `marca/`: originales en **SVG** (símbolo, logo horizontal y vertical, versiones monocromas en blanco y negro, iconos).
- `assets/marca/`: los logos que usa la app, en 1x, 2x y 3x.
- `android/.../res/mipmap-*`: icono clásico, **icono adaptativo** y versión monocroma para los iconos temáticos de Android 13 o posterior.
- `web/`: favicon e iconos instalables.
- `windows/runner/resources/app_icon.ico`: icono de la versión de escritorio.
- `fonts/`: tipografía **Nunito** (licencia SIL OFL, ver `fonts/OFL-Nunito.txt`).

## Permisos

- `android.permission.INTERNET`, necesario para el WebSocket.

La app no guarda ni envía contraseñas: solo el nombre que escribe el usuario.
