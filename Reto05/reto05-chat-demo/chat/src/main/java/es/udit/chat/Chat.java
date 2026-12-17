package es.udit.chat;

import es.udit.chat.Protocolo.ErrorChat;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeSet;
import java.util.UUID;

/**
 * El estado de TODO el chat: quién está conectado, en qué conversaciones,
 * las cuentas, las solicitudes de mensaje y los grupos.
 *
 * Hay UN solo objeto Chat y lo usan a la vez los hilos de todos los clientes.
 * Para que no se pisen, TODOS sus métodos públicos son "synchronized": solo un
 * hilo puede estar dentro a la vez. Es la forma más sencilla de hacerlo seguro.
 *
 * Tipos de conversación (el id dice de qué tipo es):
 *   con-general          la sala pública
 *   priv-Adrian-Lucia    privado entre dos (motes en orden alfabético)
 *   g-k3x9qa-general     canal "general" del grupo "k3x9qa"
 */
public class Chat {

    // ===== Los datos (records: solo guardan valores) ================================

    /** Un mensaje. tipo, archivoId y duracion solo los llevan las fotos y notas de voz. */
    public record Mensaje(String id, String conversacionId, String emisorId, String texto, String enviadoEn,
                          String tipo, String archivoId, Integer duracion) { }

    /** Una foto o nota de voz. Se guarda aparte del mensaje para que el historial pese poco. */
    public record Archivo(String id, String conversacionId, String emisorId, String tipo, String mime,
                          byte[] datos, String fecha) { }

    /** Una cuenta. tokens = SHA-256 de cada sesión abierta (una por dispositivo). */
    public record Cuenta(String mote, String sal, String huella, String creada, List<String> tokens) { }

    /** "de" quiere hablar por privado con "para". estado: "pendiente" o "aceptada". */
    public record Solicitud(String de, String para, String estado, String fecha) {
        /** Clave de la pareja, igual la mande quien la mande: "Adrian|Lucia". */
        static String clave(String a, String b) {
            return a.compareTo(b) < 0 ? a + "|" + b : b + "|" + a;
        }

        String clave() {
            return clave(de, para);
        }

        boolean aceptada() {
            return "aceptada".equals(estado);
        }
    }

    /** Un grupo, como un "servidor" de Discord. Las listas cambian al invitar o crear canales. */
    public record Grupo(String id, String nombre, String creador, List<String> miembros, List<String> canales) {
        String conversacion(String canal) {
            return "g-" + id + "-" + canal;
        }
    }

    // ===== Límites ===================================================================
    public static final int TAMANO_HISTORIAL = 50;  // mensajes que llegan al entrar en una conversación
    public static final int MAX_TEXTO = 1000;
    public static final int MIN_CONTRASENA = 6;
    public static final int MAX_SESIONES = 10;      // dispositivos a la vez por cuenta

    // ===== El estado =================================================================
    private final BaseDeDatos bd;
    private final Map<String, Set<SesionCliente>> conversaciones = new HashMap<>(); // conversación -> quién la escucha
    private final Map<SesionCliente, String> conectados = new HashMap<>();        // conexión -> mote
    private final Map<String, Cuenta> cuentas = new HashMap<>();                  // mote en minúsculas -> cuenta
    private final Map<String, Solicitud> solicitudes = new HashMap<>();           // "a|b" -> solicitud
    private final Map<String, Grupo> grupos = new LinkedHashMap<>();              // id -> grupo

    /** Al arrancar, carga lo guardado (cuentas, solicitudes y grupos). Los mensajes se leen cuando hacen falta. */
    public Chat(BaseDeDatos bd) {
        this.bd = bd;
        for (Cuenta c : bd.cuentas()) cuentas.put(c.mote().toLowerCase(), c);
        for (Solicitud s : bd.solicitudes()) solicitudes.put(s.clave(), s);
        for (Grupo g : bd.grupos()) grupos.put(g.id(), g);
    }

    /** Hace algo en la base de datos sin tumbar el chat si falla (el chat sigue en memoria). */
    private void guardar(Runnable accion) {
        try {
            accion.run();
        } catch (RuntimeException e) {
            System.err.println("No se pudo guardar en la base de datos: " + e.getMessage());
        }
    }

    // =================================================================================
    // CUENTAS: mote + contraseña
    // =================================================================================

    /** Crea una cuenta y devuelve el token de su primera sesión. */
    public synchronized String registrar(String mote, String contrasena) throws ErrorChat {
        mote = mote == null ? "" : mote.trim();
        // Letras, números, punto y guion bajo. SIN guion "-": los privados son priv-<a>-<b>.
        if (!mote.matches("[\\p{L}0-9._]{3,20}")) {
            throw new ErrorChat(Protocolo.NOMBRE_INVALIDO,
                    "El mote debe tener de 3 a 20 letras, números, puntos o guiones bajos (sin espacios)");
        }
        if (contrasena == null || contrasena.length() < MIN_CONTRASENA || contrasena.length() > 64) {
            throw new ErrorChat(Protocolo.CONTRASENA_INVALIDA, "La contraseña debe tener entre 6 y 64 caracteres");
        }
        if (cuentas.containsKey(mote.toLowerCase())) {
            throw new ErrorChat(Protocolo.MOTE_OCUPADO, "Ese mote ya está cogido");
        }
        String sal = Seguridad.aleatorio(16);
        Cuenta cuenta = new Cuenta(mote, sal, Seguridad.huella(contrasena, sal), Instant.now().toString(), new ArrayList<>());
        cuentas.put(mote.toLowerCase(), cuenta);
        return nuevaSesion(cuenta);
    }

    /** Entra con mote y contraseña. Mismo error si falla el mote o la contraseña: no damos pistas. */
    public synchronized String entrar(String mote, String contrasena) throws ErrorChat {
        Cuenta cuenta = cuenta(mote);
        if (cuenta == null || contrasena == null
                || !Seguridad.contrasenaCorrecta(contrasena, cuenta.sal(), cuenta.huella())) {
            throw new ErrorChat(Protocolo.CREDENCIALES_INVALIDAS, "Mote o contraseña incorrectos");
        }
        return nuevaSesion(cuenta);
    }

    /** Entra con el token que la app guardó la última vez (sin escribir la contraseña). */
    public synchronized void entrarConToken(String mote, String token) throws ErrorChat {
        Cuenta cuenta = cuenta(mote);
        if (cuenta == null || !cuenta.tokens().contains(Seguridad.sha256(token))) {
            throw new ErrorChat(Protocolo.SESION_CADUCADA, "La sesión ha caducado: vuelve a entrar");
        }
    }

    /** Cierra la sesión de un dispositivo: su token deja de valer. */
    public synchronized void cerrarSesion(String mote, String token) {
        Cuenta cuenta = cuenta(mote);
        if (cuenta != null && cuenta.tokens().remove(Seguridad.sha256(token))) {
            guardar(() -> bd.guardarCuenta(cuenta));
        }
    }

    /** El mote tal y como se registró ("lucia" -> "Lucia"), o null si no existe. */
    public synchronized String moteReal(String mote) {
        Cuenta cuenta = cuenta(mote);
        return cuenta == null ? null : cuenta.mote();
    }

    private Cuenta cuenta(String mote) {
        return mote == null ? null : cuentas.get(mote.trim().toLowerCase());
    }

    /** Crea un token aleatorio, guarda su SHA-256 en la cuenta y lo devuelve. */
    private String nuevaSesion(Cuenta cuenta) {
        String token = Seguridad.aleatorio(32);
        cuenta.tokens().add(Seguridad.sha256(token));
        if (cuenta.tokens().size() > MAX_SESIONES) cuenta.tokens().remove(0); // se cierra la más antigua
        guardar(() -> bd.guardarCuenta(cuenta));
        return token;
    }

    // =================================================================================
    // CONECTADOS
    // =================================================================================

    /** Alguien ha iniciado sesión: aparece "en línea" para todos. */
    public synchronized void conectar(SesionCliente sesion, String mote) {
        conectados.put(sesion, mote);
        avisarConectados();
    }

    /** Se ha cerrado una conexión: la sacamos de todo. */
    public synchronized void desconectar(SesionCliente sesion) {
        for (Set<SesionCliente> oyentes : conversaciones.values()) oyentes.remove(sesion);
        if (conectados.remove(sesion) != null) avisarConectados();
    }

    /** Motes conectados, sin repetir y en orden alfabético. */
    public synchronized List<String> conectados() {
        return new ArrayList<>(new TreeSet<>(conectados.values()));
    }

    /** Envía el evento USUARIOS a todos los conectados. */
    private void avisarConectados() {
        String json = Protocolo.crear(Protocolo.USUARIOS, "usuarios", conectados());
        for (SesionCliente s : conectados.keySet()) s.enviar(json);
    }

    /** Envía algo a todas las conexiones de un usuario (puede tener el móvil y el ordenador). */
    private void enviarA(String mote, String json) {
        for (Map.Entry<SesionCliente, String> c : conectados.entrySet()) {
            if (c.getValue().equals(mote)) c.getKey().enviar(json);
        }
    }

    // =================================================================================
    // CONVERSACIONES Y MENSAJES
    // =================================================================================

    /** ¿Puede este usuario entrar en esta conversación? */
    public synchronized boolean puedeEntrar(String conversacion, String mote) {
        if (conversacion.equals("con-general")) return true;
        if (conversacion.startsWith("priv-")) {
            // priv-A-B: tienes que ser A o B, y la solicitud tiene que estar aceptada.
            String resto = conversacion.substring(5);
            String otro = resto.startsWith(mote + "-") ? resto.substring(mote.length() + 1)
                    : resto.endsWith("-" + mote) ? resto.substring(0, resto.length() - mote.length() - 1) : null;
            return otro != null && sonContactos(mote, otro);
        }
        if (conversacion.startsWith("g-")) {
            // g-<grupo>-<canal>: tienes que ser miembro, y el canal tiene que existir.
            int guion = conversacion.indexOf('-', 2);
            Grupo g = guion < 0 ? null : grupos.get(conversacion.substring(2, guion));
            return g != null && g.miembros().contains(mote) && g.canales().contains(conversacion.substring(guion + 1));
        }
        return false;
    }

    /** Empieza a escuchar una conversación y devuelve sus últimos mensajes. */
    public synchronized List<Mensaje> unir(String conversacion, SesionCliente sesion) {
        conversaciones.computeIfAbsent(conversacion, id -> new HashSet<>()).add(sesion);
        try {
            return bd.ultimosMensajes(conversacion, TAMANO_HISTORIAL);
        } catch (RuntimeException e) {
            System.err.println("No se pudo leer el historial: " + e.getMessage());
            return List.of(); // sin base de datos, el chat sigue: solo sin historial
        }
    }

    public synchronized boolean estaUnido(String conversacion, SesionCliente sesion) {
        return conversaciones.getOrDefault(conversacion, Set.of()).contains(sesion);
    }

    /** Publica un texto. El id, la fecha y el emisor los pone el SERVIDOR, no la app. */
    public synchronized void publicar(String conversacion, String emisor, String texto) throws ErrorChat {
        if (texto == null || texto.isBlank() || texto.length() > MAX_TEXTO) {
            throw new ErrorChat(Protocolo.MENSAJE_INVALIDO, "El texto debe tener entre 1 y " + MAX_TEXTO + " caracteres");
        }
        repartir(new Mensaje("msg-" + UUID.randomUUID(), conversacion, emisor, texto, Instant.now().toString(),
                null, null, null));
    }

    /**
     * Guarda una foto o nota de voz y publica un mensaje que la señala. El texto
     * ("📷 Foto", "🎤 Nota de voz (0:12)") es lo que se ve en sitios que no muestran el archivo.
     */
    public synchronized void publicarArchivo(String conversacion, String emisor, String tipo, String mime,
                                             byte[] datos, Integer segundos) throws ErrorChat {
        String archivoId = "arc-" + UUID.randomUUID();
        String ahora = Instant.now().toString();
        try {
            bd.guardarArchivo(new Archivo(archivoId, conversacion, emisor, tipo, mime, datos, ahora));
        } catch (RuntimeException e) {
            throw new ErrorChat(Protocolo.ARCHIVO_INVALIDO, "No se pudo guardar el archivo, prueba otra vez");
        }
        boolean foto = "imagen".equals(tipo);
        String texto = foto ? "📷 Foto"
                : "🎤 Nota de voz" + (segundos == null ? "" : String.format(" (%d:%02d)", segundos / 60, segundos % 60));
        repartir(new Mensaje("msg-" + UUID.randomUUID(), conversacion, emisor, texto, ahora,
                tipo, archivoId, foto ? null : segundos));
    }

    /** Guarda el mensaje y se lo envía a todos los que escuchan su conversación. */
    private void repartir(Mensaje m) {
        guardar(() -> bd.guardarMensaje(m));
        String json = Protocolo.crear(Protocolo.MENSAJE, "mensaje", m);
        for (SesionCliente s : conversaciones.getOrDefault(m.conversacionId(), Set.of())) s.enviar(json);
    }

    /** El archivo, o null si ya no existe. */
    public synchronized Archivo archivo(String id) {
        try {
            return bd.buscarArchivo(id);
        } catch (RuntimeException e) {
            System.err.println("No se pudo leer el archivo: " + e.getMessage());
            return null;
        }
    }

    // =================================================================================
    // SOLICITUDES DE MENSAJE (para poder hablar por privado)
    // =================================================================================

    /** "de" pide hablar con "para". Si "para" ya se lo había pedido a "de", quedan aceptadas. */
    public synchronized void solicitar(String de, String para) throws ErrorChat {
        String destino = moteReal(para);
        if (destino == null) throw new ErrorChat(Protocolo.USUARIO_NO_EXISTE, "No existe nadie con el mote " + para);
        if (destino.equals(de)) throw new ErrorChat(Protocolo.NOMBRE_INVALIDO, "No puedes mandarte una solicitud a ti");
        Solicitud actual = solicitudes.get(Solicitud.clave(de, destino));
        if (actual != null && (actual.aceptada() || actual.de().equals(de))) return; // ya está hecho
        String estado = actual == null ? "pendiente" : "aceptada"; // la otra persona ya la había pedido
        cambiarSolicitud(new Solicitud(de, destino, estado, Instant.now().toString()));
    }

    /** "quien" acepta o rechaza la solicitud que le mandó "de". */
    public synchronized void responder(String quien, String de, boolean aceptar) throws ErrorChat {
        String origen = moteReal(de);
        Solicitud s = origen == null ? null : solicitudes.get(Solicitud.clave(quien, origen));
        if (s == null || s.aceptada() || !s.para().equals(quien)) {
            throw new ErrorChat(Protocolo.SOLICITUD_NO_EXISTE, "No tienes ninguna solicitud de " + de);
        }
        if (aceptar) {
            cambiarSolicitud(new Solicitud(s.de(), s.para(), "aceptada", Instant.now().toString()));
        } else { // rechazar: se borra, y más adelante se podría volver a pedir
            solicitudes.remove(s.clave());
            guardar(() -> bd.borrarSolicitud(s.clave()));
            avisarContactos(s.de());
            avisarContactos(s.para());
        }
    }

    private void cambiarSolicitud(Solicitud s) {
        solicitudes.put(s.clave(), s);
        guardar(() -> bd.guardarSolicitud(s));
        avisarContactos(s.de()); // a los dos les llega su lista actualizada
        avisarContactos(s.para());
    }

    public synchronized boolean sonContactos(String a, String b) {
        Solicitud s = solicitudes.get(Solicitud.clave(a, b));
        return s != null && s.aceptada();
    }

    /** Envía a un usuario el evento CONTACTOS: contactos aceptados, solicitudes recibidas y enviadas. */
    public synchronized void avisarContactos(String mote) {
        List<String> contactos = new ArrayList<>();
        List<String> recibidas = new ArrayList<>();
        List<String> enviadas = new ArrayList<>();
        for (Solicitud s : solicitudes.values()) {
            if (s.aceptada() && s.de().equals(mote)) contactos.add(s.para());
            else if (s.aceptada() && s.para().equals(mote)) contactos.add(s.de());
            else if (s.para().equals(mote)) recibidas.add(s.de());
            else if (s.de().equals(mote)) enviadas.add(s.para());
        }
        for (List<String> lista : List.of(contactos, recibidas, enviadas)) lista.sort(String.CASE_INSENSITIVE_ORDER);
        enviarA(mote, Protocolo.crear(Protocolo.CONTACTOS,
                "contactos", contactos, "recibidas", recibidas, "enviadas", enviadas));
    }

    // =================================================================================
    // GRUPOS (como los servidores de Discord)
    // =================================================================================

    /** Crea un grupo con el canal "general". Quien lo crea es el primer miembro. */
    public synchronized void crearGrupo(String nombre, String creador) throws ErrorChat {
        nombre = nombre == null ? "" : nombre.trim();
        if (nombre.isEmpty() || nombre.length() > 30) {
            throw new ErrorChat(Protocolo.NOMBRE_INVALIDO, "El nombre del grupo debe tener entre 1 y 30 caracteres");
        }
        String id = UUID.randomUUID().toString().substring(0, 6); // id corto, p. ej. "3f9a1c"
        Grupo g = new Grupo(id, nombre, creador, new ArrayList<>(List.of(creador)), new ArrayList<>(List.of("general")));
        grupos.put(id, g);
        cambiarGrupo(g);
    }

    /** Mete a alguien en un grupo. Solo puede hacerlo un miembro, y solo a cuentas que existen. */
    public synchronized void invitar(String grupoId, String quien, String invitado) throws ErrorChat {
        Grupo g = grupoDe(grupoId, quien);
        String mote = moteReal(invitado);
        if (mote == null) throw new ErrorChat(Protocolo.USUARIO_NO_EXISTE, "No existe nadie con el mote " + invitado);
        if (!g.miembros().contains(mote)) g.miembros().add(mote);
        cambiarGrupo(g);
    }

    /** Crea un canal: "Deberes PSP" -> "deberes-psp" (como en Discord). Máximo 20 por grupo. */
    public synchronized void crearCanal(String grupoId, String quien, String nombre) throws ErrorChat {
        Grupo g = grupoDe(grupoId, quien);
        String canal = nombre == null ? "" : nombre.trim().toLowerCase()
                .replaceAll("\\s+", "-").replaceAll("[^a-z0-9ñáéíóúü-]", "").replaceAll("-+", "-");
        if (canal.isEmpty() || canal.length() > 24 || g.canales().size() >= 20) {
            throw new ErrorChat(Protocolo.NOMBRE_INVALIDO,
                    "El canal debe tener de 1 a 24 letras, números o guiones (máximo 20 canales)");
        }
        if (!g.canales().contains(canal)) g.canales().add(canal);
        cambiarGrupo(g);
    }

    /** El grupo, comprobando que existe y que "quien" es miembro. */
    private Grupo grupoDe(String grupoId, String quien) throws ErrorChat {
        Grupo g = grupoId == null ? null : grupos.get(grupoId);
        if (g == null) throw new ErrorChat(Protocolo.GRUPO_NO_EXISTE, "El grupo no existe");
        if (!g.miembros().contains(quien)) throw new ErrorChat(Protocolo.NO_PARTICIPANTE, "No perteneces a este grupo");
        return g;
    }

    /** Guarda el grupo y manda a cada miembro su lista de grupos actualizada. */
    private void cambiarGrupo(Grupo g) {
        guardar(() -> bd.guardarGrupo(g));
        for (String miembro : g.miembros()) avisarGrupos(miembro);
    }

    /** Envía a un usuario el evento GRUPOS con sus grupos, ordenados por nombre. */
    public synchronized void avisarGrupos(String mote) {
        List<Grupo> suyos = new ArrayList<>();
        for (Grupo g : grupos.values()) {
            if (g.miembros().contains(mote)) suyos.add(g);
        }
        suyos.sort(Comparator.comparing(g -> g.nombre().toLowerCase()));
        enviarA(mote, Protocolo.crear(Protocolo.GRUPOS, "grupos", suyos));
    }

    /** Para las pruebas: los grupos de un usuario. */
    synchronized List<Grupo> gruposDe(String mote) {
        return grupos.values().stream().filter(g -> g.miembros().contains(mote)).toList();
    }
}
