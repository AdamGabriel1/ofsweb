#!/usr/bin/env bash
# Smoke test do site de exemplo examples/site/app.ofs (porta 8081).
# Verifica health, pagina estatica e validacao da API de contato.
set -uo pipefail
trap '' PIPE
cd "$(dirname "$0")/.."
OFS="${OFS:-ofs}"
status=0
port=8081
errlog="tests/.site_err.$$"

OFS_CRYSTALLIZE=0 NO_COLOR=1 OFS_PROGRESS=plain "$OFS" run examples/site/app.ofs >/dev/null 2>"$errlog" &
pid=$!
cleanup() {
  kill "$pid" 2>/dev/null
  for owner in $(ss -ltnp 2>/dev/null | grep ":$port " | grep -o 'pid=[0-9]*' | cut -d= -f2); do
    kill "$owner" 2>/dev/null
  done
  rm -f "$errlog"
}
trap cleanup EXIT

for _ in $(seq 1 100); do
  if (exec 3<>/dev/tcp/127.0.0.1/$port) 2>/dev/null; then break; fi
  sleep 0.2
done

# Envia bytes de $1 e devolve a resposta sem CR, lendo ate o servidor fechar (5 s).
request() {
  exec 3<>/dev/tcp/127.0.0.1/$port
  printf '%b' "$1" >&3
  timeout 5 cat <&3 2>/dev/null | tr -d '\r'
  exec 3<&-
}

check() {  # $1 nome, $2 resposta, $3 padrao esperado (grep -E)
  if grep -Eq "$3" <<<"$2"; then echo "PASS $1"; else echo "FAIL $1"; status=1; fi
}

check "SITE health 200" "$(request 'GET /api/health HTTP/1.1\r\nHost: t\r\n\r\n')" '^HTTP/1.1 200'
check "SITE pagina inicial" "$(request 'GET / HTTP/1.1\r\nHost: t\r\n\r\n')" 'Site de exemplo'
check "SITE estilo css" "$(request 'GET /style.css HTTP/1.1\r\nHost: t\r\n\r\n')" '^HTTP/1.1 200'

body='{"nome":"Ana","mensagem":"oi"}'
resp=$(request "POST /api/contato HTTP/1.1\r\nHost: t\r\nContent-Length: ${#body}\r\n\r\n$body")
check "SITE contato valido 201" "$resp" '^HTTP/1.1 201'

body='{"nome":"Ana"}'
resp=$(request "POST /api/contato HTTP/1.1\r\nHost: t\r\nContent-Length: ${#body}\r\n\r\n$body")
check "SITE contato sem mensagem 400" "$resp" '^HTTP/1.1 400'

exit $status
