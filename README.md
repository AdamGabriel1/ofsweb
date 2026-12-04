# ofsweb

Microframework HTTP para [OFS](https://github.com/Samwns/Obsidian-Fault-Script) (MVP).

- Roteamento por método e padrão, com parâmetros (`/api/users/:id`).
- Respostas `text`, `json`, `html` e `respond` (status e tipo MIME livres).
- Arquivos estáticos a partir de uma pasta (`static_dir`), com bloqueio de `..`.
- Parser de requisição (método, caminho, query, corpo) sobre o módulo `net` do OFS.
- Servidor de uma conexão por vez, `Connection: close`.

## Uso

```ofs
attach {F:lib/ofsweb.ofs}

vein get_user(req: Request) -> Response {
    return ofsweb.json(200, "{\"id\":\"" + ofsweb.param(req, "id") + "\"}");
}

core main() {
    forge app = ofsweb.app();
    ofsweb.static_dir(app, "public/");
    ofsweb.get(app, "/api/users/:id", get_user);
    ofsweb.serve(app, 8080);
}
```

Exemplo completo: `examples/app.ofs`.

## Executar

Precisa do `ofs` do repositório da linguagem e da runtime `magma.o`:

```bash
export OFS=/caminho/para/obsidian-fault-script/ofs/dist/ofs
export OFS_RUNTIME=/caminho/para/magma.o
$OFS run examples/app.ofs          # http://127.0.0.1:8080
bash tests/run.sh                  # testes de roteamento e parsing
```

## Limitações do MVP

- Um cliente por vez (sem threads); requisições maiores que 8 KB são truncadas.
- Não lê corpo por `Content-Length`: lê só o que chega na primeira leitura.
- Sem cookies, sessões, middleware ou HTTPS.
- Sem `Request` com cabeçalhos (ainda não expostos).
