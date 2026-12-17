package es.udit.chat;

import io.github.cdimascio.dotenv.Dotenv;
import java.net.InetSocketAddress;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import org.java_websocket.WebSocket;
import org.java_websocket.handshake.ClientHandshake;
import org.java_websocket.server.WebSocketServer;

/**
 * El servidor: arranca, acepta conexiones WebSocket y le pasa cada mensaje
 * a la SesionCliente de esa conexión.
 *
 * WebSocket va encima de TCP: empieza como una petición HTTP y deja la
 * conexión abierta para hablar en los dos sentidos. La librería gestiona sus
 * propios hilos y nos avisa con onOpen, onMessage y onClose.
 */
public class ServidorWebSocket extends WebSocketServer {

    private final Chat chat; // UNO solo, compartido por todas las conexiones

    // Cada conexión tiene su sesión. Es concurrente porque la librería abre y
    // cierra conexiones desde hilos distintos.
    private final Map<WebSocket, SesionCliente> sesiones = new ConcurrentHashMap<>();

    public ServidorWebSocket(int puerto, Chat chat) {
        super(new InetSocketAddress(puerto));
        this.chat = chat;
        setReuseAddr(true); // poder reiniciar enseguida sin esperar a que se libere el puerto
    }

    @Override
    public void onStart() {
        System.out.println("Servidor WebSocket escuchando en el puerto " + getPort());
    }

    @Override
    public void onOpen(WebSocket conexion, ClientHandshake handshake) {
        // "conexion::send" = "para escribirle a este cliente, usa send".
        sesiones.put(conexion, new SesionCliente(chat, conexion::send));
    }

    @Override
    public void onMessage(WebSocket conexion, String texto) {
        SesionCliente sesion = sesiones.get(conexion);
        if (sesion != null) sesion.procesar(texto);
    }

    @Override
    public void onClose(WebSocket conexion, int codigo, String motivo, boolean remoto) {
        SesionCliente sesion = sesiones.remove(conexion);
        if (sesion != null) chat.desconectar(sesion);
    }

    @Override
    public void onError(WebSocket conexion, Exception e) {
        System.err.println("Error en WebSocket: " + e.getMessage());
    }

    public static void main(String[] args) {
        // Lee chat/.env si existe (en tu PC). En Render no existe y se usan sus variables de entorno.
        Dotenv config = Dotenv.configure().ignoreIfMissing().load();
        int puerto = Integer.parseInt(config.get("PORT", "8080")); // Render decide el puerto
        String uri = config.get("MONGODB_URI");                    // NUNCA en el código

        BaseDeDatos bd;
        if (uri == null || uri.isBlank()) {
            System.out.println("Sin MONGODB_URI: todo se guarda en memoria");
            bd = new BaseDeDatos();
        } else {
            bd = new BaseDeDatos(uri);
            System.out.println("Conectado a MongoDB");
        }
        new ServidorWebSocket(puerto, new Chat(bd)).start(); // start() arranca los hilos y vuelve enseguida
    }
}
