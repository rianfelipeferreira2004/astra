--[[ ============================================================
  SCANNER
  Identifica mutações, árvores Giant, árvores quebradas e o
  estado do reset (curtain) do jogo.
============================================================ ]]

return function(ctx)
    local Config = ctx.Config
    local State = ctx.State

    local Scanner = {}

    local treesRemote do
        local eggGame = game:GetService("ReplicatedStorage"):WaitForChild("EggGame", 5)
        treesRemote = eggGame and eggGame:WaitForChild("Trees", 5)
    end

    -- Cache fraco por instância (não impede garbage collection).
    local cache = setmetatable({}, { __mode = "k" })

    local function fuzzyMutation(value)
        local lower = " " .. tostring(value):lower():gsub("[^%a]", " ") .. " "
        local bestName, bestRank

        for _, mutation in ipairs(Config.Mutations) do
            if lower:find(" " .. mutation:lower() .. " ", 1, true) then
                local rank = Config.MutationRank[Config.normalize(mutation)]
                if rank and (not bestRank or rank > bestRank) then
                    bestName, bestRank = mutation, rank
                end
            end
        end

        return bestName, bestRank
    end

    local function parseGiant(value)
        return tonumber(tostring(value):lower():match("giant%s*%+?%s*(%d+%.?%d*)%s*%%"))
    end

    local function quickEval(instance, fuzzy)
        local mutation, rank, isGiant, percent = nil, 0, false, 0

        local function checkName(value, useFuzzy)
            local foundRank = Config.MutationRank[Config.normalize(value)]
            if foundRank and foundRank > rank then
                mutation, rank = Config.Mutations[foundRank], foundRank
            end

            if useFuzzy then
                local fuzzyName, fuzzyRank = fuzzyMutation(value)
                if fuzzyName and fuzzyRank > rank then
                    mutation, rank = fuzzyName, fuzzyRank
                end
            end

            local giantPercent = parseGiant(value)
            if giantPercent then
                isGiant = true
                if giantPercent > percent then
                    percent = giantPercent
                end
            elseif Config.normalize(value) == "giant" then
                isGiant = true
            end
        end

        checkName(instance.Name, fuzzy)

        for key, value in pairs(instance:GetAttributes()) do
            if type(value) == "string" then
                checkName(value, true)
            elseif type(value) == "boolean" and value and key:lower() == "giant" then
                isGiant = true
            elseif type(value) == "number" and key:lower():find("giant", 1, true) then
                isGiant = true
                local normalizedPercent = value <= 50 and value * 100 or value
                if normalizedPercent > percent then
                    percent = normalizedPercent
                end
            end
        end

        if instance:IsA("StringValue") then
            checkName(instance.Value, true)
        end

        if instance:IsA("TextLabel") or instance:IsA("TextButton") then
            checkName(instance.Text or "", true)
        end

        return mutation, rank, isGiant, percent
    end

    -- Lê o que a fruta/árvore tem, SEM aplicar os filtros do farm.
    local function inspect(root, maxDescendants)
        local descendants = root:GetDescendants()
        if maxDescendants and #descendants > maxDescendants then
            return nil, 0, false, 0
        end

        local bestMutation, bestRank, isGiant, giantPercent = nil, 0, false, 0

        local function merge(instance)
            local mutation, rank, giant, percent = quickEval(
                instance,
                instance:IsA("Model") or instance:IsA("Folder")
            )

            if mutation and rank > bestRank then
                bestMutation, bestRank = mutation, rank
            end
            if giant then
                isGiant = true
            end
            if percent > giantPercent then
                giantPercent = percent
            end
        end

        merge(root)
        for _, descendant in ipairs(descendants) do
            merge(descendant)
        end

        return bestMutation, bestRank, isGiant, giantPercent
    end

    local function evaluate(root, maxDescendants)
        local bestMutation, bestRank, isGiant, giantPercent = inspect(root, maxDescendants)

        local mutationAllowed = bestMutation and State.allowed[Config.normalize(bestMutation)]
        local giantAllowed = State.pickGiant
            and isGiant
            and giantPercent >= State.giantMin

        if not (mutationAllowed or (giantAllowed and State.giantNoMut)) then
            return 0
        end

        local score = 0
        local parts = {}

        if mutationAllowed then
            score = bestRank * 10
            table.insert(parts, bestMutation)
        end

        if giantAllowed then
            score = score + 10000 + giantPercent
            table.insert(parts, 1, "Giant " .. giantPercent .. "%")
        end

        return score, table.concat(parts, " + "), bestMutation
    end

    function Scanner.cachedEval(tree, ttl)
        local cached = cache[tree]
        if cached and os.clock() - cached.time < ttl then
            return cached.score, cached.label, cached.mutation
        end

        local score, label, mutation = evaluate(tree)
        cache[tree] = {
            time = os.clock(),
            score = score,
            label = label,
            mutation = mutation,
        }

        return score, label, mutation
    end

    function Scanner.evaluate(instance, maxDescendants)
        return evaluate(instance, maxDescendants)
    end

    Scanner.inspect = inspect

    -- Fruta que deve ficar no chão (botão "Deixar Chocolate no chão").
    function Scanner.shouldLeave(mutation)
        return State.leaveChocolate == true and mutation == "Chocolate"
    end

    function Scanner.clearCache()
        cache = setmetatable({}, { __mode = "k" })
    end

    function Scanner.resetInfo()
        if not treesRemote then
            return false, math.huge
        end

        local now = workspace:GetServerTimeNow()

        if treesRemote:GetAttribute("CurtainClosed") == true then
            local openAt = treesRemote:GetAttribute("CurtainOpenAt")
            if type(openAt) == "number" then
                return true, math.max(0, openAt - now)
            end
            return true, 0
        end

        local nextClose = treesRemote:GetAttribute("CurtainNextClose")
        if type(nextClose) == "number" then
            return false, math.max(0, nextClose - now)
        end

        return false, math.huge
    end

    function Scanner.resetSoon()
        local closed, secondsLeft = Scanner.resetInfo()
        return closed or secondsLeft <= 3
    end

    function Scanner.isBroken(tree)
        if not tree or not tree.Parent or not tree:IsDescendantOf(workspace) then
            return true
        end

        for key, value in pairs(tree:GetAttributes()) do
            local lowerKey = key:lower()

            for _, brokenKey in ipairs(Config.BrokenKeys) do
                if lowerKey:find(brokenKey, 1, true) and value == true then
                    return true
                end
            end

            if (lowerKey == "health" or lowerKey == "hp")
                and type(value) == "number"
                and value <= 0
            then
                return true
            end
        end

        return false
    end

    -- Exposto apenas para a aba Debug.
    function Scanner.getRemote()
        return treesRemote
    end

    return Scanner
end
