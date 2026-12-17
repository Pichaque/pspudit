package es.udit.chat;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.Base64;
import java.util.List;
import java.util.concurrent.CopyOnWriteArrayList;
import org.junit.jupiter.api.Test;

/**
 * Prueba el chat completo SIN red: cada cliente es una SesionCliente que, en
 * vez de escribir en un socket, guarda en una lista lo que le llega.
 * La base de datos es la de memoria.
 */
class ChatTest {

    private final Chat chat = new Chat(new BaseDeDatos());

    /** Un cliente de prueba: su sesión y la lista de lo que ha recibido. */
    private record Cliente(SesionCliente sesion, List<String> recibido) {
        void manda(String json) {
            sesion.procesar(json);
        }

        String ultimo() {
            return recibido.get(recibido.size() - 1);
        }

        boolean recibio(String trozo) {
            return recibido.stream().anyMatch(j -> j.contains(trozo));
        }
    }

    private Cliente cliente() {
        List<String> recibido = new CopyOnWriteArrayList<>();
        return new Cliente(new SesionCliente(chat, recibido::add), recibido);
    }

    /** Un cliente que ya ha creado su cuenta. */
    private Cliente conCuenta(String mote) {
        Cliente c = cliente();
        c.manda("{\"evento\":\"REGISTRAR\",\"mote\":\"" + mote + "\",\"contrasena\":\"secreto1\"}");
        return c;
    }

    /** Hace contactos a dos usuarios (uno pide, el otro acepta). */
    private void contactos(Cliente a, String moteA, Cliente b, String moteB) {
        a.manda("{\"evento\":\"SOLICITAR\",\"usuarioId\":\"" + moteB + "\"}");
        b.manda("{\"evento\":\"RESPONDER\",\"usuarioId\":\"" + moteA + "\",\"aceptar\":true}");
    }

    // ===== Cuentas =====================================================================

    @Test
    void sinIniciarSesionNoSePuedeHacerNada() {
        Cliente anonimo = cliente();
        anonimo.manda("{\"evento\":\"UNIRSE\",\"conversacionId\":\"con-general\"}");
        assertTrue(anonimo.ultimo().contains(Protocolo.NO_AUTENTICADO));
    }

    @Test
    void alCrearCuentaLlegaLaSesionLosConectadosLosGruposYLosContactos() {
        Cliente lucia = conCuenta("Lucia");
        assertTrue(lucia.recibido().get(0).contains("\"evento\":\"SESION\",\"usuario\":\"Lucia\""));
        assertTrue(lucia.recibio("\"usuarios\":[\"Lucia\"]"));
        assertTrue(lucia.recibio("\"evento\":\"GRUPOS\""));
        assertTrue(lucia.recibio("\"evento\":\"CONTACTOS\""));
    }

    @Test
    void seEntraConContrasenaOConTokenYElMoteNoDistingueMayusculas() {
        Cliente alta = conCuenta("Lucia");
        String token = alta.recibido().get(0).replaceAll(".*\"token\":\"([^\"]+)\".*", "$1");

        Cliente conClave = cliente();
        conClave.manda("{\"evento\":\"ENTRAR\",\"mote\":\"lucia\",\"contrasena\":\"secreto1\"}");
        assertTrue(conClave.recibido().get(0).contains("\"usuario\":\"Lucia\""));

        Cliente conToken = cliente();
        conToken.manda("{\"evento\":\"ENTRAR\",\"mote\":\"Lucia\",\"token\":\"" + token + "\"}");
        assertTrue(conToken.recibido().get(0).contains("\"evento\":\"SESION\""));

        Cliente mal = cliente();
        mal.manda("{\"evento\":\"ENTRAR\",\"mote\":\"Lucia\",\"contrasena\":\"otra\"}");
        assertTrue(mal.ultimo().contains(Protocolo.CREDENCIALES_INVALIDAS));
    }

    @Test
    void elMoteNoSePuedeRepetirNiSerRaroYLaContrasenaEsLarga() {
        conCuenta("Adrian");
        assertTrue(conCuenta("ADRIAN").ultimo().contains(Protocolo.MOTE_OCUPADO));
        assertTrue(conCuenta("con espacio").ultimo().contains(Protocolo.NOMBRE_INVALIDO));
        assertTrue(conCuenta("a-b").ultimo().contains(Protocolo.NOMBRE_INVALIDO));
        Cliente corta = cliente();
        corta.manda("{\"evento\":\"REGISTRAR\",\"mote\":\"Nadia\",\"contrasena\":\"123\"}");
        assertTrue(corta.ultimo().contains(Protocolo.CONTRASENA_INVALIDA));
    }

    @Test
    void laContrasenaYElTokenNoSeGuardanTalCual() {
        BaseDeDatos bd = new BaseDeDatos();
        Chat otro = new Chat(bd);
        List<String> recibido = new CopyOnWriteArrayList<>();
        new SesionCliente(otro, recibido::add)
                .procesar("{\"evento\":\"REGISTRAR\",\"mote\":\"Marco\",\"contrasena\":\"patata123\"}");
        String token = recibido.get(0).replaceAll(".*\"token\":\"([^\"]+)\".*", "$1");
        Chat.Cuenta guardada = bd.cuentas().get(0);
        assertFalse(guardada.huella().contains("patata123"));
        assertFalse(guardada.tokens().contains(token)); // solo su SHA-256
        assertTrue(guardada.tokens().contains(Seguridad.sha256(token)));
    }

    @Test
    void cerrarSesionHaceQueElTokenDejeDeValer() {
        Cliente lucia = conCuenta("Lucia");
        String token = lucia.recibido().get(0).replaceAll(".*\"token\":\"([^\"]+)\".*", "$1");
        lucia.manda("{\"evento\":\"CERRAR_SESION\"}");
        Cliente otraVez = cliente();
        otraVez.manda("{\"evento\":\"ENTRAR\",\"mote\":\"Lucia\",\"token\":\"" + token + "\"}");
        assertTrue(otraVez.ultimo().contains(Protocolo.SESION_CADUCADA));
    }

    @Test
    void trasCincoContrasenasMalasSeBloquea() {
        conCuenta("Lucia");
        Cliente intruso = cliente();
        for (int i = 0; i < SesionCliente.MAX_INTENTOS; i++) {
            intruso.manda("{\"evento\":\"ENTRAR\",\"mote\":\"Lucia\",\"contrasena\":\"intento" + i + "\"}");
        }
        intruso.manda("{\"evento\":\"ENTRAR\",\"mote\":\"Lucia\",\"contrasena\":\"secreto1\"}");
        assertTrue(intruso.ultimo().contains(Protocolo.DEMASIADOS_INTENTOS));
    }

    // ===== Mensajes =====================================================================

    @Test
    void unMensajeLlegaATodosLosDeLaSalaConElEmisorQuePoneElServidor() {
        Cliente ana = conCuenta("Ana");
        Cliente luis = conCuenta("Luis");
        ana.manda("{\"evento\":\"UNIRSE\",\"conversacionId\":\"con-general\"}");
        luis.manda("{\"evento\":\"UNIRSE\",\"conversacionId\":\"con-general\"}");
        assertTrue(luis.ultimo().contains("\"evento\":\"HISTORIAL\""));

        ana.manda("{\"evento\":\"ENVIAR\",\"conversacionId\":\"con-general\",\"texto\":\"Hola\",\"emisorId\":\"Luis\"}");
        assertTrue(luis.ultimo().contains("\"evento\":\"MENSAJE\""));
        assertTrue(luis.ultimo().contains("\"emisorId\":\"Ana\"")); // aunque Ana intentó hacerse pasar por Luis
        assertFalse(luis.ultimo().contains("\"tipo\"")); // los textos no llevan los campos de archivo
    }

    @Test
    void quienEntraDespuesRecibeElHistorial() {
        Cliente ana = conCuenta("Ana");
        ana.manda("{\"evento\":\"UNIRSE\",\"conversacionId\":\"con-general\"}");
        ana.manda("{\"evento\":\"ENVIAR\",\"conversacionId\":\"con-general\",\"texto\":\"Primero\"}");
        Cliente luis = conCuenta("Luis");
        luis.manda("{\"evento\":\"UNIRSE\",\"conversacionId\":\"con-general\"}");
        assertTrue(luis.ultimo().contains("\"evento\":\"HISTORIAL\"") && luis.ultimo().contains("Primero"));
    }

    @Test
    void textosVaciosOLargosYConversacionesAjenasDanError() {
        Cliente ana = conCuenta("Ana");
        ana.manda("{\"evento\":\"ENVIAR\",\"conversacionId\":\"con-general\",\"texto\":\"Hola\"}");
        assertTrue(ana.ultimo().contains(Protocolo.NO_PARTICIPANTE)); // no se había unido
        ana.manda("{\"evento\":\"UNIRSE\",\"conversacionId\":\"con-general\"}");
        ana.manda("{\"evento\":\"ENVIAR\",\"conversacionId\":\"con-general\",\"texto\":\"  \"}");
        assertTrue(ana.ultimo().contains(Protocolo.MENSAJE_INVALIDO));
        ana.manda("{\"evento\":\"ENVIAR\",\"conversacionId\":\"con-general\",\"texto\":\"" + "x".repeat(1001) + "\"}");
        assertTrue(ana.ultimo().contains(Protocolo.MENSAJE_INVALIDO));
    }

    @Test
    void jsonRaroOEventoDesconocidoDanFormatoInvalido() {
        Cliente ana = cliente();
        ana.manda("esto no es json");
        assertTrue(ana.ultimo().contains(Protocolo.FORMATO_INVALIDO));
        Cliente luis = conCuenta("Luis");
        luis.manda("{\"evento\":\"BAILAR\"}");
        assertTrue(luis.ultimo().contains(Protocolo.FORMATO_INVALIDO));
    }

    // ===== Privados y solicitudes ===========================================================

    @Test
    void elPrivadoSoloSeAbreCuandoLaSolicitudEstaAceptada() {
        Cliente adrian = conCuenta("Adrian");
        Cliente lucia = conCuenta("Lucia");
        adrian.manda("{\"evento\":\"UNIRSE\",\"conversacionId\":\"priv-Adrian-Lucia\"}");
        assertTrue(adrian.ultimo().contains(Protocolo.NO_PARTICIPANTE));

        adrian.manda("{\"evento\":\"SOLICITAR\",\"usuarioId\":\"lucia\"}");
        assertTrue(lucia.recibio("\"recibidas\":[\"Adrian\"]"));
        assertTrue(adrian.recibio("\"enviadas\":[\"Lucia\"]"));

        lucia.manda("{\"evento\":\"RESPONDER\",\"usuarioId\":\"Adrian\",\"aceptar\":true}");
        assertTrue(adrian.recibio("\"contactos\":[\"Lucia\"]"));
        adrian.manda("{\"evento\":\"UNIRSE\",\"conversacionId\":\"priv-Adrian-Lucia\"}");
        assertTrue(adrian.ultimo().contains("\"evento\":\"HISTORIAL\""));
    }

    @Test
    void unTerceroNoPuedeEntrarEnUnPrivadoAjeno() {
        Cliente adrian = conCuenta("Adrian");
        Cliente lucia = conCuenta("Lucia");
        contactos(adrian, "Adrian", lucia, "Lucia");
        Cliente marco = conCuenta("Marco");
        marco.manda("{\"evento\":\"UNIRSE\",\"conversacionId\":\"priv-Adrian-Lucia\"}");
        assertTrue(marco.ultimo().contains(Protocolo.NO_PARTICIPANTE));
    }

    @Test
    void losMensajesPrivadosEsperanAQueLaOtraPersonaVuelva() {
        Cliente adrian = conCuenta("Adrian");
        Cliente lucia = conCuenta("Lucia");
        contactos(adrian, "Adrian", lucia, "Lucia");
        chat.desconectar(lucia.sesion()); // Lucía cierra la app

        adrian.manda("{\"evento\":\"UNIRSE\",\"conversacionId\":\"priv-Adrian-Lucia\"}");
        adrian.manda("{\"evento\":\"ENVIAR\",\"conversacionId\":\"priv-Adrian-Lucia\",\"texto\":\"¿Mañana PSP?\"}");

        Cliente luciaOtraVez = cliente();
        luciaOtraVez.manda("{\"evento\":\"ENTRAR\",\"mote\":\"Lucia\",\"contrasena\":\"secreto1\"}");
        luciaOtraVez.manda("{\"evento\":\"UNIRSE\",\"conversacionId\":\"priv-Adrian-Lucia\"}");
        assertTrue(luciaOtraVez.ultimo().contains("¿Mañana PSP?"));
    }

    @Test
    void rechazarBorraLaSolicitudYSiLosDosLaPidenSeAceptaSola() {
        Cliente adrian = conCuenta("Adrian");
        Cliente lucia = conCuenta("Lucia");
        Cliente marco = conCuenta("Marco");
        marco.manda("{\"evento\":\"SOLICITAR\",\"usuarioId\":\"Lucia\"}");
        lucia.manda("{\"evento\":\"RESPONDER\",\"usuarioId\":\"Marco\",\"aceptar\":false}");
        assertFalse(chat.sonContactos("Marco", "Lucia"));
        assertTrue(marco.ultimo().contains("\"enviadas\":[]"));

        adrian.manda("{\"evento\":\"SOLICITAR\",\"usuarioId\":\"Lucia\"}");
        lucia.manda("{\"evento\":\"SOLICITAR\",\"usuarioId\":\"Adrian\"}");
        assertTrue(chat.sonContactos("Adrian", "Lucia"));

        adrian.manda("{\"evento\":\"SOLICITAR\",\"usuarioId\":\"Fantasma\"}");
        assertTrue(adrian.ultimo().contains(Protocolo.USUARIO_NO_EXISTE));
        adrian.manda("{\"evento\":\"RESPONDER\",\"usuarioId\":\"Marco\",\"aceptar\":true}");
        assertTrue(adrian.ultimo().contains(Protocolo.SOLICITUD_NO_EXISTE));
    }

    // ===== Grupos ========================================================================

    @Test
    void crearGrupoInvitarYHablarEnUnCanal() {
        Cliente ana = conCuenta("Ana");
        Cliente luis = conCuenta("Luis");
        ana.manda("{\"evento\":\"CREAR_GRUPO\",\"nombre\":\"DAM 2\"}");
        String id = chat.gruposDe("Ana").get(0).id();
        String canal = "g-" + id + "-general";

        luis.manda("{\"evento\":\"UNIRSE\",\"conversacionId\":\"" + canal + "\"}");
        assertTrue(luis.ultimo().contains(Protocolo.NO_PARTICIPANTE)); // aún no está invitado

        ana.manda("{\"evento\":\"INVITAR\",\"grupoId\":\"" + id + "\",\"usuarioId\":\"luis\"}");
        assertTrue(luis.ultimo().contains("\"nombre\":\"DAM 2\"")); // le aparece el grupo al momento

        ana.manda("{\"evento\":\"UNIRSE\",\"conversacionId\":\"" + canal + "\"}");
        luis.manda("{\"evento\":\"UNIRSE\",\"conversacionId\":\"" + canal + "\"}");
        ana.manda("{\"evento\":\"ENVIAR\",\"conversacionId\":\"" + canal + "\",\"texto\":\"Hola grupo\"}");
        assertTrue(luis.ultimo().contains("Hola grupo"));
    }

    @Test
    void losCanalesSeNormalizanComoEnDiscord() {
        Cliente ana = conCuenta("Ana");
        ana.manda("{\"evento\":\"CREAR_GRUPO\",\"nombre\":\"DAM 2\"}");
        String id = chat.gruposDe("Ana").get(0).id();
        ana.manda("{\"evento\":\"CREAR_CANAL\",\"grupoId\":\"" + id + "\",\"nombre\":\"Deberes  PSP\"}");
        assertEquals(List.of("general", "deberes-psp"), chat.gruposDe("Ana").get(0).canales());
    }

    @Test
    void soloLosMiembrosInvitanYSoloACuentasQueExisten() {
        Cliente ana = conCuenta("Ana");
        Cliente pepe = conCuenta("Pepe");
        ana.manda("{\"evento\":\"CREAR_GRUPO\",\"nombre\":\"DAM 2\"}");
        String id = chat.gruposDe("Ana").get(0).id();
        pepe.manda("{\"evento\":\"INVITAR\",\"grupoId\":\"" + id + "\",\"usuarioId\":\"Pepe\"}");
        assertTrue(pepe.ultimo().contains(Protocolo.NO_PARTICIPANTE));
        ana.manda("{\"evento\":\"INVITAR\",\"grupoId\":\"" + id + "\",\"usuarioId\":\"Fantasma\"}");
        assertTrue(ana.ultimo().contains(Protocolo.USUARIO_NO_EXISTE));
        ana.manda("{\"evento\":\"INVITAR\",\"grupoId\":\"nada\",\"usuarioId\":\"Pepe\"}");
        assertTrue(ana.ultimo().contains(Protocolo.GRUPO_NO_EXISTE));
    }

    // ===== Fotos y notas de voz ================================================================

    private static final byte[] JPG = conRelleno((byte) 0xFF, (byte) 0xD8, (byte) 0xFF, (byte) 0xE0);
    private static final byte[] M4A = conRelleno((byte) 0, (byte) 0, (byte) 0, (byte) 0x20,
            (byte) 'f', (byte) 't', (byte) 'y', (byte) 'p');
    private static final byte[] EXE = conRelleno((byte) 'M', (byte) 'Z'); // así empiezan los .exe

    private static byte[] conRelleno(byte... inicio) {
        byte[] b = new byte[64];
        System.arraycopy(inicio, 0, b, 0, inicio.length);
        return b;
    }

    private static String archivo(String tipo, byte[] datos, String extra) {
        return "{\"evento\":\"ENVIAR_ARCHIVO\",\"conversacionId\":\"con-general\",\"tipo\":\"" + tipo
                + "\",\"datos\":\"" + Base64.getEncoder().encodeToString(datos) + "\"" + extra + "}";
    }

    @Test
    void fotoYNotaDeVozLleganComoMensajeYSeDescarganDespues() {
        Cliente ana = conCuenta("Ana");
        Cliente luis = conCuenta("Luis");
        ana.manda("{\"evento\":\"UNIRSE\",\"conversacionId\":\"con-general\"}");
        luis.manda("{\"evento\":\"UNIRSE\",\"conversacionId\":\"con-general\"}");

        ana.manda(archivo("imagen", JPG, ""));
        String foto = luis.ultimo();
        assertTrue(foto.contains("📷 Foto") && foto.contains("\"tipo\":\"imagen\""));
        ana.manda(archivo("audio", M4A, ",\"duracion\":75"));
        assertTrue(luis.ultimo().contains("🎤 Nota de voz (1:15)") && luis.ultimo().contains("\"duracion\":75"));

        String archivoId = foto.replaceAll(".*\"archivoId\":\"([^\"]+)\".*", "$1");
        luis.manda("{\"evento\":\"PEDIR_ARCHIVO\",\"archivoId\":\"" + archivoId + "\"}");
        assertTrue(luis.ultimo().contains("\"mime\":\"image/jpeg\""));
        luis.manda("{\"evento\":\"PEDIR_ARCHIVO\",\"archivoId\":\"no-existe\"}");
        assertTrue(luis.ultimo().contains("\"caducado\":true"));
    }

    @Test
    void unEjecutableDisfrazadoDeFotoSeRechaza() {
        Cliente ana = conCuenta("Ana");
        ana.manda("{\"evento\":\"UNIRSE\",\"conversacionId\":\"con-general\"}");
        ana.manda(archivo("imagen", EXE, ""));
        assertTrue(ana.ultimo().contains(Protocolo.ARCHIVO_INVALIDO));
        ana.manda(archivo("imagen", M4A, "")); // un audio no vale como foto
        assertTrue(ana.ultimo().contains(Protocolo.ARCHIVO_INVALIDO));
    }

    @Test
    void soloDescargaElArchivoQuienEstaEnSuConversacion() {
        Cliente ana = conCuenta("Ana");
        Cliente pepe = conCuenta("Pepe");
        ana.manda("{\"evento\":\"UNIRSE\",\"conversacionId\":\"con-general\"}");
        ana.manda(archivo("imagen", JPG, ""));
        String archivoId = ana.ultimo().replaceAll(".*\"archivoId\":\"([^\"]+)\".*", "$1");
        pepe.manda("{\"evento\":\"PEDIR_ARCHIVO\",\"archivoId\":\"" + archivoId + "\"}"); // Pepe no se unió
        assertTrue(pepe.ultimo().contains(Protocolo.NO_PARTICIPANTE));
    }
}
