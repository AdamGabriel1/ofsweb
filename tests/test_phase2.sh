#!/usr/bin/env bash
# Testes de socket da fase 2: HEAD sem corpo, OPTIONS, cookies de ida e volta,
# limite de corpo por aplicacao (100 bytes) e endereco de escuta invalido.
set -uo pipefail
trap '' PIPE
cd "$(dirname "$0")/.."
OFS="${OFS:-ofs}"
status=0
port=$((20000 + RANDOM % 20000))
server="tests/.phase2_server.$$.ofs"
sed "s/__PORT__/$port/" tests/phase2_server.tpl.ofs > "$server"

OFS_CRYSTALLIZE=0 NO_COLOR=1 OFS_PROGRESS=plain "$OFS" run "$server" >/dev/null 2>&1 &
pid=$!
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

# Envia o texto de $1 e deixa a resposta crua em RESP (sem $(...), que removeria o \r\n final).
request() {
  exec 3<>/dev/tcp/127.0.0.1/$port
  printf '%b' "$1" >&3
  RESP=$(timeout 5 cat <&3 2>/dev/null; printf '#')
  exec 3<&-
  RESP="${RESP%#}"
}

# HEAD: cabecalhos com Content-Length do GET, sem corpo
request "HEAD /hello HTTP/1.1\r\nHost: t\r\n\r\n"
resp="$RESP"
body_part="${resp#*$'\r\n\r\n'}"
# o corpo e tudo depois do primeiro \r\n\r\n: em HEAD deve ser vazio, e a resposta termina nos cabecalhos
if [[ "$resp" == *"HTTP/1.1 200 OK"* ]] && [[ "$resp" == *$'\r\n\r\n' ]] && [ "$body_part" != "$resp" ] && [ -z "$body_part" ] && [[ "$resp" == *"Content-Length: 8"* ]]; then
  pass "HEAD sem corpo, Content-Length do GET"
else
  fail "HEAD (resposta: $resp)"
fi

# OPTIONS: 204 com Allow
request "OPTIONS /hello HTTP/1.1\r\nHost: t\r\n\r\n"
resp="$RESP"
if [[ "$resp" == *"HTTP/1.1 204 No Content"* ]] && [[ "$resp" == *"Allow: GET, HEAD, OPTIONS"* ]]; then
  pass "OPTIONS 204 com Allow"
else
  fail "OPTIONS (resposta: $resp)"
fi

# Set-Cookie chega ao cliente com os atributos padrao
request "GET /login HTTP/1.1\r\nHost: t\r\n\r\n"
resp="$RESP"
if [[ "$resp" == *"Set-Cookie: sid=xyz; Path=/; HttpOnly; SameSite=Lax"* ]]; then
  pass "Set-Cookie com HttpOnly e SameSite"
else
  fail "Set-Cookie (resposta: $resp)"
fi

# Cookie enviado pelo cliente volta no handler
request "GET /eco HTTP/1.1\r\nHost: t\r\nCookie: a=1; sid=xyz\r\n\r\n"
resp="$RESP"
if [[ "$resp" == *"sid=xyz"* ]]; then
  pass "cookie lido no handler"
else
  fail "cookie (resposta: $resp)"
fi

# limite de corpo por aplicacao: 100 bytes aceitos, 101 -> 413
body100=$(printf 'a%.0s' $(seq 1 100))
request "POST /hello HTTP/1.1\r\nHost: t\r\nContent-Length: 100\r\n\r\n$body100"
resp="$RESP"
if [[ "$resp" != *"HTTP/1.1 413"* && "$resp" == *"HTTP/1.1 "* ]]; then
  pass "corpo de 100 bytes aceito pelo limite"
else
  fail "corpo de 100 bytes (resposta: ${resp:0:80})"
fi
request "POST /hello HTTP/1.1\r\nHost: t\r\nContent-Length: 101\r\n\r\n"
resp="$RESP"
if [[ "$resp" == *"HTTP/1.1 413"* ]]; then
  pass "corpo de 101 bytes -> 413 pelo limite da aplicacao"
else
  fail "limite de 101 bytes (resposta: ${resp:0:80})"
fi

# Transfer-Encoding: chunked decodificado (corpo e tamanho corretos)
request "POST /echo HTTP/1.1\r\nHost: t\r\nTransfer-Encoding: chunked\r\n\r\n5\r\nhello\r\n6\r\n world\r\n0\r\n\r\n"
if [[ "$RESP" == *"len=11 body=hello world"* ]]; then
  pass "chunked decodificado (hello world)"
else
  fail "chunked basico (resposta: ${RESP:0:120})"
fi

# tamanho em hex maiusculo com extensao ";ext=1"
request "POST /echo HTTP/1.1\r\nHost: t\r\nTransfer-Encoding: chunked\r\n\r\nA;ext=1\r\n0123456789\r\n0\r\n\r\n"
if [[ "$RESP" == *"len=10 body=0123456789"* ]]; then
  pass "chunked com hex maiusculo e extensao"
else
  fail "chunked hex (resposta: ${RESP:0:120})"
fi

# chunked dividido em dois pacotes
exec 3<>/dev/tcp/127.0.0.1/$port
printf 'POST /echo HTTP/1.1\r\nHost: t\r\nTransfer-Encoding: chunked\r\n\r\n3\r\nabc\r\n' >&3
sleep 0.5
printf '2\r\nde\r\n0\r\n\r\n' >&3
RESP=$(timeout 5 cat <&3 2>/dev/null; printf '#')
exec 3<&-
RESP="${RESP%#}"
if [[ "$RESP" == *"len=5 body=abcde"* ]]; then
  pass "chunked em dois pacotes"
else
  fail "chunked em pacotes (resposta: ${RESP:0:120})"
fi

# tamanho invalido -> 400
request "POST /echo HTTP/1.1\r\nHost: t\r\nTransfer-Encoding: chunked\r\n\r\nzz\r\nabc\r\n0\r\n\r\n"
if [[ "$RESP" == *"HTTP/1.1 400"* ]]; then
  pass "chunked com tamanho invalido -> 400"
else
  fail "chunked invalido (resposta: ${RESP:0:80})"
fi

# outra codificacao -> 501
request "POST /echo HTTP/1.1\r\nHost: t\r\nTransfer-Encoding: gzip, chunked\r\n\r\n0\r\n\r\n"
if [[ "$RESP" == *"HTTP/1.1 501"* ]]; then
  pass "codificacao nao suportada -> 501"
else
  fail "codificacao (resposta: ${RESP:0:80})"
fi

# corpo decodificado acima do limite de 100 bytes -> 413
request "POST /echo HTTP/1.1\r\nHost: t\r\nTransfer-Encoding: chunked\r\n\r\n40\r\n$(printf 'x%.0s' $(seq 1 64))\r\n25\r\n$(printf 'y%.0s' $(seq 1 37))\r\n0\r\n\r\n"
if [[ "$RESP" == *"HTTP/1.1 413"* ]]; then
  pass "chunked acima do limite -> 413"
else
  fail "chunked acima do limite (resposta: ${RESP:0:80})"
fi


# Le uma resposta HTTP completa do fd 3 (cabecalhos e Content-Length) para RESP.
read_response() {
  RESP=""
  local line cl=0 body=""
  while IFS= read -r -t 3 line <&3; do
    line=${line%$'\r'}
    [ -z "$line" ] && break
    RESP+="$line"$'\n'
    case "${line,,}" in content-length:*) cl=${line#*:}; cl=${cl// /};; esac
  done
  if [ "$cl" -gt 0 ] 2>/dev/null; then
    IFS= read -r -t 3 -N "$cl" body <&3
    RESP+="$body"
  fi
}

# G keep-alive: duas requisicoes na mesma conexao; a segunda pede Connection: close
exec 3<>/dev/tcp/127.0.0.1/$port
printf 'GET /hello HTTP/1.1\r\nHost: t\r\n\r\n' >&3
read_response
ka1="$RESP"
printf 'GET /hello HTTP/1.1\r\nHost: t\r\nConnection: close\r\n\r\n' >&3
read_response
ka2="$RESP"
read -t 2 -r _ <&3; ka_eof=$?
exec 3<&-
if [[ "$ka1" == *"HTTP/1.1 200"* && "$ka1" == *"Connection: keep-alive"* && "$ka1" == *"ola GET"* ]]; then
  pass "keep-alive: primeira resposta mantem a conexao"
else
  fail "keep-alive primeira (resposta: ${ka1:0:160})"
fi
if [[ "$ka2" == *"HTTP/1.1 200"* && "$ka2" == *"Connection: close"* ]] && [ "$ka_eof" -eq 1 ]; then
  pass "keep-alive: Connection: close na segunda fecha a conexao"
else
  fail "keep-alive segunda (eof=$ka_eof, resposta: ${ka2:0:160})"
fi

# HTTP/1.0 sem keep-alive explicito fecha depois da resposta
exec 3<>/dev/tcp/127.0.0.1/$port
printf 'GET /hello HTTP/1.0\r\nHost: t\r\n\r\n' >&3
read_response
read -t 2 -r _ <&3; h10_eof=$?
exec 3<&-
if [[ "$RESP" == *"Connection: close"* ]] && [ "$h10_eof" -eq 1 ]; then
  pass "HTTP/1.0 fecha por padrao"
else
  fail "HTTP/1.0 (eof=$h10_eof)"
fi

# pipelining (dois pedidos no mesmo envio) fecha a conexao apos a primeira resposta
exec 3<>/dev/tcp/127.0.0.1/$port
printf 'GET /hello HTTP/1.1\r\nHost: t\r\n\r\nGET /hello HTTP/1.1\r\nHost: t\r\n\r\n' >&3
read_response
pl1="$RESP"
read -t 2 -r _ <&3; pl_eof=$?
exec 3<&-
if [[ "$pl1" == *"HTTP/1.1 200"* && "$pl1" == *"Connection: close"* && "$pl_eof" -eq 1 ]]; then
  pass "pipelining: conexao fechada apos a primeira resposta"
else
  fail "pipelining (eof=$pl_eof, resposta: ${pl1:0:120})"
fi

cleanup
trap - EXIT

# C concorrencia: servidor com serve_pool (ofs build). Uma conexao ociosa nao
# pode travar a segunda, que deve ser atendida logo.
pport=$((20000 + RANDOM % 20000))
pool_src="tests/.phase2_pool.$$.ofs"
pool_bin="tests/.phase2_pool_bin.$$"
sed "s/__PORT__/$pport/" tests/phase2_pool.tpl.ofs > "$pool_src"
if "$OFS" build "$pool_src" -o "$pool_bin" >/dev/null 2>&1; then
  "$pool_bin" >/dev/null 2>&1 &
  ppid=$!
  for _ in $(seq 1 100); do
    if (exec 3<>/dev/tcp/127.0.0.1/$pport) 2>/dev/null; then break; fi
    sleep 0.2
  done
  # conexao ociosa: abre e nao envia nada
  exec 4<>/dev/tcp/127.0.0.1/$pport
  start=$(date +%s%N)
  exec 3<>/dev/tcp/127.0.0.1/$pport
  printf 'GET /hello HTTP/1.1\r\nHost: t\r\nConnection: close\r\n\r\n' >&3
  RESP=$(timeout 2 cat <&3 2>/dev/null; printf '#')
  exec 3<&-
  RESP="${RESP%#}"
  elapsed=$(( ($(date +%s%N) - start) / 1000000 ))
  exec 4<&-
  if [[ "$RESP" == *"HTTP/1.1 200"* && "$elapsed" -lt 2000 ]]; then
    pass "serve_pool: conexao ociosa nao bloqueia a segunda (${elapsed} ms)"
  else
    fail "serve_pool (${elapsed} ms, resposta: ${RESP:0:80})"
  fi
  for owner in $(ss -ltnp 2>/dev/null | grep ":$pport " | grep -o 'pid=[0-9]*' | cut -d= -f2); do
    kill "$owner" 2>/dev/null
  done
  kill "$ppid" 2>/dev/null
else
  fail "serve_pool: ofs build falhou"
fi
rm -f "$pool_src" "$pool_bin"

# endereco de escuta invalido: serve devolve 2 sem abrir porta
bad="tests/.phase2_bad.$$.ofs"
cat > "$bad" <<EOT
attach {F:../lib/ofsweb.ofs}
core main() {
    forge app = ofsweb.app();
    ofsweb.listen_host(app, "999.1.1.1");
    ofsweb.serve(app, $port);
}
EOT
out=$(OFS_CRYSTALLIZE=0 NO_COLOR=1 OFS_PROGRESS=plain "$OFS" run "$bad" 2>&1)
rc=$?
rm -f "$bad"
if [ $rc -eq 0 ] && ! echo "$out" | grep -q escutando; then
  pass "host invalido nao abre servidor"
else
  fail "host invalido (rc=$rc, saida: ${out:0:120})"
fi

exit $status
