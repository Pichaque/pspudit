package es.udit.chat;

import com.google.gson.Gson;
import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.google.gson.JsonParseException;
import com.google.gson.JsonParser;

/**
 * El "idioma" que hablan la app y el servidor: mensajes JSON de una línea
 * con un campo "evento" que dice qué es cada uno. Por ejemplo:
 *
 *   app -> servidor   {"evento":"ENVIAR","conversacionId":"con-general","texto":"Hola"}
 *   servidor -> app   {"evento":"MENSAJE","mensaje":{...}}
 *
 * Esta clase solo sabe LEER y ESCRIBIR esos JSON. No sabe nada de red ni de hilos.
 */
public final class Protocolo {

    // ----- Eventos que envía la APP -----
    public static final String REGISTRAR = "REGISTRAR";           // crear cuenta: mote + contrasena
    public static final String ENTRAR = "ENTRAR";                 // iniciar sesión: mote + (contrasena o token)
    public static final String CERRAR_SESION = "CERRAR_SESION";
    public static final String UNIRSE = "UNIRSE";                 // empezar a escuchar una conversación
    public static final String ENVIAR = "ENVIAR";                 // mandar un texto
    public static final String ENVIAR_ARCHIVO = "ENVIAR_ARCHIVO"; // mandar una foto o nota de voz
    public static final String PEDIR_ARCHIVO = "PEDIR_ARCHIVO";   // descargar una foto o nota de voz
    public static final String SOLICITAR = "SOLICITAR";           // pedir a alguien hablar por privado
    public static final String RESPONDER = "RESPONDER";           // aceptar o rechazar esa petición
    public static final String CREAR_GRUPO = "CREAR_GRUPO";
    public static final String INVITAR = "INVITAR";
    public static final String CREAR_CANAL = "CREAR_CANAL";

    // ----- Eventos que envía el SERVIDOR -----
    public static final String SESION = "SESION";       // has entrado: tu mote y tu token
    public static final String HISTORIAL = "HISTORIAL"; // los últimos mensajes de una conversación
    public static final String MENSAJE = "MENSAJE";     // un mensaje nuevo
    public static final String ARCHIVO = "ARCHIVO";     // los bytes de una foto o nota de voz
    public static final String USUARIOS = "USUARIOS";   // quién está conectado ahora
    public static final String CONTACTOS = "CONTACTOS"; // tus contactos y solicitudes
    public static final String GRUPOS = "GRUPOS";       // tus grupos
    public static final String ERROR = "ERROR";

    // ----- Códigos de error -----
    public static final String FORMATO_INVALIDO = "FORMATO_INVALIDO";
    public static final String MENSAJE_INVALIDO = "MENSAJE_INVALIDO";
    public static final String NO_AUTENTICADO = "NO_AUTENTICADO";
    public static final String NO_PARTICIPANTE = "NO_PARTICIPANTE";
    public static final String NOMBRE_INVALIDO = "NOMBRE_INVALIDO";
    public static final String CONTRASENA_INVALIDA = "CONTRASENA_INVALIDA";
    public static final String MOTE_OCUPADO = "MOTE_OCUPADO";
    public static final String CREDENCIALES_INVALIDAS = "CREDENCIALES_INVALIDAS";
    public static final String SESION_CADUCADA = "SESION_CADUCADA";
    public static final String DEMASIADOS_INTENTOS = "DEMASIADOS_INTENTOS";
    public static final String USUARIO_NO_EXISTE = "USUARIO_NO_EXISTE";
    public static final String SOLICITUD_NO_EXISTE = "SOLICITUD_NO_EXISTE";
    public static final String GRUPO_NO_EXISTE = "GRUPO_NO_EXISTE";
    public static final String ARCHIVO_INVALIDO = "ARCHIVO_INVALIDO";
    public static final String DEMASIADOS_ARCHIVOS = "DEMASIADOS_ARCHIVOS";

    // Un solo Gson para todo el servidor: es seguro compartirlo entre hilos.
    private static final Gson GSON = new Gson();

    private Protocolo() { } // solo tiene métodos estáticos: no se crean objetos

    /**
     * Error que se le devuelve al cliente: un código (de la lista de arriba)
     * y un texto para mostrar. Se lanza en cualquier sitio del servidor y
     * SesionCliente lo convierte en un evento ERROR.
     */
    public static class ErrorChat extends Exception {
        private final String codigo;

        public ErrorChat(String codigo, String mensaje) {
            super(mensaje);
            this.codigo = codigo;
        }

        public String codigo() {
            return codigo;
        }
    }

    // ------------------------------------------------------------------
    // LEER lo que llega de la app
    // ------------------------------------------------------------------

    /** Convierte una línea de texto en un objeto JSON y comprueba que trae "evento". */
    public static JsonObject leer(String linea) throws ErrorChat {
        try {
            JsonElement raiz = JsonParser.parseString(linea == null ? "" : linea);
            if (!raiz.isJsonObject() || texto(raiz.getAsJsonObject(), "evento") == null) {
                throw new ErrorChat(FORMATO_INVALIDO, "Falta el campo evento");
            }
            return raiz.getAsJsonObject();
        } catch (JsonParseException e) {
            throw new ErrorChat(FORMATO_INVALIDO, "JSON mal formado");
        }
    }

    /** El valor de un campo de texto, o null si no viene (o no es texto). */
    public static String texto(JsonObject json, String campo) {
        JsonElement valor = json.get(campo);
        return valor != null && valor.isJsonPrimitive() ? valor.getAsString() : null;
    }

    /** Igual que texto(), pero si falta o está vacío es un error. */
    public static String obligatorio(JsonObject json, String campo) throws ErrorChat {
        String valor = texto(json, campo);
        if (valor == null || valor.isBlank()) {
            throw new ErrorChat(FORMATO_INVALIDO, "Falta el campo " + campo);
        }
        return valor;
    }

    /** Un número entero, o null si no viene. */
    public static Integer entero(JsonObject json, String campo) {
        JsonElement valor = json.get(campo);
        try {
            return valor != null && valor.isJsonPrimitive() ? valor.getAsInt() : null;
        } catch (NumberFormatException e) {
            return null;
        }
    }

    /** true/false; si no viene, false. */
    public static boolean siNo(JsonObject json, String campo) {
        JsonElement valor = json.get(campo);
        return valor != null && valor.isJsonPrimitive() && valor.getAsBoolean();
    }

    // ------------------------------------------------------------------
    // ESCRIBIR lo que se envía a la app
    // ------------------------------------------------------------------

    /**
     * Construye un evento a partir de parejas nombre-valor. Ejemplo:
     *   crear(SESION, "usuario", "Lucia", "token", "abc")
     *   -> {"evento":"SESION","usuario":"Lucia","token":"abc"}
     * Los valores pueden ser textos, números, listas o records (Gson los convierte).
     * Los campos que valen null no se escriben.
     */
    public static String crear(String evento, Object... campos) {
        JsonObject json = new JsonObject();
        json.addProperty("evento", evento);
        for (int i = 0; i + 1 < campos.length; i += 2) {
            json.add((String) campos[i], GSON.toJsonTree(campos[i + 1]));
        }
        return GSON.toJson(json);
    }

    /** {"evento":"ERROR","codigo":"...","mensaje":"..."} */
    public static String error(String codigo, String mensaje) {
        return crear(ERROR, "codigo", codigo, "mensaje", mensaje);
    }
}
