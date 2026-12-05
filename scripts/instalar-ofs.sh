#!/usr/bin/env bash
# Instalador da linguagem OFS (release v3.0.11) para Linux.
# Usa o pacote oficial da release (apt, dnf, zypper e pacman). No Arch/CachyOS o
# pacote é instalado com 'pacman -U --overwrite' limitado aos caminhos do OFS, para
# que o pacman seja o dono dos arquivos e não fique atrás de um ~/.local/bin/ofs antigo.
# Distros sem pacote, ou --fonte, fazem o build a partir do código-fonte com clang:
# no modo usuário (padrão do build) fonte e binários ficam em ~/.local/share/ofs e o
# wrapper em ~/.local/bin, que sombreia /usr/bin no PATH. --system copia para o sistema.
set -euo pipefail

OFS_VERSION="3.0.11"
REPO="Samwns/Obsidian-Fault-Script"
BASE_URL="https://github.com/${REPO}/releases/download/v${OFS_VERSION}"
SRC_URL="https://github.com/${REPO}.git"
OS_RELEASE_FILE="${OS_RELEASE_FILE:-/etc/os-release}"
OFS_BIN="/usr/bin/ofs"

# Modo usuário (padrão, sem sudo).
USER_SHARE="$HOME/.local/share/ofs"
USER_SRC="$USER_SHARE/src"
USER_BUILD="$USER_SHARE/build"
USER_BIN="$HOME/.local/bin"
USER_ENV="$USER_BIN/ofs.env"
# Modo --system (sudo só nas cópias). Caminhos reais: em merged-usr /bin e /lib são links para /usr/bin e /usr/lib.
SYS_LIB="/usr/lib/ofs"
SYS_STDLIB="/usr/share/ofs/stdlib"
SYS_BIN="/usr/bin/ofs"

DRY_RUN=0
UNINSTALL=0
ASSUME_YES=0
SYSTEM=0
FONTE=0
WORKDIR=""

log()   { printf '[info] %s\n' "$*"; }
aviso() { printf '[aviso] %s\n' "$*" >&2; }
erro()  { printf '[erro] %s\n' "$*" >&2; }

cleanup() {
  if [ -n "$WORKDIR" ] && [ -d "$WORKDIR" ]; then
    rm -rf "$WORKDIR"
  fi
}
trap cleanup EXIT

usage() {
  cat <<TXT
Uso: $(basename "$0") [opções]

Instala a linguagem OFS v${OFS_VERSION}. Apt, dnf, zypper e pacman usam o pacote oficial
da release (com sudo). Distros sem pacote usam build do código-fonte com clang.
Com --fonte, o Arch/CachyOS também usa build do fonte, sem sudo, em modo usuário:
  fonte:    ~/.local/share/ofs/src
  binários: ~/.local/share/ofs/build (ofscc, magma.o)
  wrapper:  ~/.local/bin/ofs, com as variáveis em ~/.local/bin/ofs.env
            (faça '. ~/.local/bin/ofs.env' antes de usar o wrapper)
            (atenção: o wrapper sombreia /usr/bin/ofs no PATH)
Um build já presente é reutilizado.

Opções:
  --fonte       (pacman) build do código-fonte em vez do pacote oficial
  --dry-run     mostra o que seria feito, sem alterar nada
  --system      (build do fonte) também copia para o sistema, com sudo e
                confirmação: /usr/lib/ofs/ofscc, /usr/lib/ofs/magma.o,
                /usr/share/ofs/stdlib e /usr/bin/ofs (o wrapper já aponta para eles)
                não sobrescreve arquivo que tenha pacote dono (pacman/dpkg/rpm)
  --uninstall   sem --system: remove ~/.local/share/ofs, ~/.local/bin/ofs e ofs.env
                (apt/dnf/zypper: remove o pacote pelo gerenciador da distro)
                com --system: remove /usr/bin/ofs, /usr/lib/ofs e /usr/share/ofs/stdlib
  --yes         não pede confirmação antes dos comandos com sudo
  --help        mostra esta ajuda

Variável para testes:
  OS_RELEASE_FILE   caminho alternativo para o os-release (padrão /etc/os-release)
TXT
}

while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run)   DRY_RUN=1 ;;
    --uninstall) UNINSTALL=1 ;;
    --yes)       ASSUME_YES=1 ;;
    --system)    SYSTEM=1 ;;
    --fonte)     FONTE=1 ;;
    --help|-h)   usage; exit 0 ;;
    *) erro "opção desconhecida: $1"; usage >&2; exit 2 ;;
  esac
  shift
done

# Lê ID e ID_LIKE sem executar o os-release.
detect_family() {
  if [ ! -r "$OS_RELEASE_FILE" ]; then
    echo unknown
    return
  fi
  local id like tok
  id=$(sed -n 's/^ID=//p' "$OS_RELEASE_FILE" | head -n1 | tr -d '"')
  like=$(sed -n 's/^ID_LIKE=//p' "$OS_RELEASE_FILE" | head -n1 | tr -d '"')
  for tok in $id $like; do
    case "$tok" in
      arch|cachyos|manjaro)            echo pacman; return ;;
      ubuntu|debian|linuxmint|pop)     echo apt; return ;;
      fedora|rhel|centos)              echo dnf; return ;;
      opensuse*|sles)                  echo zypper; return ;;
    esac
  done
  echo unknown
}

FAMILY=$(detect_family)

case "$FAMILY" in
  pacman) PKG_FILE="ofs-arch-x64-installer-v${OFS_VERSION}.pkg.tar.zst" ;;
  apt)    PKG_FILE="ofs-debian-ubuntu-x64-installer-v${OFS_VERSION}.deb" ;;
  dnf|zypper) PKG_FILE="ofs-fedora-x64-installer-v${OFS_VERSION}.rpm" ;;
  *)      PKG_FILE="" ;;
esac

# Executa comando (ou só mostra, em --dry-run).
run() {
  if [ "$DRY_RUN" -eq 1 ]; then
    printf '[dry-run] %s\n' "$*"
  else
    "$@"
  fi
}

# Pede confirmação antes de qualquer sudo.
confirm() {
  if [ "$DRY_RUN" -eq 1 ] || [ "$ASSUME_YES" -eq 1 ]; then
    return 0
  fi
  if [ ! -t 0 ]; then
    erro "confirmação necessária para usar sudo; rode em terminal interativo ou use --yes"
    exit 1
  fi
  local ans
  read -r -p "[info] Executar os comandos com sudo acima? [s/N] " ans
  case "$ans" in
    s|S|y|Y) return 0 ;;
    *) log "cancelado pelo usuário"; exit 1 ;;
  esac
}

require_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    erro "comando necessário não encontrado: $1"
    exit 1
  fi
}

ofs_installed_target() {
  command -v ofs >/dev/null 2>&1 && ofs version 2>/dev/null | grep -qF "$OFS_VERSION"
}

# Pacote dono de um arquivo segundo o gerenciador disponível (vazio se nenhum).
pkg_owner() {
  if command -v pacman >/dev/null 2>&1; then pacman -Qqo "$1" 2>/dev/null || true
  elif command -v dpkg >/dev/null 2>&1; then dpkg -S "$1" 2>/dev/null | cut -d: -f1 || true
  elif command -v rpm >/dev/null 2>&1; then rpm -qf "$1" 2>/dev/null || true
  fi
}

# Build do modo usuário presente (ofscc, magma.o e a fonte com stdlib e wrapper)?
build_pronto() {
  [ -x "$USER_BUILD/ofscc" ] && [ -f "$USER_BUILD/magma.o" ] \
    && [ -f "$USER_SRC/ofs/dist/ofs" ] && [ -d "$USER_SRC/ofs/dist/stdlib" ]
}

# Grava as três variáveis do wrapper: arquivo, ofscc, runtime, stdlib.
escreve_env() {
  printf 'export OFSCC=%q\nexport OFS_RUNTIME=%q\nexport OFS_STDLIB=%q\n' "$2" "$3" "$4" > "$1"
}

install_clang_cmd() {
  case "$FAMILY" in
    pacman) run sudo pacman -S --needed clang ;;
    apt)    run sudo apt-get update
            run sudo apt-get install -y clang ;;
    dnf)    run sudo dnf install -y clang ;;
    zypper) run sudo zypper install -y clang ;;
  esac
}

install_pkg_cmd() {
  local path="$1"
  case "$FAMILY" in
    # --overwrite limitado aos caminhos do OFS: arquivos órfãos de instalações manuais
    # antigas são substituídos; arquivos de outros pacotes não são afetados.
    pacman) run sudo pacman -U --needed --overwrite '/usr/bin/ofs,/usr/lib/ofs/*,/usr/share/ofs/*' "$path" ;;
    apt)    run sudo apt-get install -y "$path" ;;
    dnf)    run sudo dnf install -y "$path" ;;
    zypper) run sudo zypper install -y "$path" ;;
  esac
}

# Baixa pacote e checksums, confere SHA-256 antes de qualquer instalação.
download_and_verify() {
  local base="$WORKDIR/download" expected actual
  mkdir -p "$base"
  run_dl() { curl -fsSL --proto '=https' --tlsv1.2 -o "$1" "$2"; }
  run_dl "$base/CHECKSUMS.sha256" "$BASE_URL/CHECKSUMS.sha256"
  run_dl "$base/$PKG_FILE" "$BASE_URL/$PKG_FILE"

  expected=$(awk -v f="$PKG_FILE" '{n=$2; sub(/^\*/, "", n); if (n == f) {print $1; exit}}' "$base/CHECKSUMS.sha256")
  if [ -z "$expected" ]; then
    erro "$PKG_FILE não consta em CHECKSUMS.sha256"
    exit 1
  fi
  actual=$(sha256sum "$base/$PKG_FILE" | awk '{print $1}')
  if [ "$expected" != "$actual" ]; then
    erro "SHA-256 não confere para $PKG_FILE; instalação abortada"
    exit 1
  fi
  log "SHA-256 conferido: $PKG_FILE"
  PKG_PATH="$base/$PKG_FILE"
}

verify_install() {
  local out
  if ! command -v ofs >/dev/null 2>&1; then
    erro "ofs não encontrado no PATH após a instalação"
    exit 1
  fi
  if ! out=$(ofs version 2>&1); then
    erro "ofs version falhou: $out"
    exit 1
  fi
  printf '%s\n' "$out"
  case "$out" in
    *"$OFS_VERSION"*) log "verificação OK: OFS $OFS_VERSION" ;;
    *) aviso "a saída de ofs version não cita $OFS_VERSION; confira a versão instalada" ;;
  esac
}

# Build do código-fonte no modo usuário (sem sudo). Reaproveita o build já presente.
source_build() {
  aviso "build do código-fonte (gerenciador: $FAMILY, ID=$(sed -n 's/^ID=//p' "$OS_RELEASE_FILE" 2>/dev/null | head -n1 | tr -d '"'))"
  aviso "manual upstream: https://github.com/${REPO}"
  if build_pronto; then
    log "build de v${OFS_VERSION} já presente em $USER_BUILD; reutilizando (nada recompilado)"
    return 0
  fi
  if [ "$DRY_RUN" -eq 0 ]; then
    require_cmd git
    require_cmd clang
  else
    log "[dry-run] requer git e clang no sistema (nenhum sudo é usado)"
  fi
  run mkdir -p "$USER_SHARE" "$USER_BUILD"
  if [ ! -d "$USER_SRC" ]; then
    run git clone --depth 1 --branch "v${OFS_VERSION}" "$SRC_URL" "$USER_SRC"
  fi
  run clang -Wno-override-module -O2 -c "$USER_SRC/ofs/dist/magma.ll" -o "$USER_BUILD/magma.o"
  run clang -Wno-override-module -Wl,--allow-multiple-definition -no-pie -rdynamic -O2 \
      "$USER_SRC/ofs/dist/ofscc.ll" "$USER_BUILD/magma.o" -lm -o "$USER_BUILD/ofscc"
  log "build pronto: $USER_BUILD/ofscc e $USER_BUILD/magma.o; stdlib em $USER_SRC/ofs/dist/stdlib"
}

# Wrapper e ofs.env em ~/.local/bin (modo usuário).
instala_usuario() {
  if [ "$DRY_RUN" -eq 1 ]; then
    log "[dry-run] criaria $USER_BIN/ofs (sed __OFS_VERSION__ -> $OFS_VERSION sobre $USER_SRC/ofs/dist/ofs)"
    log "[dry-run] gravaria $USER_ENV com OFSCC, OFS_RUNTIME e OFS_STDLIB apontando para $USER_SHARE"
    return 0
  fi
  mkdir -p "$USER_BIN"
  sed "s/__OFS_VERSION__/$OFS_VERSION/g" "$USER_SRC/ofs/dist/ofs" > "$USER_BIN/ofs"
  chmod +x "$USER_BIN/ofs"
  escreve_env "$USER_ENV" "$USER_BUILD/ofscc" "$USER_BUILD/magma.o" "$USER_SRC/ofs/dist/stdlib"
  log "wrapper: $USER_BIN/ofs; variáveis: $USER_ENV"
  verifica_usuario
}

verifica_usuario() {
  local out
  if ! out=$( . "$USER_ENV"; "$USER_BIN/ofs" version 2>&1 ); then
    erro "ofs version falhou em $USER_BIN/ofs: $out"
    exit 1
  fi
  printf '%s\n' "$out"
  case "$out" in
    *"$OFS_VERSION"*) log "verificação OK (modo usuário): OFS $OFS_VERSION" ;;
    *) aviso "a saída de ofs version não cita $OFS_VERSION; confira a versão instalada" ;;
  esac
}

# Cópia para o sistema (--system): verifica o pacman/dpkg/rpm antes e pede confirmação.
instala_sistema() {
  local alvo dono
  for alvo in "$SYS_LIB/ofscc" "$SYS_LIB/magma.o" "$SYS_STDLIB" "$SYS_BIN"; do
    dono=$(pkg_owner "$alvo")
    if [ -n "$dono" ]; then
      erro "$alvo pertence ao pacote '$dono'; não sobrescrevo"
      exit 1
    fi
    if [ -e "$alvo" ]; then
      aviso "$alvo já existe e não tem pacote dono; será substituído"
    fi
  done
  aviso "no Arch/CachyOS (merged-usr), /bin e /lib são links para /usr/bin e /usr/lib: os destinos são os caminhos reais"
  log "cópias com sudo: $SYS_LIB/ofscc, $SYS_LIB/magma.o, $SYS_STDLIB, $SYS_BIN"
  log "o wrapper do sistema tem OFSCC, OFS_RUNTIME e OFS_STDLIB apontando para esses caminhos"
  if [ "$DRY_RUN" -eq 1 ]; then
    log "[dry-run] geraria o wrapper do sistema em $USER_BUILD/ofs-sistema"
  else
    local tpl="$USER_SRC/ofs/dist/ofs"
    { head -n1 "$tpl"
      printf 'export OFSCC=%q\nexport OFS_RUNTIME=%q\nexport OFS_STDLIB=%q\n' "$SYS_LIB/ofscc" "$SYS_LIB/magma.o" "$SYS_STDLIB"
      tail -n +2 "$tpl"; } | sed "s/__OFS_VERSION__/$OFS_VERSION/g" > "$USER_BUILD/ofs-sistema"
    chmod +x "$USER_BUILD/ofs-sistema"
  fi
  confirm
  run sudo install -d -m 755 "$SYS_LIB"
  run sudo install -m 755 "$USER_BUILD/ofscc" "$SYS_LIB/ofscc"
  run sudo install -m 644 "$USER_BUILD/magma.o" "$SYS_LIB/magma.o"
  run sudo install -d -m 755 "$(dirname "$SYS_STDLIB")"
  run sudo rm -rf "$SYS_STDLIB"
  run sudo cp -a "$USER_SRC/ofs/dist/stdlib" "$SYS_STDLIB"
  run sudo install -m 755 "$USER_BUILD/ofs-sistema" "$SYS_BIN"
  if [ "$DRY_RUN" -eq 0 ]; then
    local out
    out=$("$SYS_BIN" version 2>&1) || { erro "$SYS_BIN version falhou: $out"; exit 1; }
    printf '%s\n' "$out"
    log "verificação OK (sistema): $SYS_BIN"
  fi
}

# Remove o modo usuário: fonte, binários, wrapper e ofs.env. Sem sudo.
desinstala_usuario() {
  local alvo
  for alvo in "$USER_SHARE" "$USER_BIN/ofs" "$USER_ENV"; do
    if [ -e "$alvo" ]; then
      run rm -rf "$alvo"
    else
      log "não existe: $alvo"
    fi
  done
  log "remoção do modo usuário concluída"
}

# Remove a cópia do sistema (--system) com sudo e confirmação. Pula o que o pacman possui.
desinstala_sistema() {
  local alvo dono lista=()
  for alvo in "$SYS_BIN" "$SYS_LIB" "$SYS_STDLIB"; do
    if [ ! -e "$alvo" ]; then
      log "não existe: $alvo"
      continue
    fi
    dono=$(pkg_owner "$alvo")
    if [ -n "$dono" ]; then
      aviso "$alvo pertence ao pacote '$dono'; não removo (use o gerenciador de pacotes)"
      continue
    fi
    lista+=("$alvo")
  done
  if [ "${#lista[@]}" -eq 0 ]; then
    log "nada a remover do sistema"
    return 0
  fi
  log "remover do sistema (sudo): ${lista[*]}"
  confirm
  run sudo rm -rf "${lista[@]}"
  log "remoção do sistema concluída"
}

do_uninstall() {
  local owner=""
  if [ "$FAMILY" = unknown ] || { [ "$FAMILY" = pacman ] && [ "$FONTE" -eq 1 ]; }; then
    if [ "$SYSTEM" -eq 1 ]; then
      desinstala_sistema
    else
      desinstala_usuario
    fi
    exit 0
  fi
  case "$FAMILY" in
    pacman) owner=$(pacman -Qqo "$OFS_BIN" 2>/dev/null || true) ;;
    apt)    owner=$(dpkg -S "$OFS_BIN" 2>/dev/null | cut -d: -f1 || true) ;;
    dnf|zypper) owner=$(rpm -qf "$OFS_BIN" 2>/dev/null || true) ;;
    *) log "distro sem pacote: remova manualmente o diretório de build do OFS"; exit 0 ;;
  esac
  if [ -z "$owner" ]; then
    if [ "$DRY_RUN" -eq 1 ]; then
      owner="<pacote-dono-de-$OFS_BIN>"
    else
      log "nenhum pacote OFS encontrado em $OFS_BIN; nada a remover"
      exit 0
    fi
  fi
  log "pacote a remover: $owner"
  confirm
  case "$FAMILY" in
    pacman) run sudo pacman -R "$owner" ;;
    apt)    run sudo apt-get remove -y "$owner" ;;
    dnf)    run sudo dnf remove -y "$owner" ;;
    zypper) run sudo zypper remove -y "$owner" ;;
  esac
  log "desinstalação concluída"
}

do_install() {
  # Build do fonte (distro sem pacote, ou pacman com --fonte), no modo usuário (sem sudo).
  # --system copia o resultado para o sistema depois.
  if [ "$FAMILY" = unknown ] || { [ "$FAMILY" = pacman ] && [ "$FONTE" -eq 1 ]; }; then
    source_build
    instala_usuario
    if [ "$SYSTEM" -eq 1 ]; then
      instala_sistema
    fi
    exit 0
  fi

  if [ "$FAMILY" = zypper ]; then
    aviso "openSUSE: fluxo com zypper e pacote .rpm NÃO TESTADO"
  fi

  if [ "$DRY_RUN" -eq 0 ]; then
    require_cmd curl
    require_cmd sha256sum
    require_cmd awk
  fi

  if [ "$DRY_RUN" -eq 0 ] && ofs_installed_target; then
    log "OFS $OFS_VERSION já instalada; nada a fazer"
    verify_install
    exit 0
  fi

  if [ "$DRY_RUN" -eq 1 ]; then
    log "[dry-run] baixaria $BASE_URL/$PKG_FILE e CHECKSUMS.sha256, e conferiria o SHA-256"
    PKG_PATH="<dir-temp-novo>/$PKG_FILE"
  else
    WORKDIR=$(mktemp -d "${TMPDIR:-/tmp}/ofs-install.XXXXXX")
    download_and_verify
  fi

  log "gerenciador: $FAMILY"
  confirm
  # clang só é necessário no build do fonte; o pacote pacman não precisa dele.
  if [ "$FAMILY" != pacman ]; then
    install_clang_cmd
  fi
  install_pkg_cmd "$PKG_PATH"

  if [ "$DRY_RUN" -eq 1 ]; then
    log "[dry-run] verificaria com: ofs version"
  else
    verify_install
  fi
}

if [ "$SYSTEM" -eq 1 ] && [ "$FONTE" -eq 0 ] && [ "$FAMILY" != unknown ]; then
  erro "--system vale só para o build do código-fonte (--fonte no Arch/CachyOS ou distro sem pacote); nesta distro use o pacote oficial"
  exit 2
fi

if [ "$UNINSTALL" -eq 1 ]; then
  do_uninstall
else
  do_install
fi
