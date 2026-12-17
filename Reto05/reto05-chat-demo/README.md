<p align="center">
  <img src="app/marca/logo-vertical-oscuro.svg" alt="Chateando" width="220">
</p>

<h1 align="center">Chateando</h1>
<p align="center">Chat en tiempo real · Proyecto Integrado 2.º DAM (UDIT) · PSP y AD</p>

App de mensajería instantánea hecha en **Flutter**. Se conecta por **WebSocket** a un servidor **Java** desplegado en **Render**, que guarda cuentas, mensajes, grupos, fotos y notas de voz en **MongoDB Atlas**. Tiene estética *cyberpunk* (negro, amarillo neón y cian) y funciona como un Discord: grupos con canales, mensajes directos y sala pública.

**Versión actual: 3.1**

## Enlaces

| | Enlace |
|---|---|
| **Repositorio (código fuente)** | https://github.com/Pichaque/pspudit/tree/main/Reto05/reto05-chat-demo |
| **Página de descarga (APK, QR y demo)** | https://chateando.onrender.com |
| **APK para Android** | https://chateando.onrender.com/Chateando.apk |
| **Demo web (probar sin instalar)** | https://chateando.onrender.com/web/ |
| **Servidor WebSocket** | `wss://pichaque-udit-chat.onrender.com` |

> El servidor está en el plan gratuito de Render: si nadie lo ha usado en un rato, **la primera conexión tarda cerca de un minuto** en despertar. Después funciona al instante.
>
> Para probarlo, crea **dos cuentas** (por ejemplo, una en el móvil y otra en la demo web), mándate una solicitud de mensaje y acéptala desde la otra.

<p align="center"><img src="capturas/qr-chateando.png" alt="QR de descarga de Chateando" width="240"></p>

## Capturas (app funcionando contra el servidor real)

| Entrar o crear cuenta | Inicio | Grupo | Chat de un canal |
|:---:|:---:|:---:|:---:|
| <img src="capturas/1-entrar.jpg" width="200" alt="Pantalla de entrada con mote y contraseña"> | <img src="capturas/2-inicio.jpg" width="200" alt="Sala pública y mensajes directos"> | <img src="capturas/3-grupo.jpg" width="200" alt="Canales y miembros de un grupo"> | <img src="capturas/4-chat.jpg" width="200" alt="Mensajes en el canal general de un grupo"> |

> Las capturas de inicio, grupo y chat son de la versión 2.0: el diseño es el mismo, pero aún no salen las solicitudes, la carita de emojis, el clip ni el micrófono.

En ordenador se ven las tres columnas a la vez, como en Discord:

<img src="capturas/5-escritorio.jpg" width="720" alt="Chateando en pantalla de ordenador">

## Qué hace la app

- **Cuentas con mote y contraseña.** Sin correo ni teléfono. La app recuerda la sesión con un token, así que no hay que escribir la contraseña cada vez.
- **Sala pública** (`# sala-general`) para todos.
- **Solicitudes de mensaje.** Para hablar por privado con alguien le mandas una solicitud por su mote; cuando la acepta, quedáis como contactos.
- **Chats privados permanentes.** Los contactos aparecen siempre, con su estado EN LÍNEA o DESCONECTADO. Si escribes a alguien desconectado, lo verá **como no leído** al entrar.
- **Grupos tipo Discord.** Cada grupo tiene canales (`#general`, `#deberes-psp`…) y miembros. Solo entran los invitados.
- **Fotos** desde la galería o la cámara. Se comprimen antes de enviarlas y se abren a pantalla completa con zoom.
- **Notas de voz.** Se graban con el micrófono y se escuchan con play/pausa y barra de progreso.
- **Emojis.** La carita junto al campo de texto abre un panel con unos 400 emojis por categorías.
- **No leídos** en cada chat, en cada grupo y en el botón de inicio. Se conservan aunque cierres la app.
- **Historial.** Al entrar en una conversación llegan sus últimos 50 mensajes.
- **Errores visibles.** Si el servidor rechaza algo (contraseña incorrecta, archivo no permitido…), se muestra el aviso.

## Arquitectura

```mermaid
flowchart LR
    A1["App Flutter<br/>(Android)"] -- "JSON por WebSocket (wss)" --> S
    A2["App Flutter<br/>(web)"] -- "JSON por WebSocket (wss)" --> S
    subgraph R ["Render (Docker)"]
        S["ServidorWebSocket"] --> SC["SesionCliente<br/>(una por conexión)"]
        SC --> C["Chat<br/>(estado compartido)"]
        C --> BD["BaseDeDatos"]
    end
    BD --> M[("MongoDB Atlas · udit_chat<br/>mensajes · usuarios · solicitudes<br/>grupos · archivos")]
```

| Parte | Tecnología | Dónde |
|---|---|---|
| App | Flutter / Dart: `web_socket_channel`, `shared_preferences`, `image_picker`, `record`, `audioplayers` | `app/` |
| Servidor | Java 17, Maven, Java-WebSocket, Gson | `chat/` |
| Persistencia | MongoDB Atlas (driver síncrono 5.2.1), colecciones `mensajes`, `usuarios`, `solicitudes`, `grupos` y `archivos` | `chat/.../BaseDeDatos.java` |
| Despliegue | Docker en Render (servidor) y Static Site (página, APK y web) | `chat/Dockerfile` |

### El servidor en 6 clases

| Clase | Qué hace |
|---|---|
| `ServidorWebSocket` | Arranca el servidor (`main`), acepta conexiones y pasa cada mensaje a su `SesionCliente`. |
| `SesionCliente` | Una por conexión. Lee cada evento JSON, comprueba que está permitido y se lo pide a `Chat`. Si algo falla, contesta con `ERROR`. |
| `Chat` | El estado compartido por todos: conectados, conversaciones, cuentas, solicitudes y grupos. Sus métodos son `synchronized` porque lo usan todos los hilos a la vez. Los datos son *records* (`Mensaje`, `Cuenta`, `Solicitud`, `Grupo`, `Archivo`). |
| `BaseDeDatos` | Guarda y lee de MongoDB. Si no hay `MONGODB_URI`, guarda en memoria (así funcionan las pruebas). |
| `Protocolo` | Los nombres de eventos y errores, y cómo leer y escribir el JSON. |
| `Seguridad` | Huellas de contraseñas (PBKDF2), tokens (SHA-256) y comprobación de fotos y audio por su firma. |

### Protocolo (JSON)

| Evento | Sentido | Campos |
|---|---|---|
| `REGISTRAR` | app → servidor | `mote`, `contrasena` |
| `ENTRAR` | app → servidor | `mote` y `contrasena`, o `mote` y `token` |
| `CERRAR_SESION` | app → servidor | — |
| `SESION` | servidor → app | `usuario`, `token` |
| `UNIRSE` | app → servidor | `conversacionId` |
| `ENVIAR` | app → servidor | `conversacionId`, `texto` |
| `ENVIAR_ARCHIVO` | app → servidor | `conversacionId`, `tipo` (`imagen`/`audio`), `datos` (Base64), `duracion` |
| `PEDIR_ARCHIVO` | app → servidor | `archivoId` |
| `ARCHIVO` | servidor → app | `archivoId`, `mime`, `datos` (o `caducado`) |
| `HISTORIAL` | servidor → app | `conversacionId`, `mensajes[]` |
| `MENSAJE` | servidor → app | `mensaje` (`id`, `conversacionId`, `emisorId`, `texto`, `enviadoEn` y, si lleva archivo, `tipo`, `archivoId`, `duracion`) |
| `SOLICITAR` / `RESPONDER` | app → servidor | `usuarioId` (y `aceptar`) |
| `CONTACTOS` | servidor → app | `contactos[]`, `recibidas[]`, `enviadas[]` |
| `USUARIOS` | servidor → app | `usuarios[]` (conectados ahora) |
| `CREAR_GRUPO` / `INVITAR` / `CREAR_CANAL` | app → servidor | `nombre`, `grupoId`, `usuarioId` |
| `GRUPOS` | servidor → app | `grupos[]` (`id`, `nombre`, `creador`, `miembros`, `canales`) |
| `ERROR` | servidor → app | `codigo`, `mensaje` |

El **servidor** pone el `id`, la fecha y el emisor de cada mensaje; el emisor es siempre el usuario de la sesión, nunca lo que diga el cliente. Las conversaciones tienen ids fijos:

- `con-general`: la sala pública.
- `priv-Adrian-Lucia`: un privado, con los dos motes en orden alfabético.
- `g-<grupo>-<canal>`: el canal de un grupo.

## Cómo se cumple cada punto evaluado

| Criterio | Cómo está resuelto |
|---|---|
| **Interfaz y navegación** | Entrada (entrar o crear cuenta) → principal estilo Discord (grupos · canales/mensajes directos · chat) → chat, foto a pantalla completa y diálogos. Diseño propio (logo SVG, tema *cyberpunk*, fuentes Orbitron, Rajdhani y Share Tech Mono). En el móvil el chat se abre en otra pantalla; en el ordenador se ven tres columnas. |
| **Conexión WebSocket** | Una sola conexión (`WebSocketChannel`) por sesión, en la clase `Conexion`. Se abre al entrar, se cierra al salir y se puede reconectar con el token guardado. La URL se elige al compilar con `--dart-define=SERVIDOR=...`. |
| **Envío y recepción** | `Conexion` envía cada evento con `mandar` y los recibe en `recibir` con un `switch`, el mismo patrón que `SesionCliente` en el servidor. Fotos y audio viajan en Base64 dentro del mismo JSON. |
| **Gestión de estado** | `Conexion` extiende `ChangeNotifier`: mensajes por conversación, conectados, contactos, solicitudes, grupos, archivos y no leídos. Las pantallas se redibujan con `ListenableBuilder`. |
| **APK** | `flutter build apk --release` con id `es.udit.chateando`, versión 3.1.0, permisos de Internet y micrófono, e icono adaptativo y monocromo. Se descarga desde la página con QR. |
| **Organización y buenas prácticas** | Código corto y comentado: **6 clases** en el servidor y **5 archivos** en la app, con las piezas de diseño como funciones. La sesión no sabe nada de la red (recibe una función para enviar), así que se prueba sin sockets: **26 pruebas JUnit** en el servidor y **5 pruebas** en Flutter. Sin credenciales en el código. |

## Estructura del repositorio

El proyecto está en la carpeta `Reto05/reto05-chat-demo/` del repositorio de la asignatura ([Pichaque/pspudit](https://github.com/Pichaque/pspudit)).

```
app/         App Flutter (ver app/README.md)
  lib/       main, conexion, entrada, principal y chat
  assets/    logotipos que usa la app (1x, 2x, 3x)
  marca/     originales SVG del logo
  fonts/     Orbitron, Rajdhani y Share Tech Mono (licencia SIL OFL)
  android/ web/ windows/   plataformas (icono, nombre y permisos)
chat/        Servidor Java (Maven) + Dockerfile para Render
  src/main/java/es/udit/chat/   las 6 clases del servidor
  src/test/java/es/udit/chat/   las pruebas (ChatTest y ProtocoloTest)
  prueba-websocket.html         página para probar el servidor a mano desde el navegador
docs/        Diseño del chat (Sprint 1)
capturas/    Evidencias de funcionamiento y QR
```

## Ejecutar en local

**Servidor** (Java 17 y Maven):

```bash
cd chat
cp .env.example .env        # y pon tu MONGODB_URI (si la dejas vacía, guarda en memoria)
mvn test                    # 26 pruebas
mvn -q compile dependency:copy-dependencies -DincludeScope=runtime
java -cp "target/classes;target/dependency/*" es.udit.chat.ServidorWebSocket   # en Linux/Mac usa ":" en vez de ";"
```

**App** (Flutter):

```bash
cd app
flutter pub get
flutter test
flutter run --dart-define=SERVIDOR=ws://localhost:8080          # contra el servidor local
flutter build apk --release                                      # APK contra el servidor de Render
```

> En Windows, para compilar una app con plugins hay que activar el **Modo de desarrollador** (Configuración → Sistema → Para programadores).

## Seguridad

- **Contraseñas:** nunca se guardan. Se guarda una huella **PBKDF2-SHA256** (100 000 iteraciones, con sal aleatoria por cuenta). Tras **5 intentos fallidos** seguidos, el servidor bloquea esa conexión.
- **Sesiones:** la app guarda un **token** aleatorio, no la contraseña. En la base de datos solo se guarda su SHA-256, y «Cerrar sesión» lo invalida.
- **Privados:** solo entre contactos que han aceptado la solicitud. A los grupos solo entran sus miembros.
- **Archivos:**
  - Solo se aceptan **fotos (JPG, PNG, WEBP, GIF) y audio**. El servidor comprueba la **firma real** del archivo, no su nombre: un `.exe` renombrado a `.jpg` se rechaza.
  - Como mucho **2 MB por foto**, **1 MB por nota de voz** y **20 envíos cada 10 minutos**.
  - Solo puede descargar un archivo quien está en la conversación donde se envió.
  - Los archivos **caducan a los 60 días**: un índice TTL de MongoDB los borra solo y así no se llenan los 512 MB del plan gratuito.
- **Datos de conexión:** no hay contraseñas ni cadenas de conexión en el código ni en Git. `MONGODB_URI` se lee de una variable de entorno (en Render) o de `chat/.env`, que está en `.gitignore`.
- **Validación y cifrado:** el servidor valida todo lo que llega y no escribe el texto de los mensajes en los logs. En producción la conexión va cifrada con `wss://`.

## Limitaciones conocidas

- El plan gratuito de Render duerme el servidor tras un rato sin uso, así que la primera conexión tarda.
- Las fotos y notas de voz caducan a los 60 días. En su lugar aparece «FOTO CADUCADA» o «NOTA CADUCADA».
- No hay llamadas de voz en directo; necesitarían WebRTC y un servidor de apoyo.
