package es.udit.chat;

import java.time.Instant;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeSet;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Guarda quién está en cada conversación y reparte los mensajes.
 *
 * ES UN OBJETO COMPARTIDO: lo usan a la vez todos los hilos del servidor
 * (uno por cliente). Por eso usa estructuras seguras para varios hilos.
 */
public class GestorConversaciones {

    // conversacionId -> conjunto de clientes unidos a ella.
    // ConcurrentHashMap permite que varios hilos lean y modifiquen el mapa
    // a la vez sin corromperlo (con un HashMap normal NO sería seguro).
    private final Map<String, Set<CanalCliente>> conversaciones = new ConcurrentHashMap<>();

    // ===== MONGO >>> =====
    // Antes había un contador AtomicLong para los id. Con persistencia ya no
    // vale: al reiniciar el servidor volvería a 1 y repetiría ids que ya
    // están guardados. Ahora cada id es un UUID (único aunque se reinicie).

    /** Cuántos mensajes antiguos se envían al unirse a una conversación. */
    public static final int TAMANO_HISTORIAL = 50;

    // Dónde se guardan los mensajes (memoria o Mongo). El gestor no lo sabe.
    private final RepositorioMensajes repositorio;

    /** Sin repositorio: guarda en memoria (pruebas y servidor TCP). */
    public GestorConversaciones() {
        this(new MemoriaRepositorioMensajes());
    }

    public GestorConversaciones(RepositorioMensajes repositorio) {
        this.repositorio = repositorio;
    }

    /** Los últimos mensajes de una conversación, para el evento HISTORIAL. */
    public List<Mensaje> historial(String conversacionId) {
        try {
            return repositorio.ultimos(conversacionId, TAMANO_HISTORIAL);
        } catch (RuntimeException e) {
            // Si la base de datos falla, el chat sigue: solo sin historial.
            System.err.println("No se pudo leer el historial: " + e.getMessage());
            return List.of();
        }
    }
    // ===== <<< MONGO =====

    /** Añade un cliente a una conversación (la crea si no existía). */
    public void unir(String conversacionId, CanalCliente canal) {
        conversaciones
                // computeIfAbsent es atómico: si dos hilos crean la misma
                // conversación a la vez, solo se crea un conjunto.
                .computeIfAbsent(conversacionId, id -> ConcurrentHashMap.newKeySet())
                .add(canal);
    }

    /** Saca a un cliente de una conversación. */
    public void salir(String conversacionId, CanalCliente canal) {
        Set<CanalCliente> unidos = conversaciones.get(conversacionId);
        if (unidos != null) {
            unidos.remove(canal);
        }
    }

    /** Saca a un cliente de TODAS las conversaciones (cuando se desconecta). */
    public void salirDeTodas(CanalCliente canal) {
        for (Set<CanalCliente> unidos : conversaciones.values()) {
            unidos.remove(canal);
        }
        // ===== RETO: si estaba en la lista de conectados, avisamos a los demás =====
        if (nombres.remove(canal) != null) {
            difundirUsuarios();
        }
    }

    // ===== RETO: lista de usuarios conectados =====
    // Cliente -> nombre con el que se unió. Es concurrente por lo mismo que el
    // mapa de conversaciones: lo tocan los hilos de todos los clientes.
    private final Map<CanalCliente, String> nombres = new ConcurrentHashMap<>();

    /**
     * Apunta el nombre de un cliente. Si es nuevo (o ha cambiado de nombre),
     * envía a TODOS la lista actualizada de usuarios conectados.
     */
    public void registrarUsuario(CanalCliente canal, String nombre) {
        String anterior = nombres.put(canal, nombre);
        if (!nombre.equals(anterior)) { // solo si cambia algo: evita avisos repetidos
            difundirUsuarios();
        }
    }

    /** Nombres de los usuarios conectados, sin repetir y en orden alfabético. */
    public List<String> usuariosConectados() {
        return new TreeSet<>(nombres.values()).stream().toList();
    }

    /** Envía el evento USUARIOS a todos los conectados. */
    private void difundirUsuarios() {
        String json = Protocolo.usuariosJson(usuariosConectados());
        for (CanalCliente canal : nombres.keySet()) {
            try {
                canal.enviar(json);
            } catch (RuntimeException e) {
                System.err.println("No se pudo enviar la lista de usuarios: " + e.getMessage());
            }
        }
    }

    /** ¿Está este cliente en la conversación? Sirve para el error NO_PARTICIPANTE. */
    public boolean estaUnido(String conversacionId, CanalCliente canal) {
        Set<CanalCliente> unidos = conversaciones.get(conversacionId);
        return unidos != null && unidos.contains(canal);
    }

    /**
     * Crea el mensaje y lo reparte a todos los unidos a la conversación.
     * El SERVIDOR pone el id y la fecha, no el cliente (ver docs/diseno-chat.md).
     * Devuelve el mensaje creado.
     *
     * LIMITACIÓN CONOCIDA: si dos hilos publican a la vez, dos clientes
     * podrían recibir los mensajes en distinto orden. Es un buen reto de
     * clase: ¿cómo se arregla? (pista: la palabra clave synchronized).
     */
    public Mensaje publicar(String conversacionId, String emisorId, String texto) {
        Mensaje mensaje = new Mensaje(
                "msg-" + UUID.randomUUID(), // ===== MONGO: UUID en vez de contador =====
                conversacionId,
                emisorId,
                texto,
                Instant.now().toString()); // fecha UTC en formato ISO 8601

        // ===== MONGO >>> Guardar antes de repartir =====
        try {
            repositorio.guardar(mensaje);
        } catch (RuntimeException e) {
            // Si Mongo falla al guardar, el chat en tiempo real sigue funcionando.
            System.err.println("No se pudo guardar el mensaje: " + e.getMessage());
        }
        // ===== <<< MONGO =====

        // Convertimos a JSON UNA sola vez y se lo mandamos a todos.
        String json = Protocolo.mensajeJson(mensaje);

        Set<CanalCliente> unidos = conversaciones.get(conversacionId);
        if (unidos != null) {
            // Recorrer un conjunto concurrente es seguro aunque otro hilo
            // entre o salga mientras tanto.
            for (CanalCliente canal : unidos) {
                try {
                    canal.enviar(json);
                } catch (RuntimeException e) {
                    // Si un cliente falla, los demás deben recibirlo igual.
                    System.err.println("No se pudo enviar a un cliente: " + e.getMessage());
                }
            }
        }
        return mensaje;
    }
}