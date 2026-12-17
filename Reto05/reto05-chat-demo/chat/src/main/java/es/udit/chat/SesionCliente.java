package es.udit.chat;

import com.google.gson.JsonObject;
import es.udit.chat.Protocolo.ErrorChat;
import java.util.ArrayDeque;
import java.util.function.Consumer;

/**
 * UNA conexión de un cliente (un móvil, una pestaña del navegador...).
 * Recibe cada evento JSON, comprueba que está permitido y le pide a Chat que
 * lo haga. Si algo falla, le contesta a ese cliente con un evento ERROR.
 *
 * No sabe nada de la red: para escribirle al cliente usa la función "envio"
 * que le da ServidorWebSocket. Gracias a eso se puede probar sin red.
 */
public class SesionCliente {

    public static final int MAX_INTENTOS = 5;   // contraseñas mal seguidas antes de bloquear
    public static final int MAX_ARCHIVOS = 20;  // fotos/audios como mucho cada 10 minutos

    private final Chat chat;              // el estado compartido por todos
    private final Consumer<String> envio; // "cómo escribirle a este cliente"

    private String usuario;               // null hasta que inicia sesión
    private String token;                 // el de esta conexión (para cerrar sesión)
    private int intentosFallidos = 0;
    private final ArrayDeque<Long> ultimosArchivos = new ArrayDeque<>(); // horas de los últimos envíos

    public SesionCliente(Chat chat, Consumer<String> envio) {
        this.chat = chat;
        this.envio = envio;
    }

    /** Procesa un mensaje que llega del cliente. */
    public void procesar(String linea) {
        try {
            JsonObject e = Protocolo.leer(linea);
            String evento = Protocolo.texto(e, "evento");
            // Sin iniciar sesión solo se puede crear cuenta o entrar.
            if (usuario == null && !evento.equals(Protocolo.REGISTRAR) && !evento.equals(Protocolo.ENTRAR)) {
                throw new ErrorChat(Protocolo.NO_AUTENTICADO, "Primero inicia sesión");
            }
            switch (evento) {
                case Protocolo.REGISTRAR, Protocolo.ENTRAR -> entrar(e, evento.equals(Protocolo.REGISTRAR));
                case Protocolo.CERRAR_SESION -> cerrarSesion();
                case Protocolo.UNIRSE -> unirse(Protocolo.obligatorio(e, "conversacionId"));
                case Protocolo.ENVIAR -> {
                    String conversacion = conversacionDondeEstoy(e);
                    chat.publicar(conversacion, usuario, Protocolo.texto(e, "texto"));
                }
                case Protocolo.ENVIAR_ARCHIVO -> enviarArchivo(e);
                case Protocolo.PEDIR_ARCHIVO -> pedirArchivo(Protocolo.obligatorio(e, "archivoId"));
                case Protocolo.SOLICITAR -> chat.solicitar(usuario, Protocolo.obligatorio(e, "usuarioId"));
                case Protocolo.RESPONDER ->
                        chat.responder(usuario, Protocolo.obligatorio(e, "usuarioId"), Protocolo.siNo(e, "aceptar"));
                case Protocolo.CREAR_GRUPO -> chat.crearGrupo(Protocolo.texto(e, "nombre"), usuario);
                case Protocolo.INVITAR -> chat.invitar(Protocolo.texto(e, "grupoId"), usuario, Protocolo.texto(e, "usuarioId"));
                case Protocolo.CREAR_CANAL -> chat.crearCanal(Protocolo.texto(e, "grupoId"), usuario, Protocolo.texto(e, "nombre"));
                default -> throw new ErrorChat(Protocolo.FORMATO_INVALIDO, "Evento desconocido: " + evento);
            }
        } catch (ErrorChat error) {
            // El error se le cuenta SOLO a quien lo provocó.
            enviar(Protocolo.error(error.codigo(), error.getMessage()));
        }
    }

    /** REGISTRAR (crear cuenta) o ENTRAR (con contraseña o con el token guardado). */
    private void entrar(JsonObject e, boolean registrar) throws ErrorChat {
        if (usuario != null) throw new ErrorChat(Protocolo.FORMATO_INVALIDO, "Ya has iniciado sesión");
        if (intentosFallidos >= MAX_INTENTOS) {
            throw new ErrorChat(Protocolo.DEMASIADOS_INTENTOS, "Demasiados intentos: cierra la app y vuelve a probar");
        }
        String mote = Protocolo.texto(e, "mote");
        String contrasena = Protocolo.texto(e, "contrasena");
        String tokenGuardado = Protocolo.texto(e, "token");
        try {
            if (registrar) {
                token = chat.registrar(mote, contrasena);
            } else if (tokenGuardado != null) {
                chat.entrarConToken(mote, tokenGuardado);
                token = tokenGuardado;
            } else {
                token = chat.entrar(mote, contrasena);
            }
        } catch (ErrorChat error) {
            if (!registrar) intentosFallidos++;
            throw error;
        }
        usuario = chat.moteReal(mote); // el mote como se registró ("lucia" -> "Lucia")
        System.out.println(usuario + " ha entrado");
        // Lo que recibe al entrar: su sesión, quién está conectado, sus grupos y sus contactos.
        enviar(Protocolo.crear(Protocolo.SESION, "usuario", usuario, "token", token));
        chat.conectar(this, usuario);
        chat.avisarGrupos(usuario);
        chat.avisarContactos(usuario);
    }

    private void cerrarSesion() {
        chat.cerrarSesion(usuario, token);
        chat.desconectar(this);
        usuario = null;
        token = null;
    }

    /** Empieza a escuchar una conversación. Lo primero que llega es su HISTORIAL. */
    private void unirse(String conversacion) throws ErrorChat {
        if (!chat.puedeEntrar(conversacion, usuario)) {
            throw new ErrorChat(Protocolo.NO_PARTICIPANTE, "No puedes entrar en " + conversacion);
        }
        enviar(Protocolo.crear(Protocolo.HISTORIAL, "conversacionId", conversacion,
                "mensajes", chat.unir(conversacion, this)));
    }

    /** La conversación del evento, comprobando que ya me he unido a ella. */
    private String conversacionDondeEstoy(JsonObject e) throws ErrorChat {
        String conversacion = Protocolo.obligatorio(e, "conversacionId");
        if (!chat.estaUnido(conversacion, this)) {
            throw new ErrorChat(Protocolo.NO_PARTICIPANTE, "No perteneces a la conversación " + conversacion);
        }
        return conversacion;
    }

    /** Una foto o nota de voz: límite de envíos, se comprueba qué es de verdad y se publica. */
    private void enviarArchivo(JsonObject e) throws ErrorChat {
        String conversacion = conversacionDondeEstoy(e);
        long ahora = System.currentTimeMillis();
        while (!ultimosArchivos.isEmpty() && ahora - ultimosArchivos.peekFirst() > 10 * 60 * 1000) {
            ultimosArchivos.pollFirst(); // olvidamos los de hace más de 10 minutos
        }
        if (ultimosArchivos.size() >= MAX_ARCHIVOS) {
            throw new ErrorChat(Protocolo.DEMASIADOS_ARCHIVOS, "Has enviado muchos archivos seguidos: espera unos minutos");
        }
        ultimosArchivos.addLast(ahora);

        String tipo = Protocolo.texto(e, "tipo"); // "imagen" o "audio"
        byte[] datos = Seguridad.deBase64(Protocolo.texto(e, "datos"));
        String mime = Seguridad.comprobarArchivo(tipo, datos);
        Integer segundos = Protocolo.entero(e, "duracion");
        if (segundos != null) segundos = Math.max(0, Math.min(segundos, Seguridad.MAX_SEGUNDOS_AUDIO));
        chat.publicarArchivo(conversacion, usuario, tipo, mime, datos, segundos);
    }

    /** Solo puede descargar un archivo quien está en la conversación donde se envió. */
    private void pedirArchivo(String archivoId) throws ErrorChat {
        Chat.Archivo a = chat.archivo(archivoId);
        if (a == null) { // ya caducó: la app pone "caducado" en su sitio
            enviar(Protocolo.crear(Protocolo.ARCHIVO, "archivoId", archivoId, "caducado", true));
            return;
        }
        if (!chat.estaUnido(a.conversacionId(), this)) {
            throw new ErrorChat(Protocolo.NO_PARTICIPANTE, "No puedes ver ese archivo");
        }
        enviar(Protocolo.crear(Protocolo.ARCHIVO, "archivoId", a.id(), "tipo", a.tipo(), "mime", a.mime(),
                "datos", java.util.Base64.getEncoder().encodeToString(a.datos())));
    }

    /**
     * Escribe al cliente. "synchronized" porque varios hilos pueden escribirle a
     * la vez (al repartir mensajes) y no queremos que se mezclen. Si la conexión
     * ya se cerró, no pasa nada: se ignora.
     */
    public synchronized void enviar(String json) {
        try {
            envio.accept(json);
        } catch (RuntimeException e) {
            System.err.println("No se pudo enviar a un cliente: " + e.getMessage());
        }
    }

    public String usuario() {
        return usuario;
    }
}
