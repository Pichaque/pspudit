package es.udit.chat;

import com.mongodb.ConnectionString;
import com.mongodb.MongoClientSettings;
import com.mongodb.client.MongoClient;
import com.mongodb.client.MongoClients;
import com.mongodb.client.MongoCollection;
import com.mongodb.client.model.Filters;
import com.mongodb.client.model.Indexes;
import com.mongodb.client.model.Sorts;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Date;
import java.util.List;
import java.util.concurrent.TimeUnit;
import org.bson.Document;

/**
 * Repositorio en MongoDB: cada mensaje es un DOCUMENTO de la colección
 * "mensajes" de la base de datos "udit_chat".
 *
 * MySQL: tablas y filas con esquema fijo.
 * MongoDB: colecciones y documentos parecidos a JSON, sin esquema fijo.
 * Por eso el Mensaje se guarda casi tal cual.
 */
public class MongoRepositorioMensajes implements RepositorioMensajes {

    private final MongoCollection<Document> coleccion;

    /**
     * @param uri la cadena de conexión. Se lee de MONGODB_URI (.env o variable
     *            de entorno): NUNCA se escribe en el código.
     */
    public MongoRepositorioMensajes(String uri) {
        MongoClientSettings ajustes = MongoClientSettings.builder()
                .applyConnectionString(new ConnectionString(uri))
                // 30 s y no 5: en Render (plan gratuito, poca CPU) 5 s no bastaban.
                .applyToClusterSettings(c -> c.serverSelectionTimeout(30, TimeUnit.SECONDS))
                .build();
        MongoClient cliente = MongoClients.create(ajustes);
        this.coleccion = cliente.getDatabase("udit_chat").getCollection("mensajes");

        // El índice acelera "mensajes de una conversación ordenados por fecha".
        // Además OBLIGA a conectar al arrancar: si la clave o la red están mal,
        // el servidor se detiene aquí con un error claro (y no más tarde).
        coleccion.createIndex(Indexes.ascending("conversacionId", "enviadoEn"));
    }

    @Override
    public void guardar(Mensaje m) {
        Document documento = new Document("_id", m.id()) // el id del mensaje es la clave
                .append("conversacionId", m.conversacionId())
                .append("emisorId", m.emisorId())
                .append("texto", m.texto())
                // Fecha de Mongo (Date), no texto: así se puede ordenar bien.
                .append("enviadoEn", Date.from(Instant.parse(m.enviadoEn())));
        coleccion.insertOne(documento);
    }

    @Override
    public List<Mensaje> ultimos(String conversacionId, int cantidad) {
        List<Mensaje> resultado = new ArrayList<>();
        // Los más NUEVOS primero y solo "cantidad"...
        for (Document d : coleccion.find(Filters.eq("conversacionId", conversacionId))
                .sort(Sorts.descending("enviadoEn"))
                .limit(cantidad)) {
            resultado.add(new Mensaje(
                    d.getString("_id"),
                    d.getString("conversacionId"),
                    d.getString("emisorId"),
                    d.getString("texto"),
                    d.getDate("enviadoEn").toInstant().toString()));
        }
        // ...y les damos la vuelta para mostrarlos del más antiguo al más nuevo.
        Collections.reverse(resultado);
        return resultado;
    }
}
