--[[ ============================================================
  LOGGER (Webhook Discord)
  Detecta frutas raras em TODAS as zonas (selecionadas ou não)
  e no chão, e envia cada uma uma única vez para o webhook.
  Roda em loop próprio e ignora os filtros do farm.
============================================================ ]]

return function(ctx)
    local Config = ctx.Config
    local State = ctx.State
    local Utils = ctx.Utils
    local Scanner = ctx.Scanner

    local HttpService = game:GetService("HttpService")

    local Logger = {}

    local alive = false
    local lastSent = -math.huge
    local lastNotify = -math.huge

    local pending = {} -- achados ainda não enviados
    local sentTrees = setmetatable({}, { __mode = "k" })
    local sentGround = setmetatable({}, { __mode = "k" })

    local rare = {}
    for _, mutation in ipairs(Config.Webhook.RareMutations) do
        rare[mutation] = true
    end

    local function analyze(instance, maxDescendants)
        local mutation, _, isGiant, percent = Scanner.inspect(instance, maxDescendants)

        local isRare = mutation ~= nil and rare[mutation] == true
        local giant = isGiant and percent >= State.giantMin

        if not (isRare or giant) then
            return nil
        end

        return {
            mutation = isRare and mutation or nil,
            isGiant = giant,
            giantPercent = percent,
            signature = tostring(mutation) .. "|" .. tostring(percent),
        }
    end

    local function add(instance, zoneName, sent, maxDescendants)
        local data = analyze(instance, maxDescendants)
        if data and sent[instance] ~= data.signature then
            data.zone = zoneName
            data.sent = sent
            pending[instance] = data
        end
    end

    function Logger.scan()
        local zonesFolder = Utils.zonesFolder()
        if zonesFolder then
            for _, zone in ipairs(zonesFolder:GetChildren()) do
                local trees = zone:FindFirstChild("Trees")
                if trees then
                    for _, tree in ipairs(trees:GetChildren()) do
                        if not Scanner.isBroken(tree) then
                            add(tree, zone.Name, sentTrees)
                        end
                    end
                end
            end
        end

        local groundFolder = workspace:FindFirstChild("GroundFruits")
        if groundFolder then
            for _, child in ipairs(groundFolder:GetChildren()) do
                if child:IsA("Folder") then
                    for _, nested in ipairs(child:GetChildren()) do
                        add(nested, "Chão", sentGround, 200)
                    end
                else
                    add(child, "Chão", sentGround, 200)
                end
            end
        end
    end

    -- Monta o embed a partir dos achados pendentes.
    function Logger.buildEmbed()
        local zones = {}
        local totalRare, totalGiant = 0, 0

        for _, data in pairs(pending) do
            local zone = zones[data.zone]
            if not zone then
                zone = { mutations = {}, giant = 0, giantPct = 0 }
                zones[data.zone] = zone
            end

            if data.mutation then
                zone.mutations[data.mutation] = (zone.mutations[data.mutation] or 0) + 1
                totalRare = totalRare + 1
            end
            if data.isGiant then
                zone.giant = zone.giant + 1
                zone.giantPct = zone.giantPct + data.giantPercent
                totalGiant = totalGiant + 1
            end
        end

        local names = {}
        for name in pairs(zones) do
            table.insert(names, name)
        end
        table.sort(names)

        local fields = {}
        for _, name in ipairs(names) do
            local zone = zones[name]
            local parts = {}

            for _, mutation in ipairs(Config.Webhook.RareMutations) do
                if zone.mutations[mutation] then
                    table.insert(parts, ("**%s**: %d"):format(mutation, zone.mutations[mutation]))
                end
            end
            if zone.giant > 0 then
                table.insert(parts, ("**Giant**: %d (média %d%%)"):format(
                    zone.giant,
                    math.floor(zone.giantPct / zone.giant)
                ))
            end

            local prefix = ""
            if name ~= "Chão" then
                prefix = State.zones[name] and "✅ " or "❌ "
            end

            -- O Discord aceita no máximo 25 campos por embed.
            if #fields < 25 then
                table.insert(fields, {
                    name = prefix .. name,
                    value = table.concat(parts, "  |  "),
                    inline = false,
                })
            end
        end

        if #fields == 0 then
            return nil
        end

        return {
            username = Config.Webhook.Username,
            embeds = {{
                title = "🌳 Fruit Farm - Relatório",
                description = ("**Frutas raras detectadas**\nTotal raro: %d  |  Total Giant: %d"):format(totalRare, totalGiant),
                color = 0x33C759,
                fields = fields,
                footer = {
                    text = ("Fruit Farm v%s | %s"):format(Config.Version, os.date("%d/%m/%Y %H:%M:%S")),
                },
            }},
        }
    end

    -- Retorna (true) ou (false, motivo).
    function Logger.send(payload)
        local httpRequest = (syn and syn.request)
            or http_request
            or request
            or (http and http.request)
            or (fluxus and fluxus.request)

        if not httpRequest then
            return false, "Seu executor não tem a função request/http_request."
        end

        local ok, response = pcall(function()
            return httpRequest({
                Url = State.webhookUrl,
                Method = "POST",
                Headers = { ["Content-Type"] = "application/json" },
                Body = HttpService:JSONEncode(payload),
            })
        end)

        if not ok then
            return false, "Erro na requisição: " .. tostring(response)
        end

        local status = type(response) == "table"
            and tonumber(response.StatusCode or response.Status or response.status_code)

        if not status then
            return false, "O executor não retornou resposta do Discord."
        end
        if status >= 200 and status < 300 then
            return true
        end
        if status == 401 or status == 404 then
            return false, ("HTTP %d: o webhook não existe mais. Crie outro no Discord e cole a URL na UI."):format(status)
        end
        if status == 429 then
            return false, "HTTP 429: muitas mensagens. Aumente o intervalo de envio."
        end

        return false, ("HTTP %d: %s"):format(status, tostring(response.Body):sub(1, 150))
    end

    function Logger.flush()
        local embed = Logger.buildEmbed()
        if not embed then
            return
        end

        lastSent = os.clock()
        local batch = pending
        local ok, err = Logger.send(embed)

        if ok then
            for instance, data in pairs(batch) do
                data.sent[instance] = data.signature
            end
            pending = {}
            return
        end

        warn("[Logger] Falha ao enviar webhook: " .. tostring(err))
        if os.clock() - lastNotify > 60 then
            lastNotify = os.clock()
            State:notify({
                title = "Falha no webhook",
                content = err,
                icon = "alert-triangle",
                duration = 8,
            })
        end
    end

    function Logger.tick()
        if not State.webhookEnabled then
            return
        end

        if Scanner.resetInfo() then
            -- Árvores resetando: as próximas contam como novas.
            sentTrees = setmetatable({}, { __mode = "k" })
        else
            Logger.scan()
        end

        if os.clock() - lastSent >= State.webhookInterval then
            Logger.flush()
        end
    end

    function Logger.test()
        return Logger.send({
            username = Config.Webhook.Username,
            content = ("✅ Teste do webhook - Fruit Farm v%s"):format(Config.Version),
        })
    end

    function Logger.start()
        if alive then
            return
        end
        alive = true

        task.spawn(function()
            while alive do
                local ok, err = pcall(Logger.tick)
                if not ok then
                    warn("[Logger] " .. tostring(err))
                end
                task.wait(Config.Webhook.ScanInterval)
            end
        end)
    end

    function Logger.destroy()
        alive = false
    end

    -- API pública para a UI.
    function Logger.setEnabled(value)
        State:update("webhookEnabled", value == true)
        if value then
            lastSent = -math.huge
        else
            pending = {}
        end
    end

    function Logger.setUrl(url)
        if not Config.isWebhookUrl(url) then
            return false
        end
        State:update("webhookUrl", url)
        return true
    end

    function Logger.setInterval(seconds)
        seconds = tonumber(seconds)
        if not seconds or seconds < 5 then
            return false
        end
        State:update("webhookInterval", seconds)
        return true
    end

    return Logger
end
