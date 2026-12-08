--[[ ============================================================
  FARM DE FRUTAS (Rayfield) — v2.1 (Bugfix Montaria & Reach)
  Arquitetura:
    1. Config/Estado   2. Utilitários   3. Scanner
    4. Planner         5. Ações          6. Orquestrador   7. UI
============================================================ ]]

local Rayfield = loadstring(game:HttpGet('https://sirius.menu/rayfield'))()

local Players            = game:GetService("Players")
local RunService         = game:GetService("RunService")
local ReplicatedStorage  = game:GetService("ReplicatedStorage")
local PathfindingService = game:GetService("PathfindingService")
local VirtualUser        = game:GetService("VirtualUser")
local lp = Players.LocalPlayer

-- ============================================================
-- 1. CONFIG / ESTADO
-- ============================================================
local MUTATIONS = {"Wet","Frozen","Volcanic","Toxic","Electric","Gold","Diamond","Shiny","Rainbow","Void","Dark Matter","Astral","Divine"}
local function norm(s) return (tostring(s):lower():gsub("[%s_%-]", "")) end
local RANK = {}
for i, n in ipairs(MUTATIONS) do RANK[norm(n)] = i end

local State = {
    running = false,
    token = 0,
    zones = {},
    allowed = {},
    base = nil,
    breakTimeout = 25,
    pickGiant = true,
    giantMin = 500,
    giantNoMut = true,
    resetMargin = 20,
    pickGround = true,
    noclip = true,
    axeName = "",
    blacklist = setmetatable({}, {__mode = "k"}),
    fails     = setmetatable({}, {__mode = "k"}),
    collected = 0,
    lastCollectedAt = os.clock(),
    consecutiveErrors = 0,
}
for _, n in ipairs(MUTATIONS) do State.allowed[norm(n)] = true end

local statusLabel, queueLabel, statsLabel
local function setStatus(t) if statusLabel then pcall(function() statusLabel:Set(t) end) end end
local function setQueue(t)  if queueLabel  then pcall(function() queueLabel:Set(t)  end) end end
local function setStats()
    if not statsLabel then return end
    local ago = math.floor(os.clock() - State.lastCollectedAt)
    pcall(function()
        statsLabel:Set(("Frutas entregues: %d  (última há %ds)"):format(State.collected, ago))
    end)
end

-- ============================================================
-- 2. UTILITÁRIOS
-- ============================================================
local function char() return lp.Character end
local function hum()
    local c = lp.Character
    return c and c:FindFirstChildOfClass("Humanoid") or nil
end
local function root()
    local c = lp.Character
    return c and c:FindFirstChild("HumanoidRootPart") or nil
end

local function isAlive()
    local c = lp.Character
    if not c then return false end
    local h = c:FindFirstChildOfClass("Humanoid")
    return h ~= nil and h.Health > 0 and c:FindFirstChild("HumanoidRootPart") ~= nil
end

local function zonesFolder()
    local lobby = workspace:FindFirstChild("Lobby")
    return lobby and lobby:FindFirstChild("TreeZones")
end

local function listZones()
    local t, f = {}, zonesFolder()
    if f then for _, z in ipairs(f:GetChildren()) do table.insert(t, z.Name) end end
    table.sort(t, function(a, b) return (tonumber(a:match("%d+")) or 0) < (tonumber(b:match("%d+")) or 0) end)
    return t
end

local function posOf(inst)
    if not inst then return nil end
    if inst:IsA("BasePart") then return inst.Position end
    if inst:IsA("Model")   then return inst:GetPivot().Position end
    local p = inst:FindFirstChildWhichIsA("BasePart", true)
    return p and p.Position
end

local function flatDist(a, b) return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude end

local function blacklisted(x) return State.blacklist[x] and State.blacklist[x] > os.clock() end
local function penalize(inst, secs)
    State.fails[inst] = (State.fails[inst] or 0) + 1
    State.blacklist[inst] = os.clock() + secs * math.min(State.fails[inst], 4)
end

-- noclip otimizado (5x por segundo)
local noclipConn
local lastNoclipCheck = 0
local function setNoclip(on)
    if noclipConn then noclipConn:Disconnect() noclipConn = nil end
    if not on then return end
    noclipConn = RunService.Heartbeat:Connect(function()
        local now = os.clock()
        if now - lastNoclipCheck < 0.2 then return end
        lastNoclipCheck = now
        local c = lp.Character
        if not c then return end
        for _, p in ipairs(c:GetDescendants()) do
            if p:IsA("BasePart") then p.CanCollide = false end
        end
    end)
end

-- Função para desmontar cavalos/veículos (Correção do Bug)
local function dismount()
    local c = lp.Character
    if not c then return end
    local h = c:FindFirstChildOfClass("Humanoid")
    if h and (h.Sit or h.SeatPart) then
        h.Sit = false
        h.Jump = true -- Pulo força a saída em alguns jogos
        task.wait(0.3)
    end
end

-- ============================================================
-- 3. SCANNER
-- ============================================================
local TreesRS do
    local eg = ReplicatedStorage:WaitForChild("EggGame", 5)
    TreesRS = eg and eg:WaitForChild("Trees", 5)
end

local function resetInfo()
    if not TreesRS then return false, math.huge end
    local now = workspace:GetServerTimeNow()
    if TreesRS:GetAttribute("CurtainClosed") == true then
        local openAt = TreesRS:GetAttribute("CurtainOpenAt")
        return true, (typeof(openAt) == "number") and math.max(0, openAt - now) or 0
    end
    local nextClose = TreesRS:GetAttribute("CurtainNextClose")
    if typeof(nextClose) == "number" then return false, math.max(0, nextClose - now) end
    return false, math.huge
end
local function resetSoon()
    local closed, left = resetInfo()
    return closed or left <= 3
end

local function fuzzyMutation(s)
    local low = " " .. (tostring(s):lower():gsub("[^%a]", " ")) .. " "
    local bestN, bestR
    for _, m in ipairs(MUTATIONS) do
        if low:find(" " .. m:lower() .. " ", 1, true) then
            local r = RANK[norm(m)]
            if not bestR or r > bestR then bestN, bestR = m, r end
        end
    end
    return bestN, bestR
end

local function parseGiant(s)
    return tonumber(tostring(s):lower():match("giant%s*%+?%s*(%d+%.?%d*)%s*%%"))
end

local function quickEval(i, fuzzy)
    local mut, rank, isGiant, pct = nil, 0, false, 0
    local function checkName(s, useFuzzy)
        local r = RANK[norm(s)]
        if r and r > rank then mut, rank = s, r end
        if useFuzzy then
            local fm, fr = fuzzyMutation(s)
            if fm and fr > rank then mut, rank = fm, fr end
        end
        local g = parseGiant(s)
        if g then
            isGiant = true
            if g > pct then pct = g end
        elseif norm(s) == "giant" then
            isGiant = true
        end
    end
    checkName(i.Name, fuzzy)
    for k, v in pairs(i:GetAttributes()) do
        if type(v) == "string" then checkName(v, true)
        elseif type(v) == "boolean" and v and k:lower() == "giant" then isGiant = true
        elseif type(v) == "number" and k:lower():find("giant") then
            isGiant = true
            local p = (v <= 50) and v * 100 or v
            if p > pct then pct = p end
        end
    end
    if i:IsA("StringValue") then checkName(i.Value, true) end
    if i:IsA("TextLabel") or i:IsA("TextButton") then checkName(i.Text or "", true) end
    return mut, rank, isGiant, pct
end

local function evaluate(root_, maxDesc)
    local desc = root_:GetDescendants()
    if maxDesc and #desc > maxDesc then return 0 end
    local bestMut, bestRank, giant, gpct = nil, 0, false, 0
    local function merge(i)
        local m, r, g, p = quickEval(i, i:IsA("Model") or i:IsA("Folder"))
        if m and r > bestRank then bestMut, bestRank = m, r end
        if g then giant = true end
        if p > gpct then gpct = p end
    end
    merge(root_)
    for _, d in ipairs(desc) do merge(d) end

    local mutOk = bestMut and State.allowed[norm(bestMut)]
    local giantOk = State.pickGiant and giant and gpct >= State.giantMin
    if not (mutOk or (giantOk and State.giantNoMut)) then return 0 end

    local score, parts = 0, {}
    if mutOk then score = bestRank * 10; table.insert(parts, bestMut) end
    if giantOk then
        score = score + 10000 + gpct
        table.insert(parts, 1, "Giant " .. gpct .. "%")
    end
    return score, table.concat(parts, " + ")
end

local cache = setmetatable({}, {__mode = "k"})
local function cachedEval(tree, ttl)
    local c = cache[tree]
    if c and os.clock() - c.t < ttl then return c.score, c.label end
    local s, l = evaluate(tree)
    cache[tree] = {t = os.clock(), score = s, label = l}
    return s, l
end

local BROKEN_KEYS = {"broken","chopped","destroyed","depleted","cut","dead","harvested"}
local function isBroken(tree)
    if not tree or not tree.Parent or not tree:IsDescendantOf(workspace) then return true end
    for k, v in pairs(tree:GetAttributes()) do
        local kk = k:lower()
        for _, b in ipairs(BROKEN_KEYS) do
            if kk:find(b) and v == true then return true end
        end
        if (kk == "health" or kk == "hp") and type(v) == "number" and v <= 0 then return true end
    end
    return false
end

-- ============================================================
-- 4. PLANNER
-- ============================================================
local function enabledTrees()
    local out, zf = {}, zonesFolder()
    if not zf then return out end
    for zoneName in pairs(State.zones) do
        local zone = zf:FindFirstChild(zoneName)
        local trees = zone and zone:FindFirstChild("Trees")
        if trees then
            for _, t in ipairs(trees:GetChildren()) do
                table.insert(out, {tree = t, zone = zoneName})
            end
        end
    end
    return out
end

local function findGroundItems(anchors, radius)
    local items = {}
    if not State.pickGround then return items end
    local gf = workspace:FindFirstChild("GroundFruits")
    if not gf or not anchors or #anchors == 0 then return items end
    radius = radius or 120

    local function near(p)
        for _, a in ipairs(anchors) do
            if (a - p).Magnitude < radius then return true end
        end
        return false
    end

    local function consider(f)
        if blacklisted(f) or not f.Parent then return end
        local score, label = evaluate(f, 200)
        local p = posOf(f)
        if score > 0 and p and near(p) then
            table.insert(items, {kind = "ground", inst = f, score = score, label = label, pos = p, zone = "chão"})
        end
    end
    for _, f in ipairs(gf:GetChildren()) do
        if f:IsA("Folder") then for _, s in ipairs(f:GetChildren()) do consider(s) end
        else consider(f) end
    end
    return items
end

local function buildQueue(treeList, anchors)
    local list = {}
    for _, e in ipairs(treeList) do
        local tree = e.tree
        if not blacklisted(tree) and not isBroken(tree) then
            local score, label = cachedEval(tree, 1.0)
            local p = posOf(tree)
            if score > 0 and p then
                table.insert(list, {kind = "tree", inst = tree, score = score, label = label, pos = p, zone = e.zone})
            end
        end
    end
    for _, it in ipairs(findGroundItems(anchors)) do table.insert(list, it) end

    local rp = root()
    local origin = rp and rp.Position or Vector3.zero
    table.sort(list, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        if a.kind ~= b.kind then return a.kind == "ground" end
        return (a.pos - origin).Magnitude < (b.pos - origin).Magnitude
    end)
    return list
end

-- ============================================================
-- 5. AÇÕES
-- ============================================================
local function walkTo(target, timeout, abortFn, stopDist)
    local t0 = os.clock()
    stopDist = stopDist or 4
    timeout = timeout or 40
    local function shouldStop()
        return (not State.running) or (abortFn and abortFn()) or (not isAlive())
    end

    if State.noclip then
        local lastMove = 0
        while os.clock() - t0 < timeout do
            if shouldStop() then return false end
            local rp, h = root(), hum()
            if rp and h then
                if flatDist(rp.Position, target) <= stopDist then return true end
                if os.clock() - lastMove > 0.4 then
                    h:MoveTo(target)
                    lastMove = os.clock()
                end
            end
            task.wait()
        end
        local rp = root()
        if shouldStop() or not rp then return false end
        return flatDist(rp.Position, target) <= stopDist + 3
    end

    local rp0 = root()
    if not rp0 then return false end
    local path = PathfindingService:CreatePath({AgentRadius = 2, AgentHeight = 5, AgentCanJump = true})
    local ok = pcall(function() path:ComputeAsync(rp0.Position, target) end)
    if ok and path.Status == Enum.PathStatus.Success then
        for _, wp in ipairs(path:GetWaypoints()) do
            if shouldStop() then return false end
            local h = hum()
            if not h then return false end
            if wp.Action == Enum.PathWaypointAction.Jump then h.Jump = true end
            h:MoveTo(wp.Position)
            local reached = false
            local c = h.MoveToFinished:Connect(function() reached = true end)
            local ts = os.clock()
            while not reached and os.clock() - ts < 3 and not shouldStop() do task.wait() end
            c:Disconnect()
            if os.clock() - t0 > timeout then return false end
        end
    else
        local h = hum()
        if h then h:MoveTo(target) end
        while not shouldStop() and os.clock() - t0 < timeout do
            local rp = root()
            if rp and flatDist(rp.Position, target) <= stopDist then break end
            task.wait()
        end
    end
    local rp = root()
    if shouldStop() or not rp then return false end
    return flatDist(rp.Position, target) <= stopDist + 4
end

local function isAxeTool(t)
    if not t:IsA("Tool") then return false end
    local n = t.Name:lower()
    if State.axeName ~= "" then return n == State.axeName:lower() end
    return n:find("axe") ~= nil or n:find("machado") ~= nil
end

local function ensureAxe()
    local c = lp.Character
    if not c then return nil end
    local h = c:FindFirstChildOfClass("Humanoid")
    if not h then return nil end
    for _, t in ipairs(c:GetChildren()) do
        if isAxeTool(t) then return t end
    end
    for _, t in ipairs(lp.Backpack:GetChildren()) do
        if isAxeTool(t) then h:EquipTool(t) task.wait(0.05) return t end
    end
    if State.axeName ~= "" then return nil end
    local equipped = c:FindFirstChildOfClass("Tool")
    if equipped then return equipped end
    local first = lp.Backpack:FindFirstChildWhichIsA("Tool")
    if first then h:EquipTool(first) task.wait(0.05) return first end
end

local function breakTree(tree)
    dismount() -- FORÇA DESCER DO CAVALO
    
    local axe = ensureAxe()
    local t0 = os.clock()
    
    while State.running and os.clock() - t0 < State.breakTimeout do
        if resetSoon() then return "aborted" end
        if isBroken(tree) then return "broken" end
        local score = cachedEval(tree, 0.5)
        if (score or 0) <= 0 then return "invalid" end

        local rp = root()
        local p  = posOf(tree)
        if not rp or not p then return "aborted" end

        if not (axe and axe.Parent == lp.Character) then 
            axe = ensureAxe() 
        end

        -- Chega mais perto (reduzido de 8 para 5 studs para o machado alcançar)
        if flatDist(rp.Position, p) > 5 then
            local h = hum()
            if h then h:MoveTo(p) end
        end

        rp.CFrame = CFrame.lookAt(rp.Position, Vector3.new(p.X, rp.Position.Y, p.Z))
        
        -- Ativa o machado
        if axe and axe.Parent == lp.Character then
            pcall(function() axe:Activate() end)
        end
        
        -- Clica no meio da tela (evita clicar na UI do jogo)
        local cam = workspace.CurrentCamera
        if cam then
            local centerScreen = Vector2.new(cam.ViewportSize.X / 2, cam.ViewportSize.Y / 2)
            pcall(function() VirtualUser:ClickButton1(centerScreen) end)
        end
        
        -- Aumentado de 0.08 para 0.15 para evitar Anticheat / Rate limit
        task.wait(0.15)
    end
    return "timeout"
end

local function pickUp(item)
    local inst = item.inst
    if not inst.Parent then return false end
    local function gone() return not inst.Parent end

    walkTo(item.pos, 25, function() return resetSoon() or gone() end, 3)

    if gone() then
        local rp = root()
        if not rp then return false end
        return flatDist(rp.Position, item.pos) < 6
    end
    for _ = 1, 5 do
        local prompt = inst:FindFirstChildWhichIsA("ProximityPrompt", true)
        if prompt and fireproximityprompt then
            pcall(fireproximityprompt, prompt)
        end
        task.wait(0.1)
        if gone() then return true end
    end
    penalize(inst, 20)
    return false
end

local function waitForDrop(pos, timeout)
    local t0 = os.clock()
    while State.running and os.clock() - t0 < timeout do
        local drops = findGroundItems({pos}, 45)
        if #drops > 0 then
            table.sort(drops, function(a, b) return a.score > b.score end)
            return drops[1]
        end
        task.wait(0.12)
    end
end

local function goBase()
    if not State.base then return end
    setStatus("Voltando para a base")
    walkTo(State.base, 90, nil, 5)
end

-- ============================================================
-- 6. ORQUESTRADOR
-- ============================================================
local function runGround(target)
    setStatus("Pegando fruta no chão: " .. target.label)
    if pickUp(target) then
        State.collected += 1
        State.lastCollectedAt = os.clock()
        setStats()
        goBase()
        return true
    end
    return false
end

local function runTree(target)
    local tree = target.inst
    setStatus(("[%s] %s - indo até a árvore"):format(target.zone, target.label))
    ensureAxe()

    local arrived = walkTo(target.pos, 45, function()
        if resetSoon() or isBroken(tree) then return true end
        local sc = cachedEval(tree, 0.3)
        return (sc or 0) <= 0
    end, 6)

    if not arrived then
        if isBroken(tree) then penalize(tree, 10) else penalize(tree, 30) end
        return false
    end

    setStatus(("[%s] %s - quebrando"):format(target.zone, target.label))
    local result = breakTree(tree)
    if result ~= "broken" then
        penalize(tree, result == "aborted" and 10 or 20)
        return false
    end

    setStatus("Procurando a fruta que caiu")
    local drop = waitForDrop(target.pos, 4.0)
    if drop and pickUp(drop) then
        State.collected += 1
        State.lastCollectedAt = os.clock()
        setStats()
        goBase()
        return true
    end
    return false
end

local wasClosed = false
local function step()
    if not isAlive() then setStatus("Aguardando respawn") task.wait(1) return end
    if not State.base then
        setStatus("PARADO: salve a BASE primeiro")
        task.wait(0.5) return
    end
    if next(State.zones) == nil then
        setStatus("PARADO: selecione pelo menos 1 zona")
        task.wait(0.5) return
    end

    local closed, left = resetInfo()
    if closed then
        wasClosed = true
        setStatus("Árvores resetando... abre em " .. math.ceil(left) .. "s")
        task.wait(0.5) return
    end
    if wasClosed then
        wasClosed = false
        State.blacklist = setmetatable({}, {__mode = "k"})
        State.fails     = setmetatable({}, {__mode = "k"})
        cache           = setmetatable({}, {__mode = "k"})
        task.wait(1)
    end
    if left <= State.resetMargin then
        setStatus("Reset em " .. math.ceil(left) .. "s, aguardando")
        task.wait(0.5) return
    end

    local treeList = enabledTrees()
    local anchors = {}
    for _, e in ipairs(treeList) do
        local p = posOf(e.tree)
        if p then table.insert(anchors, p) end
    end

    local queue = buildQueue(treeList, anchors)
    if #queue == 0 then
        setQueue("Fila: vazia")
        setStatus("Nenhuma fruta boa agora")
        task.wait(0.5) return
    end

    local lines = {}
    for i = 1, math.min(3, #queue) do
        lines[i] = ("%d) [%s] %s"):format(i, queue[i].zone, queue[i].label)
    end
    setQueue("Fila: " .. table.concat(lines, "  |  "))

    local target = queue[1]
    if target.kind == "ground" then runGround(target) else runTree(target) end
end

local function farmLoop(token)
    if State.noclip then setNoclip(true) end
    local lastNotify, lastStatsT = 0, 0
    while State.running and State.token == token do
        local ok, err = pcall(step)
        if ok then
            State.consecutiveErrors = 0
        else
            State.consecutiveErrors += 1
            warn(("[Farm] erro no ciclo (%dx): %s"):format(State.consecutiveErrors, tostring(err)))
            setStatus("ERRO: " .. tostring(err):sub(1, 90))
            if os.clock() - lastNotify > 5 then
                lastNotify = os.clock()
                pcall(function()
                    Rayfield:Notify({Title = "Erro no farm", Content = tostring(err):sub(1, 150), Duration = 6})
                end)
            end
            if State.consecutiveErrors >= 10 then
                setStatus("PARADO por erros consecutivos — veja F9")
                pcall(function()
                    Rayfield:Notify({Title = "Farm pausado", Content = "10 erros seguidos. Verifique o console (F9).", Duration = 8})
                end)
                State.running = false
                break
            end
            task.wait(math.min(1 + State.consecutiveErrors * 0.5, 5))
        end

        if os.clock() - lastStatsT > 1 then
            lastStatsT = os.clock()
            setStats()
        end
        task.wait()
    end
    setStatus("Parado")
    setNoclip(false)
end

-- ============================================================
-- 7. UI
-- ============================================================
local Window = Rayfield:CreateWindow({
    Name = "Farm de Frutas Mutadas",
    Icon = 0,
    LoadingTitle = "Carregando Interface",
    LoadingSubtitle = "Rayfield UI",
    Theme = "Default",
    ToggleUIKeybind = "K",
    ConfigurationSaving = {Enabled = true, FolderName = nil, FileName = "ConfigScript"},
    KeySystem = false
})

local Tab = Window:CreateTab("Farm", 0)
statusLabel = Tab:CreateLabel("Parado")
queueLabel  = Tab:CreateLabel("Fila: -")
statsLabel  = Tab:CreateLabel("Frutas entregues: 0")

Tab:CreateSection("Zonas")
Tab:CreateDropdown({
    Name = "Zonas para farmar",
    Options = listZones(),
    CurrentOption = {},
    MultipleOptions = true,
    Flag = "ZonasFarm",
    Callback = function(opts)
        State.zones = {}
        if type(opts) == "string" then opts = {opts} end
        for _, z in ipairs(opts) do State.zones[z] = true end
    end
})

Tab:CreateSection("Mutações e Giant")
Tab:CreateDropdown({
    Name = "Mutações permitidas",
    Options = MUTATIONS,
    CurrentOption = MUTATIONS,
    MultipleOptions = true,
    Flag = "MutacoesPermitidas",
    Callback = function(opts)
        State.allowed = {}
        if type(opts) == "string" then opts = {opts} end
        for _, m in ipairs(opts) do State.allowed[norm(m)] = true end
    end
})
Tab:CreateToggle({
    Name = "Pegar Giant (prioridade máxima)",
    CurrentValue = true, Flag = "PegarGiant",
    Callback = function(v) State.pickGiant = v end
})
Tab:CreateSlider({
    Name = "Giant mínimo (%)",
    Range = {50, 2000}, Increment = 50, CurrentValue = 500, Flag = "GiantMin",
    Callback = function(v) State.giantMin = v end
})
Tab:CreateToggle({
    Name = "Giant vale sozinho (sem precisar de mutação)",
    CurrentValue = true, Flag = "GiantSemMut",
    Callback = function(v) State.giantNoMut = v end
})

Tab:CreateSection("Movimento e machado")
Tab:CreateToggle({
    Name = "Noclip",
    CurrentValue = true, Flag = "NoclipFarm",
    Callback = function(v)
        State.noclip = v
        if State.running then setNoclip(v) end
    end
})
Tab:CreateInput({
    Name = "Nome do machado (vazio = automático)",
    PlaceholderText = "ex: Axe",
    RemoveTextAfterFocusLost = false,
    Flag = "NomeMachado",
    Callback = function(txt) State.axeName = txt or "" end
})

Tab:CreateSection("Base e segurança")
Tab:CreateButton({
    Name = "Salvar posição atual como BASE",
    Callback = function()
        local rp = root()
        if not rp then return end
        State.base = rp.Position
        pcall(function()
            Rayfield:Notify({Title = "Base salva", Content = "Vou voltar até aqui.", Duration = 3})
        end)
    end
})
Tab:CreateSlider({
    Name = "Não iniciar árvore se faltar menos de (seg) pro reset",
    Range = {5, 60}, Increment = 1, CurrentValue = 20, Flag = "ResetMargin",
    Callback = function(v) State.resetMargin = v end
})
Tab:CreateSlider({
    Name = "Tempo máx. para quebrar (seg)",
    Range = {5, 60}, Increment = 1, CurrentValue = 25, Flag = "BreakTimeout",
    Callback = function(v) State.breakTimeout = v end
})
Tab:CreateToggle({
    Name = "Pegar frutas que estão no chão",
    CurrentValue = true, Flag = "PegarChao",
    Callback = function(v) State.pickGround = v end
})

Tab:CreateSection("Controle")
Tab:CreateToggle({
    Name = "Auto Farm",
    CurrentValue = false,
    Flag = "AutoFarm",
    Callback = function(on)
        State.running = on
        if on then
            State.token += 1
            State.consecutiveErrors = 0
            task.spawn(farmLoop, State.token)
        end
    end
})
Tab:CreateButton({
    Name = "Resetar contador de frutas",
    Callback = function()
        State.collected = 0
        State.lastCollectedAt = os.clock()
        setStats()
    end
})

-- ===== Debug =====
local Dbg = Window:CreateTab("Debug", 0)

local function dump(inst)
    print("=== ", inst:GetFullName())
    local function line(d)
        local s = "  " .. d.ClassName .. " | " .. d:GetFullName()
        for k, v in pairs(d:GetAttributes()) do s = s .. " [" .. k .. "=" .. tostring(v) .. "]" end
        if d:IsA("TextLabel") then s = s .. " TEXT='" .. d.Text .. "'" end
        if d:IsA("ValueBase") then s = s .. " VALUE=" .. tostring(d.Value) end
        print(s)
    end
    line(inst)
    for _, d in ipairs(inst:GetDescendants()) do line(d) end
end

Dbg:CreateButton({
    Name = "Imprimir fila de alvos (F9)",
    Callback = function()
        local treeList = enabledTrees()
        local anchors = {}
        for _, e in ipairs(treeList) do
            local p = posOf(e.tree); if p then table.insert(anchors, p) end
        end
        local q = buildQueue(treeList, anchors)
        print("=== FILA (" .. #q .. ") ===")
        for i, t in ipairs(q) do
            print(i, t.kind, "[" .. t.zone .. "]", t.label, "score=" .. t.score, t.inst:GetFullName())
        end
    end
})
Dbg:CreateButton({
    Name = "Imprimir árvore mais próxima (F9)",
    Callback = function()
        local rp = root()
        if not rp then return end
        local best, bd
        for _, e in ipairs(enabledTrees()) do
            local p = posOf(e.tree)
            if p then
                local d = (rp.Position - p).Magnitude
                if not bd or d < bd then best, bd = e.tree, d end
            end
        end
        if best then dump(best) else warn("Selecione uma zona primeiro") end
    end
})
Dbg:CreateButton({
    Name = "Listar GroundFruits (F9)",
    Callback = function()
        local gf = workspace:FindFirstChild("GroundFruits")
        if not gf then return warn("GroundFruits não existe") end
        for _, f in ipairs(gf:GetChildren()) do
            local s, l = evaluate(f, 200)
            print(f.Name, "| score:", s, "|", l or "-")
        end
    end
})
Dbg:CreateButton({
    Name = "Imprimir estado do reset (F9)",
    Callback = function()
        local closed, left = resetInfo()
        print("Curtain fechada:", closed, "| segundos:", left)
        if TreesRS then for k, v in pairs(TreesRS:GetAttributes()) do print("  ", k, v) end end
    end
})