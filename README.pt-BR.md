# ofsweb

Microframework HTTP para [OFS](https://github.com/Samwns/Obsidian-Fault-Script) (MVP).

- Roteamento por método e padrão, com parâmetros (`/api/users/:id`). Vence a primeira rota que casa; caminho que casa com outro método responde 405 com o cabeçalho `Allow`. A rota ignora barras repetidas e barra final (`//hello` e `/hello/` casam `/hello`).
- Respostas `text`, `json`, `html` e `respond` (status e tipo MIME livres).
- `json_str` escapa texto para uso dentro de string JSON (não adiciona as aspas externas).
- Arquivos estáticos a partir de uma pasta (`static_dir`), apenas em GET, até 16 MiB por arquivo (arquivos maiores respondem 404).
- Parser de requisição (método, caminho, query bruta, corpo).
- Camada de socket em `lib/ofsweb_sock.ofs`: chama as funções de socket da libc por `attach {xenolith:...}`. Não usa o módulo `net` do OFS.
- Servidor sequencial (`serve`) ou concorrente (`serve_pool`, N threads, build nativo), preso a `127.0.0.1` por padrão, keep-alive HTTP/1.1, timeout ocioso por leitura de cada conexão.
- Corpo da requisição lido como bytes por `Content-Length` (teto de 64 KiB; acima disso, 413). `req.body` é string cortada no primeiro byte NUL; para dados binários use `body_byte` e `body_len`.
- Cabeçalhos lidos até a linha vazia (teto de 8192 bytes; acima disso, 431). Byte NUL na linha de requisição ou nos cabeçalhos responde 400.
- `Transfer-Encoding: chunked` é decodificado; outras codificações respondem 501 sem chamar o handler.
- Toda resposta leva `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY` e `Referrer-Policy: no-referrer`.
- Um `throw` em handler vira resposta 500 genérica; a mensagem vai para o stderr.

## Uso

Os caminhos em `attach` são relativos ao arquivo que contém o `attach`.

```ofs
attach {F:lib/ofsweb.ofs}

vein get_user(req: Request) -> Response {
    return ofsweb.json(200, "{\"id\":\"" + ofsweb.json_str(ofsweb.param(req, "id")) + "\"}");
}

core main() {
    forge app = ofsweb.app();
    ofsweb.static_dir(app, "public/");
    ofsweb.idle_timeout(app, 5);
    ofsweb.get(app, "/api/users/:id", get_user);
    ofsweb.serve(app, 8080);
}
```

Exemplo completo: `examples/app.ofs` (rotas `/`, `/api/users/:id`, `POST /api/echo` e arquivos estáticos). Execute a partir da raiz do repositório, porque `static_dir` usa caminho relativo ao diretório de trabalho e a pasta `public/` não é versionada.

### API usada

| Função | Finalidade |
|--------|------------|
| `ofsweb.app()` | Cria a aplicação (timeout ocioso de 5 s, sem pasta estática). |
| `ofsweb.static_dir(app, dir)` | Pasta estática; string vazia desliga. |
| `ofsweb.idle_timeout(app, secs)` | Segundos sem dados (por leitura) antes de fechar uma conexão ociosa; `0` desliga o timeout. |
| `ofsweb.total_timeout(app, secs)` | Prazo total, em segundos, para ler a requisição inteira (cabeçalhos e corpo) de uma conexão; `0` desliga. Padrão de 30 s. |
| `ofsweb.get` / `ofsweb.post` / `ofsweb.on` | Registro de rotas. |
| `ofsweb.text` / `json` / `html` / `respond` | Construtores de resposta. |
| `ofsweb.param(req, name)` | Valor de parâmetro de rota, ou `""`. |
| `ofsweb.json_str(s)` | Escape de string para JSON. |
| `ofsweb.body_len(req)` | Tamanho do corpo em bytes (o `Content-Length` informado pelo cliente). |
| `ofsweb.body_byte(req, i)` | Byte `i` do corpo como 0..255, ou -1 fora de `0..body_len-1`. Funciona com bytes NUL. |
| `ofsweb.serve(app, port)` | Inicia o loop do servidor em `127.0.0.1` (retorna 2 se não conseguir abrir a porta). |

O corpo da requisição está disponível em duas formas:

- `req.body` é uma string cortada no `Content-Length` informado pelo cliente, mas termina no primeiro byte NUL (semântica de `obsidian`). Por isso pode ser menor que o corpo.
- `ofsweb.body_len(req)` e `ofsweb.body_byte(req, i)` leem o corpo completo como bytes, NUL incluído. Use-os para dados binários ou corpos que podem conter NUL.

Os cabeçalhos da requisição não são expostos aos handlers (ver limitações).

## Requisitos

- O `ofs` (CLI) do repositório da linguagem OFS e a runtime `magma.o`.
- Se o `ofs` não estiver no `PATH`, carregue o ambiente gerado pelo instalador local (`~/.local/bin/ofs.env`, que define `OFSCC`, `OFS_RUNTIME` e `OFS_STDLIB`):

```bash
set -a; . ~/.local/bin/ofs.env; set +a
```

- `ss` (iproute2), `timeout` (coreutils) e bash, usados pelos testes de socket.

## Executar

```bash
ofs run examples/app.ofs      # sobe em http://127.0.0.1:8080
bash tests/run.sh             # suite de testes
```

`OFS` sobrescreve o binário `ofs` usado pelos testes (padrão: `ofs` do `PATH`).

### Testes

`tests/run.sh` executa, nesta ordem:

- `tests/test_core.ofs` (roteamento, parser, serialização; regressão, comparada com `tests/expected.txt`);
- `tests/test_bugs.ofs` (bugs BUG-01 a BUG-05, comparados com `tests/expected_bugs.txt`);
- `tests/test_must.ofs` (json_str, dotfiles e regras de arquivos estáticos, comparados com `tests/expected_must.txt`);
- `tests/test_idle.sh` (socket real: conexão ociosa é fechada e a requisição seguinte recebe 200);
- `tests/test_http.sh` (socket real: bind só em `127.0.0.1`; corpo por `Content-Length` enviado em dois pacotes; corpo de 65536 bytes aceito; 413 acima do teto; POST sem `Content-Length` recebe corpo vazio; 431 para cabeçalhos sem linha vazia);
- `tests/test_body_bytes.sh` (socket real: corpo com bytes NUL lido inteiro por `body_byte`, incluindo NUL dividido em dois pacotes; `Transfer-Encoding` chunked é decodificado e chama o handler);
- `tests/test_security.sh` (socket real, checagens `SEC-*`: cliente que goteja bytes é fechado pelo prazo total; `..` no caminho estático recebe 400, `..%2f` codificado também recebe 400 (o caminho é decodificado antes), e a decodificação de percentual em rotas e estáticos (`%41`, `%2F` não separa segmento de rota, `%2e%2e` recebe 400, `%252e` não é decodificado duas vezes, `%00` e CR/LF viram `?`); CR/LF em `Content-Type` não injeta cabeçalho; cabeçalhos de segurança em 200 e 404; NUL na linha de requisição ou nos cabeçalhos recebe 400 antes do timeout; `throw` recebe 500 sem o detalhe na resposta, com o detalhe no stderr; arquivo estático acima de 16 MiB recebe 404; barras repetidas e barra final casam rotas e estáticos).

Os scripts de socket usam porta sorteada na faixa 20000-39999 e precisam de `ss` e `timeout`.

O script termina com status 1 se alguma verificação falhar. Execute `PATH=$HOME/.local/bin:$PATH bash tests/run.sh` (cerca de 2 minutos) e leia as linhas PASS/FAIL e o status de saída (0 significa que todas as verificações passaram).

## Limitações conhecidas (estado atual)

- **Endereço de escuta:** por padrão `serve` escuta em `127.0.0.1`. `listen_host` altera o endereço (IPv4 literal); com `0.0.0.0` fica acessível pela rede.
- **Limites:** os limites de cabeçalhos (8192 bytes por padrão) e de corpo (65536 bytes por padrão) são definidos por `limits`. O limite de arquivo estático (16 MiB) continua fixo (`static_max`).
- **Cabeçalhos até 8192 bytes:** uma requisição cujo bloco de cabeçalhos (até a linha vazia) não termina dentro de 8192 bytes recebe 431. Os bytes depois da linha vazia contam apenas para o corpo.
- **Corpo até 64 KiB:** um `Content-Length` acima de 65536 recebe 413 logo após a leitura dos cabeçalhos, sem ler o corpo. Um cliente que ainda esteja enviando pode ver a conexão resetada em vez da resposta.
- **Bytes NUL:** NUL na linha de requisição ou nos cabeçalhos recebe 400. No corpo, NUL é aceito e lido por `body_byte`, mas `req.body` (a string) continua terminando no primeiro NUL.
- **Transfer-Encoding:** `chunked` é decodificado (tamanho em hex, extensões ignoradas, dados em vários pacotes). Outras codificações recebem 501 sem chamar o handler.
- **`Content-Length` inválido:** valor que não é número (ou que não pode ser lido) recebe 400.
- **Sem `Content-Length`:** o corpo fica vazio.
- **Threads:** `serve` é sequencial. `serve_pool(app, porta, workers)` usa `workers` plumes e exige `ofs build` (nativo); no `ofs run` o laço de accept nunca termina.
- **Dois timeouts por conexão:** `idle_timeout` (padrão 5 s) limita a espera entre duas leituras. `total_timeout` (padrão 30 s) limita a requisição inteira: um cliente que goteja um byte por vez é cortado ao passar do prazo, então não mantém o único servidor ocupado indefinidamente. Ambos podem ser desligados com `0`.
- **Cabeçalhos:** `header(req, "Nome")` lê qualquer cabeçalho (sem diferenciar maiúsculas). `Request.query` continua sendo a string bruta.
- **Erros de handler:** um `throw` recebe 500 com o texto genérico `Internal Server Error`, e a mensagem é escrita no stderr. Uma falha nativa (por exemplo, segmentation fault) não é capturada e encerra o processo.
- **Cabeçalhos de segurança:** `Content-Security-Policy` não é enviado, e os três cabeçalhos acima não são configuráveis pela aplicação.
- **Arquivos estáticos:**
  - apenas `GET`;
  - caminho terminado em `/` vira `index.html`;
  - só são servidas as extensões `.html`, `.css`, `.js`, `.json`, `.svg` e `.png`; as demais respondem 404;
  - qualquer segmento do caminho que começa com `.` (dotfiles, `.git/`) responde 404;
  - o caminho é decodificado uma vez antes destas regras (`+` continua `+`; bytes decodificados fora de 32..126 viram `?`, e bytes brutos de controle 0..31 e 127 também viram `?`; UTF-8 bruto é mantido), então `%2e%2e` é um segmento `..` e responde 400, e `%2e` é dotfile e responde 404;
  - `%2F` em caminho estático vira `/` (separador de diretório), diferente dos segmentos de rota (ver ADR 0001, item 3);
  - segmento `..` responde 400;
  - diretórios respondem 404;
  - arquivos maiores que 16 MiB (16777216 bytes) respondem 404 sem serem lidos; arquivos menores são lidos inteiros na memória a cada requisição.
- **Caminhos:** o casamento de rotas ignora segmentos vazios e a barra final. Segmentos de rota são decodificados por percentual antes do casamento (o padrão não é); `%2F` não separa segmento, então `/x%2Fy` não casa `/x/y`. Nos estáticos, barras repetidas são mantidas, pois o sistema de arquivos as trata como equivalentes.
- **Quebra de compatibilidade (ADR 0001):** o caminho é decodificado por percentual antes do casamento, então um `%` literal em rota ou nome de arquivo deixa de casar. `/a%20b` não casa mais a rota `/a%20b`, e o arquivo `a%20b.css` não é mais servido em `/a%20b.css`. Para alcançar um `%` literal, codifique como `%25`: a requisição `/a%2520b` (ou `/a%2520b.css`) casa a rota `/a%20b` (ou serve `a%20b.css`).
- **Linha de requisição malformada:** responde 400.
- **Não implementado:** HTTPS, pipelining (um segundo pedido no mesmo pacote fecha a conexão), trailers de chunked, rotas por regex e sessões fora da memória (somem ao reiniciar). Outras codificações de `Transfer-Encoding` respondem 501.

## Novidades da fase 2

- **Cabeçalhos da requisição:** `header(req, "Nome")`, sem diferenciar maiúsculas.
- **Cookies:** `cookie(req, "nome")` lê o cabeçalho `Cookie`; `set_cookie(res, nome, valor)` adiciona `Set-Cookie` com `Path=/; HttpOnly; SameSite=Lax`; `clear_cookie(res, nome)` remove. Nomes e valores aceitam só `A-Za-z0-9_.-`; os demais são ignorados.
- **Hooks:** `before(app, h)` roda antes do roteamento; retorne `ofsweb.pass()` para seguir ou uma resposta para interromper. `after(app, h)` roda em toda resposta, inclusive 404 e 405.
- **HEAD:** usa a rota GET e responde sem corpo, com o mesmo `Content-Length`.
- **OPTIONS:** sem rota explícita, responde 204 com `Allow`. O `Allow` inclui `HEAD` quando há GET, e `OPTIONS`.
- **Limites e host por aplicação:** `limits(app, cabeçalhos, corpo)` e `listen_host(app, "127.0.0.1")`. Um host inválido faz `serve` devolver 2.

Testes: `tests/test_phase2.ofs` (em processo) e `tests/test_phase2.sh` (socket). `tests/run.sh` passa 50 verificações.

## Fase 2, parte 2

- **Keep-alive:** HTTP/1.1 mantém a conexão aberta, salvo `Connection: close` na requisição; HTTP/1.0 fecha, salvo `Connection: keep-alive`. Se sobrarem bytes no mesmo pacote (pipelining), a conexão fecha.
- **Sessões (em memória):** `session(app, req)` devolve um `SessionRef` (cookie `ofs_sid`, 128 bits aleatórios); `session_get`, `session_set`, `session_end` e `session_cookie(s, res)` (adiciona `Set-Cookie` só em sessões novas). O armazenamento usa trava `clasp` e guarda no máximo `sess_max` (1000) sessões.
- **Formulários:** `form(req, "nome")` lê corpos urlencoded; `url_decode(s)`. Bytes fora do ASCII imprimível viram `?` (UTF-8 em `%XX` não é reconstruído). `query(req, "nome")` lê um parâmetro da query string com `+` e `%XX` decodificados (`query_param` é alias).
- **Validação:** `is_int(s)`, `len_between(s, lo, hi)`, `is_email_like(s)` (checagem leve, não é RFC 5322).
- **Concorrência:** `serve_pool(app, porta, workers)`, só com build nativo (`ofs build`). Os handlers precisam ser thread-safe.

Testes: `tests/test_phase2.ofs` e `tests/test_phase2.sh` (inclui keep-alive, pipelining e `serve_pool`).
