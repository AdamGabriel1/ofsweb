#!/usr/bin/env bash
# Corpo como bytes e Transfer-Encoding:
#   CA-B01: corpo com NUL chega inteiro, byte a byte, ate Content-Length.
#   CA-B02: NUL no corpo recebido em dois pacotes continua contado.
#   CA-B03: Transfer-Encoding chunked e decodificado e o handler roda (fase 2);
#           outra codificacao responde 501 (coberto em test_phase2.sh).
set -uo pipefail
trap '' PIPE
cd "$(dirname "$0")/.."
OFS="${OFS:-ofs}"
status=0
port=$((20000 + RANDOM % 20000))
server="tests/.body_bytes_server.$$.ofs"
sed "s/__PORT__/$port/" tests/body_bytes_server.tpl.ofs > "$server"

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

# Envia os bytes de $1 (sequencias \000 e \r\n interpretadas) e devolve a resposta.
# A resposta vai para um arquivo: bytes NUL nao cabem em variavel do bash.
out="$(dirname "$server")/.body_bytes_resp.$$"
request() {
  exec 3<>/dev/tcp/127.0.0.1/$port
  printf "$1" >&3
  timeout 5 cat <&3 >"$out" 2>/dev/null
  exec 3<&-
  tr -d '\r' <"$out"
}
trap 'cleanup; rm -f "$out"' EXIT

# CA-B01: "a", NUL, "b", NUL, "c" (5 bytes): len=5, 2 NULs, soma 97+98+99=294, ultimo 'c'=99
resp=$(request 'POST /bytes HTTP/1.1\r\nHost: t\r\nContent-Length: 5\r\n\r\na\000b\000c')
if [[ "$resp" == *'len=5 nul=2 sum=294 last=99 oob=-1' ]]; then
  pass "CA-B01 corpo com NUL lido inteiro (5 bytes, 2 NUL)"
else
  fail "CA-B01 (resposta: $(printf '%s' "$resp" | tail -n 1))"
fi

# CA-B02: NUL dividido entre dois pacotes; "\000" no fim do primeiro pacote
exec 3<>/dev/tcp/127.0.0.1/$port
printf 'POST /bytes HTTP/1.1\r\nHost: t\r\nContent-Length: 6\r\n\r\na\000' >&3
sleep 0.5
printf 'b\000\000c' >&3
timeout 5 cat <&3 >"$out" 2>/dev/null
exec 3<&-
resp=$(tr -d '\r' <"$out")
if [[ "$resp" == *'len=6 nul=3 sum=294 last=99 oob=-1' ]]; then
  pass "CA-B02 NUL em dois pacotes (6 bytes, 3 NUL)"
else
  fail "CA-B02 (resposta: $(printf '%s' "$resp" | tail -n 1))"
fi

# CA-B03: chunked e decodificado e o handler roda (200); a resposta nao e 501
resp=$(request 'POST /count HTTP/1.1\r\nHost: t\r\nTransfer-Encoding: chunked\r\n\r\n5\r\nhello\r\n0\r\n\r\n')
if [[ "$resp" == 'HTTP/1.1 200'* && "$resp" == *'handler called'* ]]; then
  pass "CA-B03 Transfer-Encoding chunked decodificado e handler chamado"
else
  fail "CA-B03 (esperado 200; resposta: $(printf '%s' "$resp" | head -n 1))"
fi

exit $status
