--[[ ============================================================
  STATE
  Estado compartilhado entre lógica, ações e UI.
  A UI registra callbacks com State:bind() e a lógica apenas
  dispara eventos (status, fila, estatísticas, notificações).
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
    end

    function State:setAllowedMutations(list)
        self.allowed = {}
        for _, mutation in ipairs(list or {}) do
            self.allowed[Config.normalize(mutation)] = true
        end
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
