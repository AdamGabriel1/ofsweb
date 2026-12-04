#!/usr/bin/env bash
# Itens do relatorio de seguranca (docs/relatorio-seguranca.md):
#   SEC-L4: CR/LF em ctype nao injeta cabecalho.
#   SEC-L6: cabecalhos de seguranca padrao em toda resposta.
#   SEC-N4: NUL na request-line ou nos cabecalhos -> 400 antes do timeout (3 s).
#   SEC-L2: throw no handler -> 500 generico, detalhe so no stderr.
#   SEC-I2: arquivo estatico acima de 16 MiB -> 404 sem ler; arquivo pequeno servido.
#   SEC-L7: barras duplicadas e barra final em rotas e estaticos.
set -uo pipefail
trap '' PIPE
cd "$(dirname "$0")/.."
OFS="${OFS:-ofs}"
status=0
port=$((20000 + RANDOM % 20000))
server="tests/.security_server.$$.ofs"
pub="tests/.security_pub.$$"
errlog="tests/.security_err.$$"
mkdir -p "$pub"
cp tests/fixtures/pub/index.css "$pub/"
head -c 16777217 /dev/zero > "$pub/big.css"   # 16 MiB + 1 byte
sed -e "s/__PORT__/$port/" -e "s|__PUB__|$pub/|" tests/security_server.tpl.ofs > "$server"

OFS_CRYSTALLIZE=0 NO_COLOR=1 OFS_PROGRESS=plain "$OFS" run "$server" >/dev/null 2>"$errlog" &
pid=$!
# `ofs run` delega a um processo filho (ofscc) que segura a porta: encerra o dono da porta.
cleanup() {
  kill "$pid" 2>/dev/null
  for owner in $(ss -ltnp 2>/dev/null | grep ":$port " | grep -o 'pid=[0-9]*' | cut -d= -f2); do
    kill "$owner" 2>/dev/null
  done
  rm -rf "$server" "$pub" "$errlog" "$resp_file"
}
resp_file="tests/.security_resp.$$"
trap cleanup EXIT

for _ in $(seq 1 100); do
  if (exec 3<>/dev/tcp/127.0.0.1/$port) 2>/dev/null; then break; fi
  sleep 0.2
done

pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; status=1; }

# Envia os bytes de $1 (\000 e \r\n interpretados) e devolve a resposta, sem CR.
# Le ate o servidor fechar ou ate $2 segundos (padrao 5).
request() {
  local secs="${2:-5}"
  exec 3<>/dev/tcp/127.0.0.1/$port
  printf '%b' "$1" >&3
  timeout "$secs" cat <&3 >"$resp_file" 2>/dev/null
  exec 3<&-
  tr -d '\r' <"$resp_file"
}

# SEC-L4: ctype com CR/LF nao vira cabecalho injetado; usa o padrao
resp=$(request 'GET /crlf HTTP/1.1\r\nHost: t\r\n\r\n')
if [[ "$resp" == 'HTTP/1.1 200'* ]] \
   && ! grep -q '^X-Injetado' <<<"$resp" \
   && grep -q '^Content-Type: text/plain; charset=utf-8$' <<<"$resp"; then
  pass "SEC-L4 CR/LF em ctype nao injeta cabecalho"
else
  fail "SEC-L4 (cabecalhos: $(grep -c '' <<<"$resp") linhas; $(head -n 1 <<<"$resp"))"
fi

# SEC-L6: cabecalhos de seguranca em resposta 200 e em resposta 404
for path in /hello /nao-existe; do
  resp=$(request "GET $path HTTP/1.1\r\nHost: t\r\n\r\n")
  if grep -q '^X-Content-Type-Options: nosniff$' <<<"$resp" \
     && grep -q '^X-Frame-Options: DENY$' <<<"$resp" \
     && grep -q '^Referrer-Policy: no-referrer$' <<<"$resp"; then
    pass "SEC-L6 cabecalhos de seguranca em $path"
  else
    fail "SEC-L6 em $path (faltam cabecalhos)"
  fi
done

# SEC-N4: NUL na request-line e nos cabecalhos -> 400 antes do timeout de 3 s
resp=$(request 'GET /hel\000lo HTTP/1.1\r\nHost: t\r\n\r\n' 2)
if [[ "$resp" == 'HTTP/1.1 400'* ]]; then
  pass "SEC-N4 NUL na request-line -> 400 antes do timeout"
else
  fail "SEC-N4 request-line (sem 400 em 2 s; resposta: $(head -n 1 <<<"$resp"))"
fi
resp=$(request 'GET /hello HTTP/1.1\r\nHost: t\r\nX-A: a\000b\r\n\r\n' 2)
if [[ "$resp" == 'HTTP/1.1 400'* ]]; then
  pass "SEC-N4 NUL no cabecalho -> 400 antes do timeout"
else
  fail "SEC-N4 cabecalho (sem 400 em 2 s; resposta: $(head -n 1 <<<"$resp"))"
fi

# SEC-L2: throw no handler -> 500 generico; detalhe so no stderr; servidor segue vivo
resp=$(request 'GET /boom HTTP/1.1\r\nHost: t\r\n\r\n')
if [[ "$resp" == 'HTTP/1.1 500'* ]] && ! grep -q 'segredo' <<<"$resp"; then
  pass "SEC-L2 throw no handler -> 500 sem detalhes"
else
  fail "SEC-L2 (resposta: $(head -n 1 <<<"$resp"))"
fi
if grep -q 'erro no handler GET /boom: segredo interno do handler' "$errlog"; then
  pass "SEC-L2 erro registrado no stderr"
else
  fail "SEC-L2 (stderr sem registro)"
fi
resp=$(request 'GET /hello HTTP/1.1\r\nHost: t\r\n\r\n')
if [[ "$resp" == 'HTTP/1.1 200'* ]]; then
  pass "SEC-L2 servidor continua atendendo apos o erro"
else
  fail "SEC-L2 (servidor nao respondeu apos o erro)"
fi

# SEC-I2: arquivo de 16 MiB + 1 -> 404 e corpo minusculo; arquivo pequeno -> 200
resp=$(request 'GET /big.css HTTP/1.1\r\nHost: t\r\n\r\n')
if [[ "$resp" == 'HTTP/1.1 404'* ]] && [ "$(wc -c <"$resp_file")" -lt 1000 ]; then
  pass "SEC-I2 estatico acima de 16 MiB -> 404 sem leitura"
else
  fail "SEC-I2 big.css (esperado 404 curto; resposta: $(head -n 1 <<<"$resp"))"
fi
resp=$(request 'GET /index.css HTTP/1.1\r\nHost: t\r\n\r\n')
if [[ "$resp" == 'HTTP/1.1 200'* ]] && grep -q '^Content-Type: text/css' <<<"$resp"; then
  pass "SEC-I2 estatico pequeno servido (200)"
else
  fail "SEC-I2 index.css (esperado 200)"
fi

# SEC-L7: barras repetidas e barra final sao normalizadas
for path in //hello /hello/ ///hello//; do
  resp=$(request "GET $path HTTP/1.1\r\nHost: t\r\n\r\n")
  if [[ "$resp" == 'HTTP/1.1 200'* && "$resp" == *$'\nok' ]]; then
    pass "SEC-L7 rota $path casa /hello"
  else
    fail "SEC-L7 rota $path (esperado 200)"
  fi
done
resp=$(request 'GET //index.css HTTP/1.1\r\nHost: t\r\n\r\n')
if [[ "$resp" == 'HTTP/1.1 200'* ]]; then
  pass "SEC-L7 estatico //index.css servido"
else
  fail "SEC-L7 estatico //index.css (esperado 200)"
fi

# H-1: cliente que goteja um byte a cada 0,25 s (sem parar o ocioso de 3 s) nao
# segura a conexao: o prazo total de 4 s fecha a conexao antes de 7 s.
exec 3<>/dev/tcp/127.0.0.1/$port
printf 'GET /hello HTTP/1.1\r\nX-Gota: ' >&3
start=$(date +%s)
closed=0
for _ in $(seq 1 40); do
  if ! printf 'a' >&3 2>/dev/null; then closed=1; break; fi
  sleep 0.25
done
elapsed=$(( $(date +%s) - start ))
exec 3<&-
if [ "$closed" -eq 1 ] && [ "$elapsed" -le 7 ]; then
  pass "H-1 cliente gotejando e fechado pelo prazo total (${elapsed}s)"
else
  fail "H-1 gotejamento (fechado=$closed apos ${elapsed}s; esperado fechar em ate 7 s)"
fi

# M-3 / L-1: segmento ".." no caminho estatico -> 400 (nunca arquivo fora de pub)
resp=$(request 'GET /../tests/fixtures/pub/index.css HTTP/1.1\r\nHost: t\r\n\r\n')
if [[ "$resp" == 'HTTP/1.1 400'* ]]; then
  pass "M-3 caminho com .. -> 400"
else
  fail "M-3 caminho com .. (esperado 400; resposta: $(head -n 1 <<<"$resp"))"
fi
resp=$(request 'GET /hello/../index.css HTTP/1.1\r\nHost: t\r\n\r\n')
if [[ "$resp" == 'HTTP/1.1 400'* ]]; then
  pass "M-3 .. no meio do caminho -> 400"
else
  fail "M-3 .. no meio (esperado 400; resposta: $(head -n 1 <<<"$resp"))"
fi
# L-1: ".." codificado nao e decodificado: vira nome de arquivo inexistente (404)
resp=$(request 'GET /..%2findex.css HTTP/1.1\r\nHost: t\r\n\r\n')
if [[ "$resp" == 'HTTP/1.1 404'* ]] && ! grep -q 'Content-Type: text/css' <<<"$resp"; then
  pass "L-1 ..%2f nao decodificado -> 404"
else
  fail "L-1 ..%2f (esperado 404; resposta: $(head -n 1 <<<"$resp"))"
fi

exit $status
