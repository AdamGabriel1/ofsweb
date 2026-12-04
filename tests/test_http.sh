#!/usr/bin/env bash
# Testes de socket real do ofsweb (camada lib/ofsweb_sock.ofs):
#   bind so em 127.0.0.1; POST com corpo por Content-Length (em dois pacotes);
#   corpo acima do teto (64 KiB) -> 413; cabecalhos sem fim -> 431; POST sem
#   Content-Length -> corpo vazio.
set -uo pipefail
trap '' PIPE
cd "$(dirname "$0")/.."
OFS="${OFS:-ofs}"
status=0
port=$((20000 + RANDOM % 20000))
server="tests/.http_server.$$.ofs"
sed "s/__PORT__/$port/" tests/http_server.tpl.ofs > "$server"

OFS_CRYSTALLIZE=0 NO_COLOR=1 OFS_PROGRESS=plain "$OFS" run "$server" >/dev/null &
pid=$!
# `ofs run` delega a um processo filho (ofscc) que segura a porta: encerra o dono da porta.
cleanup() {
  rm -f "$server"
  kill "$pid" 2>/dev/null
  for owner in $(ss -ltnp 2>/dev/null | grep ":$port " | grep -o 'pid=[0-9]*' | cut -d= -f2); do
    kill "$owner" 2>/dev/null
  done
}
trap cleanup EXIT

for _ in $(seq 1 100); do
  if (exec 3<>/dev/tcp/127.0.0.1/$port) 2>/dev/null; then break; fi
  sleep 0.2
done

pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; status=1; }

# CA-BIND: escuta so em 127.0.0.1 (nada em 0.0.0.0, [::] ou *)
listen_addrs=$(ss -ltn "sport = :$port" 2>/dev/null | awk 'NR>1 {print $4}')
if [ "$listen_addrs" = "127.0.0.1:$port" ]; then
  pass "CA-BIND (ss: $listen_addrs)"
else
  fail "CA-BIND (ss mostrou: '$listen_addrs')"
fi

# Envia o texto de $1 e devolve a resposta completa (o servidor fecha a conexao).
request() {
  local resp
  exec 3<>/dev/tcp/127.0.0.1/$port
  printf '%b' "$1" >&3
  resp=$(timeout 5 cat <&3 2>/dev/null)
  exec 3<&-
  printf '%s' "$resp"
}

# CA-M01-a: corpo de 20 bytes por Content-Length, enviado em dois pacotes
exec 3<>/dev/tcp/127.0.0.1/$port
printf 'POST /echo HTTP/1.1\r\nHost: t\r\nContent-Length: 20\r\n\r\n0123456789' >&3
sleep 0.5
printf 'abcdefghij' >&3
resp=$(timeout 5 cat <&3 2>/dev/null)
exec 3<&-
if [[ "$resp" == *'len=20 body=0123456789abcdefghij'* ]]; then
  pass "CA-M01-a corpo de 20 bytes em dois pacotes"
else
  fail "CA-M01-a (resposta: $(printf '%s' "$resp" | tr -d '\r' | tail -n 1))"
fi

# CA-M01-d: corpo de exatamente 64 KiB (o teto) e aceito
big=$(head -c 65536 /dev/zero | tr '\0' 'a')
resp=$(request "POST /echo HTTP/1.1\r\nHost: t\r\nContent-Length: 65536\r\n\r\n$big")
if [[ "$resp" == 'HTTP/1.1 200'* && "$resp" == *'len=65536'* ]]; then
  pass "CA-M01-d corpo no teto (65536) aceito"
else
  fail "CA-M01-d (teto aceito)"
fi

# CA-M01-b: Content-Length acima do teto -> 413, sem invocar o handler
resp=$(request "POST /echo HTTP/1.1\r\nHost: t\r\nContent-Length: 70000\r\n\r\n")
if [[ "$resp" == 'HTTP/1.1 413'* ]]; then
  pass "CA-M01-b corpo acima do teto -> 413"
else
  fail "CA-M01-b (esperado 413)"
fi

# CA-M01-c: POST sem Content-Length -> corpo vazio
resp=$(request "POST /echo HTTP/1.1\r\nHost: t\r\n\r\n")
if [[ "$resp" == *'len=0 body=' ]]; then
  pass "CA-M01-c sem Content-Length -> corpo vazio"
else
  fail "CA-M01-c (corpo vazio)"
fi

# CA-M02-a: cabecalhos sem \r\n\r\n acima de 8192 bytes -> 431
junk=$(head -c 9000 /dev/zero | tr '\0' 'a')
resp=$(request "GET / HTTP/1.1\r\nX-Longo: $junk")
if [[ "$resp" == 'HTTP/1.1 431'* ]]; then
  pass "CA-M02-a cabecalhos sem fim -> 431"
else
  fail "CA-M02-a (esperado 431)"
fi

exit $status
