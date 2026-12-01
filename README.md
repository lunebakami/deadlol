# deadlol

Cole o ID de uma build do **Deadlock** e veja, lado a lado, cada item da build e o item
**mais parecido do League of Legends**, mas só quando existe um equivalente razoável.
Exemplo: *Tankbuster* (spirit, dano por % de vida) → *Tormento de Liandry* (AP, anti-tanque).

Stack: Elixir + Phoenix LiveView + Tailwind, Ecto/SQLite (`ecto_sqlite3`), Req, cache em ETS.

## Setup

```bash
mix setup                    # deps, banco SQLite, migrations, assets
mix deadlol.sync_deadlock    # catálogo de itens e heróis do Deadlock
mix deadlol.sync_lol         # catálogo de itens do LoL (Data Dragon, pt_BR, versão mais recente)
mix deadlol.seed_mappings    # carrega priv/data/mappings.json no banco
mix phx.server               # http://localhost:4000
```

Testes: `mix test`. Eles não acessam a rede: usam `Req.Test` com fixtures em `test/fixtures/`.

## Fontes de dados

| Fonte | Uso |
|---|---|
| `api.deadlock-api.com/v1/builds` | builds (rota principal `?build_id=`; fallback `/v1/builds/{hero_id}/{build_id}`) |
| `api.deadlock-api.com/v1/assets/items` e `/heroes` | catálogo do Deadlock (só upgrades de loja: `type == "upgrade"` e `shopable`) |
| Data Dragon (`ddragon.leagueoflegends.com`) | itens do LoL do Summoner's Rift (completos, botas, iniciais e componentes básicos; sem consumíveis e trinkets) e feitiços de invocador do modo clássico |

> O host `assets.deadlock-api.com` citado em docs antigas não resolve mais; os assets
> agora ficam em `api.deadlock-api.com/v1/assets/*`.

## Ordem dos tasks

```
sync  →  export  →  mappings  →  seed
```

1. **sync**: `mix deadlol.sync_deadlock` e `mix deadlol.sync_lol`. Fazem upsert idempotente
   e mostram quantos registros foram criados, atualizados, removidos e quantos ficaram iguais.
   Itens que sumiram da fonte mas ainda são referenciados por um mapeamento não são apagados,
   só reportados.
   O sync também monta o **tooltip** de cada item (coluna `tooltip`, JSON) e o guarda no
   banco, então a página não consulta API nenhuma para exibi-lo. No Deadlock, o tooltip vem de
   `tooltip_sections` + `properties` do catálogo em pt-BR (`?language=brazilian`; o nome do
   item continua em inglês, porque os mapeamentos usam o nome em inglês). No LoL, ele vem do
   HTML `<mainText>` do Data Dragon (atributos de `<stats>`, seções de `<passive>`/`<active>`).
   Ver `Deadlol.Catalog.Tooltip`.
2. **export**: `mix deadlol.export` gera `priv/data/export/{deadlock_items,lol_items}.json`
   (catálogo resumido, descrições sem HTML).
3. **mappings**: os mapeamentos são escritos **fora do runtime** (curadoria feita com o
   Claude Code). A fonte fica em `priv/data/mapping_tools/mappings_src.py`, no formato
   nome do item → `(lol_id | None, tags, efeito, atributos, motivo)`. Para gerar o JSON e o relatório:
   ```bash
   python3 priv/data/mapping_tools/build.py <deadlock_client_version> <ddragon_version>
   ```
   O script lê os exports, valida nomes, IDs e tags e grava `priv/data/mappings.json` e
   `priv/data/mappings_report.md` (todos os pares, com os de baixa confiança destacados para revisão).
4. **seed**: `mix deadlol.seed_mappings` valida tudo de novo (IDs existem, tags pertencem ao
   vocabulário em `priv/data/tags.json`, confiança entre 0 e 1, sem duplicatas). Se algo
   falhar, nada é gravado. Mapeamentos com `reviewed: true` não são sobrescritos (use `--force`
   para sobrescrever).

### Critérios dos mapeamentos

- **O efeito pesa o dobro dos atributos.** Cada par tem duas notas de 0 a 1: `efeito` (o
  quanto o que o item *faz* se parece) e `atributos` (o quanto os números se parecem). A
  confiança é `(2 × efeito + atributos) / 3`. Exemplo: Glass Cannon → Ladrão de Almas de Mejai
  tem efeito 0.9 (acumula com abates e perde ao morrer) e atributos 0.2, o que dá 0.67.
- Para itens só de atributos (sem efeito), o "efeito" mede o **papel** do item: Extra Health →
  Cristal de Rubi, Extra Spirit → Tomo Amplificador.
- O alvo pode ser um item completo, uma bota, um **item inicial ou componente básico**
  (Escudo de Doran, Adaga...) ou um **feitiço de invocador** (Grit → Barreira, Warp Stone →
  Flash, Dispel Magic → Purificar). Feitiços ficam em `lol_items` com `kind: "summoner_spell"`.
- Itens sem nada parecido no LoL ficam com `lol_item_id: null`.
- Vários itens do Deadlock podem apontar para o mesmo alvo do LoL.
- O relatório (`priv/data/mappings_report.md`) mostra as duas notas de cada par.

**Regra de exibição:** o item do LoL só aparece se `lol_item_id` não for nulo **e**
`confidence >= 0.6` (configurável em `config :deadlol, min_confidence: 0.6`). Nos outros casos
aparece "Sem equivalente", com o motivo.

## Atualizando depois de um patch

1. `mix deadlol.sync_deadlock && mix deadlol.sync_lol`. Confira no log os itens criados e
   removidos.
2. `mix deadlol.export`.
3. Edite `priv/data/mapping_tools/mappings_src.py`: adicione os itens novos e revise os que
   mudaram. O `build.py` falha e lista os itens de loja sem mapeamento e os nomes que não
   existem mais.
4. Rode o `build.py` com as versões novas (a versão do cliente Deadlock é o maior valor de
   `GET /v1/assets/client-versions`) e revise `priv/data/mappings_report.md`.
5. `mix deadlol.seed_mappings`.

## Deploy (Render, plano grátis)

O `Dockerfile` roda sync + seed **durante o build** e embute o SQLite pronto na imagem
(`/app/data/deadlol.db`). Assim o app não precisa de disco persistente (o plano grátis do
Render tem disco efêmero) nem chama as APIs de catálogo ao iniciar. A cada deploy, os dados
do patch mais recente entram na imagem.

1. No Render: **New → Blueprint** e escolha este repositório (ele lê o `render.yaml`).
2. Quando o Render pedir `SECRET_KEY_BASE`, cole a saída de `mix phx.gen.secret`.
3. Para atualizar depois de um patch: atualize os mapeamentos (veja acima), faça push, e o
   auto-deploy reconstrói a imagem. Para só renovar os catálogos sem mudar código, use
   **Manual Deploy → Clear build cache & deploy**.

O build falha de propósito se uma API estiver fora do ar ou se o `mappings.json` citar itens
que não existem mais, para nunca publicar um catálogo quebrado. No plano grátis o serviço
dorme depois de ~15 min sem acesso, e o primeiro acesso leva alguns segundos.

Variáveis: `SECRET_KEY_BASE` (obrigatória), `PHX_HOST` (opcional, para domínio próprio;
sem ela é usada `RENDER_EXTERNAL_HOSTNAME`), `PORT` (o Render define).

## Arquitetura

- `Deadlol.Catalog`: schemas (`deadlock_items`, `deadlock_heroes`, `lol_items`, `mappings`),
  sync, export, seed e tags. Nome e imagem nunca ficam em `mappings`; vêm sempre por join com
  os catálogos.
- `Deadlol.DeadlockApi`: cliente das builds (rota principal + fallback, timeout, retry com
  backoff em 429) com cache ETS de cerca de 10 min.
- `Deadlol.LolData`: cliente do Data Dragon.
- `Deadlol.Translator`: build → cabeçalho + seções em ordem, com pares
  `{item_deadlock, item_lol | nil, tags, confiança, motivo}`.
- `DeadlolWeb.HomeLive` (`/`) e `DeadlolWeb.BuildLive` (`/builds/:build_id?hero_id=`).

## Créditos e avisos

Dados de builds e itens do Deadlock: [deadlock-api.com](https://deadlock-api.com) (API
comunitária, não oficial). Deadlock é marca da Valve; este projeto não tem afiliação com a Valve.

deadlol não é endossado pela Riot Games e não reflete as opiniões da Riot Games nem de qualquer
pessoa oficialmente envolvida na produção ou no gerenciamento de League of Legends. League of
Legends e Riot Games são marcas comerciais ou registradas da Riot Games, Inc.
