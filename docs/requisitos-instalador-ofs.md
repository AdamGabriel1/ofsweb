# Requisitos: instalador da linguagem OFS e melhorias no ofsweb

Tarefa: T01-requirements.
Escopo: transformar o pedido em requisitos funcionais e critérios de aceitação para um MVP.

## 1. Contexto

- **ofsweb** (`lib/ofsweb.ofs`, ~280 linhas): microframework HTTP escrito em OFS. Oferece roteamento por método e padrão com parâmetros (`/api/users/:id`), respostas `text`/`json`/`html`/`respond`, arquivos estáticos a partir de `static_dir` com bloqueio de `..`, parser de requisição sobre o módulo `net` e servidor de uma conexão por vez com `Connection: close`.
- **Testes**: `tests/run.sh` executa `tests/test_core.ofs` com `OFS` (binário) e compara a saída com `tests/expected.txt`.
- **Exemplos**: `examples/app.ofs` e `public/` (index.html, style.css).
- **Execução atual**: o README exige `OFS=<caminho>/ofs/dist/ofs` e `OFS_RUNTIME=<caminho>/magma.o`. Ou seja, hoje o usuário precisa compilar/obter a linguagem manualmente e apontar variáveis de ambiente.
- **OFS upstream** (`github.com/Samwns/Obsidian-Fault-Script`): segundo a página do repositório, a instalação indicada é baixar a última release (`releases/latest`). Comandos citados: `ofs run`, `ofs refract`, `ofs build <arquivo> -o <saída>`, `ofs build --relatorio`. Plataformas citadas: Linux x86-64 e aarch64, Termux, Windows (cross build com `--target windows --nolibc`). Variável citada: `OFS_LIBC=auto`. Não foram encontrados na capa: passos de `git clone`/`make`, lista de dependências de build, caminho do binário `ofs` gerado e a runtime `magma.o`.

**Lacuna a resolver antes da implementação**: o upstream não menciona `magma.o` nem `OFS_RUNTIME`, e não confirma o fluxo de build. A equipe de pesquisa deve ler `docs/en/GETTING_STARTED.md` e os arquivos de release do upstream antes de fixar o script (ver RF-08 e Questões em aberto).

## 2. Objetivo do MVP

Um comando (script de instalação) que, em Linux (Ubuntu, Fedora, Arch/CachyOS, openSUSE e outras distros), deixe a linguagem OFS instalada localmente e pronta para executar o ofsweb, sem o usuário ter de ajustar variáveis manualmente. Em paralelo, o projeto ofsweb deve ganhar um caminho de execução simples e testável com a OFS instalada.

Fora do MVP: suporte a Windows, Termux, macOS; build do LLVM a partir do código-fonte se a release oficial servir; empacotamento como `.deb`, `.rpm` ou AUR; atualização automática.

## 3. Requisitos funcionais

### Instalador da OFS

- **RF-01 (Detecção de distro)**: o script identifica a distro por `/etc/os-release` (campos `ID` e `ID_LIKE`) e trata ao menos: `ubuntu`/`debian` (apt), `fedora` (dnf), `arch`/`cachyos` (pacman), `opensuse-*`/`sles` (zypper). Para outras distros, deve parar com mensagem clara e instruções manuais, sem falhar silenciosamente.
- **RF-02 (Dependências do sistema)**: o script instala apenas as dependências que a OFS exige (ex.: `git`, `curl` ou `wget`, `tar`, compilador/linker se a release exigir), usando o gerenciador da distro detectada. Deve pedir confirmação antes de usar `sudo`.
- **RF-03 (Obtenção da OFS)**: o script baixa a versão indicada (padrão: última release estável) do repositório `Samwns/Obsidian-Fault-Script`, verifica integridade (checksum publicado na release, quando existir) e extrai em diretório do usuário. Clonagem git é alternativa quando a release não atender (decisão na pesquisa).
- **RF-04 (Local de instalação)**: padrão `~/.local/share/ofs` com binário linkado em `~/.local/bin/ofs`. Caminho configurável por variável (ex.: `OFS_HOME`). Não exige root para a instalação em si.
- **RF-05 (Ambiente)**: o script informa como adicionar `~/.local/bin` ao `PATH` quando necessário e configura as variáveis que o ofsweb usa (`OFS`, `OFS_RUNTIME`, se aplicável), por arquivo de perfil do shell do usuário (bash/zsh/fish), sem duplicar linhas em execuções repetidas.
- **RF-06 (Idempotência)**: reexecutar o script atualiza ou confirma a instalação sem quebrar o estado existente; não apaga arquivos do usuário fora de `OFS_HOME`.
- **RF-07 (Desinstalação)**: opção `--uninstall` remove o binário, o link e as linhas de ambiente que o próprio script adicionou.
- **RF-08 (Verificação pós-instalação)**: ao final, o script executa `ofs --version` (ou equivalente, confirmado na pesquisa) e um programa de teste mínimo (`ofs run` em arquivo temporário com saída esperada). Falha de verificação retorna código de saída diferente de zero.
- **RF-09 (Modo de ajuda e não interativo)**: `--help`, `--dry-run` (mostra o que faria sem alterar nada), `--yes` (sem perguntas) e `--prefix` ou equivalente.
- **RF-10 (Log)**: cada ação relevante é impressa com prefixo claro (`[info]`, `[aviso]`, `[erro]`), e erros indicam o passo que falhou.

### Projeto ofsweb

- **RF-11 (Execução com OFS instalada)**: após a instalação, `bash tests/run.sh` e `ofs run examples/app.ofs` funcionam sem exportar variáveis manualmente, desde que a instalação tenha sido feita pelo script.
- **RF-12 (Testes em CI-local)**: o `tests/run.sh` retorna código 0 em sucesso e diferente de zero em falha, e pode ser chamado pelo script de instalação como etapa final opcional (`--with-tests`).
- **RF-13 (Documentação de uso)**: o README passa a documentar o caminho "instalar OFS com o script" como o caminho principal, mantendo a configuração manual como alternativa.

Observação: melhorias de código no ofsweb (ex.: `Content-Length`, cabeçalhos em `Request`, leitura de corpo completo) estão fora deste MVP e ficam listadas em "Backlog" abaixo, conforme limitações já declaradas no README.

## 4. Requisitos não funcionais

- **RNF-01 (Distros)**: testado em Ubuntu LTS, Fedora estável, Arch/CachyOS e openSUSE Tumbleweed (ou Leap). Outras distros: caminho de erro documentado.
- **RNF-02 (Segurança)**: o script não executa `curl | sh`; baixa arquivo versionado, valida checksum quando publicado e usa `sudo` somente para instalar pacotes do sistema, com aviso antes. Nenhum segredo é gravado em arquivos de perfil.
- **RNF-03 (Portabilidade do shell)**: script em `bash` com `set -euo pipefail`, compatível com o bash do sistema nas distros-alvo. Não depende de zsh ou fish para rodar (apenas para escrever o perfil).
- **RNF-04 (Sem dependências extras)**: além de bash, coreutils e o gerenciador de pacotes da distro, nada precisa estar instalado.
- **RNF-05 (Idioma)**: mensagens do script em português, consistente com a documentação do projeto.
- **RNF-06 (Tamanho)**: script único de até cerca de 300 linhas, sem framework externo.

## 5. Critérios de aceitação (Given/When/Then)

| ID | Requisito | Critério |
|----|-----------|----------|
| CA-01 | RF-01 | Dado `/etc/os-release` com `ID=cachyos` ou `ID_LIKE=arch`, quando o script roda com `--dry-run`, então ele informa o gerenciador `pacman`. |
| CA-02 | RF-01 | Dado uma distro não listada (ex.: `ID=alpine`), quando o script roda, então sai com código diferente de zero e mensagem indicando instalação manual e o link do upstream. |
| CA-03 | RF-02 | Dado Ubuntu, quando o script instala dependências, então usa `apt` e pede confirmação antes do `sudo`. Em `--yes`, prossegue sem perguntar. |
| CA-04 | RF-03 | Dado uma release com checksum publicado, quando o download é alterado, então o script aborta antes de extrair e não cria o link. |
| CA-05 | RF-04 | Dado instalação padrão, quando termina com sucesso, então `~/.local/bin/ofs` existe e aponta para um binário executável em `~/.local/share/ofs`. |
| CA-06 | RF-05 | Dado zsh como shell, quando o script configura o ambiente, então escreve em `~/.zshrc` uma única vez mesmo se rodar duas vezes. |
| CA-07 | RF-06 | Dado instalação existente, quando o script roda de novo, então termina com código 0 e a contagem de linhas duplicadas em perfis permanece a mesma. |
| CA-08 | RF-07 | Dado instalação feita pelo script, quando roda `--uninstall`, então `~/.local/bin/ofs` e `OFS_HOME` são removidos e as linhas adicionadas no perfil também. Arquivos fora desses caminhos permanecem. |
| CA-09 | RF-08 | Dado instalação concluída, quando a verificação roda, então um programa de teste imprime a saída esperada e o script sai com 0. Com binário corrompido, sai com erro. |
| CA-10 | RF-09 | Dado `--dry-run`, quando roda em máquina limpa, então nenhum arquivo é criado nem pacote instalado. |
| CA-11 | RF-11 | Dado instalação concluída em um novo shell, quando roda `bash tests/run.sh` no ofsweb, então imprime `PASS tests/test_core.ofs`. |
| CA-12 | RF-12 | Dado saída de teste alterada (`tests/expected.txt` não confere), quando roda `tests/run.sh`, então sai com código diferente de zero. |
| CA-13 | RF-10 | Dado falha em qualquer etapa, quando o script termina, então a última linha `[erro]` indica o passo e o código de saída é não zero. |
| CA-14 | RNF-02 | Dado o código do script, quando revisado, então não contém `curl ... | sh` nem grava senhas, tokens ou chaves. |

## 6. Priorização (MoSCoW)

- **Must**: RF-01, RF-02, RF-03, RF-04, RF-05, RF-06, RF-08, RF-09 (`--dry-run`, `--help`), RF-10, RF-11, CA-01 a CA-07, CA-09, CA-10, CA-11, CA-13, CA-14.
- **Should**: RF-07 (desinstalação), RF-12 (`--with-tests`), checksum (CA-04), suporte a fish no perfil.
- **Could**: `--prefix` customizado, saída em JSON, instalação de modo `--system`.
- **Won't (agora)**: Windows, Termux, macOS, pacotes `.deb`/`.rpm`/AUR, build a partir do código-fonte do LLVM, atualização automática.

## 7. Backlog do ofsweb (fora do MVP)

Itens já declarados como limitações no README, para uma futura iteração:

- Leitura do corpo por `Content-Length` e limite maior que 8 KB.
- Cabeçalhos expostos em `Request`.
- Múltiplos clientes (threads ou `fork` equivalente).
- Cookies, middleware e HTTPS.

## 8. Premissas

- O usuário autorizou clonagem e instalação local (conforme pedido).
- A máquina-alvo principal é CachyOS/Arch, com `bash`, `sudo` e acesso à internet.
- A OFS publica release baixável para Linux x86-64. Se não publicar para aarch64, o script deve detectar a arquitetura e falhar com mensagem clara.

## 9. Questões em aberto (para pesquisa e arquitetura)

1. A release oficial traz o binário `ofs` pronto, ou exige build com LLVM/libc? Qual versão de LLVM?
2. Existe `magma.o` na release? Se não, o ofsweb precisa de mudança em `OFS_RUNTIME` ou o caminho foi substituído pelo `ofs build`?
3. Qual é o comando de versão da OFS (`ofs --version` ou outro)?
4. A release publica checksum (SHA256)? Onde?
5. O ofsweb deve continuar exigindo `OFS` e `OFS_RUNTIME`, ou o script passa a exportá-los sozinho?
6. Confirmar a documentação em `docs/en/GETTING_STARTED.md` do upstream antes de fixar os passos de instalação.

## 10. Próximos passos

1. Pesquisa (agente research): responder às questões 1 a 4 com a documentação oficial e registrar em `docs/pesquisa/`.
2. Arquitetura: definir se o instalador é um único `install.sh` ou um script com módulos por distro.
3. Implementação do script e testes em containers das distros-alvo (QA).
4. Atualizar o README do ofsweb com o caminho de instalação.
