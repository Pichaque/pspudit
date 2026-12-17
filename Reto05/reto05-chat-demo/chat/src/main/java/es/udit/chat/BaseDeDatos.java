package es.udit.chat;

import com.mongodb.ConnectionString;
import com.mongodb.MongoClientSettings;
import com.mongodb.client.MongoClients;
import com.mongodb.client.MongoCollection;
import com.mongodb.client.MongoDatabase;
import com.mongodb.client.model.Filters;
import com.mongodb.client.model.IndexOptions;
import com.mongodb.client.model.Indexes;
import com.mongodb.client.model.ReplaceOptions;
import com.mongodb.client.model.Sorts;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Date;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.TimeUnit;
import org.bson.Document;
import org.bson.types.Binary;

/**
 * Dónde se guarda todo. Dos modos:
 *
 *  - CON MongoDB (en Render): base de datos "udit_chat" en MongoDB Atlas, con
 *    una colección para cada cosa: mensajes, usuarios, solicitudes, grupos y archivos.
 *  - SIN MongoDB (pruebas, o si no hay MONGODB_URI): en listas y mapas en memoria.
 *    Se pierde al parar el servidor, pero el chat funciona igual.
 *
 * Cada método mira "mongo == null" para saber en qué modo está.
 * Solo la usa la clase Chat, y siempre desde métodos synchronized: por eso
 * aquí no hace falta preocuparse de los hilos.
 */
public class BaseDeDatos {

    /** Los archivos (fotos y audio) se borran solos a los 60 días: el plan gratuito tiene 512 MB. */
    public static final long DIAS_ARCHIVOS = 60;

    private final MongoDatabase mongo; // null = modo memoria

    // ----- Modo memoria -----
    private final List<Chat.Mensaje> mensajes = new ArrayList<>();
    private final Map<String, Chat.Cuenta> cuentas = new HashMap<>();
    private final Map<String, Chat.Solicitud> solicitudes = new HashMap<>();
    private final Map<String, Chat.Grupo> grupos = new HashMap<>();
    private final Map<String, Chat.Archivo> archivos = new HashMap<>();

    /** Modo memoria (pruebas). */
    public BaseDeDatos() {
        this.mongo = null;
    }

    /**
     * Modo MongoDB. La cadena de conexión viene de MONGODB_URI: NUNCA se escribe en el código.
     * Si la clave o la red están mal, el servidor se para aquí con un error claro.
     */
    public BaseDeDatos(String uri) {
        MongoClientSettings ajustes = MongoClientSettings.builder()
                .applyConnectionString(new ConnectionString(uri))
                // 30 s: en Render gratis (poca CPU) 5 s no bastaban para conectar.
                .applyToClusterSettings(c -> c.serverSelectionTimeout(30, TimeUnit.SECONDS))
                .build();
        this.mongo = MongoClients.create(ajustes).getDatabase("udit_chat");
        // Índice para pedir rápido "los mensajes de una conversación ordenados por fecha".
        coleccion("mensajes").createIndex(Indexes.ascending("conversacionId", "enviadoEn"));
        // Índice TTL ("time to live"): Mongo borra solo los archivos con más de DIAS_ARCHIVOS días.
        coleccion("archivos").createIndex(Indexes.ascending("fecha"),
                new IndexOptions().expireAfter(DIAS_ARCHIVOS, TimeUnit.DAYS));
    }

    private MongoCollection<Document> coleccion(String nombre) {
        return mongo.getCollection(nombre);
    }

    /** Guarda un documento: si ya existe uno con ese _id lo sustituye; si no, lo crea ("upsert"). */
    private void guardar(String coleccion, Document documento) {
        coleccion(coleccion).replaceOne(Filters.eq("_id", documento.get("_id")), documento,
                new ReplaceOptions().upsert(true));
    }

    // ===== MENSAJES =================================================================

    public void guardarMensaje(Chat.Mensaje m) {
        if (mongo == null) {
            mensajes.add(m);
            return;
        }
        Document d = new Document("_id", m.id())
                .append("conversacionId", m.conversacionId())
                .append("emisorId", m.emisorId())
                .append("texto", m.texto())
                .append("enviadoEn", Date.from(Instant.parse(m.enviadoEn()))); // Date: así Mongo ordena bien
        if (m.tipo() != null) { // solo los mensajes con foto o audio
            d.append("tipo", m.tipo()).append("archivoId", m.archivoId()).append("duracion", m.duracion());
        }
        coleccion("mensajes").insertOne(d);
    }

    /** Los últimos "cuantos" mensajes de una conversación, del más antiguo al más nuevo. */
    public List<Chat.Mensaje> ultimosMensajes(String conversacionId, int cuantos) {
        List<Chat.Mensaje> lista = new ArrayList<>();
        if (mongo == null) {
            for (Chat.Mensaje m : mensajes) {
                if (m.conversacionId().equals(conversacionId)) lista.add(m);
            }
            return new ArrayList<>(lista.subList(Math.max(0, lista.size() - cuantos), lista.size()));
        }
        // Los más nuevos primero (y solo "cuantos")...
        for (Document d : coleccion("mensajes").find(Filters.eq("conversacionId", conversacionId))
                .sort(Sorts.descending("enviadoEn")).limit(cuantos)) {
            lista.add(new Chat.Mensaje(d.getString("_id"), d.getString("conversacionId"), d.getString("emisorId"),
                    d.getString("texto"), d.getDate("enviadoEn").toInstant().toString(),
                    d.getString("tipo"), d.getString("archivoId"), d.getInteger("duracion")));
        }
        Collections.reverse(lista); // ...y les damos la vuelta: del más antiguo al más nuevo
        return lista;
    }

    // ===== CUENTAS ==================================================================
    // El _id es el mote en minúsculas: así "Lucia" y "lucia" no pueden ser dos cuentas.

    public void guardarCuenta(Chat.Cuenta c) {
        if (mongo == null) {
            cuentas.put(c.mote().toLowerCase(), c);
            return;
        }
        guardar("usuarios", new Document("_id", c.mote().toLowerCase())
                .append("mote", c.mote())
                .append("sal", c.sal())
                .append("huella", c.huella())
                .append("creada", c.creada())
                .append("tokens", c.tokens()));
    }

    public List<Chat.Cuenta> cuentas() {
        if (mongo == null) return new ArrayList<>(cuentas.values());
        List<Chat.Cuenta> lista = new ArrayList<>();
        for (Document d : coleccion("usuarios").find()) {
            lista.add(new Chat.Cuenta(d.getString("mote"), d.getString("sal"), d.getString("huella"),
                    d.getString("creada"), new ArrayList<>(d.getList("tokens", String.class))));
        }
        return lista;
    }

    // ===== SOLICITUDES DE MENSAJE ===================================================
    // Una por pareja; el _id es "Adrian|Lucia" (los dos motes en orden).

    public void guardarSolicitud(Chat.Solicitud s) {
        if (mongo == null) {
            solicitudes.put(s.clave(), s);
            return;
        }
        guardar("solicitudes", new Document("_id", s.clave())
                .append("de", s.de())
                .append("para", s.para())
                .append("estado", s.estado())
                .append("fecha", s.fecha()));
    }

    public void borrarSolicitud(String clave) {
        if (mongo == null) {
            solicitudes.remove(clave);
            return;
        }
        coleccion("solicitudes").deleteOne(Filters.eq("_id", clave));
    }

    public List<Chat.Solicitud> solicitudes() {
        if (mongo == null) return new ArrayList<>(solicitudes.values());
        List<Chat.Solicitud> lista = new ArrayList<>();
        for (Document d : coleccion("solicitudes").find()) {
            lista.add(new Chat.Solicitud(d.getString("de"), d.getString("para"),
                    d.getString("estado"), d.getString("fecha")));
        }
        return lista;
    }

    // ===== GRUPOS ===================================================================
    // Los miembros y canales se guardan como listas dentro del documento
    // (en MySQL harían falta otras tablas; en Mongo no).

    public void guardarGrupo(Chat.Grupo g) {
        if (mongo == null) {
            grupos.put(g.id(), g);
            return;
        }
        guardar("grupos", new Document("_id", g.id())
                .append("nombre", g.nombre())
                .append("creador", g.creador())
                .append("miembros", g.miembros())
                .append("canales", g.canales()));
    }

    public List<Chat.Grupo> grupos() {
        if (mongo == null) return new ArrayList<>(grupos.values());
        List<Chat.Grupo> lista = new ArrayList<>();
        for (Document d : coleccion("grupos").find()) {
            lista.add(new Chat.Grupo(d.getString("_id"), d.getString("nombre"), d.getString("creador"),
                    new ArrayList<>(d.getList("miembros", String.class)),
                    new ArrayList<>(d.getList("canales", String.class))));
        }
        return lista;
    }

    // ===== ARCHIVOS (fotos y notas de voz) ==========================================
    // Cada archivo es un documento con sus bytes dentro (Mongo admite hasta 16 MB
    // por documento y nosotros limitamos a 2 MB).

    public void guardarArchivo(Chat.Archivo a) {
        if (mongo == null) {
            archivos.put(a.id(), a);
            return;
        }
        coleccion("archivos").insertOne(new Document("_id", a.id())
                .append("conversacionId", a.conversacionId())
                .append("emisorId", a.emisorId())
                .append("tipo", a.tipo())
                .append("mime", a.mime())
                .append("datos", new Binary(a.datos()))
                .append("fecha", Date.from(Instant.parse(a.fecha())))); // Date: el índice TTL lo necesita
    }

    /** El archivo, o null si no existe o ya caducó. */
    public Chat.Archivo buscarArchivo(String id) {
        if (mongo == null) return archivos.get(id);
        Document d = coleccion("archivos").find(Filters.eq("_id", id)).first();
        if (d == null) return null;
        return new Chat.Archivo(d.getString("_id"), d.getString("conversacionId"), d.getString("emisorId"),
                d.getString("tipo"), d.getString("mime"), d.get("datos", Binary.class).getData(),
                d.getDate("fecha").toInstant().toString());
    }
}
