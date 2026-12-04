#!/usr/bin/env bash
# Roda os testes do ofsweb e compara a saida com o esperado.
# Requer: OFS (ofs/dist/ofs do repositorio da linguagem) e OFS_RUNTIME (magma.o).
set -euo pipefail
cd "$(dirname "$0")/.."
OFS="${OFS:-ofs}"
out=$(OFS_CRYSTALLIZE=0 NO_COLOR=1 OFS_PROGRESS=plain "$OFS" run tests/test_core.ofs 2>/dev/null)
if diff -u tests/expected.txt <(printf '%s\n' "$out"); then
  echo "PASS tests/test_core.ofs"
else
  echo "FAIL tests/test_core.ofs"; exit 1
fi
