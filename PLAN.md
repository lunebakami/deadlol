Você vai criar do zero um app web em Elixir/Phoenix (LiveView) chamado `deadlol`. O usuário cola o ID de uma build do Deadlock e o app mostra, lado a lado, os itens dessa build e o item MAIS PARECIDO do League of Legends para cada um, apenas quando existir um equivalente razoável. Exemplo: Tankbuster (Deadlock, spirit, dano baseado em % de vida) → Liandry's Torment (LoL, AP, anti-tanque).

Trabalhe em etapas, rode os testes ao fim de cada uma e me mostre um resumo antes de passar para a próxima.

## Stack
- Elixir + Phoenix 1.7+ com LiveView e Tailwind (padrão do mix phx.new)
- Ecto com SQLite (ecto_sqlite3)
- HTTP com Req
- Cache em memória com ETS (ou Cachex)
- Sem autenticação

## Fontes de dados (verifique cada uma antes de codar)

### 1. Builds do Deadlock: api.deadlock-api.com (comunitária, não oficial)
Spec: https://api.deadlock-api.com/openapi.json
- GET /v1/builds?build_id={id}&only_latest=true → array de Build. Caminho principal (não exige hero_id).
- GET /v1/builds/{hero_id}/{build_id} → um Build, buscado no Game Coordinator se necessário. Fallback quando o primeiro vier vazio e o hero_id for informado (campo opcional na UI).
- Trate 404, 429 e 500 com mensagens amigáveis.

Estrutura relevante:
Build
└─ hero_build
   ├─ hero_id, hero_build_id, name, description, version, author_account_id
   └─ details.mod_categories[]   # seções da build
        ├─ name, description, optional
        └─ mods[] → ability_id (ID do item), annotation, imbue_target_ability_id
Preserve a ordem e o agrupamento por mod_categories.

### 2. Catálogo Deadlock: assets.deadlock-api.com
Docs: https://assets.deadlock-api.com/docs. Confira o endpoint atual de itens (ex.: /v2/items) e os campos de id, nome, tipo (só itens de loja/upgrades, não habilidades), slot (weapon/vitality/spirit), tier, custo, descrição e imagem. Puxe também os heróis (nome + imagem).

### 3. Catálogo LoL: Data Dragon
- Versões: https://ddragon.leagueoflegends.com/api/versions.json (a primeira é a mais recente)
- Itens: https://ddragon.leagueoflegends.com/cdn/{versao}/data/pt_BR/item.json
- Imagem: https://ddragon.leagueoflegends.com/cdn/{versao}/img/item/{id}.png
- Filtre: maps["11"] == true, gold.purchasable == true, sem consumíveis/trinkets, priorizando itens completos e botas.

## Modelo de dados
- deadlock_items: id (PK = ability_id), name, slot, tier, cost, description, image_url, raw (JSON), synced_at
- lol_items: id (PK), name, tags (JSON), gold_total, description, image_url, ddragon_version, synced_at
- mappings: deadlock_item_id (FK, único), lol_item_id (FK, NULLABLE = sem equivalente), tags (JSON), confidence (0–1), reason (texto curto pt-BR), deadlock_patch, lol_version, reviewed (bool), timestamps
Nome e imagem nunca em mappings; sempre via join com os catálogos.

Tags: vocabulário fechado em priv/data/tags.json (antitank, antiheal, lifesteal, spellvamp, ap, ad, attack_speed, crit, armor, magic_resist, hp, mobility, cc, shield, cdr, burn, execute, anti_cc, stealth, utility), cada uma com rótulo pt-BR e cor.

## Sync
mix deadlol.sync_deadlock e mix deadlol.sync_lol: upsert idempotente, com log de criados/atualizados/removidos.

## Geração dos mapeamentos (feita por VOCÊ, Claude Code, não em runtime)
1. Exporte os catálogos resumidos (id, nome, slot/tags, tier/custo, descrição sem HTML) para priv/data/export/.
2. Analise os itens e escreva priv/data/mappings.json:
   {"deadlock_item_id": 123, "deadlock_name": "Tankbuster", "lol_item_id": 6653, "lol_name": "Liandry's Torment", "tags": ["antitank","ap","burn"], "confidence": 0.85, "reason": "Dano mágico baseado em % da vida máxima, forte contra tanques."}
3. Critérios: compare a FUNÇÃO antes dos stats crus; respeite o slot (spirit↔AP, weapon↔AD/atk speed, vitality↔tank/sustain); itens ativos sem análogo → null; muitos-para-um é permitido; seja conservador no confidence.
4. Processe em lotes por slot.
5. mix deadlol.seed_mappings: valida (IDs existem, tags válidas) e faz upsert, sem sobrescrever reviewed: true.
6. Gere priv/data/mappings_report.md com todos os pares e os casos de baixa confiança para eu revisar.

## Regra de exibição
Só mostrar o item do LoL se lol_item_id não for nulo E confidence >= 0.6 (configurável). Senão, mostrar "Sem equivalente" com o reason.

## Fluxo
1. "/" (LiveView): input do build ID + hero_id opcional, com validação numérica.
2. Navega para /builds/:build_id (URL compartilhável).
3. Deadlol.DeadlockApi: principal → fallback, cache ETS de ~10 min, timeout e retry com backoff em 429.
4. Deadlol.Translator: devolve cabeçalho (nome da build, herói com imagem, autor, versão) + seções em ordem com pares {deadlock_item, lol_item | nil, tags, confidence, reason}. IDs fora do catálogo são ignorados.
5. UI: Deadlock à esquerda, LoL à direita, agrupado por seção; cor por slot; chips de tags; tooltip com o reason; resumo no topo ("9 de 12 itens com equivalente").
6. Estados de loading, não encontrada, rate limit e erro.

## Qualidade
- Contextos: Deadlol.Catalog, Deadlol.DeadlockApi, Deadlol.LolData, Deadlol.Translator.
- ExUnit com Req.Test/fixtures em test/fixtures/, sem bater nas APIs. Cubra parsing, tradução com/sem equivalente, filtro de confiança e validação do seed.
- mix format e mix compile --warnings-as-errors limpos.
- README pt-BR: setup, ordem dos tasks (sync → export → mappings → seed) e como atualizar após patch.
- Rodapé creditando a deadlock-api.com + aviso de fan project da Riot.

## Etapas
1. Scaffold + SQLite + schemas/migrations
2. Clientes das APIs + sync (rode e me mostre as contagens)
3. Export + mappings.json + seed + relatório
4. Translator + testes
5. LiveViews e UI
6. Polimento, README, checagem final
