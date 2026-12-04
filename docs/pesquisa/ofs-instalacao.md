# Pesquisa: instalação do OFS (Obsidian Fault Script) em Linux

Tarefa T03-research. Fonte: repositório https://github.com/Samwns/Obsidian-Fault-Script
(clone em `/tmp/claude-1000/ofs-src`, commit `39966e2`, VERSION `3.0.0`; última release publicada: `v3.0.6`).

## 1. O que é o OFS

Linguagem de programação self-hosted (o compilador é escrito em OFS). Duas formas de execução:

- `ofs run arq.ofs`: interpretador AST integrado, não precisa de compilador de sistema.
- `ofs build arq.ofs -o binário`: backend LLVM. Gera IR (`.ll`) e liga com `clang`.

Ferramentas incluídas: `ofs` (CLI), `ofscc` (compilador nativo), biblioteca padrão (`stdlib/`), runtime `magma.o`, formatador, `quarry` (gerenciador de pacotes), `ofs doc`, `ofs test`, etc.

## 2. Como é construído

Não usa Makefile, CMake, Cargo, pip nem npm para o compilador. O ciclo é:

1. O repositório versiona o IR do compilador: `ofs/dist/ofscc.ll` (~16 MB) e o IR do runtime `ofs/dist/magma.ll`. Ambos são texto LLVM IR.
2. `clang` compila `magma.ll` para `magma.o`.
3. `clang` liga `ofscc.ll` + `magma.o` (`-lm`, `-rdynamic`, `-no-pie`) e gera o binário `ofscc`.
4. A CLI `ofs` é um script de shell (`src/packaging/linux/ofs`, com `__OFS_VERSION__` substituído na hora do empacotamento). Ele localiza `ofscc`, o runtime e a stdlib, e chama `ofscc`/`clang`/`llc` conforme o caso.

Não há dependência de C++, CMake ou LLVM SDK no sentido de "compilar LLVM"; só o `clang` do sistema (que traz LLVM) é necessário para gerar binários nativos. Para usar só `ofs run`, nenhum compilador é necessário.

Dependências de build (a partir do repo):
- `clang` (testado com 23.1.5; CI usa Ubuntu 22.04 com clang 14, que exige `-mllvm -opaque-pointers`, o que o próprio `ofs` detecta).
- `ld`/`binutils` (o link passa pelo driver do clang).
- `libm` (padrão do sistema).
- Opcional: `llc` (usado quando clang não está disponível), `ld.lld` (o wrapper o procura para alvos Windows e para o modo sem libc).

Dependências de runtime dos pacotes oficiais:
- `.deb`: `Depends: clang, libc6` (declarado em `src/packaging/linux/build-native-packages.sh`).
- `.rpm`: `Requires: clang`.
- `.pkg.tar.zst` (Arch): `depend = clang` (confirmado no `.PKGINFO` do pacote v3.0.6).

## 3. Método oficial de instalação

O README oficial (`README.md`, em inglês; `README.pt-BR.md` e `README.es.md` seguem o mesmo conteúdo) aponta para a página de releases e não traz comandos de instalação por distro. Os comandos oficiais estão em `docs/GETTING_STARTED.md` (seção 1) e no próprio `ofs update` (`src/packaging/linux/ofs`, função de atualização):

- Debian/Ubuntu: `sudo dpkg -i ofs-debian-ubuntu-x64-installer-v*.deb`
- Fedora/RHEL: `sudo rpm -Uvh ofs-fedora-x64-installer-v*.rpm`
- Arch/Manjaro: `sudo pacman -U ofs-arch-x64-installer-v*.pkg.tar.zst` (REJEITADO pelo pacman na v3.0.6: "faltando metadados do pacote", membros do tar começam com `./`; ver decisão na seção 8)
- Termux: `install_termux.sh` (aarch64, instala `clang` via `pkg`).
- Build a partir do código-fonte: `bash ofs/bootstrap/scripts/bootstrap-minimal.sh` (ver seção 5, há problema).

Assets da release `v3.0.6` (publicados em 2026-12-02): `ofs-arch-x64-installer-v3.0.6.pkg.tar.zst`, `ofs-debian-ubuntu-x64-installer-v3.0.6.deb`, `ofs-fedora-x64-installer-v3.0.6.rpm`, `ofs-macos-arm64-installer-v3.0.6.pkg`, `ofs-windows-x64-installer-v3.0.6.exe`, `ofs-termux-aarch64.tar.gz`, `obsidian-fault-script-3.0.6.vsix`, `CHECKSUMS.sha256`. Não há tarball genérico para Linux x86-64 na release atual.

Os três pacotes Linux foram baixados e o SHA-256 bateu com `CHECKSUMS.sha256` (confirmado com `sha256sum -c`).

## 4. Nome do comando e binários

- Comando do usuário: `ofs` (em `/usr/bin/ofs`).
- Compilador nativo: `ofscc` (em `/usr/bin/ofscc`, symlink para `/usr/lib/ofs/ofscc`).
- Runtime: `/usr/lib/ofs/magma.o`; stdlib: `/usr/share/ofs/stdlib`.
- Teste feito: `ofs version` e `ofs run`/`ofs build` funcionaram (ver seção 6).

## 5. Compatibilidade por distro

| Distro | Método recomendado | Gerenciador | Observações |
|---|---|---|---|
| CachyOS / Arch | Build do código-fonte da tag v3.0.6 com `clang` (pacote oficial NÃO usado: rejeitado pelo pacman) | pacman | `clang` vem do repositório oficial. Decisão registrada na seção 8. `ofs update` suporta Arch. |
| Ubuntu / Debian | `.deb` com `sudo apt install ./arquivo.deb` | apt | Prefira `apt install ./x.deb` em vez de `dpkg -i`, pois `apt` resolve `clang`. O `ofs update` usa `apt-get install`. |
| Fedora / RHEL / CentOS | `.rpm` com `sudo dnf install ./arquivo.rpm` | dnf | `ofs update` suporta. |
| openSUSE | `.rpm` com `sudo zypper install ./arquivo.rpm` | zypper | Não há pacote específico. `ofs update` NÃO reconhece openSUSE (cai em "unsupported distribution"). Nome do pacote `clang` no openSUSE: não verificado. |
| Qualquer outra | build a partir do código-fonte com `clang` instalado | gerenciador local | Usar `ofs run` sem clang é possível. Para `ofs build` é necessário `clang`. |

Pacotes de build por distro (nomes a conferir, não testados):
- Ubuntu/Debian: `clang` (e `libc6-dev` ao linkar com libc, em geral já presente).
- Fedora: `clang`.
- Arch/CachyOS: `clang`.
- openSUSE: `clang` (e `binutils`).

Termux (Android) usa `pkg install clang` e é um caminho à parte.

## 6. Validação feita nesta pesquisa

Ambiente: CachyOS (kernel 7.3.5-2-cachyos), clang 23.1.5, llvm 23.1.5, gcc, ld.lld disponíveis.

- Clone limpo de `https://github.com/Samwns/Obsidian-Fault-Script` em `/tmp/claude-1000/ofs-src`.
- Build do runtime: `clang -Wno-override-module -O2 -c ofs/dist/magma.ll -o selfhost/magma.o`. Sucesso em ~4 s, gerou `magma.o` (142 KB).
- Build do compilador: `clang -Wno-override-module -Wl,--allow-multiple-definition -no-pie -rdynamic -O2 ofs/dist/ofscc.ll selfhost/magma.o -lm -o selfhost/ofscc`. Sucesso em ~2,5 min, gerou `ofscc` (2 MB).
- `ofscc --help` funcionou.
- Wrapper: `sed 's/__OFS_VERSION__/local/g' src/packaging/linux/ofs > selfhost/ofs` com `OFSCC`, `OFS_RUNTIME` e `OFS_STDLIB` apontando para o build. `ofs version` retornou status "stable".
- `ofs run hello.ofs` imprimiu `Ola via OFS`.
- `ofs build hello.ofs -o hello` gerou um ELF de ~106 KB; `./hello` imprimiu a mensagem.
- Downloads da release v3.0.6 (arch, deb, rpm) e verificação SHA-256: OK. Metadados do `.PKGINFO` do Arch conferidos.

Não testado: instalação real dos pacotes com `pacman -U`, `dpkg`/`apt`, `dnf`/`rpm`, e `zypper`. Também não testei `ofs refract`, Termux, macOS, Windows, nem o bootstrap do repositório (ver issue I-2).

## 7. Issues encontrados

| Severidade | Issue |
|---|---|
| Alta | `ofs/bootstrap/scripts/bootstrap-minimal.sh` (e `bootstrap.sh`, que o chama) falha em clone limpo: procura `ofs/dist/magma.o` como `RUNTIME`, mas esse arquivo é ignorado pelo git (`*.o` no `.gitignore`) e não existe no repo; o repo só tem `ofs/dist/magma.ll` e `libofs_runtime.a`. Resultado: `Runtime OFS nativo não encontrado`. O README de bootstrap cita "[OK] ... Determinismo validado", que não ocorre. Correção sugerida: compilar `magma.ll` antes (como faz o CI), ou apontar `OFS_RUNTIME` para o `.o` gerado. |
| Alta | O mesmo `bootstrap-minimal.sh` tenta baixar um seed de release cujo nome termina em `linux-x64-installer*.tar.gz`. A release v3.0.6 não publica esse asset, então esse fallback não funciona. Hoje só funciona se `ofs/dist/ofscc` já existir (existe no repo). |
| Média | `ofs update` não reconhece openSUSE; o usuário precisa instalar o `.rpm` manualmente com zypper. |
| Média | Não há pacote oficial para Linux genérico (tarball). Quem não usa Debian/Fedora/Arch precisa compilar do código-fonte, e a receita de build é a do CI (seção 2), não a do bootstrap. |
| Média | O `ofs/dist/ofs` (wrapper do repo) e o `src/packaging/linux/ofs` (template dos pacotes) são diferentes. O wrapper do repo espera `dist/magma.o` ao lado do `ofscc`. Usar o wrapper do repo sem os passos de build dá erro. |
| Baixa | `build.yml` e `release.yml` testam com clang 14 (Ubuntu 22.04), mas o desenvolvimento local com clang 23 funciona sem flags extras. Clang 14 precisa de `-mllvm -opaque-pointers`, que o wrapper já injeta. |
| Info | O build do `ofscc` a partir do IR levou ~2,5 min nesta máquina (medido; a causa não foi investigada). |
| Info | Nomes de comando: `ofs` (CLI) e `ofscc` (compilador). README mostra `ofs run`, `ofs refract`, `ofs build`. |
| Info | O repositório contém um arquivo binário grande na raiz (`qemu_dl_test_a64b_*.core`, 8,9 MB) que não pertence ao código. Não afeta a instalação, mas não deveria ser versionado. |

## 8. Recomendação para o script de instalação

1. Preferir os pacotes oficiais da release mais recente (via `gh release download` ou `curl` na API do GitHub) e instalar com o gerenciador nativo, que resolve `clang`:
   - Arch/CachyOS: NÃO usar `pacman -U`. Decisão do usuário: o `.pkg.tar.zst` oficial da v3.0.6 é rejeitado pelo pacman ("faltando metadados do pacote"; os membros do tar começam com `./`; repacotar sem `./` funcionou, mas não será usado). Caminho adotado: `pacman -S --needed clang` e build do código-fonte (tag v3.0.6) com clang, como em `scripts/instalar-ofs.sh`.
   - Debian/Ubuntu: `sudo apt install ./<deb>`
   - Fedora: `sudo dnf install ./<rpm>`
   - openSUSE: `sudo zypper install ./<rpm>` (não testado)
2. Verificar SHA-256 contra `CHECKSUMS.sha256` antes de instalar.
3. Para outras distros: instalar `clang` pelo gerenciador local e compilar do código-fonte com os comandos de `ofs/dist/magma.ll` e `ofs/dist/ofscc.ll` (seção 2), instalando `ofs` e `ofscc` em um prefixo.
4. Verificar com `ofs version` e `ofs build` de um hello world.

Nenhuma ação foi executada no sistema do usuário (sem `sudo`, sem instalação de pacote). A instalação real é a próxima etapa.
