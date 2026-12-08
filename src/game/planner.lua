--[[ ============================================================
  PLANNER
  Monta a fila de alvos priorizando score, frutas no chão e
  distância. Não executa nenhuma ação.
============================================================ ]]

return function(ctx)
    local State = ctx.State
    local Utils = ctx.Utils
    local Scanner = ctx.Scanner

    local Planner = {}

    function Planner.enabledTrees()
        local list = {}
        local zonesFolder = Utils.zonesFolder()
        if not zonesFolder then
            return list
        end

        for zoneName in pairs(State.zones) do
            local zone = zonesFolder:FindFirstChild(zoneName)
            local trees = zone and zone:FindFirstChild("Trees")

            if trees then
                for _, tree in ipairs(trees:GetChildren()) do
                    table.insert(list, {
                        tree = tree,
                        zone = zoneName,
                    })
                end
            end
        end

        return list
    end

    function Planner.getAnchors(treeList)
        local anchors = {}

        for _, entry in ipairs(treeList) do
            local position = Utils.posOf(entry.tree)
            if position then
                table.insert(anchors, position)
            end
        end

        return anchors
    end

    function Planner.findGroundItems(anchors, radius)
        local items = {}

        if not State.pickGround or not anchors or #anchors == 0 then
            return items
        end

        local groundFolder = workspace:FindFirstChild("GroundFruits")
        if not groundFolder then
            return items
        end

        radius = radius or 120

        local function near(position)
            for _, anchor in ipairs(anchors) do
                if (anchor - position).Magnitude < radius then
                    return true
                end
            end
            return false
        end

        local function consider(instance)
            if not instance.Parent or State:isBlacklisted(instance) then
                return
            end

            local score, label, mutation = Scanner.evaluate(instance, 200)
            local position = Utils.posOf(instance)

            if score > 0 and position and near(position)
                and not Scanner.shouldLeave(mutation)
            then
                table.insert(items, {
                    kind = "ground",
                    inst = instance,
                    score = score,
                    label = label,
                    pos = position,
                    zone = "chão",
                })
            end
        end

        for _, child in ipairs(groundFolder:GetChildren()) do
            if child:IsA("Folder") then
                for _, nested in ipairs(child:GetChildren()) do
                    consider(nested)
                end
            else
                consider(child)
            end
        end

        return items
    end

    function Planner.buildQueue(treeList, anchors)
        local queue = {}

        for _, entry in ipairs(treeList) do
            local tree = entry.tree
            if not State:isBlacklisted(tree) and not Scanner.isBroken(tree) then
                local score, label, mutation = Scanner.cachedEval(tree, 1.0)
                local position = Utils.posOf(tree)

                if score > 0 and position then
                    table.insert(queue, {
                        kind = "tree",
                        inst = tree,
                        score = score,
                        label = label,
                        mutation = mutation,
                        pos = position,
                        zone = entry.zone,
                    })
                end
            end
        end

        for _, item in ipairs(Planner.findGroundItems(anchors)) do
            table.insert(queue, item)
        end

        local rootPart = Utils.getRootPart()
        local origin = rootPart and rootPart.Position or Vector3.zero

        table.sort(queue, function(a, b)
            if a.score ~= b.score then
                return a.score > b.score
            end
            if a.kind ~= b.kind then
                return a.kind == "ground"
            end
            return (a.pos - origin).Magnitude < (b.pos - origin).Magnitude
        end)

        return queue
    end

    function Planner.buildCurrentQueue()
        local treeList = Planner.enabledTrees()
        local anchors = Planner.getAnchors(treeList)
        return treeList, anchors, Planner.buildQueue(treeList, anchors)
    end

    return Planner
end
