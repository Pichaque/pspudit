<p align="center">
  <img src="app/marca/logo-vertical-oscuro.svg" alt="Chateando" width="220">
</p>

<h1 align="center">Chateando</h1>
<p align="center">Chat en tiempo real · Proyecto Integrado 2.º DAM (UDIT) · PSP y AD</p>

App de mensajería instantánea hecha en **Flutter**, conectada por **WebSocket** a un servidor **Java** desplegado en **Render**, que guarda los mensajes en **MongoDB Atlas**.

## Enlaces de la entrega

| | Enlace |
|---|---|
| **Repositorio (código fuente)** | https://github.com/Pichaque/pspudit/tree/main/Reto05/reto05-chat-demo |
| **APK para Android** | https://chateando.onrender.com/Chateando.apk |
| **Página de descarga (con QR)** | https://chateando.onrender.com |
| **Demo web (probar sin instalar)** | https://chateando.onrender.com/web/ |
| **Servidor WebSocket** | `wss://pichaque-udit-chat.onrender.com` |

> El servidor está en el plan gratuito de Render: si nadie lo ha usado en un rato, **la primera conexión tarda cerca de un minuto** en despertar. Después funciona al instante.
>
> Para probar la conversación, abre la app en **dos dispositivos** (o en el móvil y en la demo web) con **nombres distintos**.

<p align="center"><img src="capturas/qr-chateando.png" alt="QR de descarga de Chateando" width="260"></p>

## Capturas (app funcionando contra el servidor real)

| Inicio | Conectados | Chat privado |
|:---:|:---:|:---:|
| <img src="capturas/1-inicio.jpg" width="230" alt="Pantalla de inicio"> | <img src="capturas/2-conectados.jpg" width="230" alt="Lista de usuarios conectados con mensajes sin leer"> | <img src="capturas/3-chat-privado.jpg" width="230" alt="Chat privado entre Adrian y Lucia"> |

En ordenador el contenido se centra y no se estira:

<img src="capturas/4-escritorio.jpg" width="640" alt="Chat en pantalla de ordenador">

## Qué hace la app

- **Entrar con un nombre** (sin contraseña; el login es una ampliación posible).
- **Chat general** con todos los conectados.
- **Lista de usuarios conectados** que se actualiza sola cuando alguien entra o sale.
- **Chats privados** entre dos personas: tocas a alguien de la lista y habláis solo vosotros.
- **Mensajes sin leer**: contador junto a cada conversación.
- **Historial**: al entrar en una conversación llegan los últimos 50 mensajes guardados en MongoDB.
- **Errores visibles**: si el servidor rechaza algo (texto vacío, más de 1000 caracteres…) se muestra el aviso.

## Arquitectura

```mermaid
flowchart LR
    A1["App Flutter<br/>(Android)"] -- "JSON por WebSocket (wss)" --> S
    A2["App Flutter<br/>(web)"] -- "JSON por WebSocket (wss)" --> S
    subgraph R ["Render (Docker)"]
        S["ServidorWebSocket"] --> SC["SesionCliente<br/>(una por conexión)"]
        SC --> G["GestorConversaciones"]
    end
    G --> M[("MongoDB Atlas<br/>udit_chat.mensajes")]
```

| Parte | Tecnología | Dónde |
|---|---|---|
| App | Flutter / Dart, `web_socket_channel` | `app/` |
| Servidor | Java 17, Maven, Java-WebSocket, Gson | `chat/` |
| Persistencia | MongoDB Atlas (driver síncrono 5.2.1) | `chat/.../MongoRepositorioMensajes.java` |
| Despliegue | Docker en Render (servidor) y Static Site (APK + web) | `chat/Dockerfile` |

### Protocolo (JSON)

| Evento | Sentido | Campos |
|---|---|---|
| `UNIRSE` | app → servidor | `conversacionId`, `usuarioId` |
| `ENVIAR` | app → servidor | `conversacionId`, `texto` |
| `HISTORIAL` | servidor → app | `conversacionId`, `mensajes[]` |
| `MENSAJE` | servidor → app | `mensaje` (`id`, `conversacionId`, `emisorId`, `texto`, `enviadoEn`) |
| `USUARIOS` | servidor → app | `usuarios[]` (conectados) |
| `ERROR` | servidor → app | `codigo`, `mensaje` |

El **servidor** pone el `id` (UUID), la fecha y el emisor: el cliente nunca los envía. Los chats privados usan un `conversacionId` fijo con los dos nombres en orden alfabético (`priv-Adrian-Lucia`), así los dos acaban en la misma conversación.

## Cómo se cumple cada punto evaluado

| Criterio | Cómo está resuelto |
|---|---|
| **Interfaz y navegación** | Tres pantallas con `Navigator`: nombre → conversaciones → chat. Identidad propia (logo SVG, tema oscuro, tipografía Nunito), `SafeArea` para no quedar bajo la barra de Android y diseño adaptable a móvil, tablet y ordenador. |
| **Conexión WebSocket** | Una sola conexión (`WebSocketChannel`) por sesión, en la clase `Conexion`; se abre al entrar y se cierra en `dispose`. La URL se elige al compilar con `--dart-define=SERVIDOR=...`. |
| **Envío y recepción** | `Conexion.enviar` manda `ENVIAR`; `Conexion.recibir` reparte cada evento con un `switch` (el mismo patrón que `SesionCliente` en el servidor). |
| **Gestión de estado** | `Conexion` extiende `ChangeNotifier` y guarda mensajes por conversación, usuarios conectados y no leídos; las pantallas se redibujan con `ListenableBuilder`. |
| **APK** | `flutter build apk --release` con permiso de Internet, icono adaptativo y nombre «Chateando». Descargable desde la página con QR. |
| **Organización y buenas prácticas** | Servidor con una responsabilidad por clase, protocolo aislado del transporte (TCP y WebSocket comparten `SesionCliente`), **20 pruebas JUnit** + prueba de widget en Flutter, sin credenciales en el código. |

## Estructura del repositorio

El proyecto está en la carpeta `Reto05/reto05-chat-demo/` del repositorio de la asignatura ([Pichaque/pspudit](https://github.com/Pichaque/pspudit)).

```
app/       App Flutter (código fuente de la entrega)
  lib/main.dart      Conexión, estado y las tres pantallas
  assets/marca/      Logotipos usados por la app (1x, 2x, 3x)
  marca/             Originales SVG del logo (color, monocromo, iconos)
  fonts/             Tipografía Nunito (licencia OFL)
  android/ web/ windows/   Plataformas (icono, nombre y favicon de Chateando)
chat/      Servidor Java (Maven) + Dockerfile para Render
docs/      Diseño del chat (Sprint 1)
capturas/  Evidencias de funcionamiento y QR
```

## Ejecutar en local

**Servidor** (Java 17 y Maven):

```bash
cd chat
cp .env.example .env        # y pon tu MONGODB_URI (si la dejas vacía, guarda en memoria)
mvn test                    # 20 pruebas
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

## Seguridad

- No hay contraseñas ni cadenas de conexión en el código ni en Git.
- `MONGODB_URI` se lee de una variable de entorno (en Render) o de `chat/.env`, que está en `.gitignore`.
- El servidor valida todo lo que llega (`FORMATO_INVALIDO`, `MENSAJE_INVALIDO`, `NO_PARTICIPANTE`) y no escribe el texto de los mensajes en los logs.
- Conexión cifrada `wss://` en producción.

## Limitaciones conocidas

- No hay login: si dos personas usan el mismo nombre, se mezclan sus conversaciones privadas.
- El plan gratuito de Render duerme el servidor tras un rato sin uso.
