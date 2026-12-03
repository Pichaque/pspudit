package es.udit.chat;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.List;
import java.util.concurrent.CopyOnWriteArrayList;
import org.junit.jupiter.api.Test;

/**
 * Prueba la lógica del chat SIN red: en vez de un socket, cada sesión
 * escribe en una lista. Así vemos qué le llegaría a cada cliente.
 */
class SesionClienteTest {

    @Test
    void unirseYEnviarLlegaALosDemasConElEmisorQuePoneElServidor() {
        GestorConversaciones gestor = new GestorConversaciones();
        List<String> aAna = new CopyOnWriteArrayList<>();
        List<String> aLuis = new CopyOnWriteArrayList<>();
        SesionCliente ana = new SesionCliente(gestor, aAna::add);
        SesionCliente luis = new SesionCliente(gestor, aLuis::add);

        ana.procesar("{\"evento\":\"UNIRSE\",\"conversacionId\":\"con-general\",\"usuarioId\":\"ana\"}");
        luis.procesar("{\"evento\":\"UNIRSE\",\"conversacionId\":\"con-general\",\"usuarioId\":\"luis\"}");
        ana.procesar("{\"evento\":\"ENVIAR\",\"conversacionId\":\"con-general\",\"texto\":\"Hola\"}");

        // ===== MONGO >>> Esta prueba cambia A PROPÓSITO en el paso 7: al unirse,
        // lo primero que llega es un HISTORIAL, y después el MENSAJE de Ana.
        // ===== RETO >>> Y cambia otra vez con la lista de usuarios: después del
        // HISTORIAL llega USUARIOS (ya están ana y luis) y por último el MENSAJE.
        assertEquals(3, aLuis.size());
        assertTrue(aLuis.get(0).contains("\"evento\":\"HISTORIAL\""));
        assertTrue(aLuis.get(1).contains("\"usuarios\":[\"ana\",\"luis\"]"));
        assertTrue(aLuis.get(2).contains("\"evento\":\"MENSAJE\""));
        assertTrue(aLuis.get(2).contains("\"emisorId\":\"ana\""));
    }

    @Test
    void enviarSinHaberseUnidoDaNoParticipante() {
        GestorConversaciones gestor = new GestorConversaciones();
        List<String> recibidos = new CopyOnWriteArrayList<>();
        SesionCliente ana = new SesionCliente(gestor, recibidos::add);

        ana.procesar("{\"evento\":\"ENVIAR\",\"conversacionId\":\"con-general\",\"texto\":\"Hola\"}");

        assertEquals(1, recibidos.size());
        assertTrue(recibidos.get(0).contains(Protocolo.NO_PARTICIPANTE));
    }

    @Test
    void unEventoDesconocidoDaFormatoInvalido() {
        GestorConversaciones gestor = new GestorConversaciones();
        List<String> recibidos = new CopyOnWriteArrayList<>();
        SesionCliente ana = new SesionCliente(gestor, recibidos::add);

        ana.procesar("{\"evento\":\"BAILAR\"}");

        assertEquals(1, recibidos.size());
        assertTrue(recibidos.get(0).contains(Protocolo.FORMATO_INVALIDO));
    }
}
