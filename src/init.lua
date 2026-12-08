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
        if previous.state and type(previous.state.invalidate) == "function" then
            pcall(previous.state.invalidate, previous.state)
        end
        if type(previous.stopLogger) == "function" then
            pcall(previous.stopLogger)
        end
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
    local Storage = Load("src/core/storage.lua")(Config)
    local State = Load("src/core/state.lua")(Config)
    local Utils = Load("src/core/utils.lua")()

    -- Carrega as configurações salvas antes de montar a UI.
    local settingsLoaded = false
    local settingsError

    local savedSettings, loadError = Storage.load()
    if savedSettings then
        local ok, err = pcall(State.applySettings, State, savedSettings)
        settingsLoaded = ok
        if not ok then
            settingsError = tostring(err)
        end
    elseif loadError then
        settingsError = loadError
    end

    State.saveSettings = function(data)
        return Storage.save(data)
    end

    -- Garante que o tema salvo ainda existe nesta versão do WindUI.
    if type(WindUI.GetThemes) == "function" then
        local ok, themes = pcall(WindUI.GetThemes, WindUI)
        if ok and type(themes) == "table" and not themes[State.theme] then
            State.theme = "Dark"
        end
    end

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

    local Logger = Load("src/features/logger.lua")({
        Config = Config,
        State = State,
        Utils = Utils,
        Scanner = Scanner,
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
        Logger = Logger,
        Storage = Storage,
        settingsLoaded = settingsLoaded,
        settingsError = settingsError,
    })

    -- O webhook roda em loop próprio, mesmo com o Auto Farm desligado.
    Logger.start()

    environment.FruitFarm = {
        version = Config.Version,
        window = App.Window,
        state = State,
        stop = Farm.stop,
        stopLogger = Logger.destroy,
        save = function()
            return State:saveNow()
        end,
    }

    return {
        Config = Config,
        State = State,
        Storage = Storage,
        Utils = Utils,
        Scanner = Scanner,
        Planner = Planner,
        Actions = Actions,
        Farm = Farm,
        Logger = Logger,
        App = App,
    }
end
