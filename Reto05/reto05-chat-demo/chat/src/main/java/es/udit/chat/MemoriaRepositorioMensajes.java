package es.udit.chat;

import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CopyOnWriteArrayList;

/**
 * Repositorio en memoria: los mensajes se pierden al parar el servidor.
 * Sirve para las pruebas y para arrancar sin MongoDB.
 */
public class MemoriaRepositorioMensajes implements RepositorioMensajes {

    // Lista segura para varios hilos: varios clientes guardan a la vez.
    // Se añade siempre al final, así queda ordenada por llegada.
    private final List<Mensaje> mensajes = new CopyOnWriteArrayList<>();

    @Override
    public void guardar(Mensaje mensaje) {
        mensajes.add(mensaje);
    }

    @Override
    public List<Mensaje> ultimos(String conversacionId, int cantidad) {
        List<Mensaje> deLaConversacion = new ArrayList<>();
        for (Mensaje m : mensajes) {
            if (m.conversacionId().equals(conversacionId)) {
                deLaConversacion.add(m);
            }
        }
        // Nos quedamos solo con los últimos "cantidad".
        int desde = Math.max(0, deLaConversacion.size() - cantidad);
        return new ArrayList<>(deLaConversacion.subList(desde, deLaConversacion.size()));
    }
}
