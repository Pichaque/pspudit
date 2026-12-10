package es.udit.chat;

import io.github.cdimascio.dotenv.Dotenv;
import java.net.InetSocketAddress;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import org.java_websocket.WebSocket;
import org.java_websocket.handshake.ClientHandshake;
import org.java_websocket.server.WebSocketServer;

/**
 * Transporte WebSocket: el MISMO chat que ServidorChat, pero por WebSocket.
 *
 * WebSocket va encima de TCP: empieza como una petición HTTP y deja la
 * conexión abierta. Los navegadores, los proxies y Render lo entienden.
 *
 * Diferencia con TCP: aquí NO creamos un hilo por cliente. La librería
 * gestiona sus propios hilos y nos avisa con onOpen, onMessage y onClose.
 * Protocolo, SesionCliente y GestorConversaciones no cambian ni una línea.
 */
public class ServidorWebSocket extends WebSocketServer {

    // UN solo gestor, COMPARTIDO por todas las conexiones.
    private final GestorConversaciones gestor;

    // Cada conexión WebSocket tiene su SesionCliente. Es concurrente porque
    // la librería puede abrir y cerrar conexiones desde hilos distintos.
    private final Map<WebSocket, SesionCliente> sesiones = new ConcurrentHashMap<>();

    public ServidorWebSocket(int puerto, GestorConversaciones gestor) {
        super(new InetSocketAddress(puerto));
        this.gestor = gestor;
        // Permite reiniciar el servidor enseguida sin esperar a que el
        // sistema operativo libere el puerto.
        setReuseAddr(true);
    }

    @Override
    public void onStart() {
        System.out.println("Servidor WebSocket escuchando en el puerto " + getPort());
    }

    @Override
    public void onOpen(WebSocket conexion, ClientHandshake handshake) {
        // "conexion::send" = "para escribirle a este cliente, usa send".
        // En TCP era this::escribir; la sesión no nota la diferencia.
        sesiones.put(conexion, new SesionCliente(gestor, conexion::send));
        System.out.println("Cliente conectado: " + conexion.getRemoteSocketAddress());
    }

    @Override
    public void onMessage(WebSocket conexion, String texto) {
        // Cada mensaje WebSocket es un evento del protocolo (no hace falta
        // separar por líneas como en TCP: WebSocket ya separa los mensajes).
        SesionCliente sesion = sesiones.get(conexion);
        if (sesion != null) {
            sesion.procesar(texto);
        }
    }

    @Override
    public void onClose(WebSocket conexion, int codigo, String motivo, boolean remoto) {
        // Igual que el finally de ManejadorConexion: lo sacamos de todo.
        SesionCliente sesion = sesiones.remove(conexion);
        if (sesion != null) {
            gestor.salirDeTodas(sesion);
        }
        System.out.println("Cliente desconectado");
    }

    @Override
    public void onError(WebSocket conexion, Exception e) {
        // conexion es null si el error es del propio servidor (p. ej. puerto ocupado).
        System.err.println("Error en WebSocket: " + e.getMessage());
    }

    public static void main(String[] args) {
        // ===== MONGO >>> Configuración desde el .env =====
        // Lee chat/.env si existe (en tu PC). Si no existe (en Render), no pasa
        // nada: dotenv también mira las variables de entorno del sistema.
        Dotenv config = Dotenv.configure().ignoreIfMissing().load();

        // Render decide el puerto y lo pone en la variable PORT. En tu PC: 8080.
        int puerto = Integer.parseInt(config.get("PORT", "8080"));

        // La cadena de conexión NUNCA está en el código: viene de MONGODB_URI.
        String uri = config.get("MONGODB_URI");
        RepositorioMensajes repositorio;
        if (uri == null || uri.isBlank()) {
            System.out.println("Sin MONGODB_URI: los mensajes se guardan solo en memoria");
            repositorio = new MemoriaRepositorioMensajes();
        } else {
            // Si la clave o la red están mal, se detiene aquí con un error claro.
            repositorio = new MongoRepositorioMensajes(uri);
            System.out.println("Conectado a MongoDB");
        }
        // ===== <<< MONGO =====

        // start() arranca los hilos de la librería y vuelve enseguida.
        new ServidorWebSocket(puerto, new GestorConversaciones(repositorio)).start();
    }
}
