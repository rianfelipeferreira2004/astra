--[[ ============================================================
  FARM
  Orquestrador: decide o próximo alvo, executa e trata erros.
============================================================ ]]

return function(ctx)
    local State = ctx.State
    local Utils = ctx.Utils
    local Scanner = ctx.Scanner
    local Planner = ctx.Planner
    local Actions = ctx.Actions

    local Farm = {}

    local wasClosed = false

    function Farm.runGround(target)
        State:setStatus("Pegando fruta no chão: " .. tostring(target.label))

        if Actions.pickUp(target) then
            State:markCollected()
            Actions.goBase()
            return true
        end

        return false
    end

    function Farm.runTree(target)
        local tree = target.inst
        State:setStatus(("[%s] %s - indo até a árvore"):format(target.zone, target.label))
        Actions.ensureAxe()

        local arrived = Actions.walkTo(target.pos, 45, function()
            if Scanner.resetSoon() or Scanner.isBroken(tree) then
                return true
            end

            local score = Scanner.cachedEval(tree, 0.3)
            return (score or 0) <= 0
        end, 6)

        if not arrived then
            State:penalize(tree, Scanner.isBroken(tree) and 10 or 30)
            return false
        end

        State:setStatus(("[%s] %s - quebrando"):format(target.zone, target.label))

        local result = Actions.breakTree(tree)
        if result ~= "broken" then
            State:penalize(tree, result == "aborted" and 10 or 20)
            return false
        end

        -- Chocolate com o botão ligado: só quebra e deixa a fruta no chão.
        if Scanner.shouldLeave(target.mutation) then
            State:setStatus(("[%s] %s - fruta deixada no chão"):format(target.zone, target.label))
            State:penalize(tree, 20)
            return true
        end

        State:setStatus("Procurando a fruta que caiu")

        local drop = Actions.waitForDrop(target.pos, 4.0)
        if drop and Actions.pickUp(drop) then
            State:markCollected()
            Actions.goBase()
            return true
        end

        return false
    end

    function Farm.step()
        if not Utils.isAlive() then
            State:setStatus("Aguardando respawn")
            task.wait(1)
            return
        end

        if not State.base then
            State:setStatus("PARADO: salve a BASE primeiro")
            task.wait(0.5)
            return
        end

        if next(State.zones) == nil then
            State:setStatus("PARADO: selecione pelo menos 1 zona")
            task.wait(0.5)
            return
        end

        local closed, secondsLeft = Scanner.resetInfo()

        if closed then
            wasClosed = true
            State:setStatus("Árvores resetando... abre em " .. math.ceil(secondsLeft) .. "s")
            task.wait(0.5)
            return
        end

        if wasClosed then
            wasClosed = false
            State:clearPenalties()
            Scanner.clearCache()
            task.wait(1)
        end

        if secondsLeft <= State.resetMargin then
            State:setStatus("Reset em " .. math.ceil(secondsLeft) .. "s, aguardando")
            task.wait(0.5)
            return
        end

        local treeList = Planner.enabledTrees()
        local anchors = Planner.getAnchors(treeList)
        local queue = Planner.buildQueue(treeList, anchors)

        if #queue == 0 then
            State:setQueue("Fila: vazia")
            State:setStatus("Nenhuma fruta boa agora")
            task.wait(0.5)
            return
        end

        local lines = {}
        for index = 1, math.min(3, #queue) do
            lines[index] = ("%d) [%s] %s"):format(
                index,
                queue[index].zone,
                queue[index].label
            )
        end
        State:setQueue("Fila: " .. table.concat(lines, "  |  "))

        local target = queue[1]
        if target.kind == "ground" then
            Farm.runGround(target)
        else
            Farm.runTree(target)
        end
    end

    function Farm.start()
        if State.running then
            return
        end

        State.token = State.token + 1
        State.consecutiveErrors = 0
        State:setRunning(true)
        task.spawn(Farm.loop, State.token)
    end

    function Farm.stop()
        if not State.running then
            return
        end

        State:setRunning(false)
        Utils.setNoclip(false)
    end

    function Farm.loop(token)
        if State.noclip then
            Utils.setNoclip(true)
        end

        local lastNotify = 0
        local lastStats = 0
        local stoppedByError = false

        while State.running and State.token == token do
            local ok, err = pcall(Farm.step)

            if ok then
                State.consecutiveErrors = 0
            else
                State.consecutiveErrors = State.consecutiveErrors + 1
                warn(("[FruitFarm] erro no ciclo (%dx): %s"):format(
                    State.consecutiveErrors,
                    tostring(err)
                ))
                State:setStatus("ERRO: " .. tostring(err):sub(1, 90))

                if os.clock() - lastNotify > 5 then
                    lastNotify = os.clock()
                    State:notify({
                        title = "Erro no farm",
                        content = tostring(err):sub(1, 150),
                        icon = "alert-triangle",
                        duration = 6,
                    })
                end

                if State.consecutiveErrors >= 10 then
                    stoppedByError = true
                    State:setStatus("PARADO por erros consecutivos - veja F9")
                    State:notify({
                        title = "Farm pausado",
                        content = "10 erros seguidos. Verifique o console (F9).",
                        icon = "pause",
                        duration = 8,
                    })
                    State:setRunning(false)
                    break
                end

                task.wait(math.min(1 + State.consecutiveErrors * 0.5, 5))
            end

            if os.clock() - lastStats > 1 then
                lastStats = os.clock()
                State:refreshStats()
            end

            task.wait()
        end

        -- Se outro loop já iniciou, não mexe no estado global.
        if State.token == token then
            State:setRunning(false)
            Utils.setNoclip(false)

            if not stoppedByError then
                State:setStatus("Parado")
            end
        end
    end

    return Farm
end
