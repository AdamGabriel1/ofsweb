# ADR 0001: Decodificação de percentual no caminho e acesso à query por nome

- Status: aceito e implementado (T03)
- Escopo: `lib/ofsweb.ofs` e testes em `tests/`
- Requisitos relacionados: S-04 (decodificação de percentual no caminho), S-03 (`ofsweb.query(req, "x")`), `docs/requisitos-microframework.md`

## Contexto

Hoje `parse` (~linha 751-800) guarda `req.path` e `req.query` crus. Nada decodifica o caminho:

- `match_path` (~336-354) compara o segmento cru com o padrão. `/%41` não casa a rota `/A`.
- `static_file` (~478-497) recebe `req.path` cru. `/%2e%2e/index.css` não é barrado por `has_dotdot` (~521) porque o segmento ainda é `%2e%2e`. Hoje cai em 404 apenas porque o arquivo não existe.
- `url_decode` (~658-676) transforma `+` em espaço, o que é correto para query/formulário e errado para caminho. `ascii_char` (~647-653) troca bytes fora de 32..126 por `?`.
- `query_param` (~703-705) já decodifica por nome via `urlenc_get`, mas o nome público exigido pelo requisito é `ofsweb.query`. Não há nenhum chamador de `query_param` no repositório, e o README não o documenta.
- O teste L-1 (`tests/test_security.sh`, ~171-177) espera 404 para `GET /..%2findex.css`. Esse comportamento só existe porque o caminho não é decodificado. Com a decodificação, o caminho vira `/../index.css` e o correto passa a ser 400.

Restrições: a menor mudança possível, sem tocar em `parse`, sem alterar `req.path` (handlers continuam recebendo o caminho cru), sem novas dependências.

## Decisão

### 1. Função separada para caminho: `path_decode`

Nova função `path_decode(s)` ao lado de `url_decode`:

- Não converte `+` em espaço. `+` permanece `+`.
- Decodifica `%XX` uma única vez, sem reprocessar o resultado (`%252e` vira `%2e` e para aí).
- Bytes decodificados fora de 32..126 viram `?`. Diferente de `url_decode`, `\n`, `\r` e `\t` também viram `?`, porque caminho e parâmetros de rota podem ir para cabeçalhos (`Location`, `Content-Disposition`) e CR/LF não podem passar (SEC-L4).
- Bytes brutos de controle (0..31 e 127) também viram `?`, para que um LF cru na linha de requisição não chegue a `pvals`. Bytes brutos >= 128 (UTF-8) são mantidos, para nomes de arquivo.
- `%00` vira `?`. Não existe NUL em string de caminho que chegue ao sistema de arquivos. Recusar com 400 exigiria um ramo novo para pouco ganho.
- `url_decode` fica como está, só para query e formulário.

### 2. Decodificação por segmento em `match_path`

`match_path` decodifica cada segmento de `path` com `path_decode` antes de comparar com o padrão. O padrão (`pattern`) não é decodificado.

Como `split` ocorre antes da decodificação, `%2F` dentro de um segmento não cria separador: `/a%2Fb` continua com um único segmento `a/b`. O valor de um parâmetro `:id` (`pvals`) também sai decodificado.

`req.path` não muda. Isso mantém a compatibilidade com quem lê `req.path` nos handlers.

### 3. Ordem em `static_file`

1. `rel = path_decode(path)` (uma única vez).
2. Se terminar em `/`, acrescenta `index.html`.
3. `has_dotdot(rel)` -> 400.
4. `has_dotfile(rel)` -> 404.
5. `mime_of(rel)` vazio -> 404.
6. Existência, diretório, tamanho (`static_max`), leitura.

A decodificação precisa ser a primeira etapa. Se as checagens rodassem antes, `%2e%2e` passaria. Como `path_decode` é chamada uma vez e o resultado não volta a ser decodificado, `%252e` não vira `..`.

Sobre `%2F`: em `static_file`, `%2F` decodifica para `/`, ou seja, é separador de diretório, igual ao `/` literal. Não é "barrado" como caractere. Ele é inócuo porque `full = a.pub + rel` é sempre prefixado por `a.pub`, e `has_dotdot` roda depois da decodificação. Assim `%2F%2e%2e%2F` vira `/../` e é barrado com 400. Esta é a única divergência intencional entre rotas (onde `%2F` não separa) e estáticos (onde `%2F` vira `/`). Motivo: arquivos estáticos mapeiam o caminho para o sistema de arquivos, e a convenção do navegador e dos servidores é tratar `%2F` como `/` nessa etapa.

### 4. Nome público

Adotar `ofsweb.query(req, name)` como nome principal. Ele chama `urlenc_get(req.query, name)`, que já decodifica `%XX` e `+`, e acrescenta o mesmo comportamento de `url_decode` (`?` para bytes fora de ASCII imprimível).

Manter `query_param` como alias de uma linha que chama `query`. Justificativa: a função está no `namespace ofsweb`, então é API pública mesmo sem documentação, e o custo de manter o alias é zero. Remover seria uma quebra sem ganho.

Risco de nome: `query` coincide com o campo `Request.query`. Em OFS, campo e função podem ser ambíguos. A implementação precisa de um teste de compilação; se houver conflito, o nome muda para `query_str` e o requisito S-03 precisa ser revisto (ver issues).

### 5. Testes

Ver lista abaixo.

## Alternativas consideradas

- **Decodificar em `parse` e substituir `req.path`.** Rejeitada. Muda o contrato dos handlers, e `%2F` viraria separador em rotas, o que contradiz o requisito. Também mistura a decodificação de caminho com a de formulário.
- **Reutilizar `url_decode` no caminho.** Rejeitada. Transforma `+` em espaço e, portanto, altera arquivos e rotas com `+` no nome.
- **Decodificar em `route_dispatch` e passar `probe` decodificado.** Rejeitada. Espalha a regra e obriga a decodificar de novo em `static_file`.
- **Decodificar duas vezes para aceitar clientes com dupla codificação.** Rejeitada. Abre a porta para `%252e%252e` virar `..` e não traz benefício real.
- **Recusar `%00` com 400.** Possível, mas exige um ramo a mais. `?` é consistente com o restante e não deixa NUL chegar ao sistema de arquivos.
- **Remover `query_param`.** Rejeitada pelo motivo do item 4.

## Consequências

- Positivas: decodificação em um único ponto por caminho; regras de segurança rodam sobre o caminho decodificado; `req.path` e o contrato dos handlers não mudam.
- Negativas: o teste L-1 muda de 404 para 400. Um cliente que dependia do 404 para `..%2f` passa a receber 400. É a resposta correta.
- **Quebra de compatibilidade (intencional):** o caminho passa a ser decodificado antes do casamento. Um `%` literal deixa de casar:
  - a rota `/a%20b` não casa mais: o padrão não é decodificado, e a requisição `GET /a%20b` chega como `/a b`, que não casa; só `%2520` produz `%20` no caminho decodificado;
  - o arquivo `a%20b.css` não é mais servido em `/a%20b.css`.
  - Contorno: codificar o `%` literal como `%25`. A requisição `/a%2520b` casa a rota `/a%20b`, e `/a%2520b.css` serve `a%20b.css`.
- Bytes brutos de controle em caminho viram `?` (ver Decisão 1). Um nome de arquivo ou rota com caractere de controle deixa de ser alcançável.
- Limitação: UTF-8 em `%XX` não é reconstruído (`%C3%A9` vira `??`). Um arquivo `é.css` ou uma rota com acento literal não casa. Isso já vale para a query hoje e fica como limitação documentada.

## Lista de alterações

Arquivo `lib/ofsweb.ofs`:

| Função | Ação | Linha aproximada |
|---|---|---|
| `path_decode(s)` | nova; uma passada, `+` preservado, CR/LF/TAB viram `?` | logo após `url_decode` (~677) |
| `match_path` | alterar: `x` passa por `path_decode` antes de `ofs_str_eq` e antes de virar `pvals` | ~336-354 |
| `static_file` | alterar: `rel = path_decode(path)` no início, antes de `index.html` | ~478-497 |
| `query(req, name)` | nova; retorna `urlenc_get(req.query, name)` | ao lado de `query_param` (~703) |
| `query_param` | alterar: vira `return query(req, name);` | ~703-705 |

Não alterar: `parse`, `url_decode`, `ascii_char`, `has_dotdot`, `has_dotfile`, `route_dispatch` (só recebe o caminho cru, que continua sendo passado a `match_path` e `static_file`).

Testes:

- `tests/test_security.sh`: alterar L-1 (`/..%2findex.css`) de 404 para 400. Adicionar os casos da tabela abaixo que são de estático.
- Rotas (`%41`, `%2F`, `%252e`, `+`): precisam de rotas no servidor de teste. Verificar se `tests/security_server.tpl.ofs` ou `tests/test_core.ofs` já expõe rotas com parâmetro; se não, adicionar uma rota `/A`, `/x/:v` e `/plus+x` ao servidor de teste.
- `tests/test_phase2.ofs`: adicionar `query` para `a=%41&b=x+y` e `query(req, "b")` -> `x y`.

## Casos de teste (entrada -> status esperado)

| Entrada | Caminho de teste | Esperado |
|---|---|---|
| `GET /%41` com rota `GET /A` | rota | 200, handler de `/A` |
| `GET /x/a%2Fb` com rota `GET /x/:v` | rota | 200, `pvals` = `["a/b"]` (um segmento só) |
| `GET /x%2Fy` com rota `GET /x/y` | rota | 404 (não casa, não separa) |
| `GET /%2e%2e/index.css` | estático | 400 |
| `GET /%2e%2e%2findex.css` | estático | 400 |
| `GET /..%2findex.css` (L-1) | estático | 400 (muda de 404) |
| `GET /%2e` ou `GET /.%2e` | estático | `/.` ou `/..`: `/.` -> 404 (dotfile); `/..` -> 400 |
| `GET /%2eenv` | estático | 404 (dotfile, `.env` decodificado) |
| `GET /%252e%252e/index.css` | estático | 404 (vira `%2e%2e` literal, arquivo inexistente; nunca 400 nem 200) |
| `GET /a+b.css` | estático | 200 se o arquivo `a+b.css` existe; 404 caso contrário. Nunca decodifica `+` como espaço |
| `GET /%2Bx` com rota `GET /+x` | rota | 200 (`%2B` vira `+`) |
| `GET /%00` | estático e rota | nunca 500; estático 404 (`?` não existe); rota não casa literal `?` |
| `GET /x%0D%0Ay` com rota `GET /x/:v` | rota | 200, `pvals` contém `?` no lugar de CR/LF; nenhum CR/LF em cabeçalho |
| `GET /index.css` | estático | 200, sem regressão |
| `GET /dir/` | estático | `index.html` aplicado após decodificação, sem regressão |
| `HEAD /%41` com rota `GET /A` | rota | igual ao GET (200, sem corpo) |
| `HEAD /%2e%2e/index.css` | estático | 400 igual ao GET |
| `query`: `GET /?a=%41&b=x+y` | `ofsweb.query(req, "a")` | `A`; `query(req, "b")` -> `x y` |
| `query`: `GET /?a=%E9` | `query(req, "a")` | `?` (limitação UTF-8 documentada) |
| `query_param` (alias) | `query_param(req, "a")` | igual a `query` |

## Riscos

- **Conflito de nome `query`.** Campo `Request.query` e função `query` no mesmo namespace. Mitigação: teste de compilação antes do restante. Se falhar, renomear para `query_str` e registrar a mudança de requisito.
- **UTF-8 em nomes de arquivo.** `ascii_char` substitui bytes acima de 126. Um arquivo com acento no nome não é servido por `%XX`. Mitigação: documentar; a correção exige tratar bytes brutos, o que é outra etapa.
- **`%2F` diferente entre rotas e estáticos.** Intencional (item 3), mas precisa estar no README para não surpreender quem mapeia `/`.
- **Compatibilidade de HEAD/GET.** `route_dispatch` passa o mesmo `req.path` para `match_path` e `static_file`; a decodificação fica dentro das duas, então HEAD e GET ficam iguais. Não decodificar em `route_dispatch` evita dupla decodificação.
- **CR/LF em parâmetros de rota.** Se `path_decode` usasse `ascii_char` e mantivesse `\r` e `\n`, `%0D%0A` chegaria a `pvals` e poderia ser refletido em cabeçalho. Por isso `path_decode` não usa `ascii_char` para 9, 10 e 13.

## Issues (achados da leitura)

- **Média:** `query_param` não tem chamadores, mas é API do namespace. O alias preserva o nome; não remover.
- **Média:** S-03 em `docs/requisitos-microframework.md` diz "Não implementado", o que bate com o código. Atualizar o status após a implementação.
- **Baixa:** `static_file` aplica `index.html` antes de `has_dotdot`. Com a decodificação no topo, `/..%2f` vira `../index.html` e continua barrado. Mantido por ser seguro, mas a ordem precisa estar no comentário da função.
- **Baixa:** comentários de `static_file` dizem "recusa caminhos com '..' (400)"; passam a valer para o caminho decodificado. Atualizar o comentário.
- **Verificar:** README (pt-BR, en, es) menciona `url_decode` e a regra de `?`. Atualizar a seção de caminho com a regra de `%2F` e do `+`.
