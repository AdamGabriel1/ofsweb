# ofsweb

Microframework HTTP para [OFS](https://github.com/Samwns/Obsidian-Fault-Script) (MVP).

- Enrutamiento por método y patrón, con parámetros (`/api/users/:id`). Gana la primera ruta que coincide; una ruta que coincide con otro método responde 405 con la cabecera `Allow`. La coincidencia de rutas ignora barras repetidas y la barra final (`//hello` y `/hello/` coinciden con `/hello`).
- Respuestas `text`, `json`, `html` y `respond` (estado y tipo MIME libres).
- `json_str` escapa texto para usarlo dentro de una cadena JSON (no añade las comillas externas).
- Archivos estáticos desde una carpeta (`static_dir`), solo con GET, hasta 16 MiB por archivo (los archivos mayores responden 404).
- Analizador de peticiones (método, ruta, query sin procesar, cuerpo).
- Capa de sockets en `lib/ofsweb_sock.ofs`: llama a las funciones de socket de libc mediante `attach {xenolith:...}`. No usa el módulo `net` de OFS.
- Servidor secuencial (`serve`) o concurrente (`serve_pool`, N hilos, build nativo), ligado a `127.0.0.1` por defecto, keep-alive HTTP/1.1, tiempo de espera de inactividad por lectura en cada conexión.
- Cuerpo de la petición leído como bytes por `Content-Length` (límite de 64 KiB; por encima, 413). `req.body` es una cadena cortada en el primer byte NUL; para datos binarios usa `body_byte` y `body_len`.
- Cabeceras leídas hasta la línea vacía (límite de 8192 bytes; por encima, 431). Un byte NUL en la línea de petición o en las cabeceras responde 400.
- `Transfer-Encoding: chunked` se decodifica; otras codificaciones responden 501 sin llamar al handler.
- Toda respuesta lleva `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY` y `Referrer-Policy: no-referrer`.
- Un `throw` en un handler se convierte en una respuesta 500 genérica; el mensaje va a stderr.

## Uso

Las rutas en `attach` son relativas al archivo que contiene el `attach`.

```ofs
attach {F:lib/ofsweb.ofs}

vein get_user(req: Request) -> Response {
    return ofsweb.json(200, "{\"id\":\"" + ofsweb.json_str(ofsweb.param(req, "id")) + "\"}");
}

core main() {
    forge app = ofsweb.app();
    ofsweb.static_dir(app, "public/");
    ofsweb.idle_timeout(app, 5);
    ofsweb.get(app, "/api/users/:id", get_user);
    ofsweb.serve(app, 8080);
}
```

Ejemplo completo: `examples/app.ofs` (rutas `/`, `/api/users/:id`, `POST /api/echo` y archivos estáticos). Ejecútalo desde la raíz del repositorio, porque `static_dir` usa una ruta relativa al directorio de trabajo y la carpeta `public/` no está versionada.

### API utilizada

| Función | Finalidad |
|---------|-----------|
| `ofsweb.app()` | Crea la aplicación (tiempo de espera de inactividad de 5 s, sin carpeta estática). |
| `ofsweb.static_dir(app, dir)` | Carpeta estática; una cadena vacía la desactiva. |
| `ofsweb.idle_timeout(app, secs)` | Segundos sin datos (por lectura) antes de cerrar una conexión inactiva; `0` desactiva el tiempo de espera. |
| `ofsweb.total_timeout(app, secs)` | Plazo total, en segundos, para leer la petición completa (cabeceras y cuerpo) de una conexión; `0` lo desactiva. Por defecto 30 s. |
| `ofsweb.get` / `ofsweb.post` / `ofsweb.on` | Registro de rutas. |
| `ofsweb.text` / `json` / `html` / `respond` | Constructores de respuesta. |
| `ofsweb.param(req, name)` | Valor de parámetro de ruta, o `""`. |
| `ofsweb.json_str(s)` | Escape de cadenas para JSON. |
| `ofsweb.body_len(req)` | Tamaño del cuerpo en bytes (el `Content-Length` que indica el cliente). |
| `ofsweb.body_byte(req, i)` | Byte `i` del cuerpo como 0..255, o -1 fuera de `0..body_len-1`. Funciona con bytes NUL. |
| `ofsweb.serve(app, port)` | Inicia el bucle del servidor en `127.0.0.1` (devuelve 2 si no se puede abrir el puerto). |

El cuerpo de la petición está disponible en dos formas:

- `req.body` es una cadena recortada al `Content-Length` que indica el cliente, pero termina en el primer byte NUL (semántica de `obsidian`). Por eso puede ser más corta que el cuerpo.
- `ofsweb.body_len(req)` y `ofsweb.body_byte(req, i)` leen el cuerpo completo como bytes, incluido NUL. Úsalos para datos binarios o cuerpos que puedan contener NUL.

Las cabeceras de la petición no se exponen a los handlers (ver limitaciones).

## Requisitos

- El `ofs` (CLI) del repositorio del lenguaje OFS y su runtime `magma.o`.
- Si `ofs` no está en el `PATH`, carga el entorno generado por el instalador local (`~/.local/bin/ofs.env`, que define `OFSCC`, `OFS_RUNTIME` y `OFS_STDLIB`):

```bash
set -a; . ~/.local/bin/ofs.env; set +a
```

- `ss` (iproute2), `timeout` (coreutils) y bash, usados por las pruebas de socket.

## Ejecutar

```bash
ofs run examples/app.ofs      # sirve en http://127.0.0.1:8080
bash tests/run.sh             # suite de pruebas
```

`OFS` sobrescribe el binario `ofs` usado por las pruebas (por defecto: `ofs` del `PATH`).

### Pruebas

`tests/run.sh` ejecuta, en este orden:

- `tests/test_core.ofs` (enrutamiento, análisis, serialización; regresión, comparada con `tests/expected.txt`);
- `tests/test_bugs.ofs` (errores BUG-01 a BUG-05, comparados con `tests/expected_bugs.txt`);
- `tests/test_must.ofs` (json_str, dotfiles y reglas de archivos estáticos, comparados con `tests/expected_must.txt`);
- `tests/test_idle.sh` (socket real: una conexión inactiva se cierra y la siguiente petición recibe 200);
- `tests/test_http.sh` (socket real: bind solo en `127.0.0.1`; cuerpo por `Content-Length` enviado en dos paquetes; cuerpo de 65536 bytes aceptado; 413 por encima del límite; POST sin `Content-Length` recibe cuerpo vacío; 431 para cabeceras sin línea vacía);
- `tests/test_body_bytes.sh` (socket real: cuerpo con bytes NUL leído completo por `body_byte`, incluido un NUL dividido en dos paquetes; `Transfer-Encoding` chunked se decodifica y llama al handler);
- `tests/test_security.sh` (socket real, comprobaciones `SEC-*`: un cliente que envía bytes poco a poco se cierra por el plazo total; `..` en la ruta estática recibe 400, `..%2f` codificado también recibe 400 (la ruta se decodifica antes), y la decodificación de porcentaje en rutas y estáticos (`%41`, `%2F` no separa segmento de ruta, `%2e%2e` recibe 400, `%252e` no se decodifica dos veces, `%00` y CR/LF se convierten en `?`); CR/LF en `Content-Type` no inyecta cabeceras; cabeceras de seguridad en 200 y 404; NUL en la línea de petición o en las cabeceras recibe 400 antes del timeout; un `throw` recibe 500 sin el detalle en la respuesta, con el detalle en stderr; archivo estático por encima de 16 MiB recibe 404; barras repetidas y barra final coinciden en rutas y estáticos).

Los scripts de socket usan un puerto aleatorio en el rango 20000-39999 y necesitan `ss` y `timeout`.

El script termina con estado 1 si alguna verificación falla. Ejecute `PATH=$HOME/.local/bin:$PATH bash tests/run.sh` (unos 2 minutos) y lea las líneas PASS/FAIL y el estado de salida (0 significa que todas las verificaciones pasaron).

## Limitaciones conocidas (estado actual)

- **Dirección de escucha:** por defecto `serve` escucha en `127.0.0.1`. `listen_host` cambia la dirección (IPv4 literal); con `0.0.0.0` queda accesible desde la red.
- **Límites:** los límites de cabeceras (8192 bytes por defecto) y de cuerpo (65536 bytes por defecto) se cambian con `limits`. El límite de archivo estático (16 MiB) sigue fijo (`static_max`).
- **Cabeceras hasta 8192 bytes:** una petición cuyo bloque de cabeceras (hasta la línea vacía) no termina dentro de 8192 bytes recibe 431. Los bytes después de la línea vacía cuentan solo para el cuerpo.
- **Cuerpo hasta 64 KiB:** un `Content-Length` por encima de 65536 recibe 413 justo después de leer las cabeceras, sin leer el cuerpo. Un cliente que todavía esté enviando puede ver la conexión reiniciada en lugar de la respuesta.
- **Bytes NUL:** NUL en la línea de petición o en las cabeceras recibe 400. En el cuerpo, NUL se acepta y lo lee `body_byte`, pero `req.body` (la cadena) sigue terminando en el primer NUL.
- **Transfer-Encoding:** `chunked` se decodifica (tamaño hex, extensiones ignoradas, datos en varios paquetes). Otras codificaciones reciben 501 sin llamar al handler.
- **`Content-Length` no válido:** un valor que no es número (o que no se puede leer) recibe 400.
- **Sin `Content-Length`:** el cuerpo queda vacío.
- **Hilos:** `serve` es secuencial. `serve_pool(app, puerto, workers)` usa `workers` plumes y requiere `ofs build` (nativo); con `ofs run` el bucle de accept nunca termina.
- **Dos tiempos de espera por conexión:** `idle_timeout` (por defecto 5 s) limita la espera entre dos lecturas. `total_timeout` (por defecto 30 s) limita la petición completa: un cliente que envía un byte a la vez se corta al pasar el plazo, así que no mantiene ocupado el único servidor indefinidamente. Ambos se desactivan con `0`.
- **Cabeceras:** `header(req, "Nombre")` lee cualquier cabecera (sin distinguir mayúsculas). `Request.query` sigue siendo la cadena sin procesar.
- **Errores de handler:** un `throw` recibe 500 con el texto genérico `Internal Server Error`, y el mensaje se escribe en stderr. Un fallo nativo (por ejemplo, un segmentation fault) no se captura y termina el proceso.
- **Cabeceras de seguridad:** `Content-Security-Policy` no se envía, y las tres cabeceras anteriores no son configurables por la aplicación.
- **Archivos estáticos:**
  - solo `GET`;
  - una ruta que termina en `/` se convierte en `index.html`;
  - solo se sirven las extensiones `.html`, `.css`, `.js`, `.json`, `.svg` y `.png`; las demás responden 404;
  - cualquier segmento de la ruta que empiece por `.` (dotfiles, `.git/`) responde 404;
  - la ruta se decodifica una vez antes de estas reglas (`+` se mantiene; los bytes decodificados fuera de 32..126 pasan a `?`, y los bytes de control brutos 0..31 y 127 también pasan a `?`; el UTF-8 bruto se mantiene), así que `%2e%2e` es un segmento `..` y responde 400, y `%2e` es un dotfile y responde 404;
  - `%2F` en una ruta estática pasa a `/` (separador de directorio), a diferencia de los segmentos de ruta (ver ADR 0001, punto 3);
  - un segmento `..` responde 400;
  - los directorios responden 404;
  - los archivos mayores de 16 MiB (16777216 bytes) responden 404 sin leerse; los archivos menores se leen completos en memoria en cada petición.
- **Rutas:** la coincidencia de rutas ignora segmentos vacíos y la barra final. Los segmentos de ruta se decodifican por porcentaje antes de comparar (el patrón no); `%2F` no separa segmentos, así que `/x%2Fy` no coincide con `/x/y`. En los estáticos se mantienen las barras repetidas, que el sistema de archivos trata como equivalentes.
- **Cambio de compatibilidad (ADR 0001):** la ruta se decodifica por porcentaje antes de comparar, así que un `%` literal en una ruta o nombre de archivo deja de coincidir. `/a%20b` ya no coincide con la ruta `/a%20b`, y el archivo `a%20b.css` ya no se sirve en `/a%20b.css`. Para llegar a un `%` literal, codifíquelo como `%25`: la petición `/a%2520b` (o `/a%2520b.css`) coincide con la ruta `/a%20b` (o sirve `a%20b.css`).
- **Línea de petición malformada:** responde 400.
- **No implementado:** HTTPS, pipelining (una segunda petición en el mismo paquete cierra la conexión), trailers de chunked, rutas por expresión regular y sesiones fuera de la memoria (se pierden al reiniciar). Otras codificaciones de `Transfer-Encoding` responden 501.

## Novedades de la fase 2

- **Cabeceras de la petición:** `header(req, "Nombre")`, sin distinguir mayúsculas.
- **Cookies:** `cookie(req, "nombre")` lee la cabecera `Cookie`; `set_cookie(res, nombre, valor)` añade `Set-Cookie` con `Path=/; HttpOnly; SameSite=Lax`; `clear_cookie(res, nombre)` la borra. Nombres y valores solo admiten `A-Za-z0-9_.-`; otros se ignoran.
- **Hooks:** `before(app, h)` corre antes del enrutamiento; devuelve `ofsweb.pass()` para seguir o una respuesta para cortar. `after(app, h)` corre en toda respuesta, incluidas 404 y 405.
- **HEAD:** usa la ruta GET y responde sin cuerpo, con el mismo `Content-Length`.
- **OPTIONS:** sin ruta explícita, responde 204 con `Allow`. El `Allow` incluye `HEAD` cuando hay GET, y `OPTIONS`.
- **Límites y host por aplicación:** `limits(app, cabeceras, cuerpo)` y `listen_host(app, "127.0.0.1")`. Un host inválido hace que `serve` devuelva 2.

Pruebas: `tests/test_phase2.ofs` (en proceso) y `tests/test_phase2.sh` (socket). `tests/run.sh` pasa 50 verificaciones.

## Fase 2, parte 2

- **Keep-alive:** HTTP/1.1 mantiene la conexión abierta, salvo `Connection: close` en la petición; HTTP/1.0 cierra, salvo `Connection: keep-alive`. Si sobran bytes en el mismo paquete (pipelining), la conexión se cierra.
- **Sesiones (en memoria):** `session(app, req)` devuelve un `SessionRef` (cookie `ofs_sid`, 128 bits aleatorios); `session_get`, `session_set`, `session_end` y `session_cookie(s, res)` (añade `Set-Cookie` solo en sesiones nuevas). El almacén usa un bloqueo `clasp` y guarda como máximo `sess_max` (1000) sesiones.
- **Formularios:** `form(req, "nombre")` lee cuerpos urlencoded; `url_decode(s)`. Los bytes fuera de ASCII imprimible se decodifican como `?` (UTF-8 en `%XX` no se reconstruye). `query(req, "nombre")` lee un parámetro de la query string con `+` y `%XX` decodificados (`query_param` es un alias).
- **Validación:** `is_int(s)`, `len_between(s, lo, hi)`, `is_email_like(s)` (comprobación ligera, no es RFC 5322).
- **Concurrencia:** `serve_pool(app, puerto, workers)`, solo con build nativo (`ofs build`). Los handlers deben ser thread-safe.

Pruebas: `tests/test_phase2.ofs` y `tests/test_phase2.sh` (incluye keep-alive, pipelining y `serve_pool`).
