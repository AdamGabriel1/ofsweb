#!/usr/bin/env bash
# M-03: cliente ocioso e desconectado sem travar o servidor sequencial.
#   CA-M03-a: cliente que nao envia nada e fechado pelo servidor (timeout de 1 s).
#   CA-M03-c: requisicao valida enviada depois responde 200.
set -uo pipefail
# escrita em socket fechado pelo servidor vira erro (FAIL), nao morte por SIGPIPE
trap '' PIPE
cd "$(dirname "$0")/.."
OFS="${OFS:-ofs}"
# Porta sorteada e servidor gerado a partir do modelo: o bind falha se a porta
# ainda estiver em TIME_WAIT da execucao anterior (o servidor fecha primeiro).
port=$((20000 + RANDOM % 20000))
status=0
server="tests/.idle_server.$$.ofs"
sed "s/__PORT__/$port/" tests/idle_server.tpl.ofs > "$server"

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

# CA-M03-a: conexao ociosa deve ser encerrada pelo servidor (EOF antes de 5 s)
exec 3<>/dev/tcp/127.0.0.1/$port
timeout 5 cat <&3 >/dev/null
rc=$?
exec 3<&-
if [ "$rc" -eq 0 ]; then
  echo "PASS CA-M03-a"
else
  echo "FAIL CA-M03-a (servidor nao fechou conexao ociosa, rc=$rc)"; status=1
fi

# CA-M03-c: depois do ocioso, o servidor continua atendendo
exec 3<>/dev/tcp/127.0.0.1/$port
printf 'GET / HTTP/1.1\r\nHost: t\r\n\r\n' >&3
resp=$(timeout 5 cat <&3 2>/dev/null)
exec 3<&-
if printf '%s' "$resp" | grep -q '^HTTP/1.1 200'; then
  echo "PASS CA-M03-c"
else
  echo "FAIL CA-M03-c (sem resposta 200 apos cliente ocioso)"; status=1
fi

exit $status
