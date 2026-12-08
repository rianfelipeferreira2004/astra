--[[ ============================================================
  STORAGE
  Persistência das configurações no workspace do executor.
  Arquivo: FruitFarm/settings.json

  Funciona apenas em executores que oferecem as funções
  writefile/readfile/isfile. Caso contrário, o script continua
  funcionando normalmente, mas sem salvar entre execuções.
============================================================ ]]

return function(Config)
    local Storage = {
        folder = Config.Storage.Folder,
        file = Config.Storage.SettingsFile,
        path = Config.Storage.Folder .. "/" .. Config.Storage.SettingsFile,
        available = false,
        reason = nil,
    }

    if type(writefile) == "function"
        and type(readfile) == "function"
        and type(isfile) == "function"
    then
        Storage.available = true
    else
        Storage.reason = "Seu executor não oferece writefile/readfile."
    end

    local function httpService()
        return game:GetService("HttpService")
    end

    local function ensureFolder()
        if type(makefolder) ~= "function" then
            return
        end

        if type(isfolder) == "function" then
            local ok, exists = pcall(isfolder, Storage.folder)
            if ok and exists then
                return
            end
        end

        pcall(makefolder, Storage.folder)
    end

    -- Retorna (data) em caso de sucesso, (nil, motivo) caso contrário.
    function Storage.load()
        if not Storage.available then
            return nil, Storage.reason
        end

        local okExists, exists = pcall(isfile, Storage.path)
        if not okExists then
            return nil, "Falha ao verificar " .. Storage.path
        end
        if not exists then
            return nil
        end

        local okRead, content = pcall(readfile, Storage.path)
        if not okRead or type(content) ~= "string" then
            return nil, "Falha ao ler " .. Storage.path
        end

        local okDecode, data = pcall(function()
            return httpService():JSONDecode(content)
        end)
        if not okDecode or type(data) ~= "table" then
            return nil, "Arquivo de configurações inválido."
        end

        return data
    end

    -- Retorna (true) ou (false, motivo).
    function Storage.save(data)
        if not Storage.available then
            return false, Storage.reason
        end
        if type(data) ~= "table" then
            return false, "Dados de configuração inválidos."
        end

        ensureFolder()

        local okEncode, content = pcall(function()
            return httpService():JSONEncode(data)
        end)
        if not okEncode or type(content) ~= "string" then
            return false, "Falha ao codificar as configurações."
        end

        local okWrite, err = pcall(writefile, Storage.path, content)
        if not okWrite then
            return false, "Falha ao escrever " .. Storage.path .. ": " .. tostring(err)
        end

        return true
    end

    function Storage.clear()
        if type(delfile) ~= "function" then
            return false, "Seu executor não oferece delfile."
        end

        local ok, err = pcall(delfile, Storage.path)
        if not ok then
            return false, tostring(err)
        end

        return true
    end

    return Storage
end
