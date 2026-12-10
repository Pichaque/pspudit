package es.udit.chat;

import java.util.List;

/**
 * Dónde se guardan los mensajes. Es una interfaz: el gestor sabe QUÉ puede
 * pedir (guardar y consultar), pero no DÓNDE se guardan.
 *
 * Hay dos implementaciones:
 *  - MemoriaRepositorioMensajes: una lista en memoria (pruebas y arranque sin Mongo).
 *  - MongoRepositorioMensajes: documentos en MongoDB Atlas.
 * Cambiar de base de datos no obliga a tocar el resto del servidor.
 */
public interface RepositorioMensajes {

    /** Guarda un mensaje. */
    void guardar(Mensaje mensaje);

    /** Devuelve los últimos "cantidad" mensajes de una conversación, del más antiguo al más nuevo. */
    List<Mensaje> ultimos(String conversacionId, int cantidad);
}
