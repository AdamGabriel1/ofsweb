# Requisitos do microframework ofsweb

Escopo: `lib/ofsweb.ofs` (microframework HTTP em OFS), `lib/ofsweb_sock.ofs` (camada de socket), o exemplo `examples/app.ofs` e a suite `tests/`.
Os requisitos do instalador da linguagem estão em `docs/requisitos-instalador-ofs.md` e não são tratados aqui.

Fontes: `README.md`, `lib/ofsweb.ofs` (625 linhas), `lib/ofsweb_sock.ofs` (99 linhas), `examples/app.ofs`, `tests/run.sh`, `tests/test_core.ofs`, `tests/test_bugs.ofs`, `tests/test_must.ofs`, `tests/test_idle.sh`, `tests/test_http.sh`.

Observação sobre o relatório de segurança: ele está em `docs/relatorio-seguranca.md`. Os itens de segurança abaixo (S-*, e as referências a L-*, N-*) vêm da lista informada pelo solicitante e da auditoria registrada nesse relatório.

Estado de verificação: `bash tests/run.sh` foi executado com todas as verificações em PASS (test_core, test_bugs, test_must, test_idle, test_http). Um item é "implementado" quando a verificação correspondente passa.

## 1. Requisitos funcionais existentes

| ID | Requisito existente | Onde está | Cobertura de teste |
|----|---------------------|-----------|--------------------|
| RF-E01 | Criar aplicação (`app()`) com lista de rotas, pasta estática vazia e timeout ocioso de 5 s | `ofsweb.app`, `lib/ofsweb.ofs` | Indireta (test_core, test_idle) |
| RF-E02 | Registrar rotas GET e POST (`get`, `post`) e genérico (`on`) | `on`, `get`, `post` | test_core (GET), test_http (POST) |
| RF-E03 | Casar padrão por segmento, com parâmetros `:nome` | `match_path` | test_core (`/users/:id`) |
| RF-E04 | Primeira rota com método e padrão casando vence | `dispatch` | test_core |
| RF-E05 | 405 com cabeçalho `Allow` quando só o padrão casa | `dispatch` | test_bugs (BUG-05, implementado) |
| RF-E06 | 404 quando nada casa | `dispatch` | test_core |
| RF-E07 | Servir arquivo estático de `static_dir` em GET, com tipo MIME por extensão (html, css, js, json, svg, png); demais extensões 404 | `static_file`, `mime_of` | test_must (`index.css` 200, `data.bin` 404) |
| RF-E08 | Caminho terminado em `/` vira `index.html` | `static_file` | Não testado |
| RF-E09 | Recusar segmento `..` no caminho estático com 400 | `has_dotdot`, `static_file` | Não testado diretamente (BUG-04, segmento exato, passa) |
| RF-E10 | Resposta de texto, JSON e HTML com tipo MIME correto | `text`, `json`, `html`, `respond` | test_core (JSON) |
| RF-E11 | Serialização HTTP/1.1 com status, `Content-Type`, `Content-Length` (tamanho do corpo) e `Connection: close` | `serialize` | test_core (`expected.txt`) |
| RF-E12 | Parser de linha de requisição (método, caminho, query) | `parse` | test_core, test_bugs (BUG-01) |
| RF-E13 | Corpo da requisição = bytes depois da linha vazia, cortado no `Content-Length` (até 64 KiB) | `parse`, `respond_request`, `handle_client` | test_http (CA-M01-a, CA-M01-d) |
| RF-E14 | Validação mínima da linha de requisição; malformada responde 400 | `request_line_ok`, `respond_request` | Não testado |
| RF-E15 | Obter parâmetro de rota por nome (`param`), `""` se ausente | `param` | test_core |
| RF-E16 | Servidor TCP sequencial: `serve(app, porta)` escuta somente em `127.0.0.1`, aceita, lê cabeçalhos (até 8192 bytes) e corpo (até 64 KiB), responde e fecha | `serve`, `handle_client`, `lib/ofsweb_sock.ofs` | test_http (CA-BIND, CA-M01, CA-M02-a) e test_idle |
| RF-E17 | Mensagem de status por código para os códigos listados | `reason` | test_bugs (BUG-02, `403` = `Forbidden`) |
| RF-E18 | Camada de socket própria: chama libc via `attach {xenolith:...}`, sem o módulo `net` | `lib/ofsweb_sock.ofs` | Indireta (test_http, test_idle) |

Limitações declaradas no README e confirmadas no código: uma conexão por vez; cabeçalhos limitados a 8192 bytes (431 acima); corpo limitado a 64 KiB (413 acima, sem ler o corpo); limites são constantes internas (`hdr_max`, `body_max`, `static_max`), sem configuração; `req.body` (string) é truncado no primeiro NUL, e o corpo completo fica acessível por `body_byte`/`body_len`; `Transfer-Encoding` responde 501 e não é decodificado; timeout é por leitura, sem prazo total por conexão; sem HEAD, OPTIONS, HTTPS, keep-alive, cookies, sessões e middleware; `Request` sem cabeçalhos.

### Defeitos conhecidos (BUG-01 a BUG-05): implementados

Reproduzidos em `tests/test_bugs.ofs`; `tests/expected_bugs.txt` registra o comportamento correto. A suíte passa, então os cinco defeitos estão corrigidos.

- BUG-01: requisição sem versão HTTP (`GET /hello\r\n...`) devolve caminho `/hello`, sem os cabeçalhos. Implementado (`parse` procura o fim do alvo na primeira linha).
- BUG-02: `reason(403)` devolve `Forbidden`. Implementado.
- BUG-03: `GET` de diretório sem barra final (ex.: `/lib`) responde 404. Implementado (decisão: 404, não redirecionamento 301).
- BUG-04: `has_dotdot("v1..2.txt")` devolve `false`; `..` só é recusado como segmento exato. Implementado.
- BUG-05: resposta 405 traz `Allow: POST`. Implementado.

## 2. Requisitos faltantes (MoSCoW)

### Must

- **M-01 Leitura do corpo por `Content-Length`.** Implementado. Lê cabeçalhos, obtém `Content-Length` e lê até completar o corpo, como bytes (NUL incluído, acessível por `body_byte`). Corpo acima do teto responde 413 sem invocar o handler. Desvio em relação ao texto original: o teto é constante interna de 64 KiB (`body_max`), não configurável. Limitações: `req.body` (string) é truncado no primeiro NUL; `Transfer-Encoding` responde 501 e não é decodificado.
- **M-02 Leitura completa dos cabeçalhos com limite.** Implementado. Lê em laços até `\r\n\r\n`. Acima de 8192 bytes sem fim de cabeçalhos responde 431. Desvio: limite interno fixo (`hdr_max`), não configurável.
- **M-03 Timeout de conexão ociosa.** Implementado. `SO_RCVTIMEO` e `SO_SNDTIMEO` são definidos por conexão com `idle_timeout` (padrão 5 s; `0` desliga). Cliente ocioso é desconectado sem travar o servidor sequencial. Verificado por test_idle.sh (com timeout de 1 s no servidor de teste).
- **M-04 Bloqueio de dotfiles em `static_dir`.** Implementado. Qualquer segmento iniciado por `.` responde 404, independentemente de o arquivo existir.
- **M-05 Escaping seguro no exemplo e helper de JSON.** Implementado. `ofsweb.json_str(s)` existe e é usado em `examples/app.ofs` para `id`, `req.body` e o eco.
- **M-06 Correção de BUG-01 a BUG-05.** Implementado (ver seção acima).

### Should

- **S-01 Cabeçalhos de segurança padrão** em todas as respostas. Implementado parcialmente: `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY` e `Referrer-Policy: no-referrer` são enviados em toda resposta (`serialize`, testados por SEC-L6). Não implementado: `Content-Security-Policy`, e nenhum dos cabeçalhos é configurável por aplicação.
- **S-02 Cabeçalhos da requisição em `Request`** (leitura por nome, sem diferenciar maiúsculas), incluindo `Content-Type` e `Content-Length`. Não implementado (`Request` não tem campo de cabeçalhos; `Content-Length` é lido internamente).
- **S-03 Acesso a query string por nome** (`ofsweb.query(req, "x")`) com decodificação de percentual (`%20`, `+`). Implementado: ver `docs/adr/0001-decodificacao-percentual-no-caminho-e-query-por-nome.md` e os testes em `tests/test_phase2.ofs` e `tests/test_security.sh`.
- **S-04 Decodificação de percentual no caminho** antes do casamento de rota e do acesso estático, sempre seguida de revalidação de `..` e dotfiles (evita `%2e%2e`). Implementado: ver `docs/adr/0001-decodificacao-percentual-no-caminho-e-query-por-nome.md` (decisão e consequências, incluindo a quebra de compatibilidade de `%` literal) e os casos `S-04` em `tests/test_security.sh`.
- **S-05 Limite de tamanho de arquivo estático** e leitura sem carregar arquivo inteiro na memória quando acima do limite. Implementado: arquivos acima de 16 MiB (`static_max`) respondem 404 sem serem lidos (`fs__size` antes de `fs__read`; SEC-I2). Arquivos até o limite ainda são lidos inteiros, uma vez por requisição.
- **S-06 Resposta 500 controlada** quando um handler falha, com log de erro no console. Implementado para `throw` (500 genérico, detalhe no stderr; SEC-L2). Não implementado: tratamento de dado inválido devolvido pelo handler, e falha nativa (segfault) não é capturada.
- **S-07 Suporte a `HEAD`** (mesmos cabeçalhos de `GET`, sem corpo) e `OPTIONS` mínimo. Não implementado.
- **S-08 Endereço de escuta configurável.** Hoje `serve` fixa `127.0.0.1` (verificado por CA-BIND); a porta é passada por argumento. Não implementado: não há opção de endereço.

### Could

- **C-01 Múltiplos clientes** (threads ou `fork` equivalente, se a OFS oferecer), mantendo a interface de `serve`. Não implementado.
- **C-02 Keep-alive** (`Connection: keep-alive` com reuso de conexão). Não implementado (`Connection: close` sempre).
- **C-03 Middleware simples** (lista de funções executadas antes do handler). Não implementado.
- **C-04 Cache de cabeçalhos condicionais** (`ETag`, `Last-Modified`, 304) em estáticos. Não implementado.
- **C-05 Tipos MIME adicionais** (`.txt`, `.ico`, `.woff2`, `.webp`). Não implementado.

### Won't (neste ciclo)

- Cookies, sessões e autenticação (fora do MVP).
- HTTPS / TLS.
- Chunked transfer encoding na leitura de requisição.
- Roteamento por expressão regular.

## 3. Critérios de aceitação (Given/When/Then) para os Must

Os valores abaixo são os implementados. Quando o critério original dizia outro valor, a diferença está anotada.

**M-01 Corpo por `Content-Length`: implementado**

- CA-M01-a: Dado `Content-Length: 20` com corpo de 20 bytes enviado em dois pacotes, então `req.body` contém os 20 bytes. Verificado por test_http.sh.
- CA-M01-b: Dado `Content-Length` acima do teto, então 413 sem invocar o handler. Verificado por test_http.sh com `Content-Length: 70000`. Teto implementado: 65536 bytes (o texto original citava 1 MB como exemplo).
- CA-M01-c: Dado POST sem `Content-Length`, então `req.body` é `""`. Verificado por test_http.sh.
- CA-M01-d: Dado corpo de exatamente 65536 bytes, então é aceito (200). Verificado por test_http.sh.

**M-02 Cabeçalhos completos com limite: implementado**

- CA-M02-a: Dado cabeçalhos de 9000 bytes sem fim (acima de 8192), então 431, sem executar rota. Verificado por test_http.sh.
- CA-M02-b: Dado cabeçalhos de 300 bytes enviados em três pacotes, então a requisição é processada com todos os cabeçalhos. Não verificado por teste dedicado (a leitura em laço é coberta indiretamente por CA-M01-a).

**M-03 Timeout de conexão ociosa: implementado**

- CA-M03-a: Dado cliente que conecta e não envia nada, então o servidor fecha a conexão ao expirar o timeout e aceita a próxima. Verificado por test_idle.sh (timeout de 1 s no servidor de teste; o padrão do framework é 5 s).
- CA-M03-b: Dado cliente que envia cabeçalhos parciais e para, então o timeout fecha a conexão sem responder 200. Não verificado por teste dedicado.
- CA-M03-c: Dado requisição válida enviada antes do timeout, então a resposta 200 chega. Verificado por test_idle.sh.

**M-04 Dotfiles bloqueados: implementado**

- CA-M04-a: Dado `public/.env` existente, quando `GET /.env`, então 404 e sem o conteúdo. Verificado por test_must.ofs.
- CA-M04-b: Dado `GET /.oculto/x.txt`, então 404. Verificado por test_must.ofs. (`/.git/config` segue a mesma regra e não tem teste próprio.)
- CA-M04-c: Dado `GET /index.css`, então 200. Verificado por test_must.ofs.

**M-05 Escaping no exemplo: implementado**

- CA-M05-a: Dado `ofsweb.json_str("a\"b\\c")`, então devolve `a\"b\\c`. Verificado por test_must.ofs.
- CA-M05-b: Dado `POST /api/echo` com corpo `x"}`, então o JSON é válido. Não verificado por requisição real ao exemplo; a função `json_str` é verificada (`x\"}`) e o exemplo a usa.
- CA-M05-c: Dado parâmetro com `"`, então o JSON gerado é válido. Verificado no nível da função `json_str` (test_must.ofs), não pelo exemplo em execução.

**M-06 Correção de BUG-01 a BUG-05: implementado**

- CA-M06-a: `parse("GET /hello\r\nHost: t\r\n\r\n")` tem `path` `/hello`. Verificado por test_bugs.ofs (BUG-01a).
- CA-M06-b: `reason(403)` é `Forbidden`. Verificado por test_bugs.ofs (BUG-02).
- CA-M06-c: `GET /lib` com diretório `lib` responde 404. Verificado por test_bugs.ofs (BUG-03).
- CA-M06-d: `has_dotdot("v1..2.txt")` é `false`. Verificado por test_bugs.ofs (BUG-04). O caso `has_dotdot("a/../b")` = `true` não tem teste próprio nesta suíte.
- CA-M06-e: `GET /x` com rota só `POST /x` responde 405 com `Allow: POST`. Verificado por test_bugs.ofs (BUG-05).

## 4. Fora de escopo

- Cookies, sessões, autenticação e autorização de usuários.
- HTTPS e TLS (terminação deve ficar em proxy externo).
- Chunked transfer encoding na leitura de requisição.
- Compressão gzip.
- WebSocket e HTTP/2.
- Roteamento por regex e validação de tipos de parâmetro.
- ORM, templates e gerenciamento de dependências.
- Alterações no instalador da linguagem OFS (tratadas em `docs/requisitos-instalador-ofs.md`).

## 5. Premissas e perguntas em aberto

- Premissa resolvida: a libc oferece timeout de socket. `lib/ofsweb_sock.ofs` usa `setsockopt` com `SO_RCVTIMEO`/`SO_SNDTIMEO` (M-03 implementado).
- Premissa resolvida: a leitura em laço com retorno parcial funciona. `handle_client` lê até completar cabeçalhos e `Content-Length`.
- Resposta: os limites de cabeçalhos e corpo são constantes internas, não configuráveis em `app()` nem por rota. Continua em aberto se devem ser configuráveis.
- Resposta: `Request` expõe o corpo bruto por `ofsweb.body_byte(req, i)` e `ofsweb.body_len(req)`, para upload binário. `req.body` continua sendo string e truncado no primeiro NUL.
- Decisão tomada: BUG-03 responde 404 (não 301 para barra final).
- Pergunta em aberto: a verificação de `AVISO DE FALHA` do compilador (uso de `as` com ponteiro fora de bloco `fracture`/`bedrock`/`abyss`) precisa ser tratada antes que vire erro na data indicada pelo compilador.
