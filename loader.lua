--[[ ============================================================
  FRUIT FARM - LOADER
  ------------------------------------------------------------
  Ponto de entrada do script. Este arquivo deve ser o link
  usado no executor:

    loadstring(game:HttpGet(
      "https://raw.githubusercontent.com/rianfelipeferreira2004/astra/main/loader.lua"
    ))()

  IMPORTANTE:
    Se o repositório ou a branch mudarem, atualize
    GITHUB_OWNER, GITHUB_REPO e GITHUB_BRANCH abaixo.
============================================================ ]]

local GITHUB_OWNER = "rianfelipeferreira2004"
local GITHUB_REPO  = "astra"
local GITHUB_BRANCH = "main"

-- URL oficial do WindUI (última release).
local WINDUI_URL = "https://github.com/Footagesus/WindUI/releases/latest/download/main.lua"

local VERSION = "2.2.0"
local CACHE_BUSTER = tostring(os.time())

local BASE_URL = ("https://raw.githubusercontent.com/%s/%s/%s/"):format(
    GITHUB_OWNER,
    GITHUB_REPO,
    GITHUB_BRANCH
)

local httpGet = game.HttpGet or game.HttpGetAsync
local compile = loadstring or load

local WindUI

-- ============================================================
-- HTTP / MÓDULOS
-- ============================================================
local function fetch(url)
    local lastError
    for attempt = 1, 3 do
        local ok, body = pcall(httpGet, game, url)
        if ok and type(body) == "string" and #body > 0
            and not body:match("^404:")
            and not body:find("<!DOCTYPE html>", 1, true)
        then
            return body
        end

        lastError = ok and "resposta inválida do GitHub" or tostring(body)
        task.wait(0.35 * attempt)
    end

    error(("Falha ao baixar %s (%s)"):format(url, tostring(lastError)), 0)
end

local function loadModule(relativePath)
    local url = BASE_URL .. relativePath .. "?v=" .. CACHE_BUSTER
    local source = fetch(url)

    local chunk, compileError = compile(source, "@" .. relativePath)
    if not chunk then
        error(("Erro de sintaxe em %s: %s"):format(relativePath, tostring(compileError)), 0)
    end

    local ok, result = pcall(chunk)
    if not ok then
        error(("Erro ao executar %s: %s"):format(relativePath, tostring(result)), 0)
    end

    return result
end

-- ============================================================
-- BOOTSTRAP
-- ============================================================
local function boot()
    if not httpGet then
        error("Seu executor não possui HttpGet/HttpGetAsync.", 0)
    end
    if not compile then
        error("Seu executor não possui loadstring/load.", 0)
    end

    if not game:IsLoaded() then
        game.Loaded:Wait()
    end

    print(("[FruitFarm] Carregando v%s..."):format(VERSION))

    local winduiSource = fetch(WINDUI_URL)
    local winduiChunk, winduiError = compile(winduiSource, "@WindUI")
    if not winduiChunk then
        error("Falha ao compilar o WindUI: " .. tostring(winduiError), 0)
    end

    WindUI = winduiChunk()

    local init = loadModule("src/init.lua")
    if type(init) ~= "function" then
        error("src/init.lua não retornou uma função de inicialização.", 0)
    end

    init({
        WindUI = WindUI,
        LoadModule = loadModule,
        Version = VERSION,
    })

    print(("[FruitFarm] v%s carregado com sucesso."):format(VERSION))
end

local ok, err = xpcall(boot, function(problem)
    return tostring(problem) .. "\n" .. debug.traceback()
end)

if not ok then
    warn("[FruitFarm] Falha ao iniciar:\n" .. tostring(err))

    if WindUI and WindUI.Notify then
        pcall(function()
            WindUI:Notify({
                Title = "Fruit Farm",
                Content = "Falha ao carregar. Abra o console (F9) para ver o erro.",
                Icon = "alert-triangle",
                Duration = 10,
            })
        end)
    end
end
