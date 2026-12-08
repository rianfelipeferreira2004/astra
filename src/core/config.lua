--[[ ============================================================
  CONFIG
  Valores estáticos do script. Não guarda estado de execução.
============================================================ ]]

local Config = {}

Config.Name = "Fruit Farm"
Config.Version = "2.3.0"
Config.Repository = "https://github.com/rianfelipeferreira2004/astra"

-- Logs de frutas raras no Discord.
Config.Webhook = {
    DefaultUrl = "https://discord.com/api/webhooks/1579978308609900664/N6JRobUqPvBpbGilmbvEMskeuyNRiawu9sZnXWsC0PhdnxiCfzNoMBOJFPyhlWXBPSLW",
    Username = "Astra HUB",
    ScanInterval = 2.5,
    ReportInterval = 20,
    RareMutations = {
        "Chocolate",
        "Rainbow",
        "Void",
        "Dark Matter",
        "Astral",
        "Divine",
    },
}

-- Ordem crescente de raridade.
Config.Mutations = {
    "Wet",
    "Frozen",
    "Chocolate",
    "Volcanic",
    "Toxic",
    "Electric",
    "Gold",
    "Diamond",
    "Shiny",
    "Rainbow",
    "Void",
    "Dark Matter",
    "Astral",
    "Divine",
}

-- Atributos que indicam que a árvore já foi quebrada.
Config.BrokenKeys = {
    "broken",
    "chopped",
    "destroyed",
    "depleted",
    "cut",
    "dead",
    "harvested",
}

Config.Defaults = {
    theme = "Dark",
    autoSave = true,
    webhookEnabled = true,
    webhookUrl = Config.Webhook.DefaultUrl,
    webhookInterval = 20,
    breakTimeout = 25,
    pickGiant = true,
    giantMin = 500,
    giantNoMut = true,
    resetMargin = 20,
    pickGround = true,
    leaveChocolate = false,
    noclip = true,
    axeName = "",
}

-- Pasta usada no workspace do executor para persistência.
Config.Storage = {
    Folder = "FruitFarm",
    SettingsFile = "settings.json",
}

-- Pathfinding do Roblox.
Config.PathAgent = {
    AgentRadius = 2,
    AgentHeight = 5,
    AgentCanJump = true,
}

-- Usado para comparar nomes com ou sem espaço, "_" e "-".
function Config.normalize(value)
    return (tostring(value):lower():gsub("[%s_%-]", ""))
end

-- Aceita discord.com, discordapp.com e as versões ptb/canary.
function Config.isWebhookUrl(url)
    if type(url) ~= "string" then
        return false
    end
    for _, host in ipairs({ "discord", "discordapp", "ptb%.discord", "canary%.discord" }) do
        if url:find("^https://" .. host .. "%.com/api/webhooks/%d+/[%w_%-]+") then
            return true
        end
    end
    return false
end

-- Ranking normalizado: wet = 1, divine = 14.
Config.MutationRank = {}
for index, mutation in ipairs(Config.Mutations) do
    Config.MutationRank[Config.normalize(mutation)] = index
end

return Config
