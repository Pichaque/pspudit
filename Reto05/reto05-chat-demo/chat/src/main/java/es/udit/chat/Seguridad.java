package es.udit.chat;

import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.util.Base64;
import javax.crypto.SecretKeyFactory;
import javax.crypto.spec.PBEKeySpec;

/**
 * Todo lo de seguridad en un sitio: contraseñas, tokens y archivos.
 * No usa ninguna librería: todo viene con Java.
 */
public final class Seguridad {

    private static final SecureRandom AZAR = new SecureRandom(); // números aleatorios seguros
    private static final Base64.Encoder BASE64 = Base64.getUrlEncoder().withoutPadding();

    public static final int MAX_FOTO = 2 * 1024 * 1024;  // 2 MB (la app ya la comprime antes)
    public static final int MAX_AUDIO = 1024 * 1024;     // 1 MB: varios minutos de voz
    public static final int MAX_SEGUNDOS_AUDIO = 120;

    private Seguridad() { }

    // ------------------------------------------------------------------
    // CONTRASEÑAS: nunca se guardan. Se guarda una "huella" PBKDF2: sale de
    // mezclar la contraseña con una "sal" aleatoria 100 000 veces. Con la
    // huella se puede COMPROBAR una contraseña, pero no se puede recuperar.
    // ------------------------------------------------------------------

    /** Texto aleatorio de 16 bytes (para la sal) o de 32 (para los tokens). */
    public static String aleatorio(int bytes) {
        byte[] datos = new byte[bytes];
        AZAR.nextBytes(datos);
        return BASE64.encodeToString(datos);
    }

    /** La huella de una contraseña con su sal. */
    public static String huella(String contrasena, String sal) {
        try {
            PBEKeySpec spec = new PBEKeySpec(contrasena.toCharArray(),
                    sal.getBytes(StandardCharsets.UTF_8), 100_000, 256);
            byte[] hash = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).getEncoded();
            return BASE64.encodeToString(hash);
        } catch (GeneralSecurityException e) {
            throw new IllegalStateException(e);
        }
    }

    /** ¿Es correcta la contraseña? (se compara en tiempo constante para no dar pistas) */
    public static boolean contrasenaCorrecta(String contrasena, String sal, String huellaGuardada) {
        return MessageDigest.isEqual(huella(contrasena, sal).getBytes(StandardCharsets.UTF_8),
                huellaGuardada.getBytes(StandardCharsets.UTF_8));
    }

    /**
     * Los TOKENS de sesión tampoco se guardan tal cual: se guarda su SHA-256.
     * Así, aunque alguien leyera la base de datos, no podría entrar con ellos.
     */
    public static String sha256(String texto) {
        try {
            byte[] hash = MessageDigest.getInstance("SHA-256").digest(texto.getBytes(StandardCharsets.UTF_8));
            return BASE64.encodeToString(hash);
        } catch (GeneralSecurityException e) {
            throw new IllegalStateException(e);
        }
    }

    // ------------------------------------------------------------------
    // ARCHIVOS: solo fotos y audio. Se mira el CONTENIDO real (los primeros
    // bytes, la "firma"), no lo que diga el cliente: un .exe renombrado a
    // .jpg se rechaza igual.
    // ------------------------------------------------------------------

    /** Pasa el archivo de Base64 (como viaja en el JSON) a bytes. */
    public static byte[] deBase64(String texto) throws Protocolo.ErrorChat {
        if (texto == null || texto.isEmpty() || texto.length() > MAX_FOTO / 3 * 4 + 16) {
            throw new Protocolo.ErrorChat(Protocolo.ARCHIVO_INVALIDO, "El archivo está vacío o es demasiado grande");
        }
        try {
            return Base64.getDecoder().decode(texto);
        } catch (IllegalArgumentException e) {
            throw new Protocolo.ErrorChat(Protocolo.ARCHIVO_INVALIDO, "El archivo no está bien codificado");
        }
    }

    /**
     * Comprueba que el archivo es del tipo que dice ("imagen" o "audio") y que
     * no se pasa de tamaño. Devuelve su tipo MIME real (image/jpeg, audio/mp4...).
     */
    public static String comprobarArchivo(String tipo, byte[] datos) throws Protocolo.ErrorChat {
        String mime = tipoReal(datos);
        boolean esFoto = "imagen".equals(tipo) && mime != null && mime.startsWith("image/");
        boolean esAudio = "audio".equals(tipo) && mime != null && mime.startsWith("audio/");
        if (!esFoto && !esAudio) {
            throw new Protocolo.ErrorChat(Protocolo.ARCHIVO_INVALIDO, "Solo se pueden enviar fotos y notas de voz");
        }
        if (datos.length > (esFoto ? MAX_FOTO : MAX_AUDIO)) {
            throw new Protocolo.ErrorChat(Protocolo.ARCHIVO_INVALIDO,
                    esFoto ? "La foto ocupa más de 2 MB" : "La nota de voz ocupa más de 1 MB");
        }
        return mime;
    }

    /** Mira la firma del archivo y dice qué es, o null si no es nada permitido. */
    static String tipoReal(byte[] b) {
        if (b == null || b.length < 12) return null;
        if (byteEn(b, 0) == 0xFF && byteEn(b, 1) == 0xD8 && byteEn(b, 2) == 0xFF) return "image/jpeg";
        if (byteEn(b, 0) == 0x89 && empiezaPor(b, 1, "PNG")) return "image/png";
        if (empiezaPor(b, 0, "GIF8")) return "image/gif";
        if (empiezaPor(b, 0, "RIFF") && empiezaPor(b, 8, "WEBP")) return "image/webp";
        if (empiezaPor(b, 4, "ftyp")) return "audio/mp4";   // .m4a: lo que graba Android
        if (empiezaPor(b, 0, "OggS")) return "audio/ogg";
        if (byteEn(b, 0) == 0x1A && byteEn(b, 1) == 0x45 && byteEn(b, 2) == 0xDF && byteEn(b, 3) == 0xA3) {
            return "audio/webm";                             // lo que graba Chrome
        }
        if (empiezaPor(b, 0, "RIFF") && empiezaPor(b, 8, "WAVE")) return "audio/wav";
        if (empiezaPor(b, 0, "ID3")) return "audio/mpeg";
        return null;
    }

    private static int byteEn(byte[] b, int posicion) {
        return b[posicion] & 0xFF; // los byte de Java van de -128 a 127: así quedan de 0 a 255
    }

    private static boolean empiezaPor(byte[] b, int desde, String letras) {
        for (int i = 0; i < letras.length(); i++) {
            if (b[desde + i] != (byte) letras.charAt(i)) return false;
        }
        return true;
    }
}
