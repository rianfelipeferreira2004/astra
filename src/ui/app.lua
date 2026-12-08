--[[ ============================================================
  UI (WindUI)
  Toda a interface fica aqui. A lógica nunca chama elementos
  diretamente: ela dispara eventos no State e a UI escuta.
============================================================ ]]

return function(ctx)
    local WindUI = ctx.WindUI
    local Config = ctx.Config
    local State = ctx.State
    local Utils = ctx.Utils
    local Scanner = ctx.Scanner
    local Planner = ctx.Planner
    local Farm = ctx.Farm
    local Storage = ctx.Storage

    local App = {}

    local function getThemes()
        if type(WindUI.GetThemes) ~= "function" then
            return nil
        end

        local ok, themes = pcall(WindUI.GetThemes, WindUI)
        if ok and type(themes) == "table" then
            return themes
        end

        return nil
    end

    local function applyTheme(key)
        if type(key) ~= "string" then
            return nil, "tema inválido"
        end
        if type(WindUI.SetTheme) ~= "function" then
            return nil, "API de temas indisponível"
        end

        local ok, theme = pcall(WindUI.SetTheme, WindUI, key)
        if not ok then
            return nil, tostring(theme)
        end
        if not theme then
            return nil, "tema não encontrado"
        end

        return theme
    end

    local function themeEntries()
        local list = {}
        local themes = getThemes()

        if type(themes) ~= "table" then
            return {
                { Title = "Dark", Value = "Dark" },
            }
        end

        for key, theme in pairs(themes) do
            table.insert(list, {
                Title = type(theme) == "table" and (theme.Name or key) or tostring(key),
                Value = key,
            })
        end

        table.sort(list, function(a, b)
            return a.Title < b.Title
        end)

        if #list == 0 then
            table.insert(list, { Title = "Dark", Value = "Dark" })
        end

        return list
    end

    local function themeTitle(key)
        local themes = getThemes()
        local theme = type(themes) == "table" and themes[key] or nil

        if type(theme) == "table" then
            return theme.Name or key
        end

        return tostring(key)
    end

    local function selectionToArray(selection)
        if selection == nil then
            return {}
        end
        if type(selection) ~= "table" then
            return { tostring(selection) }
        end

        local result = {}
        for _, value in ipairs(selection) do
            if type(value) == "table" then
                value = value.Title or value.Value
            end
            if value ~= nil then
                table.insert(result, tostring(value))
            end
        end
        return result
    end

    local function copyList(list)
        local result = {}
        for _, value in ipairs(list) do
            table.insert(result, value)
        end
        return result
    end

    -- ========================================================
    -- WINDOW
    -- ========================================================
    local Window = WindUI:CreateWindow({
        Title = Config.Name,
        Author = "v" .. Config.Version,
        Folder = "FruitFarm",
        Icon = "sprout",
        Size = UDim2.fromOffset(640, 520),
        ToggleKey = Enum.KeyCode.K,
        Transparent = true,
        Theme = State.theme or "Dark",
        Resizable = true,
        SideBarWidth = 200,
        HideSearchBar = true,
        OpenButton = {
            Title = "Fruit Farm",
            Icon = "sprout",
            CornerRadius = UDim.new(1, 0),
            StrokeThickness = 2,
            Enabled = true,
            Draggable = true,
            OnlyMobile = false,
            Color = ColorSequence.new(
                Color3.fromHex("#30FF6A"),
                Color3.fromHex("#7CF7C4")
            ),
        },
    })

    Window:Tag({
        Title = "v" .. Config.Version,
        Icon = "github",
        Color = Color3.fromHex("#1c1c1c"),
        Radius = 8,
    })

    App.Window = Window

    -- ========================================================
    -- ABA FARM
    -- ========================================================
    local FarmTab = Window:Tab({
        Title = "Farm",
        Icon = "sprout",
    })

    local statusSection = FarmTab:Section({
        Title = "Status",
        Opened = true,
    })

    local statusParagraph = statusSection:Paragraph({
        Title = "Status",
        Desc = "Parado",
    })

    local queueParagraph = statusSection:Paragraph({
        Title = "Fila",
        Desc = "Fila: -",
    })

    local statsParagraph = statusSection:Paragraph({
        Title = "Progresso",
        Desc = "Frutas entregues: 0",
    })

    -- --------------------------------------------------------
    -- Zonas
    -- --------------------------------------------------------
    local zonesSection = FarmTab:Section({
        Title = "Zonas",
        Opened = true,
    })

    local savedZones = State:listZones()
    local zonesDropdown
    zonesDropdown = zonesSection:Dropdown({
        Title = "Zonas para farmar",
        Desc = "Selecione uma ou mais zonas",
        Values = Utils.listZones(),
        Value = #savedZones > 0 and savedZones or nil,
        Multi = true,
        AllowNone = true,
        Callback = function(selection)
            State:setZones(selectionToArray(selection))
        end,
    })

    zonesSection:Button({
        Title = "Atualizar lista de zonas",
        Desc = "Use se o mapa ainda não tinha carregado",
        Icon = "refresh-cw",
        Callback = function()
            local zones = Utils.listZones()
            zonesDropdown:Refresh(zones)
            State:notify({
                title = "Zonas atualizadas",
                content = ("%d zonas encontradas."):format(#zones),
                icon = "refresh-cw",
                duration = 3,
            })
        end,
    })

    -- --------------------------------------------------------
    -- Mutações e Giant
    -- --------------------------------------------------------
    local mutationsSection = FarmTab:Section({
        Title = "Mutações e Giant",
        Opened = true,
    })

    local mutationsDropdown
    mutationsDropdown = mutationsSection:Dropdown({
        Title = "Mutações permitidas",
        Desc = "Apenas frutas com estas mutações serão alvo",
        Values = Config.Mutations,
        Value = State:listAllowedMutations(),
        Multi = true,
        AllowNone = true,
        Callback = function(selection)
            State:setAllowedMutations(selectionToArray(selection))
        end,
    })

    local pickGiantToggle
    pickGiantToggle = mutationsSection:Toggle({
        Title = "Pegar Giant",
        Desc = "Prioridade máxima na fila",
        Value = State.pickGiant,
        Callback = function(value)
            State:update("pickGiant", value)
        end,
    })

    local giantMinSlider
    giantMinSlider = mutationsSection:Slider({
        Title = "Giant mínimo (%)",
        Step = 50,
        Value = {
            Min = 50,
            Max = 2000,
            Default = State.giantMin,
        },
        Callback = function(value)
            State:update("giantMin", value)
        end,
    })

    local giantNoMutToggle
    giantNoMutToggle = mutationsSection:Toggle({
        Title = "Giant vale sozinho",
        Desc = "Não precisa ter mutação para ser escolhido",
        Value = State.giantNoMut,
        Callback = function(value)
            State:update("giantNoMut", value)
        end,
    })

    -- --------------------------------------------------------
    -- Movimento e machado
    -- --------------------------------------------------------
    local movementSection = FarmTab:Section({
        Title = "Movimento e machado",
        Opened = false,
    })

    local noclipToggle
    noclipToggle = movementSection:Toggle({
        Title = "Noclip",
        Value = State.noclip,
        Callback = function(value)
            State:update("noclip", value)
            if State.running then
                Utils.setNoclip(value)
            end
        end,
    })

    local axeInput
    axeInput = movementSection:Input({
        Title = "Nome do machado",
        Desc = "Vazio = detectar automaticamente",
        Value = State.axeName,
        Placeholder = "ex: Axe",
        Callback = function(text)
            local name = (text or ""):match("^%s*(.-)%s*$") or ""
            State:update("axeName", name)
        end,
    })

    -- --------------------------------------------------------
    -- Base e segurança
    -- --------------------------------------------------------
    local safetySection = FarmTab:Section({
        Title = "Base e segurança",
        Opened = false,
    })

    safetySection:Button({
        Title = "Salvar posição atual como BASE",
        Desc = "O farm volta para cá após cada fruta",
        Icon = "map-pin",
        Callback = function()
            local rootPart = Utils.getRootPart()
            if not rootPart then
                return
            end

            State.base = rootPart.Position
            State:requestSave()
            State:notify({
                title = "Base salva",
                content = "O farm vai voltar para esta posição.",
                icon = "map-pin",
                duration = 3,
            })
        end,
    })

    local resetMarginSlider
    resetMarginSlider = safetySection:Slider({
        Title = "Margem de reset (seg)",
        Desc = "Não inicia árvore se faltar menos que isso",
        Step = 1,
        Value = {
            Min = 5,
            Max = 60,
            Default = State.resetMargin,
        },
        Callback = function(value)
            State:update("resetMargin", value)
        end,
    })

    local breakTimeoutSlider
    breakTimeoutSlider = safetySection:Slider({
        Title = "Tempo máx. para quebrar (seg)",
        Step = 1,
        Value = {
            Min = 5,
            Max = 60,
            Default = State.breakTimeout,
        },
        Callback = function(value)
            State:update("breakTimeout", value)
        end,
    })

    local pickGroundToggle
    pickGroundToggle = safetySection:Toggle({
        Title = "Pegar frutas no chão",
        Value = State.pickGround,
        Callback = function(value)
            State:update("pickGround", value)
        end,
    })

    -- --------------------------------------------------------
    -- Controle
    -- --------------------------------------------------------
    local controlSection = FarmTab:Section({
        Title = "Controle",
        Opened = true,
    })

    local autoFarmToggle
    autoFarmToggle = controlSection:Toggle({
        Title = "Auto Farm",
        Desc = "Inicia ou pausa o farm automático",
        Value = false,
        Callback = function(enabled)
            if enabled then
                Farm.start()
            else
                Farm.stop()
            end
        end,
    })

    controlSection:Button({
        Title = "Resetar contador de frutas",
        Icon = "rotate-ccw",
        Callback = function()
            State.collected = 0
            State.lastCollectedAt = os.clock()
            State:refreshStats()
            State:notify({
                title = "Contador resetado",
                content = "Frutas entregues: 0",
                icon = "rotate-ccw",
                duration = 3,
            })
        end,
    })

    -- ========================================================
    -- ABA CONFIGURAÇÕES
    -- ========================================================
    local SettingsTab = Window:Tab({
        Title = "Configurações",
        Icon = "settings",
    })

    local appearanceSection = SettingsTab:Section({
        Title = "Aparência",
        Opened = true,
    })

    local themeDropdown
    themeDropdown = appearanceSection:Dropdown({
        Title = "Tema da interface",
        Desc = "As cores do WindUI são aplicadas na hora",
        Values = themeEntries(),
        Value = themeTitle(State.theme),
        AllowNone = false,
        Callback = function(selection)
            local key = type(selection) == "table"
                and (selection.Value or selection.Title)
                or selection

            local theme, themeError = applyTheme(key)
            if not theme then
                State:notify({
                    title = "Tema inválido",
                    content = "Não foi possível aplicar "
                        .. tostring(key)
                        .. ": "
                        .. tostring(themeError),
                    icon = "alert-triangle",
                    duration = 4,
                })
                return
            end

            State.theme = key
            State:requestSave()
        end,
    })

    appearanceSection:Paragraph({
        Title = "Dica",
        Desc = "O tema escolhido também é restaurado na próxima execução.",
    })

    -- --------------------------------------------------------
    -- Webhook Discord
    -- --------------------------------------------------------
    local webhookSection = SettingsTab:Section({
        Title = "Webhook Discord (logs de frutas raras)",
        Opened = true,
    })

    local webhookToggle
    webhookToggle = webhookSection:Toggle({
        Title = "Enviar logs para o Discord",
        Desc = "Detecta Rainbow, Divine, Astral, Void, Dark Matter e Giant em TODAS as zonas",
        Value = State.webhookEnabled,
        Callback = function(value)
            State:update("webhookEnabled", value)
            if ctx.Logger and type(ctx.Logger.setEnabled) == "function" then
                ctx.Logger.setEnabled(value)
            end
        end,
    })

    local webhookInput
    webhookInput = webhookSection:Input({
        Title = "URL do Webhook",
        Desc = "Deixe vazio para usar o padrão do Astra HUB",
        Value = State.webhookUrl,
        Placeholder = "https://discord.com/api/webhooks/...",
        Callback = function(text)
            local url = (text or ""):match("^%s*(.-)%s*$") or ""
            if url == "" then
                url = Config.Webhook.DefaultUrl
            end
            if ctx.Logger and type(ctx.Logger.setUrl) == "function" then
                local ok = ctx.Logger.setUrl(url)
                if ok then
                    State:update("webhookUrl", url)
                    State:notify({
                        title = "Webhook atualizado",
                        content = "URL válida salva.",
                        icon = "check",
                        duration = 3,
                    })
                else
                    State:notify({
                        title = "URL inválida",
                        content = "Use uma URL https://discord.com/api/webhooks/...",
                        icon = "alert-triangle",
                        duration = 5,
                    })
                end
            else
                State:update("webhookUrl", url)
            end
        end,
    })

    local webhookIntervalSlider
    webhookIntervalSlider = webhookSection:Slider({
        Title = "Intervalo de envio (segundos)",
        Desc = "Mínimo 5s para não spammar o Discord",
        Step = 5,
        Value = {
            Min = 5,
            Max = 300,
            Default = State.webhookInterval,
        },
        Callback = function(value)
            State:update("webhookInterval", value)
            if ctx.Logger and type(ctx.Logger.setInterval) == "function" then
                ctx.Logger.setInterval(value)
            end
        end,
    })

    webhookSection:Button({
        Title = "Testar webhook agora",
        Desc = "Envia um embed de teste com os contadores atuais",
        Icon = "send",
        Callback = function()
            if ctx.Logger and type(ctx.Logger.getStats) == "function" then
                local stats = ctx.Logger.getStats()
                if stats then
                    -- Força um envio de teste.
                    local found = {}
                    for zone, data in pairs(stats.counts or {}) do
                        found[zone] = {}
                        for mut, count in pairs(data) do
                            if type(count) == "number" and count > 0 then
                                for i = 1, count do
                                    table.insert(found[zone], { mutation = mut, isGiant = mut == "Giant", giantPercent = 100 })
                                end
                            end
                        end
                    end
                    ctx.Logger.accumulate(found)
                    local embed = ctx.Logger.buildEmbed()
                    if embed then
                        ctx.Logger.send(embed)
                        State:notify({
                            title = "Teste enviado",
                            content = "Verifique seu canal do Discord.",
                            icon = "check",
                            duration = 4,
                        })
                    else
                        State:notify({
                            title = "Nada para enviar",
                            content = "Nenhuma fruta rara detectada ainda.",
                            icon = "info",
                            duration = 4,
                        })
                    end
                end
            end
        end,
    })

    webhookSection:Paragraph({
        Title = "Como funciona",
        Desc = "O script varre TODAS as zonas a cada " .. Config.Webhook.ScanInterval .. "s. Frutas Rainbow, Divine, Astral, Void, Dark Matter e Giant (% média) são contadas e enviadas no intervalo configurado. Zonas não selecionadas aparecem com ❌ no relatório.",
    })

    local storageSection = SettingsTab:Section({
        Title = "Configurações salvas",
        Opened = true,
    })

    local storageAvailable = Storage and Storage.available
    local storagePath = Storage and Storage.path or "FruitFarm/settings.json"

    local saveStatusParagraph
    saveStatusParagraph = storageSection:Paragraph({
        Title = "Arquivo",
        Desc = storageAvailable
            and ("Configurações em " .. storagePath)
            or (
                "Sem salvamento: "
                .. tostring(
                    ctx.settingsError
                        or (Storage and Storage.reason)
                        or "executor sem arquivos"
                )
            ),
    })

    local autoSaveToggle
    autoSaveToggle = storageSection:Toggle({
        Title = "Salvar automaticamente",
        Desc = "Grava as alterações sem precisar clicar em salvar",
        Value = State.autoSave,
        Callback = function(value)
            State.autoSave = value
            State:saveNow()
        end,
    })

    storageSection:Button({
        Title = "Salvar agora",
        Desc = "Força a gravação das configurações atuais",
        Icon = "save",
        Callback = function()
            local ok, err = State:saveNow()
            if ok then
                State:notify({
                    title = "Configurações salvas",
                    content = storagePath,
                    icon = "check",
                    duration = 3,
                })
            else
                State:notify({
                    title = "Falha ao salvar",
                    content = tostring(err),
                    icon = "alert-triangle",
                    duration = 6,
                })
            end
        end,
    })

    local resetArmed = false
    local resetButton
    resetButton = storageSection:Button({
        Title = "Restaurar padrões",
        Desc = "Clique duas vezes para confirmar",
        Icon = "rotate-ccw",
        Callback = function()
            if not resetArmed then
                resetArmed = true
                resetButton:SetDesc("Clique novamente em 5 segundos para confirmar")
                task.delay(5, function()
                    resetArmed = false
                    pcall(function()
                        resetButton:SetDesc("Clique duas vezes para confirmar")
                    end)
                end)
                return
            end

            resetArmed = false
            State:resetDefaults()

            -- Sincroniza todos os elementos com os padrões.
            zonesDropdown:Select({})
            zonesDropdown:Display()
            mutationsDropdown:Select(copyList(Config.Mutations))
            mutationsDropdown:Display()
            pickGiantToggle:Set(State.pickGiant)
            giantMinSlider:Set(State.giantMin)
            giantNoMutToggle:Set(State.giantNoMut)
            noclipToggle:Set(State.noclip)
            axeInput:Set(State.axeName)
            resetMarginSlider:Set(State.resetMargin)
            breakTimeoutSlider:Set(State.breakTimeout)
            pickGroundToggle:Set(State.pickGround)
            autoSaveToggle:Set(State.autoSave)
            webhookToggle:Set(State.webhookEnabled)
            webhookInput:Set(State.webhookUrl)
            webhookIntervalSlider:Set(State.webhookInterval)
            applyTheme(State.theme)
            themeDropdown:Select(themeTitle(State.theme))
            themeDropdown:Display()
            resetButton:SetDesc("Clique duas vezes para confirmar")

            if ctx.Logger then
                if type(ctx.Logger.setEnabled) == "function" then
                    ctx.Logger.setEnabled(State.webhookEnabled)
                end
                if type(ctx.Logger.setUrl) == "function" then
                    ctx.Logger.setUrl(State.webhookUrl)
                end
                if type(ctx.Logger.setInterval) == "function" then
                    ctx.Logger.setInterval(State.webhookInterval)
                end
            end

            if State.running then
                Utils.setNoclip(State.noclip)
            end

            local ok, err = State:saveNow()
            State:notify({
                title = ok and "Padrões restaurados" or "Padrões restaurados (não salvos)",
                content = ok and "As configurações foram gravadas." or tostring(err),
                icon = ok and "check" or "alert-triangle",
                duration = ok and 3 or 6,
            })
        end,
    })

    local infoSection = SettingsTab:Section({
        Title = "Sobre",
        Opened = false,
    })

    infoSection:Paragraph({
        Title = "Versão",
        Desc = "v" .. Config.Version,
    })

    infoSection:Paragraph({
        Title = "Repositório",
        Desc = Config.Repository,
    })

    if ctx.settingsLoaded then
        infoSection:Paragraph({
            Title = "Configurações",
            Desc = "Carregadas de " .. storagePath,
        })
    elseif ctx.settingsError then
        infoSection:Paragraph({
            Title = "Aviso",
            Desc = tostring(ctx.settingsError),
        })
    end

    -- ========================================================
    -- ABA DEBUG
    -- ========================================================
    local DebugTab = Window:Tab({
        Title = "Debug",
        Icon = "bug",
    })

    local debugSection = DebugTab:Section({
        Title = "Diagnóstico",
        Desc = "Resultados vão para o console (F9)",
        Opened = true,
    })

    local function dump(instance)
        print("=== " .. instance:GetFullName())

        local function printLine(descendant)
            local text = "  " .. descendant.ClassName .. " | " .. descendant:GetFullName()

            for key, value in pairs(descendant:GetAttributes()) do
                text = text .. " [" .. key .. "=" .. tostring(value) .. "]"
            end

            if descendant:IsA("TextLabel") then
                text = text .. " TEXT='" .. descendant.Text .. "'"
            elseif descendant:IsA("ValueBase") then
                text = text .. " VALUE=" .. tostring(descendant.Value)
            end

            print(text)
        end

        printLine(instance)
        for _, descendant in ipairs(instance:GetDescendants()) do
            printLine(descendant)
        end
    end

    debugSection:Button({
        Title = "Imprimir fila de alvos",
        Icon = "list",
        Callback = function()
            local _, _, queue = Planner.buildCurrentQueue()
            print(("=== FILA (%d) ==="):format(#queue))

            for index, target in ipairs(queue) do
                print(
                    index,
                    target.kind,
                    "[" .. target.zone .. "]",
                    target.label,
                    "score=" .. target.score,
                    target.inst:GetFullName()
                )
            end
        end,
    })

    debugSection:Button({
        Title = "Imprimir árvore mais próxima",
        Icon = "trees",
        Callback = function()
            local rootPart = Utils.getRootPart()
            if not rootPart then
                return
            end

            local bestTree, bestDistance

            for _, entry in ipairs(Planner.enabledTrees()) do
                local position = Utils.posOf(entry.tree)
                if position then
                    local distance = (rootPart.Position - position).Magnitude
                    if not bestDistance or distance < bestDistance then
                        bestTree, bestDistance = entry.tree, distance
                    end
                end
            end

            if bestTree then
                dump(bestTree)
            else
                State:notify({
                    title = "Debug",
                    content = "Selecione uma zona primeiro.",
                    icon = "info",
                    duration = 4,
                })
            end
        end,
    })

    debugSection:Button({
        Title = "Listar GroundFruits",
        Icon = "apple",
        Callback = function()
            local groundFolder = workspace:FindFirstChild("GroundFruits")
            if not groundFolder then
                warn("GroundFruits não existe.")
                return
            end

            for _, child in ipairs(groundFolder:GetChildren()) do
                local score, label = Scanner.evaluate(child, 200)
                print(child.Name, "| score:", score, "|", label or "-")
            end
        end,
    })

    debugSection:Button({
        Title = "Imprimir estado do reset",
        Icon = "timer",
        Callback = function()
            local closed, secondsLeft = Scanner.resetInfo()
            print("Curtain fechada:", closed, "| segundos:", secondsLeft)

            local remote = Scanner.getRemote()
            if remote then
                for key, value in pairs(remote:GetAttributes()) do
                    print("  ", key, value)
                end
            end
        end,
    })

    -- ========================================================
    -- BIND STATE -> UI
    -- ========================================================
    State:bind({
        status = function(text)
            statusParagraph:SetDesc(text)
        end,

        queue = function(text)
            queueParagraph:SetDesc(text)
        end,

        stats = function(collected, secondsAgo)
            statsParagraph:SetDesc(
                ("Frutas entregues: %d  (última há %ds)"):format(collected, secondsAgo)
            )
        end,

        notify = function(payload)
            WindUI:Notify({
                Title = payload.title or Config.Name,
                Content = payload.content or "",
                Icon = payload.icon or "bell",
                Duration = payload.duration or 5,
            })
        end,

        saved = function(ok, err)
            if ok then
                saveStatusParagraph:SetDesc("Configurações salvas em " .. storagePath)
            else
                saveStatusParagraph:SetDesc("Falha ao salvar: " .. tostring(err))
            end
        end,

        running = function(value)
            autoFarmToggle:Set(value)
        end,
    })

    State:setStatus("Pronto. Selecione as zonas e salve a base.")
    State:setQueue("Fila: -")
    State:refreshStats()

    return App
end
