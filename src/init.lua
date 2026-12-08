--[[ ============================================================
  INIT
  Composition root: carrega os módulos, injeta dependências e
  inicia a UI.
============================================================ ]]

return function(ctx)
    local Load = assert(ctx.LoadModule, "LoadModule não foi injetado pelo loader.")
    local WindUI = assert(ctx.WindUI, "WindUI não foi injetado pelo loader.")

    -- Recarregar o script destrói a instância anterior.
    local environment = (typeof(getgenv) == "function" and getgenv()) or _G
    local previous = environment.FruitFarm

    if type(previous) == "table" then
        if type(previous.stop) == "function" then
            pcall(previous.stop)
        end
        if previous.window and type(previous.window.Destroy) == "function" then
            pcall(previous.window.Destroy, previous.window)
        end
    end

    -- ========================================================
    -- CORE
    -- ========================================================
    local Config = Load("src/core/config.lua")
    local State = Load("src/core/state.lua")(Config)
    local Utils = Load("src/core/utils.lua")()

    -- ========================================================
    -- GAME
    -- ========================================================
    local Scanner = Load("src/game/scanner.lua")({
        Config = Config,
        State = State,
    })

    local Planner = Load("src/game/planner.lua")({
        State = State,
        Utils = Utils,
        Scanner = Scanner,
    })

    local Actions = Load("src/game/actions.lua")({
        Config = Config,
        State = State,
        Utils = Utils,
        Scanner = Scanner,
        Planner = Planner,
    })

    -- ========================================================
    -- FEATURES
    -- ========================================================
    local Farm = Load("src/features/farm.lua")({
        State = State,
        Utils = Utils,
        Scanner = Scanner,
        Planner = Planner,
        Actions = Actions,
    })

    -- ========================================================
    -- UI
    -- ========================================================
    local App = Load("src/ui/app.lua")({
        WindUI = WindUI,
        Config = Config,
        State = State,
        Utils = Utils,
        Scanner = Scanner,
        Planner = Planner,
        Farm = Farm,
    })

    environment.FruitFarm = {
        version = Config.Version,
        window = App.Window,
        stop = Farm.stop,
    }

    return {
        Config = Config,
        State = State,
        Utils = Utils,
        Scanner = Scanner,
        Planner = Planner,
        Actions = Actions,
        Farm = Farm,
        App = App,
    }
end
