# Fruit Farm

Script de farm de frutas mutadas para Roblox, organizado em módulos e com interface feita em [WindUI](https://github.com/Footagesus/WindUI).

> Projeto client-side para uso em executor. Use por sua conta e risco.

---

## Recursos

- Farm automático por zonas configuráveis
- Prioridade para frutas **Giant**
- Filtro por mutações (Wet até Divine)
- Coleta de frutas no chão
- Opção **Deixar Chocolate no chão** (quebra a árvore e não pega a fruta)
- Noclip opcional
- Detecção automática de machado (ou nome customizado)
- Retorno para a base após cada fruta
- Tratamento de erros com pausa automática após 10 falhas
- Aba **Debug** com diagnóstico pelo console (F9)
- Aba **Configurações** com troca de tema do WindUI
- Configurações salvas automaticamente em `FruitFarm/settings.json`
- Restauração de padrões com um clique duplo
- **Logs no Discord via webhook** (Rainbow, Divine, Astral, Void, Dark Matter, Giant + %)
- Detecção em **todas as zonas** (incluindo não selecionadas — aparecem com ❌)
- Intervalo de envio configurável (mín. 5s)
- Recarregamento seguro ao executar o loader novamente

---

## Estrutura

```text
Script/
├── loader.lua                 # Entrypoint usado no executor
├── README.md
├── .editorconfig
├── .gitattributes
├── .gitignore
├── legacy/
│   └── rayfield_v2.1.lua      # Script antigo mantido como referência
└── src/
    ├── init.lua               # Composition root (injeta dependências)
    ├── core/
    │   ├── config.lua         # Constantes e valores padrão
    │   ├── state.lua          # Estado compartilhado + eventos para a UI
    │   ├── storage.lua        # Persistência em FruitFarm/settings.json
    │   └── utils.lua          # Helpers de personagem, zonas e noclip
    ├── game/
    │   ├── scanner.lua        # Mutações, Giant, árvore quebrada e reset
    │   ├── planner.lua        # Monta a fila de alvos
    │   └── actions.lua        # Andar, quebrar, coletar, voltar à base
    ├── features/
    │   └── farm.lua           # Orquestrador do loop de farm
    └── ui/
        └── app.lua            # Interface WindUI
```

### Fluxo

```text
loader.lua
  └── baixa WindUI
  └── baixa src/init.lua
        ├── core/config.lua
        ├── core/storage.lua
        ├── core/state.lua
        ├── core/utils.lua
        ├── game/scanner.lua
        ├── game/planner.lua
        ├── game/actions.lua
        ├── features/farm.lua
        └── ui/app.lua
```

A lógica **não conhece a UI**. Ela dispara eventos no `State` (`status`, `queue`, `stats`, `notify`, `saved`, `running`) e a interface apenas escuta. Isso permite trocar a UI sem mexer no farm.

---

## Configuração no GitHub

### 1. Confira o loader

Este projeto já está configurado para o repositório:

```lua
local GITHUB_OWNER = "rianfelipeferreira2004"
local GITHUB_REPO  = "astra"
local GITHUB_BRANCH = "main"
```

Se você renomear o repositório ou usar outra branch, altere esses três valores.

### 2. Crie o repositório

1. Crie um repositório **público** no GitHub.
2. Envie o conteúdo desta pasta (não envie a pasta pai):
   - `loader.lua`
   - `src/`
   - `README.md`
   - `.gitignore`
   - `.editorconfig`
   - `.gitattributes`
   - `legacy/` (opcional)

> O repositório precisa ser público para o `raw.githubusercontent.com` funcionar sem token. O GitHub pode levar de 1 a 5 minutos para atualizar o cache da branch `main`.

### 3. Execute no executor

```lua
loadstring(game:HttpGet(
    "https://raw.githubusercontent.com/rianfelipeferreira2004/astra/main/loader.lua"
))()
```

Esse é o endereço do seu repositório. O repositório precisa continuar **público**.

---

## Como usar

1. Execute o loader.
2. Abra a UI com o botão flutuante ou pela tecla `K`.
3. Em **Zonas**, selecione as zonas desejadas.
4. Em **Base e segurança**, clique em **Salvar posição atual como BASE**.
5. Em **Configurações**, escolha o tema da interface.
6. Ative **Auto Farm**.

### Dicas

- Se as zonas não aparecerem, aguarde o mapa carregar e use **Atualizar lista de zonas**.
- Deixe o machado no inventário. O script detecta nomes com `axe` ou `machado`; se o seu for diferente, informe o nome em **Movimento e machado**.
- Use a aba **Debug** e o console `F9` para investigar filas, árvores e estado do reset.

---

## Webhook Discord (Logs de frutas raras)

O script pode enviar relatórios periódicos para um canal do Discord via webhook.

### O que é reportado
- **Mutações raras**: Chocolate, Rainbow, Void, Dark Matter, Astral, Divine
- **Giant**: quantidade e % médio (ex.: `Giant: 3 (média 142%)`)
- **Por zona**: cada zona aparece no embed; zonas **não selecionadas** para farm vêm com ❌
- **Chão**: frutas caídas no chão também são contadas

### Como configurar
1. Abra a aba **Configurações** → seção **Webhook Discord**
2. Ative **Enviar logs para o Discord**
3. A URL padrão já aponta para o webhook do Astra HUB; se quiser usar outro, cole a URL completa (`https://discord.com/api/webhooks/...`)
4. Ajuste o **Intervalo de envio** (mínimo 5 segundos)

> O script varre **TODAS as zonas** a cada 2.5s, mesmo com o Auto Farm desligado, e envia cada fruta rara nova uma única vez, no intervalo configurado.

---

## Configurações salvas

O script grava suas preferências em:

```text
FruitFarm/settings.json
```

Esse caminho fica na pasta de trabalho do executor (a mesma usada por `writefile`). O arquivo guarda:

- Tema do WindUI
- Zonas selecionadas
- Mutações permitidas
- Toggles e sliders (Giant, reset, noclip, timeout etc.)
- Nome do machado
- Posição da base

Na próxima execução, tudo é carregado automaticamente antes da interface ser criada. O salvamento automático vem ativado e usa um pequeno atraso para não gravar a cada movimento de slider.

Na aba **Configurações** você também pode:

- Desativar o salvamento automático
- Clicar em **Salvar agora** para gravar na hora
- Clicar duas vezes em **Restaurar padrões** para voltar ao estado inicial

> Se o executor não oferecer `writefile`, `readfile` e `isfile` (ou se você estiver no Studio), o script continua funcionando, mas a aba **Configurações** vai avisar que não é possível salvar. Para apagar tudo manualmente, remova `FruitFarm/settings.json` pelo executor ou pelo gerenciador de arquivos.

---

## Estrutura esperada do jogo

O scanner usa estes caminhos:

| Caminho | Uso |
|---|---|
| `ReplicatedStorage.EggGame.Trees` | Atributos de reset (`CurtainClosed`, `CurtainNextClose`...) |
| `workspace.Lobby.TreeZones` | Zonas e árvores |
| `workspace.GroundFruits` | Frutas caídas no chão |

Se o jogo mudar esses nomes, ajuste `src/core/utils.lua` e `src/game/scanner.lua` / `src/game/planner.lua`.

---

## Desenvolvimento

Cada módulo é uma função que recebe dependências e retorna uma tabela:

```lua
-- src/game/planner.lua
return function(ctx)
    local State = ctx.State
    local Utils = ctx.Utils
    local Scanner = ctx.Scanner

    local Planner = {}
    -- ...
    return Planner
end
```

Para adicionar um módulo novo:

1. Crie o arquivo em `src/` seguindo esse padrão.
2. Carregue-o em `src/init.lua` com `Load("src/...")`.
3. Injete apenas as dependências necessárias.

O loader usa `?v=<timestamp>` nos módulos para reduzir cache do GitHub. Ao alterar o script, publique no repositório e execute o loader novamente — a janela anterior é destruída automaticamente pelo registro em `getgenv().FruitFarm`.

---

## Créditos

- [WindUI](https://github.com/Footagesus/WindUI) por Footagesus (MIT)
- Script original em Rayfield preservado em `legacy/rayfield_v2.1.lua`
```
