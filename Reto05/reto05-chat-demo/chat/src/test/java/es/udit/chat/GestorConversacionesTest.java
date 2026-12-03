package es.udit.chat;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.ArrayList;
import java.util.List;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CopyOnWriteArrayList;
import org.junit.jupiter.api.Test;



class GestorConversacionesTest {

    /** Cliente falso: en vez de un socket, guarda en una lista lo que recibe. */
    private static class CanalFalso implements CanalCliente {
        final List<String> recibidos = new CopyOnWriteArrayList<>();

        @Override
        public void enviar(String json) {
            recibidos.add(json);
        }
    }

    @Test
    void elMensajeSoloLlegaAQuienEstaUnidoALaConversacion() {
        GestorConversaciones gestor = new GestorConversaciones();
        CanalFalso ana = new CanalFalso();
        CanalFalso luis = new CanalFalso();
        CanalFalso pedro = new CanalFalso();
        gestor.unir("con-general", ana);
        gestor.unir("con-general", luis);
        gestor.unir("con-otra", pedro); // pedro está en OTRA conversación

        gestor.publicar("con-general", "ana", "Hola");

        assertEquals(1, ana.recibidos.size());
        assertEquals(1, luis.recibidos.size());
        assertEquals(0, pedro.recibidos.size());
    }

    @Test
    void quienSaleYaNoRecibeMensajes() {
        GestorConversaciones gestor = new GestorConversaciones();
        CanalFalso ana = new CanalFalso();
        gestor.unir("con-general", ana);
        gestor.salir("con-general", ana);

        gestor.publicar("con-general", "luis", "Hola");

        assertEquals(0, ana.recibidos.size());
    }

    @Test
    void sabeSiUnClienteEstaUnido() {
        GestorConversaciones gestor = new GestorConversaciones();
        CanalFalso ana = new CanalFalso();

        assertFalse(gestor.estaUnido("con-general", ana));
        gestor.unir("con-general", ana);
        assertTrue(gestor.estaUnido("con-general", ana));
    }

    @Test
    void unClienteQueFallaNoImpideEntregarALosDemas() {
        GestorConversaciones gestor = new GestorConversaciones();
        CanalCliente roto = json -> {
            throw new RuntimeException("conexión caída");
        };
        CanalFalso luis = new CanalFalso();
        gestor.unir("con-general", roto);
        gestor.unir("con-general", luis);

        gestor.publicar("con-general", "ana", "Hola");

        assertEquals(1, luis.recibidos.size());
    }

    // ===== MONGO >>> =====
    @Test
    void elHistorialSeGuardaYSeDevuelveEnOrden() {
        GestorConversaciones gestor = new GestorConversaciones(new MemoriaRepositorioMensajes());
        gestor.publicar("con-general", "ana", "uno");
        gestor.publicar("con-otra", "luis", "de otra conversación");
        gestor.publicar("con-general", "luis", "dos");

        List<Mensaje> historial = gestor.historial("con-general");

        assertEquals(2, historial.size()); // solo los de con-general
        assertEquals("uno", historial.get(0).texto()); // del más antiguo...
        assertEquals("dos", historial.get(1).texto()); // ...al más nuevo
    }

    // ===== RETO: lista de usuarios conectados =====
    @Test
    void todosRecibenLaListaDeUsuariosAlEntrarYAlSalirAlguien() {
        GestorConversaciones gestor = new GestorConversaciones();
        CanalFalso ana = new CanalFalso();
        CanalFalso luis = new CanalFalso();

        gestor.registrarUsuario(ana, "ana");
        gestor.registrarUsuario(luis, "luis");
        assertEquals(List.of("ana", "luis"), gestor.usuariosConectados());
        // ana ya estaba: recibe la lista nueva en la que aparece luis
        assertTrue(ana.recibidos.get(ana.recibidos.size() - 1).contains("[\"ana\",\"luis\"]"));

        gestor.salirDeTodas(luis); // luis se desconecta
        assertEquals(List.of("ana"), gestor.usuariosConectados());
        assertTrue(ana.recibidos.get(ana.recibidos.size() - 1).contains("[\"ana\"]"));
    }

    @Test
    void registrarDosVecesElMismoNombreNoRepiteElAviso() {
        GestorConversaciones gestor = new GestorConversaciones();
        CanalFalso ana = new CanalFalso();

        gestor.registrarUsuario(ana, "ana");
        gestor.registrarUsuario(ana, "ana"); // p. ej. al unirse a otra conversación

        assertEquals(1, ana.recibidos.size());
    }

    @Test
    void conMuchosHilosLosIdNuncaSeRepiten() throws InterruptedException {
        GestorConversaciones gestor = new GestorConversaciones();
        int hilos = 10;
        int mensajesPorHilo = 100;
        Set<String> ids = ConcurrentHashMap.newKeySet(); // un conjunto no admite repetidos

        List<Thread> lista = new ArrayList<>();
        for (int i = 0; i < hilos; i++) {
            Thread hilo = new Thread(() -> {
                for (int j = 0; j < mensajesPorHilo; j++) {
                    ids.add(gestor.publicar("con-general", "ana", "hola").id());
                }
            });
            lista.add(hilo);
            hilo.start(); // los 10 hilos publican AL MISMO TIEMPO
        }
        for (Thread hilo : lista) {
            hilo.join(); // esperamos a que todos terminen
        }

        // Si algún id se hubiera repetido, el conjunto tendría menos de 1000.
        assertEquals(hilos * mensajesPorHilo, ids.size());
    }
}