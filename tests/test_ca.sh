#!/usr/bin/env bash
# Criterios de aceite do ofsweb em docs/requisitos-instalador-ofs.md:
#   CA-11: suite imprime "PASS tests/test_core.ofs".
#   CA-12: suite sai com codigo diferente de zero se a saida nao confere.
# (CA-01 a CA-10, CA-13 e CA-14 sao do instalador e nao estao aqui.)
set -uo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
fail=0

out=$(bash "$root/tests/run.sh" 2>&1)
if printf '%s\n' "$out" | grep -qx 'PASS tests/test_core.ofs'; then
  echo "PASS CA-11"
else
  echo "FAIL CA-11"; fail=1
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp -r "$root/." "$tmp/"
printf 'linha-inesperada\n' >> "$tmp/tests/expected.txt"
if bash "$tmp/tests/run.sh" >/dev/null 2>&1; then
  echo "FAIL CA-12 (saida alterada nao derrubou a suite)"; fail=1
else
  echo "PASS CA-12"
fi

exit $fail
