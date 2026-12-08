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

    local App = {}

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
        Theme = "Dark",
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

    local zonesDropdown
    zonesDropdown = zonesSection:Dropdown({
        Title = "Zonas para farmar",
        Desc = "Selecione uma ou mais zonas",
        Values = Utils.listZones(),
        Value = nil,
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

    mutationsSection:Dropdown({
        Title = "Mutações permitidas",
        Desc = "Apenas frutas com estas mutações serão alvo",
        Values = Config.Mutations,
        Value = copyList(Config.Mutations),
        Multi = true,
        AllowNone = true,
        Callback = function(selection)
            State:setAllowedMutations(selectionToArray(selection))
        end,
    })

    mutationsSection:Toggle({
        Title = "Pegar Giant",
        Desc = "Prioridade máxima na fila",
        Value = State.pickGiant,
        Callback = function(value)
            State.pickGiant = value
        end,
    })

    mutationsSection:Slider({
        Title = "Giant mínimo (%)",
        Step = 50,
        Value = {
            Min = 50,
            Max = 2000,
            Default = State.giantMin,
        },
        Callback = function(value)
            State.giantMin = value
        end,
    })

    mutationsSection:Toggle({
        Title = "Giant vale sozinho",
        Desc = "Não precisa ter mutação para ser escolhido",
        Value = State.giantNoMut,
        Callback = function(value)
            State.giantNoMut = value
        end,
    })

    -- --------------------------------------------------------
    -- Movimento e machado
    -- --------------------------------------------------------
    local movementSection = FarmTab:Section({
        Title = "Movimento e machado",
        Opened = false,
    })

    movementSection:Toggle({
        Title = "Noclip",
        Value = State.noclip,
        Callback = function(value)
            State.noclip = value
            if State.running then
                Utils.setNoclip(value)
            end
        end,
    })

    movementSection:Input({
        Title = "Nome do machado",
        Desc = "Vazio = detectar automaticamente",
        Value = State.axeName,
        Placeholder = "ex: Axe",
        Callback = function(text)
            State.axeName = (text or ""):match("^%s*(.-)%s*$") or ""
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
            State:notify({
                title = "Base salva",
                content = "O farm vai voltar para esta posição.",
                icon = "map-pin",
                duration = 3,
            })
        end,
    })

    safetySection:Slider({
        Title = "Margem de reset (seg)",
        Desc = "Não inicia árvore se faltar menos que isso",
        Step = 1,
        Value = {
            Min = 5,
            Max = 60,
            Default = State.resetMargin,
        },
        Callback = function(value)
            State.resetMargin = value
        end,
    })

    safetySection:Slider({
        Title = "Tempo máx. para quebrar (seg)",
        Step = 1,
        Value = {
            Min = 5,
            Max = 60,
            Default = State.breakTimeout,
        },
        Callback = function(value)
            State.breakTimeout = value
        end,
    })

    safetySection:Toggle({
        Title = "Pegar frutas no chão",
        Value = State.pickGround,
        Callback = function(value)
            State.pickGround = value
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

        running = function(value)
            autoFarmToggle:Set(value)
        end,
    })

    State:setStatus("Pronto. Selecione as zonas e salve a base.")
    State:setQueue("Fila: -")
    State:refreshStats()

    return App
end
