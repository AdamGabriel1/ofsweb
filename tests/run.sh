#!/usr/bin/env bash
# Roda os testes do ofsweb e compara a saida com o esperado.
# Requer: OFS (ofs/dist/ofs do repositorio da linguagem) e OFS_RUNTIME (magma.o).
# test_core.ofs: regressao (deve passar). test_bugs.ofs: reproducoes de bugs
# conhecidos (falha ate a correcao; ver expected_bugs.txt).
set -euo pipefail
cd "$(dirname "$0")/.."
OFS="${OFS:-ofs}"
status=0

check() {
  local src="$1" exp="$2" out
  # stderr nao e descartado: avisos do compilador (ex.: "AVISO DE FALHA") aparecem aqui
  if ! out=$(OFS_CRYSTALLIZE=0 NO_COLOR=1 OFS_PROGRESS=plain "$OFS" run "$src"); then
    echo "ERROR $src: runtime OFS falhou"; status=1; return
  fi
  if diff -u "$exp" <(printf '%s\n' "$out"); then
    echo "PASS $src"
  else
    echo "FAIL $src"; status=1
  fi
}

check tests/test_core.ofs tests/expected.txt
check tests/test_bugs.ofs tests/expected_bugs.txt
check tests/test_must.ofs tests/expected_must.txt
if bash tests/test_idle.sh; then :; else status=1; fi
if bash tests/test_http.sh; then :; else status=1; fi
if bash tests/test_body_bytes.sh; then :; else status=1; fi
if bash tests/test_security.sh; then :; else status=1; fi
if bash tests/test_site.sh; then :; else status=1; fi
check tests/test_phase2.ofs tests/expected_phase2.txt
check tests/test_template.ofs tests/expected_template.txt
if bash tests/test_phase2.sh; then :; else status=1; fi
exit $status
