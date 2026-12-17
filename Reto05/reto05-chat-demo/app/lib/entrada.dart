import 'package:flutter/material.dart';

import 'conexion.dart';
import 'main.dart';
import 'principal.dart';

/// PANTALLA 1: el logotipo y la cuenta. Dos pestañas con los mismos campos:
///   ENTRAR        si ya tienes cuenta
///   CREAR CUENTA  si eres nuevo (solo pide mote y contraseña, y repetirla)
/// Si ya entraste antes en este dispositivo, entra sola con el token guardado.
class PantallaEntrada extends StatefulWidget {
  const PantallaEntrada({super.key});

  @override
  State<PantallaEntrada> createState() => _PantallaEntradaState();
}

class _PantallaEntradaState extends State<PantallaEntrada> with SingleTickerProviderStateMixin {
  final TextEditingController mote = TextEditingController();
  final TextEditingController clave = TextEditingController();
  final TextEditingController clave2 = TextEditingController();

  bool crearCuenta = false; // false = pestaña ENTRAR, true = pestaña CREAR CUENTA
  bool verClave = false;    // el ojo para ver la contraseña
  bool conectando = false;  // esperando respuesta del servidor
  String? error;            // el error que se muestra en rojo
  Conexion? conexion;       // la conexión que se está abriendo
  int avisosVistos = 0;

  // Cursor parpadeante "_" del texto de terminal.
  late final AnimationController parpadeo =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 700))..repeat(reverse: true);

  @override
  void initState() {
    super.initState();
    entrarConSesionGuardada();
  }

  @override
  void dispose() {
    parpadeo.dispose();
    mote.dispose();
    clave.dispose();
    clave2.dispose();
    super.dispose();
  }

  /// Si en este dispositivo ya se entró antes, se entra solo con el token guardado.
  Future<void> entrarConSesionGuardada() async {
    try {
      final guardada = await sesionGuardada(); // [mote, token] o null
      if (!mounted) return;
      if (guardada != null) {
        mote.text = guardada[0];
        conectar(Conexion(mote: guardada[0], token: guardada[1]));
      } else {
        mote.text = await ultimoMote();
      }
    } catch (_) {
      // Sin almacenamiento (por ejemplo, el navegador lo bloquea): se entra a mano.
    }
  }

  /// El botón ENTRAR / CREAR CUENTA: comprueba los campos y abre la conexión.
  void enviar() {
    final m = mote.text.trim();
    final c = clave.text;
    if (m.isEmpty || c.isEmpty) {
      setState(() => error = 'Escribe tu mote y tu contraseña');
      return;
    }
    if (crearCuenta) {
      if (m.length < 3 || m.length > 20 || !RegExp(r'^[\p{L}0-9._]+$', unicode: true).hasMatch(m)) {
        setState(() => error = 'El mote: de 3 a 20 letras, números, "." o "_", sin espacios');
        return;
      }
      if (c.length < 6) {
        setState(() => error = 'La contraseña debe tener al menos 6 caracteres');
        return;
      }
      if (c != clave2.text) {
        setState(() => error = 'Las contraseñas no coinciden');
        return;
      }
    }
    conectar(Conexion(mote: m, contrasena: c, registrar: crearCuenta));
  }

  /// Espera a que el servidor diga SESION (dentro) o ERROR (fallo).
  void conectar(Conexion nueva) {
    setState(() {
      conexion = nueva;
      conectando = true;
      error = null;
    });
    avisosVistos = nueva.numeroAviso;
    nueva.addListener(vigilar);
  }

  void vigilar() {
    final c = conexion;
    if (c == null || !mounted) return;
    if (c.sesionIniciada) {
      c.removeListener(vigilar);
      clave.clear();
      clave2.clear();
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => PantallaPrincipal(conexion: c)));
    } else if (c.numeroAviso != avisosVistos) {
      c.removeListener(vigilar);
      if (c.codigoAviso == 'SESION_CADUCADA') olvidarSesion();
      c.cerrar();
      setState(() {
        conexion = null;
        conectando = false;
        error = c.aviso;
      });
    }
  }

  void cambiarModo(bool crear) {
    if (conectando) return;
    setState(() {
      crearCuenta = crear;
      error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
          child: Center(
            // Si sale el teclado o la pantalla es baja, se desplaza.
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420), // en ordenador no se estira
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Image.asset(
                          'assets/marca/logo-vertical.png',
                          width: (MediaQuery.sizeOf(context).width * 0.66).clamp(180.0, 260.0),
                          semanticLabel: 'Chateando',
                        ),
                      ),
                      const SizedBox(height: 20),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Text('> RED DE MENSAJERÍA EN LÍNEA',
                              style: TextStyle(color: cian, fontFamily: fuenteMono, fontSize: 13, letterSpacing: 1.5)),
                          FadeTransition(
                            opacity: parpadeo,
                            child: const Text('_', style: TextStyle(color: cian, fontFamily: fuenteMono, fontSize: 13)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 28),
                      // Selector ENTRAR / CREAR CUENTA
                      Row(
                        children: [
                          Expanded(child: pestana('ENTRAR', !crearCuenta, () => cambiarModo(false))),
                          const SizedBox(width: 10),
                          Expanded(child: pestana('CREAR CUENTA', crearCuenta, () => cambiarModo(true))),
                        ],
                      ),
                      const SizedBox(height: 22),
                      TextField(
                        controller: mote,
                        enabled: !conectando,
                        autofillHints: const [AutofillHints.username],
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                        decoration: const InputDecoration(
                          labelText: 'MOTE',
                          hintText: 'Tu nombre en Chateando',
                          prefixIcon: Icon(Icons.badge_outlined, color: amarillo),
                        ),
                        textInputAction: TextInputAction.next,
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: clave,
                        enabled: !conectando,
                        obscureText: !verClave,
                        autofillHints: [crearCuenta ? AutofillHints.newPassword : AutofillHints.password],
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                        decoration: InputDecoration(
                          labelText: 'CONTRASEÑA',
                          prefixIcon: const Icon(Icons.lock_outline, color: amarillo),
                          suffixIcon: IconButton(
                            tooltip: verClave ? 'Ocultar' : 'Mostrar',
                            icon: Icon(verClave ? Icons.visibility_off : Icons.visibility, color: textoSuave),
                            onPressed: () => setState(() => verClave = !verClave),
                          ),
                        ),
                        textInputAction: crearCuenta ? TextInputAction.next : TextInputAction.go,
                        onSubmitted: (_) {
                          if (!crearCuenta) enviar();
                        },
                      ),
                      if (crearCuenta) ...[
                        const SizedBox(height: 14),
                        TextField(
                          controller: clave2,
                          enabled: !conectando,
                          obscureText: !verClave,
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                          decoration: const InputDecoration(
                            labelText: 'REPITE LA CONTRASEÑA',
                            prefixIcon: Icon(Icons.lock_reset, color: amarillo),
                          ),
                          textInputAction: TextInputAction.go,
                          onSubmitted: (_) => enviar(),
                        ),
                      ],
                      if (error != null) ...[
                        const SizedBox(height: 14),
                        Text('> $error', style: const TextStyle(color: magenta, fontFamily: fuenteMono, fontSize: 13)),
                      ],
                      const SizedBox(height: 18),
                      if (conectando)
                        const Column(
                          children: [
                            SizedBox(width: 28, height: 28, child: CircularProgressIndicator(color: amarillo, strokeWidth: 3)),
                            SizedBox(height: 12),
                            Text('CONECTANDO… si el servidor estaba dormido, puede tardar hasta un minuto',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: textoSuave, fontFamily: fuenteMono, fontSize: 12)),
                          ],
                        )
                      else
                        botonNeon(crearCuenta ? 'CREAR CUENTA' : 'ENTRAR', enviar,
                            icono: crearCuenta ? Icons.person_add_alt_1 : Icons.bolt),
                      if (crearCuenta && !conectando) ...[
                        const SizedBox(height: 12),
                        const Text('Solo necesitas un mote y una contraseña. Nada de correo ni teléfono.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: textoSuave, fontSize: 14)),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
    );
  }

  /// Una de las dos pestañas de arriba (ENTRAR / CREAR CUENTA).
  Widget pestana(String texto, bool activa, VoidCallback alPulsar) {
    return Material(
      color: activa ? panel2 : Colors.transparent,
      shape: biselado(10, color: activa ? cian : borde, grosor: activa ? 2 : 1),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: alPulsar,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(texto,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontFamily: fuenteTitulos, fontWeight: FontWeight.w900, fontSize: 12, letterSpacing: 1.2,
                  color: activa ? cian : textoSuave)),
        ),
      ),
    );
  }
}
