package es.udit.chat;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.google.gson.JsonObject;
import java.util.List;
import org.junit.jupiter.api.Test;

/** El formato de los mensajes JSON y las comprobaciones de seguridad. */
class ProtocoloTest {

    @Test
    void leeLosCamposDeUnEvento() throws Protocolo.ErrorChat {
        JsonObject e = Protocolo.leer("{\"evento\":\"ENVIAR\",\"conversacionId\":\"con-general\",\"duracion\":12}");
        assertEquals("ENVIAR", Protocolo.texto(e, "evento"));
        assertEquals("con-general", Protocolo.obligatorio(e, "conversacionId"));
        assertEquals(Integer.valueOf(12), Protocolo.entero(e, "duracion"));
        assertNull(Protocolo.texto(e, "texto"));
    }

    @Test
    void sinEventoOConJsonRotoEsFormatoInvalido() {
        for (String malo : List.of("", "[]", "{\"texto\":\"hola\"}", "{roto")) {
            try {
                Protocolo.leer(malo);
                throw new AssertionError("Debería fallar: " + malo);
            } catch (Protocolo.ErrorChat e) {
                assertEquals(Protocolo.FORMATO_INVALIDO, e.codigo());
            }
        }
    }

    @Test
    void creaEventosEnUnaLineaSinLosCamposNulos() {
        String json = Protocolo.crear(Protocolo.SESION, "usuario", "Lucia", "token", null, "lista", List.of("a"));
        assertEquals("{\"evento\":\"SESION\",\"usuario\":\"Lucia\",\"lista\":[\"a\"]}", json);
        assertTrue(Protocolo.error(Protocolo.NO_PARTICIPANTE, "No").contains("\"codigo\":\"NO_PARTICIPANTE\""));
    }

    @Test
    void reconoceLosArchivosPorSuFirma() throws Protocolo.ErrorChat {
        byte[] png = new byte[20];
        png[0] = (byte) 0x89;
        png[1] = 'P';
        png[2] = 'N';
        png[3] = 'G';
        assertEquals("image/png", Seguridad.comprobarArchivo("imagen", png));
        assertNull(Seguridad.tipoReal(new byte[20])); // ceros: no es nada conocido
    }

    @Test
    void laHuellaDeUnaContrasenaSoloCoincideConEsaContrasena() {
        String sal = Seguridad.aleatorio(16);
        String huella = Seguridad.huella("secreto1", sal);
        assertTrue(Seguridad.contrasenaCorrecta("secreto1", sal, huella));
        assertTrue(!Seguridad.contrasenaCorrecta("secreto2", sal, huella));
        assertTrue(!huella.equals(Seguridad.huella("secreto1", Seguridad.aleatorio(16)))); // otra sal, otra huella
    }
}
