# ofsweb

HTTP microframework for [OFS](https://github.com/Samwns/Obsidian-Fault-Script) (MVP).

- Routing by method and pattern, with `:name` parameters (`/api/users/:id`). The first matching route wins; a path that matches with another method returns 405 with an `Allow` header. Route matching ignores repeated slashes and a trailing slash (`//hello` and `/hello/` match `/hello`).
- Responses: `text`, `json`, `html` and `respond` (free status and MIME type).
- `json_str` escapes text for use inside JSON strings (it does not add the surrounding quotes).
- Static files from a folder (`static_dir`), GET only, up to 16 MiB per file (larger files return 404).
- Request parser (method, path, raw query, body).
- Socket layer in `lib/ofsweb_sock.ofs`: calls the libc socket functions through `attach {xenolith:...}`. It does not use the OFS `net` module.
- Sequential `serve` (one connection at a time) or `serve_pool` (N threads, native build), bound to `127.0.0.1` by default, HTTP/1.1 keep-alive, idle timeout per connection read.
- Request body read as bytes by `Content-Length` (limit 64 KiB, 413 above it). `req.body` is a string cut at the first NUL byte; for binary data use `body_byte` and `body_len`.
- Request headers read up to the blank line (limit 8192 bytes, 431 above it). A NUL byte in the request line or the headers gets 400.
- `Transfer-Encoding: chunked` is decoded; other codings get 501 without calling the handler.
- Every response carries `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY` and `Referrer-Policy: no-referrer`.
- A `throw` in a handler becomes a generic 500 response; the message goes to stderr.

## Usage

Paths in `attach` are relative to the file that contains them.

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

Full example: `examples/app.ofs` (routes `/`, `/api/users/:id`, `POST /api/echo`, static files). Run it from the repository root, because `static_dir` uses a path relative to the working directory and `public/` is not versioned.

### API in use

| Function | Purpose |
|----------|---------|
| `ofsweb.app()` | Creates the application (idle timeout 5 s, no static folder). |
| `ofsweb.static_dir(app, dir)` | Static folder; an empty string disables it. |
| `ofsweb.idle_timeout(app, secs)` | Seconds without data (per read) before an idle connection is closed; `0` disables the timeout. |
| `ofsweb.total_timeout(app, secs)` | Total deadline, in seconds, to read a whole request (headers and body) on one connection; `0` disables it. Default 30 s. |
| `ofsweb.get` / `ofsweb.post` / `ofsweb.on` | Route registration. |
| `ofsweb.text` / `json` / `html` / `respond` | Response builders. |
| `ofsweb.param(req, name)` | Route parameter value, or `""`. |
| `ofsweb.json_str(s)` | JSON string escaping. |
| `ofsweb.html_esc(s)` | HTML escaping (`& < > " '`) for text and attributes. |
| `ofsweb.render(tpl, chaves, valores)` | Replaces `{{nome}}` with the escaped value (missing name gives empty text; unclosed `{{` is kept literal). |
| `ofsweb.exige` / `exige_tamanho` / `exige_inteiro` / `exige_email` | Form validation: each adds `campo: mensagem` to the `erros` array when the check fails. |
| `ofsweb.body_len(req)` | Body size in bytes (the `Content-Length` announced by the client). |
| `ofsweb.body_byte(req, i)` | Byte `i` of the body as 0..255, or -1 outside `0..body_len-1`. Works with NUL bytes. |
| `ofsweb.serve(app, port)` | Starts the server loop on `127.0.0.1` (returns 2 if the port cannot be bound). |

The request body is available in two forms:

- `req.body` is a string cut to the `Content-Length` announced by the client, but it ends at the first NUL byte (`obsidian` semantics). It can therefore be shorter than the body.
- `ofsweb.body_len(req)` and `ofsweb.body_byte(req, i)` read the complete body as bytes, NUL included. Use them for binary data or any body that may contain NUL.

Request headers are not exposed to handlers (see limitations).

## Requirements

- The `ofs` CLI from the OFS language repository and its runtime `magma.o`.
- If `ofs` is not on `PATH`, you can load the environment written by the local installer (`~/.local/bin/ofs.env`, which sets `OFSCC`, `OFS_RUNTIME` and `OFS_STDLIB`):

```bash
set -a; . ~/.local/bin/ofs.env; set +a
```

- `ss` (iproute2), `timeout` (coreutils) and bash, used by the socket tests.

## Run

```bash
ofs run examples/app.ofs      # serves on http://127.0.0.1:8080
bash tests/run.sh             # test suite
```

`OFS` overrides the `ofs` binary used by the tests (default: `ofs` on `PATH`).

### Tests

`tests/run.sh` runs, in order:

- `tests/test_core.ofs` (routing, parsing, serialization; regression, compared with `tests/expected.txt`);
- `tests/test_bugs.ofs` (former bugs BUG-01 to BUG-05, compared with `tests/expected_bugs.txt`);
- `tests/test_must.ofs` (json_str, dotfiles and static-file rules, compared with `tests/expected_must.txt`);
- `tests/test_idle.sh` (real socket: an idle connection is closed, and the next request gets 200);
- `tests/test_http.sh` (real socket: bind on `127.0.0.1` only; body by `Content-Length` sent in two packets; 65536-byte body accepted; 413 above the limit; POST without `Content-Length` gets an empty body; 431 for headers without a blank line);
- `tests/test_body_bytes.sh` (real socket: a body with NUL bytes is read whole through `body_byte`, including a NUL split across two packets; `Transfer-Encoding` chunked is decoded and calls the handler);
- `tests/test_security.sh` (real socket, `SEC-*` checks: a client that drips bytes is closed by the total deadline; `..` in the static path gets 400, an encoded `..%2f` also gets 400 (the path is decoded first), and percent-decoding in routes and static paths (`%41` matches `/A`, `%2F` does not split a route segment, `%2e%2e` gets 400, `%252e` is not decoded twice, `%00` and CR/LF become `?`); CR/LF in `Content-Type` does not inject a header; security headers on 200 and 404; NUL in the request line or headers gets 400 before the timeout; a `throw` gets 500 without the detail in the response, with the detail in stderr; static file above 16 MiB gets 404; repeated slashes and trailing slash match routes and static files).

The socket scripts use a random port in the 20000-39999 range and need `ss` and `timeout`.

The script exits with status 1 if any check fails. Run `PATH=$HOME/.local/bin:$PATH bash tests/run.sh` (about 2 minutes) and read the PASS/FAIL lines and the exit status (0 means all checks passed).

## Known limitations (current state)

- **Bind address:** `serve` listens on `127.0.0.1` by default. `listen_host` changes it (IPv4 literal); with `0.0.0.0` it is reachable from the network.
- **Limits:** the header (8192 bytes by default) and body (65536 bytes by default) limits are set with `limits`. The static-file limit (16 MiB) is still fixed (`static_max`).
- **Headers up to 8192 bytes:** a request whose header block (through the blank line) does not finish within 8192 bytes gets 431. Bytes after the blank line count towards the body only.
- **Body up to 64 KiB:** a `Content-Length` above 65536 gets 413 right after the headers are read, without reading the body. A client that is still sending may see the connection reset instead of the response.
- **NUL bytes:** a NUL byte in the request line or in the headers gets 400. In the body, NUL is allowed and read by `body_byte`, but `req.body` (the string) still ends at the first NUL.
- **Transfer-Encoding:** `chunked` is decoded (hex size, extensions ignored, data across packets). Other codings get 501 without calling the handler.
- **Invalid `Content-Length`:** a value that is not a number (or a request whose length cannot be read) gets 400.
- **No `Content-Length`:** the body is empty.
- **Threads:** `serve` is sequential. `serve_pool(app, port, workers)` uses `workers` plumes and needs `ofs build` (native); under `ofs run` the accept loop never returns.
- **Two timeouts per connection:** `idle_timeout` (default 5 s) limits the wait between two reads. `total_timeout` (default 30 s) limits the whole request: a client that drips one byte at a time is cut off when the deadline passes, so it cannot keep the single server busy indefinitely. Both can be disabled with `0`.
- **Chunked bodies:** `Transfer-Encoding: chunked` is decoded (hex size, extensions ignored, bodies split across packets). The decoded body is limited by `limits`; raw bytes count against the header+body buffer.
- **Headers:** `header(req, "Name")` reads any request header (case-insensitive). `Request.query` is still the raw string.
- **Handler errors:** a `throw` gets 500 with the generic text `Internal Server Error`, and the message is written to stderr. A native failure (for example a segmentation fault) is not caught and ends the process.
- **Security headers:** `Content-Security-Policy` is not sent, and the three headers above cannot be configured by the application.
- **Static files:**
  - only `GET`;
  - a path ending in `/` maps to `index.html`;
  - only `.html`, `.css`, `.js`, `.json`, `.svg` and `.png` are served; other extensions return 404;
  - any path segment starting with `.` (dotfiles, `.git/`) returns 404;
  - the path is percent-decoded once before these checks (`+` stays `+`; decoded bytes outside 32..126 become `?`, and raw control bytes 0..31 and 127 become `?` too; raw UTF-8 bytes are kept), so `%2e%2e` is a `..` segment and returns 400, and `%2e` is a dotfile and returns 404;
  - `%2F` in a static path becomes `/` (a directory separator), unlike route segments (see ADR 0001, item 3);
  - a `..` segment returns 400;
  - directories return 404;
  - files larger than 16 MiB (16777216 bytes) return 404 without being read; smaller files are read whole into memory for each request.
- **Paths:** route matching ignores empty segments and a trailing slash. Route segments are percent-decoded before matching (the pattern is not), and `%2F` does not split a segment: `/x%2Fy` does not match `/x/y`. Static paths keep repeated slashes, which the file system treats as equivalent.
- **Compatibility change (ADR 0001):** paths are percent-decoded before matching, so a literal `%` in a route or file name no longer matches. `/a%20b` is no longer matched by a route `/a%20b`, and a file `a%20b.css` is no longer served under `/a%20b.css`. To reach a literal `%`, encode it as `%25`: request `/a%2520b` (or `/a%2520b.css`) matches the route `/a%20b` (or serves `a%20b.css`).
- **Malformed request line:** responds 400.
- **Not implemented:** HTTPS, pipelining (a second request in the same packet closes the connection), chunked trailers, regex routes, and sessions outside memory (they are lost on restart). Other `Transfer-Encoding` codings respond 501.

## Phase 2 additions

- **Request headers:** `header(req, "Name")`, case-insensitive.
- **Cookies:** `cookie(req, "name")` reads the `Cookie` header; `set_cookie(res, name, value)` adds `Set-Cookie` with `Path=/; HttpOnly; SameSite=Lax`; `clear_cookie(res, name)` removes it. Names and values accept only `A-Za-z0-9_.-`; others are ignored.
- **Hooks:** `before(app, h)` runs before routing; return `ofsweb.pass()` to continue or a response to short-circuit. `after(app, h)` runs on every response, including 404 and 405.
- **HEAD:** uses the GET route and responds without a body, with the same `Content-Length`.
- **OPTIONS:** without an explicit route, responds 204 with `Allow`. `Allow` includes `HEAD` when GET exists, and `OPTIONS`.
- **Per-app limits and host:** `limits(app, headers, body)` and `listen_host(app, "127.0.0.1")`. An invalid host makes `serve` return 2.

- **Content-Security-Policy:** `content_security_policy(app, policy)` sends the header in every dispatched response (404 and 405 included).

Tests: `tests/test_phase2.ofs` (in-process) and `tests/test_phase2.sh` (sockets). `tests/run.sh` passes the full suite.

## Phase 2, part 2

- **Keep-alive:** HTTP/1.1 keeps the connection open unless the request sends `Connection: close`; HTTP/1.0 closes unless it sends `Connection: keep-alive`. A request followed by extra bytes in the same packet closes the connection.
- **Sessions (in memory):** `session(app, req)` returns a `SessionRef` (cookie `ofs_sid`, 128 random bits); `session_get`, `session_set`, `session_end` and `session_cookie(s, res)` (adds `Set-Cookie` only for new sessions). The store is protected by a `clasp` lock and keeps at most `sess_max` (1000) sessions.
- **Forms:** `form(req, "name")` reads urlencoded bodies; `url_decode(s)`. Bytes outside printable ASCII decode to `?` (multi-byte UTF-8 in `%XX` is not reconstructed). `query(req, "name")` reads a query-string parameter with `+` and `%XX` decoded (`query_param` is an alias).
- **Validation:** `is_int(s)`, `len_between(s, lo, hi)`, `is_email_like(s)` (light check, not RFC 5322).
- **Concurrency:** `serve_pool(app, port, workers)`, native build only (`ofs build`). Handlers must be thread-safe.

Tests: `tests/test_phase2.ofs`, `tests/test_phase2.sh` (includes keep-alive, pipelining and `serve_pool`).
