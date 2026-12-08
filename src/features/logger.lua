--[[ ============================================================
  LOGGER (Webhook Discord)
  Detecta frutas raras em TODAS as zonas (selecionadas ou não),
  calcula % Giant, conta por zona e envia resumo no webhook.
============================================================ ]]

return function(ctx)
    local Config = ctx.Config
    local State = ctx.State
    local Utils = ctx.Utils
    local Scanner = ctx.Scanner

    local Logger = {
        enabled = false,
        url = Config.Webhook.DefaultUrl,
        interval = 20,
        lastSent = 0,
        counts = {},
        rareMutations = Config.Webhook.RareMutations,
        zoneNames = {},
    }

    local HttpService = game:GetService("HttpService")

    -- Normaliza o nome da zona (remove espaços extras).
    local function normZone(name)
        return tostring(name):match("^%s*(.-)%s*$")
    end

    -- Retorna a lista completa de zonas existentes no mapa.
    local function getAllZones()
        local zonesFolder = Utils.zonesFolder()
        if not zonesFolder then
            return {}
        end

        local list = {}
        for _, zone in ipairs(zonesFolder:GetChildren()) do
            table.insert(list, zone.Name)
        end
        table.sort(list, function(a, b)
            local na = tonumber(a:match("%d+"))
            local nb = tonumber(b:match("%d+"))
            if na and nb then return na < nb end
            if na then return true end
            if nb then return false end
            return a < b
        end)
        return list
    end

    -- Identifica mutação e % Giant em uma instância (tree ou ground fruit).
    local function analyze(instance)
        local score, label = Scanner.evaluate(instance, 200)
        if score <= 0 then
            return nil
        end

        local mutation = nil
        local isGiant = false
        local giantPercent = 0

        -- O label vem como "Giant 120% + Divine" ou só "Divine" etc.
        if label:find("Giant", 1, true) then
            isGiant = true
            local pct = label:match("Giant%s+(%d+)%%")
            if pct then giantPercent = tonumber(pct) end
        end

        -- Extrai a mutação "base" (a de maior rank no label).
        local bestRank = 0
        for mut in label:gmatch("(%S+)") do
            local rank = Config.MutationRank[Config.normalize(mut)]
            if rank and rank > bestRank then
                bestRank = rank
                mutation = mut
            end
        end

        return {
            mutation = mutation,
            isGiant = isGiant,
            giantPercent = giantPercent,
            label = label,
        }
    end

    -- Escaneia todas as zonas e frutas no chão.
    function Logger.scan()
        local found = {}

        -- Árvores em TODAS as zonas.
        local zonesFolder = Utils.zonesFolder()
        if zonesFolder then
            for _, zone in ipairs(zonesFolder:GetChildren()) do
                local trees = zone:FindFirstChild("Trees")
                if trees then
                    for _, tree in ipairs(trees:GetChildren()) do
                        if not State:isBlacklisted(tree) and not Scanner.isBroken(tree) then
                            local data = analyze(tree)
                            if data then
                                local zoneName = normZone(zone.Name)
                                if not found[zoneName] then found[zoneName] = {} end
                                table.insert(found[zoneName], data)
                            end
                        end
                    end
                end
            end
        end

        -- Frutas no chão (GroundFruits).
        local groundFolder = workspace:FindFirstChild("GroundFruits")
        if groundFolder then
            local zoneName = "Chão"
            for _, child in ipairs(groundFolder:GetChildren()) do
                local function check(inst)
                    local data = analyze(inst)
                    if data then
                        if not found[zoneName] then found[zoneName] = {} end
                        table.insert(found[zoneName], data)
                    end
                end
                if child:IsA("Folder") then
                    for _, nested in ipairs(child:GetChildren()) do check(nested) end
                else
                    check(child)
                end
            end
        end

        return found
    end

    -- Agrega os achados da varredura atual no contador acumulado.
    function Logger.accumulate(found)
        for zoneName, items in pairs(found) do
            if not Logger.counts[zoneName] then
                Logger.counts[zoneName] = {
                    Rainbow = 0,
                    Void = 0,
                    ["Dark Matter"] = 0,
                    Astral = 0,
                    Divine = 0,
                    Giant = 0,
                    GiantTotalPct = 0,
                    GiantCount = 0,
                }
            end

            local zoneData = Logger.counts[zoneName]

            for _, data in ipairs(items) do
                if data.mutation and zoneData[data.mutation] ~= nil then
                    zoneData[data.mutation] = zoneData[data.mutation] + 1
                end
                if data.isGiant then
                    zoneData.Giant = zoneData.Giant + 1
                    zoneData.GiantTotalPct = zoneData.GiantTotalPct + data.giantPercent
                    zoneData.GiantCount = zoneData.GiantCount + 1
                end
            end
        end
    end

    -- Monta o embed para o Discord.
    function Logger.buildEmbed()
        local selectedZones = {}
        for zone, v in pairs(State.zones) do
            if v then selectedZones[zone] = true end
        end

        local fields = {}
        local totalRare = 0
        local totalGiant = 0

        for zoneName, data in pairs(Logger.counts) do
            local isSelected = selectedZones[zoneName] == true
            local prefix = isSelected and "✅" or "❌"

            local parts = {}

            for _, mut in ipairs(Logger.rareMutations) do
                if data[mut] and data[mut] > 0 then
                    table.insert(parts, ("**%s**: %d"):format(mut, data[mut]))
                    totalRare = totalRare + data[mut]
                end
            end

            if data.Giant > 0 then
                local avgPct = math.floor(data.GiantTotalPct / data.GiantCount)
                table.insert(parts, ("**Giant**: %d (média %d%%)"):format(data.Giant, avgPct))
                totalGiant = totalGiant + data.Giant
            end

            if #parts > 0 then
                table.insert(fields, {
                    name = prefix .. " " .. zoneName,
                    value = table.concat(parts, "  |  "),
                    inline = false,
                })
            end
        end

        if #fields == 0 then
            return nil
        end

        local description = ("**Frutas raras detectadas**\nTotal raro: %d  |  Total Giant: %d"):format(totalRare, totalGiant)

        return {
            username = Config.Webhook.Username,
            embeds = {{
                title = "🌳 Fruit Farm - Relatório",
                description = description,
                color = 0x33C759,
                fields = fields,
                footer = {
                    text = ("Fruit Farm v%s | %s"):format(Config.Version, os.date("%d/%m/%Y %H:%M:%S")),
                },
            }},
        }
    end

    function Logger.send(embed)
        if not embed then return end

        local ok, err = pcall(function()
            local body = HttpService:JSONEncode(embed)
            local headers = {
                ["Content-Type"] = "application/json",
            }
            local request = (syn and syn.request) or http_request or request
            if request then
                request({
                    Url = Logger.url,
                    Method = "POST",
                    Headers = headers,
                    Body = body,
                })
            else
                error("Executor sem http_request/syn.request")
            end
        end)

        if not ok then
            warn("[Logger] Falha ao enviar webhook: " .. tostring(err))
        end
    end

    function Logger.reset()
        Logger.counts = {}
        Logger.lastSent = os.clock()
    end

    function Logger.tick()
        if not Logger.enabled then return end

        local now = os.clock()
        if now - Logger.lastSent >= Logger.interval then
            local found = Logger.scan()
            Logger.accumulate(found)
            local embed = Logger.buildEmbed()
            Logger.send(embed)
            Logger.reset()
        end
    end

    -- API pública para a UI.
    function Logger.setEnabled(v)
        Logger.enabled = v == true
        if Logger.enabled then
            Logger.lastSent = os.clock() - Logger.interval + 0.5 -- envia logo no início
        end
        if State then
            State:update("webhookEnabled", Logger.enabled)
        end
    end

    function Logger.setUrl(url)
        if type(url) == "string" and url:find("^https://discord%.com/api/webhooks/") then
            Logger.url = url
            if State then
                State:update("webhookUrl", url)
            end
            return true
        end
        return false
    end

    function Logger.setInterval(seconds)
        seconds = tonumber(seconds)
        if seconds and seconds >= 5 then
            Logger.interval = seconds
            if State then
                State:update("webhookInterval", seconds)
            end
            return true
        end
        return false
    end

    function Logger.getStats()
        return {
            enabled = Logger.enabled,
            url = Logger.url,
            interval = Logger.interval,
            counts = Logger.counts,
        }
    end

    return Logger
end