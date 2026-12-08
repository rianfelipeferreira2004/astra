--[[ ============================================================
  STATE
  Estado compartilhado entre lógica, ações e UI.
  A UI registra callbacks com State:bind() e a lógica apenas
  dispara eventos (status, fila, estatísticas, notificações).

  A persistência é injetada pelo init em State.saveSettings;
  aqui ficam apenas a serialização e o debounce de gravação.
============================================================ ]]

return function(Config)
    local State = {
        -- Execução
        running = false,
        token = 0,
        consecutiveErrors = 0,

        -- Configurações em tempo real
        zones = {},
        allowed = {},
        base = nil,
        breakTimeout = 0,
        pickGiant = false,
        giantMin = 0,
        giantNoMut = false,
        resetMargin = 0,
        pickGround = false,
        leaveChocolate = false,
        noclip = false,
        axeName = "",

        -- Estatísticas
        collected = 0,
        lastCollectedAt = os.clock(),

        -- Controle interno
        status = "Parado",
        queueText = "Fila: -",
        blacklist = setmetatable({}, { __mode = "k" }),
        fails = setmetatable({}, { __mode = "k" }),

        -- Persistência: o init injeta saveSettings().
        saveSettings = nil,
        saveToken = 0,
        suppressSave = false,
        lastSavedAt = nil,
    }

    for key, value in pairs(Config.Defaults) do
        State[key] = value
    end

    for _, mutation in ipairs(Config.Mutations) do
        State.allowed[Config.normalize(mutation)] = true
    end

    local handlers = {}

    local function emit(event, ...)
        local handler = handlers[event]
        if type(handler) ~= "function" then
            return
        end

        local ok, err = pcall(handler, ...)
        if not ok then
            warn("[FruitFarm/UI] " .. tostring(err))
        end
    end

    -- A UI registra seus callbacks aqui.
    function State:bind(newHandlers)
        handlers = newHandlers or {}
    end

    function State:setStatus(text)
        self.status = tostring(text)
        emit("status", self.status)
    end

    function State:setQueue(text)
        self.queueText = tostring(text)
        emit("queue", self.queueText)
    end

    function State:refreshStats()
        local ago = math.max(0, math.floor(os.clock() - self.lastCollectedAt))
        emit("stats", self.collected, ago)
    end

    function State:markCollected()
        self.collected = self.collected + 1
        self.lastCollectedAt = os.clock()
        self:refreshStats()
    end

    function State:notify(payload)
        if type(payload) ~= "table" then
            payload = { content = tostring(payload) }
        end
        emit("notify", payload)
    end

    function State:setRunning(value)
        local running = value == true
        if self.running == running then
            return
        end

        self.running = running
        emit("running", running)
    end

    function State:setZones(list)
        self.zones = {}
        for _, zoneName in ipairs(list or {}) do
            self.zones[tostring(zoneName)] = true
        end
        self:requestSave()
    end

    function State:setAllowedMutations(list)
        self.allowed = {}
        for _, mutation in ipairs(list or {}) do
            self.allowed[Config.normalize(mutation)] = true
        end
        self:requestSave()
    end

    function State:listZones()
        local list = {}
        for zoneName, enabled in pairs(self.zones) do
            if enabled then
                table.insert(list, zoneName)
            end
        end
        table.sort(list)
        return list
    end

    function State:listAllowedMutations()
        local list = {}
        for _, mutation in ipairs(Config.Mutations) do
            if self.allowed[Config.normalize(mutation)] then
                table.insert(list, mutation)
            end
        end
        return list
    end

    -- Atualiza uma configuração simples e agenda a gravação.
    function State:update(key, value)
        if self[key] == value then
            return value
        end

        self[key] = value
        self:requestSave()
        return value
    end

    -- Monta a tabela que vai para o settings.json.
    function State:exportSettings()
        local base
        if self.base then
            base = {
                x = self.base.X,
                y = self.base.Y,
                z = self.base.Z,
            }
        end

        return {
            version = Config.Version,
            theme = self.theme,
            autoSave = self.autoSave,
            webhookEnabled = self.webhookEnabled,
            webhookUrl = self.webhookUrl,
            webhookInterval = self.webhookInterval,
            zones = self:listZones(),
            mutations = self:listAllowedMutations(),
            breakTimeout = self.breakTimeout,
            pickGiant = self.pickGiant,
            giantMin = self.giantMin,
            giantNoMut = self.giantNoMut,
            resetMargin = self.resetMargin,
            pickGround = self.pickGround,
            leaveChocolate = self.leaveChocolate,
            noclip = self.noclip,
            axeName = self.axeName,
            base = base,
        }
    end

    local function clampNumber(value, minimum, maximum, fallback)
        value = tonumber(value)
        if not value then
            return fallback
        end
        if value < minimum then
            return minimum
        end
        if value > maximum then
            return maximum
        end
        return value
    end

    function State:applySettings(data)
        if type(data) ~= "table" then
            return false
        end

        self.suppressSave = true

        if type(data.theme) == "string" and data.theme ~= "" then
            self.theme = data.theme
        end

        if type(data.autoSave) == "boolean" then
            self.autoSave = data.autoSave
        end

        if type(data.webhookEnabled) == "boolean" then
            self.webhookEnabled = data.webhookEnabled
        end

        if Config.isWebhookUrl(data.webhookUrl) then
            self.webhookUrl = data.webhookUrl
        end

        self.webhookInterval = clampNumber(data.webhookInterval, 5, 300, self.webhookInterval)

        if type(data.zones) == "table" then
            local zones = {}
            for _, zoneName in ipairs(data.zones) do
                if type(zoneName) == "string" then
                    table.insert(zones, zoneName)
                end
            end
            self:setZones(zones)
        end

        if type(data.mutations) == "table" then
            local requested = {}
            for _, mutation in ipairs(data.mutations) do
                if type(mutation) == "string" then
                    requested[Config.normalize(mutation)] = true
                end
            end

            local allowed = {}
            for _, mutation in ipairs(Config.Mutations) do
                if requested[Config.normalize(mutation)] then
                    table.insert(allowed, mutation)
                end
            end
            self:setAllowedMutations(allowed)
        end

        self.breakTimeout = clampNumber(data.breakTimeout, 5, 60, self.breakTimeout)
        self.giantMin = clampNumber(data.giantMin, 50, 2000, self.giantMin)
        self.resetMargin = clampNumber(data.resetMargin, 5, 60, self.resetMargin)

        if type(data.pickGiant) == "boolean" then
            self.pickGiant = data.pickGiant
        end
        if type(data.giantNoMut) == "boolean" then
            self.giantNoMut = data.giantNoMut
        end
        if type(data.pickGround) == "boolean" then
            self.pickGround = data.pickGround
        end
        if type(data.leaveChocolate) == "boolean" then
            self.leaveChocolate = data.leaveChocolate
        end
        if type(data.noclip) == "boolean" then
            self.noclip = data.noclip
        end
        if type(data.axeName) == "string" then
            self.axeName = data.axeName:match("^%s*(.-)%s*$") or ""
        end

        if type(data.base) == "table"
            and tonumber(data.base.x)
            and tonumber(data.base.y)
            and tonumber(data.base.z)
            and type(Vector3) == "table"
        then
            self.base = Vector3.new(data.base.x, data.base.y, data.base.z)
        end

        self.suppressSave = false
        return true
    end

    function State:resetDefaults()
        self.suppressSave = true

        for key, value in pairs(Config.Defaults) do
            self[key] = value
        end

        self.base = nil
        self.zones = {}
        self.allowed = {}
        for _, mutation in ipairs(Config.Mutations) do
            self.allowed[Config.normalize(mutation)] = true
        end

        self.suppressSave = false
    end

    -- Agenda uma gravação curta para não escrever a cada movimento de slider.
    function State:requestSave()
        if self.suppressSave or not self.autoSave then
            return
        end
        if type(self.saveSettings) ~= "function" then
            return
        end

        self.saveToken = self.saveToken + 1
        local token = self.saveToken

        local function commit()
            if token == self.saveToken then
                self:saveNow()
            end
        end

        if type(task) == "table" and type(task.delay) == "function" then
            task.delay(0.8, commit)
        else
            commit()
        end
    end

    function State:saveNow()
        if type(self.saveSettings) ~= "function" then
            return false, "Persistência indisponível."
        end

        local ok, err = self.saveSettings(self:exportSettings())
        if ok then
            self.lastSavedAt = os.clock()
        end

        emit("saved", ok == true, err)
        return ok, err
    end

    -- Chamado ao recarregar o script: impede gravações atrasadas
    -- da instância antiga de sobrescreverem o arquivo novo.
    function State:invalidate()
        self.saveToken = self.saveToken + 1
        self.saveSettings = nil
    end

    -- Penalidades temporárias para alvos problemáticos.
    function State:isBlacklisted(instance)
        local untilTime = self.blacklist[instance]
        return untilTime ~= nil and untilTime > os.clock()
    end

    function State:penalize(instance, seconds)
        self.fails[instance] = (self.fails[instance] or 0) + 1
        local multiplier = math.min(self.fails[instance], 4)
        self.blacklist[instance] = os.clock() + seconds * multiplier
    end

    function State:clearPenalties()
        self.blacklist = setmetatable({}, { __mode = "k" })
        self.fails = setmetatable({}, { __mode = "k" })
    end

    return State
end
