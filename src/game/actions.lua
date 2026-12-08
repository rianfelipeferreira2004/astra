--[[ ============================================================
  ACTIONS
  Tudo que altera o personagem/mundo: andar, equipar machado,
  quebrar árvore, coletar fruta e voltar para a base.
============================================================ ]]

return function(ctx)
    local Config = ctx.Config
    local State = ctx.State
    local Utils = ctx.Utils
    local Scanner = ctx.Scanner
    local Planner = ctx.Planner

    local PathfindingService = game:GetService("PathfindingService")
    local VirtualUser = game:GetService("VirtualUser")
    local player = Utils.getPlayer()

    local Actions = {}

    function Actions.walkTo(target, timeout, abortFn, stopDist)
        local startedAt = os.clock()
        stopDist = stopDist or 4
        timeout = timeout or 40

        local function shouldStop()
            return (not State.running)
                or (abortFn and abortFn())
                or (not Utils.isAlive())
        end

        -- Modo noclip: movimento direto, sem pathfinding.
        if State.noclip then
            local lastMove = 0

            while os.clock() - startedAt < timeout do
                if shouldStop() then
                    return false
                end

                local rootPart = Utils.getRootPart()
                local humanoid = Utils.getHumanoid()

                if rootPart and humanoid then
                    if Utils.flatDist(rootPart.Position, target) <= stopDist then
                        return true
                    end

                    if os.clock() - lastMove > 0.4 then
                        humanoid:MoveTo(target)
                        lastMove = os.clock()
                    end
                end

                task.wait()
            end

            local rootPart = Utils.getRootPart()
            if shouldStop() or not rootPart then
                return false
            end
            return Utils.flatDist(rootPart.Position, target) <= stopDist + 3
        end

        local startRoot = Utils.getRootPart()
        if not startRoot then
            return false
        end

        local path = PathfindingService:CreatePath(Config.PathAgent)
        local pathOk = pcall(function()
            path:ComputeAsync(startRoot.Position, target)
        end)

        if pathOk and path.Status == Enum.PathStatus.Success then
            for _, waypoint in ipairs(path:GetWaypoints()) do
                if shouldStop() then
                    return false
                end

                local humanoid = Utils.getHumanoid()
                if not humanoid then
                    return false
                end

                if waypoint.Action == Enum.PathWaypointAction.Jump then
                    humanoid.Jump = true
                end

                humanoid:MoveTo(waypoint.Position)

                local reached = false
                local connection = humanoid.MoveToFinished:Connect(function()
                    reached = true
                end)

                local waypointStartedAt = os.clock()
                while not reached and os.clock() - waypointStartedAt < 3 and not shouldStop() do
                    task.wait()
                end

                connection:Disconnect()

                if os.clock() - startedAt > timeout then
                    return false
                end
            end
        else
            local humanoid = Utils.getHumanoid()
            if humanoid then
                humanoid:MoveTo(target)
            end

            while not shouldStop() and os.clock() - startedAt < timeout do
                local rootPart = Utils.getRootPart()
                if rootPart and Utils.flatDist(rootPart.Position, target) <= stopDist then
                    break
                end
                task.wait()
            end
        end

        local rootPart = Utils.getRootPart()
        if shouldStop() or not rootPart then
            return false
        end

        return Utils.flatDist(rootPart.Position, target) <= stopDist + 4
    end

    local function isAxeTool(tool)
        if not tool:IsA("Tool") then
            return false
        end

        local name = tool.Name:lower()

        if State.axeName ~= "" then
            return name == State.axeName:lower()
        end

        return name:find("axe", 1, true) ~= nil
            or name:find("machado", 1, true) ~= nil
    end

    Actions.isAxeTool = isAxeTool

    function Actions.ensureAxe()
        local character = player.Character
        if not character then
            return nil
        end

        local humanoid = character:FindFirstChildOfClass("Humanoid")
        if not humanoid then
            return nil
        end

        for _, tool in ipairs(character:GetChildren()) do
            if isAxeTool(tool) then
                return tool
            end
        end

        local backpack = player:FindFirstChildOfClass("Backpack")
        if backpack then
            for _, tool in ipairs(backpack:GetChildren()) do
                if isAxeTool(tool) then
                    humanoid:EquipTool(tool)
                    task.wait(0.05)
                    return tool
                end
            end
        end

        -- Com nome customizado, não usa fallback.
        if State.axeName ~= "" then
            return nil
        end

        local equipped = character:FindFirstChildOfClass("Tool")
        if equipped then
            return equipped
        end

        if backpack then
            local firstTool = backpack:FindFirstChildWhichIsA("Tool")
            if firstTool then
                humanoid:EquipTool(firstTool)
                task.wait(0.05)
                return firstTool
            end
        end

        return nil
    end

    function Actions.breakTree(tree)
        Utils.dismount()

        local axe = Actions.ensureAxe()
        local startedAt = os.clock()

        while State.running and os.clock() - startedAt < State.breakTimeout do
            if Scanner.resetSoon() then
                return "aborted"
            end
            if Scanner.isBroken(tree) then
                return "broken"
            end

            local score = Scanner.cachedEval(tree, 0.5)
            if (score or 0) <= 0 then
                return "invalid"
            end

            local rootPart = Utils.getRootPart()
            local treePosition = Utils.posOf(tree)
            if not rootPart or not treePosition then
                return "aborted"
            end

            if not (axe and axe.Parent == player.Character) then
                axe = Actions.ensureAxe()
            end

            -- Mantém distância curta para o machado alcançar.
            if Utils.flatDist(rootPart.Position, treePosition) > 5 then
                local humanoid = Utils.getHumanoid()
                if humanoid then
                    humanoid:MoveTo(treePosition)
                end
            end

            rootPart.CFrame = CFrame.lookAt(
                rootPart.Position,
                Vector3.new(treePosition.X, rootPart.Position.Y, treePosition.Z)
            )

            if axe and axe.Parent == player.Character then
                pcall(function()
                    axe:Activate()
                end)
            end

            -- Clique no centro da tela evita clicar na UI do jogo.
            local camera = workspace.CurrentCamera
            if camera then
                local center = Vector2.new(
                    camera.ViewportSize.X / 2,
                    camera.ViewportSize.Y / 2
                )
                pcall(function()
                    VirtualUser:ClickButton1(center)
                end)
            end

            -- Delay evita rate limit/anticheat.
            task.wait(0.15)
        end

        return "timeout"
    end

    function Actions.pickUp(item)
        local instance = item.inst
        if not instance.Parent then
            return false
        end

        local function gone()
            return not instance.Parent
        end

        Actions.walkTo(item.pos, 25, function()
            return Scanner.resetSoon() or gone()
        end, 3)

        if gone() then
            local rootPart = Utils.getRootPart()
            if not rootPart then
                return false
            end
            return Utils.flatDist(rootPart.Position, item.pos) < 6
        end

        for _ = 1, 5 do
            local prompt = instance:FindFirstChildWhichIsA("ProximityPrompt", true)
            if prompt and type(fireproximityprompt) == "function" then
                pcall(fireproximityprompt, prompt)
            end

            task.wait(0.1)

            if gone() then
                return true
            end
        end

        State:penalize(instance, 20)
        return false
    end

    function Actions.waitForDrop(position, timeout)
        local startedAt = os.clock()

        while State.running and os.clock() - startedAt < timeout do
            local drops = Planner.findGroundItems({ position }, 45)

            if #drops > 0 then
                table.sort(drops, function(a, b)
                    return a.score > b.score
                end)
                return drops[1]
            end

            task.wait(0.12)
        end

        return nil
    end

    function Actions.goBase()
        if not State.base then
            return
        end

        State:setStatus("Voltando para a base")
        Actions.walkTo(State.base, 90, nil, 5)
    end

    return Actions
end
