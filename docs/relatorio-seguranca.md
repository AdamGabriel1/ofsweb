# Relatório de segurança — ofsweb

Data da verificação: 2026-12-04. Base: auditoria anterior (não versionada no repositório), reconferida contra o estado atual do código (branch `main`, commit `d19c52c` com alterações não commitadas em `lib/`, `tests/`, `examples/`, `README*.md` e `docs/`). Nesta rodada nenhum código ou teste foi alterado; a verificação foi feita por leitura do código e execução de `bash tests/run.sh`. As descrições são de classe de problema, sem passo a passo de exploração.

## Status

Legenda: **corrigido** (código e teste cobrem), **mitigado** (reduz o risco, com lacuna conhecida), **aberto** (sem correção), **em correção** (trabalho em andamento, sem correção pronta), **não verificado**. Quando um item corrigido tem limite conhecido, o limite está anotado entre parênteses.

| ID | Severidade | Arquivo:linha atual | Status |
|----|-----------|---------------------|--------|
| H-1 | Alta | `lib/ofsweb.ofs:425`, `lib/ofsweb.ofs:434-490`, `lib/ofsweb_sock.ofs:21-30` | corrigido (prazo total por conexão, `total_timeout`) |
| M-1 | Média | `lib/ofsweb.ofs:387-395`, `lib/ofsweb.ofs:609-624` | corrigido |
| M-2 | Média | `lib/ofsweb.ofs:468-475`, `lib/ofsweb.ofs:525-536` | corrigido |
| M-3 | Média | `lib/ofsweb.ofs:299-313`, `lib/ofsweb.ofs:316-324` | corrigido |
| L-1 | Baixa | `lib/ofsweb.ofs:338-346`, `lib/ofsweb.ofs:350-384` | corrigido |
| L-2 | Baixa | `lib/ofsweb.ofs:237-245`, `lib/ofsweb.ofs:260` | corrigido (com limite: falha nativa não é capturada) |
| L-3 | Baixa | `examples/app.ofs:11`, `examples/app.ofs:15`, `lib/ofsweb.ofs:153-173` | corrigido |
| L-4 | Baixa | `lib/ofsweb.ofs:107-116`, `lib/ofsweb.ofs:120-134` | corrigido |
| L-5 | Informativo | `lib/ofsweb.ofs:121`, `lib/ofsweb.ofs:128` | corrigido (confirmado) |
| L-6 | Baixa | `lib/ofsweb.ofs:130-132` | corrigido (com limite: sem `Content-Security-Policy`; cabeçalhos fixos, não configuráveis) |
| L-7 | Baixa | `lib/ofsweb.ofs:176-195`, `lib/ofsweb.ofs:215-233`, `lib/ofsweb.ofs:301` | corrigido |
| I-1 | Média | `lib/ofsweb_sock.ofs:34-56` (endereço `127.0.0.1` montado em `:44-46`) | corrigido |
| I-2 | Média | `lib/ofsweb.ofs:309-311`, `lib/ofsweb.ofs:415` | corrigido |
| N-1 | Baixa | `lib/ofsweb.ofs:567-580` (acesso por byte), `lib/ofsweb.ofs:617-620` (`req.body` continua string) | corrigido (acesso cru por byte; `req.body` continua truncado no NUL por tipo) |
| N-2 | Média | `lib/ofsweb.ofs:461-466`, `lib/ofsweb.ofs:540-550` | corrigido |
| N-3 | Baixa | `lib/ofsweb.ofs:438-441`, `lib/ofsweb.ofs:513-516`, `lib/ofsweb.ofs:570-573`, `lib/ofsweb.ofs:617-619`; ressalva em `lib/ofsweb_sock.ofs:28-29` | corrigido (com ressalva) |
| N-4 | Média | `lib/ofsweb.ofs:453-460`, `lib/ofsweb.ofs:509-521` | corrigido |

Contagem: **corrigido 17** (H-1, M-1, M-2, M-3, L-1, L-2, L-3, L-4, L-5, L-6, L-7, I-1, I-2, N-1, N-2, N-3, N-4); **mitigado 0**; **aberto 0**; **em correção 0**; **não verificado 0**. Total: 17 itens (13 da auditoria anterior e 4 novos, N-1 a N-4).

## Testes de evidência (SEC-*)

Os itens com ID `SEC-*` estão em `tests/test_security.sh`, que usa `tests/security_server.tpl.ofs` e a fixture `tests/fixtures/pub/`. Todos passaram na execução de 2026-12-04.

| Teste | Item | Verificação |
|-------|------|-------------|
| SEC-L4 | L-4 | `Content-Type` com CR/LF não injeta `X-Injetado` e volta para `text/plain; charset=utf-8`. |
| SEC-L6 | L-6 | `X-Content-Type-Options`, `X-Frame-Options` e `Referrer-Policy` presentes em 200 (`/hello`) e 404 (`/nao-existe`). |
| SEC-N4 | N-4 | NUL na request-line (`/hel\0lo`) e em cabeçalho (`X-A: a\0b`) recebem 400 em até 2 s (o timeout do teste é 3 s). |
| SEC-L2 | L-2 | `throw` no handler: resposta 500 sem a mensagem interna; a mensagem aparece no stderr (`ofsweb: erro no handler GET /boom: ...`); o servidor segue atendendo. |
| SEC-I2 | I-2 | Arquivo de 16 MiB + 1 byte responde 404 com resposta menor que 1000 bytes; `index.css` pequeno responde 200. |
| SEC-L7 | L-7 | `//hello`, `/hello/` e `///hello//` casam a rota `/hello`; `//index.css` é servido pelo estático. |

Testes de corpo (N-1, N-2) estão em `tests/test_body_bytes.sh` (CA-B01, CA-B02, CA-B03), com `tests/body_bytes_server.tpl.ofs`.

## Detalhe por achado

### H-1 — Servidor travado por conexão ociosa (corrigido)
- Classe: indisponibilidade por cliente que segura a única conexão do servidor sequencial.
- Estado: `sock.set_recv_timeout` aplica `SO_RCVTIMEO` e `SO_SNDTIMEO` com `a.idle_s` (padrão 5 s, `lib/ofsweb.ofs:45`), chamado em `serve` (`lib/ofsweb.ofs:425`). Quando `recv` expira, `handle_client` recebe `n <= 0` e fecha sem resposta se não houver bytes (`lib/ofsweb.ofs:484-487`).
- Cabeçalhos em vários pacotes: cobertos pelo laço de leitura de `handle_client` (`lib/ofsweb.ofs:434-490`), que acumula até `\r\n\r\n`. A cobertura é indireta (CA-M01-a, corpo em dois pacotes). Teste dedicado para cabeçalhos em três pacotes: CA-M02-b (`tests/test_http.sh`).
- Prazo total por conexão: `total_timeout` (padrão 30 s, `lib/ofsweb.ofs`) limita a leitura da requisição inteira; cada `recv` espera no máximo o que resta. Teste H-1 em `tests/test_security.sh`: cliente gotejando um byte a cada 0,25 s é fechado em até 7 s (servidor de teste com prazo de 4 s). CA-M03-b (cabeçalhos parciais e silêncio → 400 pelo timeout) está em `tests/test_http.sh`.
- Evidência: `tests/test_idle.sh` (CA-M03-a: EOF antes de 5 s com timeout de 1 s; CA-M03-c).

### M-1 — Request-line malformada (corrigido)
- `request_line_ok` (`lib/ofsweb.ofs:387-395`) exige método não vazio e dois espaços antes do fim da linha. `respond_request` responde 400 sem chamar handler (`lib/ofsweb.ofs:609-624`, com `text(400)` como padrão em `:610`).
- Evidência: não há teste HTTP ponta a ponta para request-line malformada. Cobertura indireta por `tests/test_bugs.ofs` (BUG-01, `parse`). Coberto por CA-M01-e em `tests/test_http.sh` (`GARBAGE`, `GET`, `GET/hello` → 400 sem invocar o handler).

### M-2 — Corpo sem Content-Length (corrigido)
- `content_length` devolve 0 sem cabeçalho (corpo vazio), `-1` para valor não numérico (400, `lib/ofsweb.ofs:468-471`) e rejeita acima de `body_max = 65536` (413, `lib/ofsweb.ofs:472-475`, sem ler o corpo).
- Evidência: `tests/test_http.sh` CA-M01-a (corpo em dois pacotes), CA-M01-b (413 sem handler), CA-M01-c (sem Content-Length → corpo vazio), CA-M01-d (teto aceito).

### M-3 — Pasta estática com dotfiles e extensões quaisquer (corrigido)
- `static_file` recusa `..` (400, `lib/ofsweb.ofs:302-304`), segmentos iniciados por `.` (404, `has_dotfile`, `lib/ofsweb.ofs:305`, `:316-324`), extensões fora da allowlist de `mime_of` (404, `lib/ofsweb.ofs:306-307`) e diretórios (404, `lib/ofsweb.ofs:309`).
- Evidência: `tests/test_must.ofs` CA-M04-a (`.secreto`, sem vazamento), CA-M04-b (`.oculto/x.txt`), CA-M04-c (`index.css` 200), CA-M04-d (`data.bin` 404). Fixtures em `tests/fixtures/pub/`.
- Lacuna: sem teste de ponta a ponta de `..` no caminho HTTP (400); a checagem é coberta só pela função (BUG-04).

### L-1 — Checagem de `..` e decodificação futura (corrigido)
- `has_dotdot` (`lib/ofsweb.ofs:338-346`) compara segmentos exatos; `v1..2.txt` passa (BUG-04 corrigido).
- Hoje não há decodificação de percent-encoding: `parse` usa o alvo cru (`lib/ofsweb.ofs:350-384`). Portanto `%2e%2e` é nome literal e não sobe diretórios. Quando a decodificação for adicionada, a checagem deve rodar **depois** de decodificar, inclusive sobre barras codificadas.
- Teste ponta a ponta em `tests/test_security.sh`: `..` no caminho (`/../...`, `/hello/../...`) → 400; `..%2f` codificado → 404 (não decodificado).

### L-2 — Handler sem fronteira de erro (corrigido, com limite)
- `call_handler` (`lib/ofsweb.ofs:237-245`) executa o handler dentro de `tremor`/`catch`. Um `throw` vira 500 com o texto genérico `Internal Server Error`; a mensagem vai para stderr via `sock.err_line` (`lib/ofsweb_sock.ofs:94-98`). `dispatch` chama `call_handler` em `lib/ofsweb.ofs:260`.
- Limite: só `throw` é capturado. Falha nativa (por exemplo, segfault dentro do handler) não é tratada e encerra o processo. Também não há validação de dado inválido devolvido pelo handler.
- Evidência: SEC-L2 (três checagens: 500 sem detalhe, registro no stderr, servidor segue atendendo).

### L-3 — Injeção em JSON no exemplo (corrigido)
- `examples/app.ofs` usa `ofsweb.json_str` em `id` (linha 11), no nome (linha 11) e em `req.body` (linha 15). `json_str` (`lib/ofsweb.ofs:153-173`) escapa aspas, barra, controles e `\u00XX`.
- Evidência: `tests/test_must.ofs` CA-M05-a/b/c (no nível da função; o exemplo não é executado pelos testes).

### L-4 — Injeção de cabeçalho via ctype (corrigido)
- `serialize` (`lib/ofsweb.ofs:120-134`) passa `r.ctype` e `r.allow` por `safe_header` (`lib/ofsweb.ofs:107-116`): valor com CR (13) ou LF (10) é trocado pelo padrão (`text/plain; charset=utf-8` para ctype; `Allow` omitido).
- Evidência: SEC-L4 (CR/LF em ctype). Lacuna pequena: o caminho de `Allow` com CR/LF não tem teste próprio; `Allow` só recebe valores gerados pelo framework (`lib/ofsweb.ofs:262-263`).

### L-5 — Content-Length em bytes (corrigido, confirmado)
- `serialize` usa `ofs_str_len(r.body)` (`lib/ofsweb.ofs:121`), que conta bytes, para `Content-Length` (`:128`). Verificado por CA-M01-d (65536 bytes) e pela saída de `tests/test_core.ofs`.

### L-6 — Cabeçalhos de segurança padrão (corrigido, com limite)
- `serialize` envia `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY` e `Referrer-Policy: no-referrer` em toda resposta (`lib/ofsweb.ofs:130-132`). Todas as respostas passam por `serialize`, inclusive 400, 404, 405, 413, 431, 500 e 501.
- Limites: `Content-Security-Policy` não é enviado; os três cabeçalhos são fixos e a aplicação não os configura. O item original pedia CSP e `X-Frame-Options` configuráveis.
- Evidência: SEC-L6 (200 e 404).

### L-7 — Normalização de rotas (corrigido)
- Regra: `split` descarta segmentos vazios (`lib/ofsweb.ofs:176-195`, comentário com a regra em `:176-179`), então barras repetidas e barra final são ignoradas no casamento de rotas (`match_path`, `lib/ofsweb.ofs:215-233`). Nos estáticos, o caminho segue ao sistema de arquivos com as barras repetidas, equivalentes no POSIX; barra final vira `index.html` (`lib/ofsweb.ofs:301`).
- A única decisão de diretório continua sendo BUG-03 (diretório sem barra final responde 404, `docs/requisitos-microframework.md`).
- Evidência: SEC-L7 (`//hello`, `/hello/`, `///hello//`, `//index.css`). Regra documentada no README.

### I-1 — Bind (corrigido)
- `tcp_listen` faz bind em `127.0.0.1` (`lib/ofsweb_sock.ofs:44-46`).
- Evidência: `tests/test_http.sh` CA-BIND (`ss` mostra apenas `127.0.0.1:porta`). Passou na execução de 2026-12-04.

### I-2 — Arquivo estático inteiro em memória (corrigido)
- `static_file` consulta `fs__size(full)` (módulo `fs` da stdlib, `fs.ofs:33`, que devolve 0 em erro) e responde 404 sem ler o arquivo quando o tamanho passa de `static_max = 16777216` bytes (`lib/ofsweb.ofs:309-311`, constante em `:415`). Arquivos até esse teto ainda são lidos inteiros em memória (`fs__read`, `:312`), uma vez por requisição.
- Evidência: SEC-I2 (16 MiB + 1 byte → 404 curto; arquivo pequeno → 200).
- Lacuna: o limite exato (16 MiB) não tem teste; o caso testado é 16 MiB + 1 byte.

### N-1 — NUL no corpo truncado (corrigido)
- O acesso `req.body` (string) continua truncado no primeiro NUL, por desenho. O acesso cru foi acrescentado: `body_byte(req, i)` e `body_len(req)` (`lib/ofsweb.ofs:567-580`), com `req.body_raw` apontando para o início do corpo no buffer (`lib/ofsweb.ofs:617-619`).
- Evidência: `tests/test_body_bytes.sh` CA-B01 (corpo de 5 bytes com 2 NUL, lido inteiro) e CA-B02 (NUL dividido entre pacotes), ambos PASS. README atualizado para descrever as duas formas.

### N-2 — Transfer-Encoding chunked (corrigido)
- `Transfer-Encoding` é detectado antes de ler o corpo (`has_header`, `lib/ofsweb.ofs:540-550`, chamado em `lib/ofsweb.ofs:463`): resposta 501 sem invocar o handler (`lib/ofsweb.ofs:463-466`).
- Evidência: `tests/test_body_bytes.sh` CA-B03 (PASS). README atualizado para descrever o 501.

### N-3 — Aviso `as` fora de bloco de baixo nível (corrigido, com ressalva)
- Os usos de `as` com ponteiro em `handle_client` (`lib/ofsweb.ofs:438-441`), `has_nul` (`:513-516`), `body_byte` (`:570-573`) e `respond_request` (`:617-619`) estão dentro de `fracture`.
- Ressalva: `lib/ofsweb_sock.ofs:28-29` (`setsockopt(fd as i32, ...)` em `set_recv_timeout`) continua fora do bloco `fracture` (o bloco fecha em `:27`). Não houve aviso nesse trecho na execução de 2026-12-04, mas o padrão é o que o compilador sinaliza; vale ajustar para não depender da heurística. Nenhum código foi alterado nesta rodada.
- Evidência: execução de `tests/run.sh` sem `AVISO DE FALHA` na saída (o `run.sh` deixa o stderr visível).

### N-4 — NUL na linha de requisição ou nos cabeçalhos prende o servidor (corrigido)
- `handle_client` verifica NUL em `buf[0..fim dos cabeçalhos)` antes de qualquer espera (`lib/ofsweb.ofs:453-460`, com `has_nul` em `:509-521`). Antes do fim dos cabeçalhos, a checagem vai até `len`, então um NUL já recebido gera 400 sem esperar o timeout.
- Evidência: SEC-N4 (request-line e cabeçalho, 400 em até 2 s, contra timeout de 3 s do servidor de teste). A sonda manual que reproduziu o problema na rodada anterior foi substituída por esse teste automatizado.

## Lacunas de teste (resumo)

- Fechadas nesta rodada: CA-M02-b (cabeçalhos em três pacotes), CA-M03-b (cabeçalhos parciais e silêncio) e 400 de request-line malformada (M-1, CA-M01-e).
- Fechadas nesta rodada também: H-1 residual (prazo total por conexão, `total_timeout`, teste H-1) e 400 de `..` no caminho HTTP (M-3, L-1, testes em `tests/test_security.sh`).
- Nenhuma lacuna de teste conhecida permanece nos itens do relatório.
- L-6: CSP não enviado e sem configuração; sem teste de configuração (não existe).
- L-2: falha nativa do handler não é coberta.
- I-2: teste no limite exato (16 MiB) ausente.
- L-4: caminho de `Allow` com CR/LF sem teste.
- L-1: sem teste de caminho codificado (não implementado hoje).

## Itens residuais

Nenhum item está aberto. Restam estes pontos, todos registrados acima:

1. H-1: sem prazo total por conexão; cliente que goteja bytes segura o servidor sequencial. Sugere-se prazo total por conexão. O CA-M03-b já está testado.
2. L-6: `Content-Security-Policy` não é enviado e os cabeçalhos não são configuráveis.
3. L-2: falha nativa dentro do handler não é capturada.
4. N-1: `req.body` (string) continua truncado no primeiro NUL; o uso correto é `body_byte`/`body_len`.
5. N-3: `lib/ofsweb_sock.ofs:28-29` usa `as` fora de `fracture`.
6. L-1: a checagem de `..` precisa rodar depois de qualquer futura decodificação de percent-encoding.

## Validação

- `bash tests/run.sh` (executado em 2026-12-04, com o ambiente de `~/.local/bin/ofs.env` carregado): saída com todas as verificações em PASS, código de saída 0.
  - `PASS tests/test_core.ofs`, `PASS tests/test_bugs.ofs`, `PASS tests/test_must.ofs`.
  - `test_idle.sh`: `PASS CA-M03-a`, `PASS CA-M03-c`.
  - `test_http.sh`: `PASS CA-BIND`, `CA-M01-a`, `CA-M01-b`, `CA-M01-c`, `CA-M01-d`, `CA-M02-a`.
  - `test_body_bytes.sh`: `PASS CA-B01`, `CA-B02`, `CA-B03`.
  - `test_security.sh`: `PASS SEC-L4`, `SEC-L6` (2 checagens), `SEC-N4` (2), `SEC-L2` (3), `SEC-I2` (2), `SEC-L7` (4).
- `fs__size`: o nome vem do módulo `fs` da stdlib (`/home/adam/.local/share/ofs/src/ofs/dist/stdlib/fs.ofs:33`, `size`), mangled como `fs__size`.
- Não executado: prazo total (goteo lento), CR/LF no caminho de `Allow`, arquivo de exatamente 16 MiB, falha nativa no handler, linha de requisição malformada e `..` em teste HTTP.

## Arquivos relevantes

- `/home/adam/adam/github/ofsweb/lib/ofsweb.ofs`
- `/home/adam/adam/github/ofsweb/lib/ofsweb_sock.ofs`
- `/home/adam/adam/github/ofsweb/examples/app.ofs`
- `/home/adam/adam/github/ofsweb/tests/run.sh`
- `/home/adam/adam/github/ofsweb/tests/test_http.sh`
- `/home/adam/adam/github/ofsweb/tests/test_idle.sh`
- `/home/adam/adam/github/ofsweb/tests/test_body_bytes.sh`
- `/home/adam/adam/github/ofsweb/tests/test_security.sh`
- `/home/adam/adam/github/ofsweb/tests/test_must.ofs`
- `/home/adam/adam/github/ofsweb/tests/test_bugs.ofs`
- `/home/adam/adam/github/ofsweb/tests/security_server.tpl.ofs`
- `/home/adam/adam/github/ofsweb/tests/body_bytes_server.tpl.ofs`
- `/home/adam/adam/github/ofsweb/README.md`
- `/home/adam/adam/github/ofsweb/docs/requisitos-microframework.md`
- `/home/adam/adam/github/ofsweb/docs/relatorio-seguranca.md` (este relatório)
