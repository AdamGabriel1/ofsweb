# ofsweb

HTTP microframework for [OFS](https://github.com/Samwns/Obsidian-Fault-Script) (MVP).

- Routing by method and pattern, with `:name` parameters (`/api/users/:id`). The first matching route wins; a path that matches with another method returns 405 with an `Allow` header. Route matching ignores repeated slashes and a trailing slash (`//hello` and `/hello/` match `/hello`).
- Responses: `text`, `json`, `html` and `respond` (free status and MIME type).
- `json_str` escapes text for use inside JSON strings (it does not add the surrounding quotes).
- Static files from a folder (`static_dir`), GET only, up to 16 MiB per file (larger files return 404).
- Request parser (method, path, raw query, body).
- Socket layer in `lib/ofsweb_sock.ofs`: calls the libc socket functions through `attach {xenolith:...}`. It does not use the OFS `net` module.
- Sequential server (one connection at a time), bound to `127.0.0.1` only, `Connection: close`, idle timeout per connection read.
- Request body read as bytes by `Content-Length` (limit 64 KiB, 413 above it). `req.body` is a string cut at the first NUL byte; for binary data use `body_byte` and `body_len`.
- Request headers read up to the blank line (limit 8192 bytes, 431 above it). A NUL byte in the request line or the headers gets 400.
- `Transfer-Encoding` in the request gets 501 without calling the handler (chunked bodies are not decoded).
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
- `tests/test_body_bytes.sh` (real socket: a body with NUL bytes is read whole through `body_byte`, including a NUL split across two packets; `Transfer-Encoding` gets 501 without calling the handler);
- `tests/test_security.sh` (real socket, `SEC-*` checks: a client that drips bytes is closed by the total deadline; `..` in the static path gets 400 and an encoded `..%2f` gets 404; CR/LF in `Content-Type` does not inject a header; security headers on 200 and 404; NUL in the request line or headers gets 400 before the timeout; a `throw` gets 500 without the detail in the response, with the detail in stderr; static file above 16 MiB gets 404; repeated slashes and trailing slash match routes and static files).

The socket scripts use a random port in the 20000-39999 range and need `ss` and `timeout`.

The script exits with status 1 if any check fails. Last full run of this state (2026-12-04): every check printed PASS and the exit status was 0.

## Known limitations (current state)

- **Bind address:** `serve` listens only on `127.0.0.1`. There is no option to choose another address.
- **Fixed limits:** the header limit (8192 bytes), the body limit (65536 bytes) and the static-file limit (16 MiB) are internal constants in `lib/ofsweb.ofs` (`hdr_max`, `body_max`, `static_max`). The application cannot change them yet.
- **Headers up to 8192 bytes:** a request whose header block (through the blank line) does not finish within 8192 bytes gets 431. Bytes after the blank line count towards the body only.
- **Body up to 64 KiB:** a `Content-Length` above 65536 gets 413 right after the headers are read, without reading the body. A client that is still sending may see the connection reset instead of the response.
- **NUL bytes:** a NUL byte in the request line or in the headers gets 400. In the body, NUL is allowed and read by `body_byte`, but `req.body` (the string) still ends at the first NUL.
- **Transfer-Encoding:** a request with `Transfer-Encoding` gets 501 and the handler is not called. Chunked bodies are not decoded.
- **Invalid `Content-Length`:** a value that is not a number (or a request whose length cannot be read) gets 400.
- **No `Content-Length`:** the body is empty.
- **One client at a time:** the server is sequential, with no threads.
- **Two timeouts per connection:** `idle_timeout` (default 5 s) limits the wait between two reads. `total_timeout` (default 30 s) limits the whole request: a client that drips one byte at a time is cut off when the deadline passes, so it cannot keep the single server busy indefinitely. Both can be disabled with `0`.
- **No request headers:** `Request` has no headers field and there is no accessor for them. `Request.query` is the raw string; there is no helper to read it by name.
- **Handler errors:** a `throw` gets 500 with the generic text `Internal Server Error`, and the message is written to stderr. A native failure (for example a segmentation fault) is not caught and ends the process.
- **Security headers:** `Content-Security-Policy` is not sent, and the three headers above cannot be configured by the application.
- **Static files:**
  - only `GET`;
  - a path ending in `/` maps to `index.html`;
  - only `.html`, `.css`, `.js`, `.json`, `.svg` and `.png` are served; other extensions return 404;
  - any path segment starting with `.` (dotfiles, `.git/`) returns 404;
  - a `..` segment returns 400;
  - directories return 404;
  - files larger than 16 MiB (16777216 bytes) return 404 without being read; smaller files are read whole into memory for each request.
- **Paths:** route matching ignores empty segments and a trailing slash. Static paths keep repeated slashes, which the file system treats as equivalent.
- **Malformed request line:** responds 400.
- **Not implemented:** `HEAD`, `OPTIONS`, HTTPS, cookies, sessions, middleware, keep-alive, chunked requests, regex routes.
