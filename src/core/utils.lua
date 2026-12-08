--[[ ============================================================
  UTILS
  Helpers do jogador e do personagem. Sem regra de farm.
============================================================ ]]

return function()
    local Players = game:GetService("Players")
    local RunService = game:GetService("RunService")

    local player = Players.LocalPlayer

    local Utils = {}

    local noclipConnection
    local lastNoclipCheck = 0

    function Utils.getPlayer()
        return player
    end

    function Utils.getCharacter()
        return player.Character
    end

    function Utils.getHumanoid()
        local character = player.Character
        if not character then
            return nil
        end
        return character:FindFirstChildOfClass("Humanoid")
    end

    function Utils.getRootPart()
        local character = player.Character
        if not character then
            return nil
        end
        return character:FindFirstChild("HumanoidRootPart")
    end

    function Utils.isAlive()
        local character = player.Character
        if not character then
            return false
        end

        local humanoid = character:FindFirstChildOfClass("Humanoid")
        return humanoid ~= nil
            and humanoid.Health > 0
            and character:FindFirstChild("HumanoidRootPart") ~= nil
    end

    function Utils.zonesFolder()
        local lobby = workspace:FindFirstChild("Lobby")
        return lobby and lobby:FindFirstChild("TreeZones")
    end

    function Utils.listZones()
        local names = {}
        local folder = Utils.zonesFolder()

        if folder then
            for _, zone in ipairs(folder:GetChildren()) do
                table.insert(names, zone.Name)
            end
        end

        table.sort(names, function(a, b)
            local numberA = tonumber(a:match("%d+"))
            local numberB = tonumber(b:match("%d+"))

            if numberA and numberB then
                return numberA < numberB
            end
            if numberA then
                return true
            end
            if numberB then
                return false
            end
            return a < b
        end)

        return names
    end

    function Utils.posOf(instance)
        if not instance then
            return nil
        end
        if instance:IsA("BasePart") then
            return instance.Position
        end
        if instance:IsA("Model") then
            return instance:GetPivot().Position
        end

        local part = instance:FindFirstChildWhichIsA("BasePart", true)
        return part and part.Position or nil
    end

    function Utils.flatDist(a, b)
        return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
    end

    -- Noclip leve: atualiza no máximo 5 vezes por segundo.
    function Utils.setNoclip(enabled)
        if noclipConnection then
            noclipConnection:Disconnect()
            noclipConnection = nil
        end

        if not enabled then
            return
        end

        noclipConnection = RunService.Heartbeat:Connect(function()
            local now = os.clock()
            if now - lastNoclipCheck < 0.2 then
                return
            end
            lastNoclipCheck = now

            local character = player.Character
            if not character then
                return
            end

            for _, descendant in ipairs(character:GetDescendants()) do
                if descendant:IsA("BasePart") then
                    descendant.CanCollide = false
                end
            end
        end)
    end

    -- Força a saída de montarias/veículos.
    function Utils.dismount()
        local character = player.Character
        if not character then
            return
        end

        local humanoid = character:FindFirstChildOfClass("Humanoid")
        if humanoid and (humanoid.Sit or humanoid.SeatPart) then
            humanoid.Sit = false
            humanoid.Jump = true
            task.wait(0.3)
        end
    end

    return Utils
end
