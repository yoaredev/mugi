--[=[
    MugiHub Gen 2 - Server Tools
    Base de abas + foco em Misc / troca de servidores.

    Compatibilidade:
      - Roblox executor com request/syn.request/http_request/request
      - UI: https://github.com/ftgless/MugiGen2
]=]

local MugiHub = loadstring(game:HttpGet("https://raw.githubusercontent.com/ftgless/MugiGen2/main/UI"))()
local Library = MugiHub.Library

local Players = game:GetService("Players")
local TeleportService = game:GetService("TeleportService")
local HttpService = game:GetService("HttpService")
local Stats = game:GetService("Stats")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local LocalPlayer = Players.LocalPlayer
local PlaceId = game.PlaceId

-- Declarado aqui para poder ser usado pelos emotes, criado na aba GUI.
local ActionGui

local Window = Library:CreateWindow({
    Title = "MugiHub",
    Description = "Server Tools",
    SizeUi = UDim2.fromOffset(560, 340),
    Keybind = Enum.KeyCode.RightControl,
    Icon = "hub",
    Bubble = {
        Type = "Draggable",
        Icon = "hub",
        Size = 46,
        Position = UDim2.new(0.05, 0, 0.12, 0),
    },
    Theme = "Ocean",
    Style = "Sidebar",
    ButtonStyle = "Card",
    ToggleStyle = "Switch",
})

local Teleporting = false
local RequestCooldown = false
local MaxPages = 5

local DoStab, ToggleAutoStab, DoThrowKnife, DoGrabGun
local AutoGrab, GrabBusy

local function Notify(content, kind)
    Library:SetNotification({
        Type = kind or "info",
        Content = content,
        Delay = 4,
    })
end

local function GetRequest()
    return request or http_request or (syn and syn.request) or (fluxus and fluxus.request)
end

local function GetJson(url)
    local requestFn = GetRequest()
    if requestFn then
        local ok, response = pcall(requestFn, {
            Url = url,
            Method = "GET",
            Headers = { ["Content-Type"] = "application/json" },
        })
        if not ok or not response then
            return nil, "request falhou"
        end

        local status = tonumber(response.StatusCode or response.Status or 200)
        if status < 200 or status >= 300 then
            return nil, "HTTP " .. tostring(status)
        end

        local decodedOk, decoded = pcall(HttpService.JSONDecode, HttpService, response.Body)
        if decodedOk then
            return decoded
        end
        return nil, "JSON inválido"
    end

    local ok, body = pcall(function()
        return game:HttpGet(url)
    end)
    if not ok then
        return nil, "executor sem HTTP request"
    end

    local decodedOk, decoded = pcall(HttpService.JSONDecode, HttpService, body)
    if decodedOk then
        return decoded
    end
    return nil, "JSON inválido"
end

local function GetServers()
    local servers = {}
    local cursor = ""

    for _ = 1, MaxPages do
        local url = string.format(
            "https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=2&limit=100%s",
            PlaceId,
            cursor ~= "" and ("&cursor=" .. HttpService:UrlEncode(cursor)) or ""
        )

        local page, err = GetJson(url)
        if not page then
            return nil, err
        end

        for _, server in ipairs(page.data or {}) do
            if server.id and server.id ~= game.JobId and (server.playing or 0) < (server.maxPlayers or math.huge) then
                table.insert(servers, server)
            end
        end

        cursor = page.nextPageCursor or ""
        if cursor == "" then
            break
        end
    end

    return servers
end

local function Shuffle(list)
    for i = #list, 2, -1 do
        local j = math.random(1, i)
        list[i], list[j] = list[j], list[i]
    end
    return list
end

local function GetPlayerLevel(player)
    local leaderstats = player:FindFirstChild("leaderstats")
    if not leaderstats then
        return nil
    end

    for _, child in ipairs(leaderstats:GetChildren()) do
        if string.lower(child.Name):find("level") or string.lower(child.Name) == "lvl" then
            local value = tonumber(child.Value)
            if value then
                return value
            end
        end
    end

    return nil
end

local function CurrentAverageLevel()
    local total, count = 0, 0
    for _, player in ipairs(Players:GetPlayers()) do
        local level = GetPlayerLevel(player)
        if level then
            total += level
            count += 1
        end
    end
    return count > 0 and (total / count) or nil
end

local function ChooseServer(mode, servers)
    if #servers == 0 then
        return nil
    end

    if mode == "menor" then
        table.sort(servers, function(a, b)
            return (a.playing or 0) < (b.playing or 0)
        end)
        return servers[1]
    end

    if mode == "gringo" then
        Shuffle(servers)
        table.sort(servers, function(a, b)
            return (a.playing or 0) > (b.playing or 0)
        end)
        return servers[math.random(1, math.min(#servers, 10))]
    end

    if mode == "baixo" or mode == "alto" then
        table.sort(servers, function(a, b)
            return (a.playing or 0) < (b.playing or 0)
        end)
        if mode == "alto" then
            table.sort(servers, function(a, b)
                return (a.playing or 0) > (b.playing or 0)
            end)
        end
        return servers[1]
    end

    return servers[math.random(1, #servers)]
end

local function JoinServer(mode, label)
    if Teleporting then
        Notify("Já existe um teleport em andamento.", "warning")
        return
    end
    if RequestCooldown then
        Notify("Aguarda alguns segundos antes de procurar novamente.", "warning")
        return
    end

    Teleporting = true
    RequestCooldown = true
    task.delay(3, function()
        RequestCooldown = false
    end)

    Notify("A procurar servidor: " .. label .. "...", "info")

    task.spawn(function()
        local servers, err = GetServers()
        if not servers then
            Teleporting = false
            Notify("Não foi possível obter servidores: " .. tostring(err), "error")
            return
        end

        local selected = ChooseServer(mode, servers)
        if not selected then
            Teleporting = false
            Notify("Não encontrei um servidor disponível.", "warning")
            return
        end

        Notify(string.format("A entrar em %s (%d/%d)...", label, selected.playing or 0, selected.maxPlayers or 0), "success")
        local ok, err = pcall(function()
            TeleportService:TeleportToPlaceInstance(PlaceId, selected.id, LocalPlayer)
        end)

        if not ok then
            Teleporting = false
            Notify("Falha no teleport: " .. tostring(err), "error")
        end
    end)
end

local Main = Window:AddTab({
    Name = "Main",
    Icon = "home",
    Color = "Ocean",
    Description = "Funções principais do hub.",
})
Main:AddSection("Estado"):AddLabel("MugiHub Gen 2 carregado. Usa a aba Misc para trocar de servidor.")

local Misc = Window:AddTab({
    Name = "Misc",
    Icon = "shuffle",
    Color = "Violet",
    Description = "Ferramentas de servidor, teleporte e emotes.",
})

local ServerSection = Misc:AddSection("Server Hop")
ServerSection:AddButton({
    Name = "Join em outro server",
    Icon = "shuffle",
    Hint = "servidor aleatório",
    Callback = function()
        JoinServer("outro", "servidor aleatório")
    end,
})
ServerSection:AddButton({
    Name = "Join server menor",
    Icon = "minus-circle",
    Hint = "menos jogadores",
    Callback = function()
        JoinServer("menor", "servidor menor")
    end,
})
ServerSection:AddButton({
    Name = "Join server gringo",
    Icon = "globe",
    Hint = "heurística; região não é exposta pela API",
    Callback = function()
        JoinServer("gringo", "servidor gringo")
    end,
})
ServerSection:AddButton({
    Name = "Join com nível baixo",
    Icon = "trending-down",
    Hint = "aproximação por ocupação",
    Callback = function()
        JoinServer("baixo", "nível baixo")
    end,
})
ServerSection:AddButton({
    Name = "Join com nível alto",
    Icon = "trending-up",
    Hint = "aproximação por ocupação",
    Callback = function()
        JoinServer("alto", "nível alto")
    end,
})

local InfoSection = Misc:AddSection("Limitações da API")
InfoSection:AddParagraph({
    "Nota",
    "Região e nível remoto não aparecem na API pública. Os dois botões usam heurísticas; para um filtro real, precisamos do nome do jogo e do caminho exato do leaderstats.",
})
InfoSection:AddButton({
    Name = "Ver nível médio deste server",
    Icon = "bar-chart-2",
    Callback = function()
        local average = CurrentAverageLevel()
        if average then
            Notify(string.format("Nível médio visível neste server: %.1f", average), "info")
        else
            Notify("Não encontrei leaderstats.Level/lvl neste jogo.", "warning")
        end
    end,
})

local KnifeSection = Misc:AddSection("Knife")
local StabRange = 8
local AutoStab = false

KnifeSection:AddButton({
    Name = "Stab",
    Icon = "target",
    Hint = "equipa a faca e desfere",
    Callback = function()
        DoStab()
    end,
})
KnifeSection:AddButton({
    Name = "Throw Knife",
    Icon = "navigation",
    Hint = "arremessa no alvo automático",
    Callback = function()
        DoThrowKnife(false)
    end,
})
KnifeSection:AddButton({
    Name = "Auto Stab",
    Icon = "zap",
    Hint = "alterna automático",
    Callback = function()
        ToggleAutoStab()
    end,
})
KnifeSection:AddSlider({
    Name = "Stab Range",
    Min = 3,
    Max = 20,
    Default = 8,
    Increment = 1,
    Suffix = " studs",
    Callback = function(value)
        StabRange = value
    end,
})

local SessionSection = Misc:AddSection("Sessão")
local SessionLabel = SessionSection:AddLabel("FPS: -- | Ping: --")
local RoundLabel = SessionSection:AddLabel("Mapa: -- | Vivos: --")
SessionSection:AddButton({
    Name = "Rejoin partida",
    Icon = "refresh-cw",
    Callback = function()
        TeleportService:Teleport(PlaceId, LocalPlayer)
    end,
})
SessionSection:AddButton({
    Name = "Copiar JobId",
    Icon = "copy",
    Callback = function()
        if setclipboard then
            setclipboard(tostring(game.JobId))
        end
    end,
})
SessionSection:AddButton({
    Name = "Copiar PlaceId",
    Icon = "copy",
    Callback = function()
        if setclipboard then
            setclipboard(tostring(PlaceId))
        end
    end,
})
task.spawn(function()
    local last = os.clock()
    while true do
        local now = os.clock()
        local fps = math.floor(1 / math.max(now - last, 0.001))
        last = now
        local ping = "--"
        local ok, value = pcall(function()
            return Stats.Network.ServerStatsItem["Data Ping"]:GetValueString()
        end)
        if ok and value then
            ping = tostring(value)
        end
        SessionLabel.Set("FPS: " .. tostring(fps) .. " | Ping: " .. ping)
        local mapName = "--"
        local map = workspace:FindFirstChild("Map")
        if map then
            for _, child in ipairs(map:GetChildren()) do
                if child:IsA("Model") or child:IsA("Folder") then
                    mapName = child.Name
                    break
                end
            end
        end
        local alive = 0
        for _, player in ipairs(Players:GetPlayers()) do
            local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
            if humanoid and humanoid.Health > 0 then
                alive += 1
            end
        end
        local timeText = "--"
        local roundPart = workspace:FindFirstChild("RoundTimerPart")
        local timeLeft = roundPart and roundPart:GetAttribute("Time")
        if type(timeLeft) == "number" and timeLeft >= 0 then
            timeText = string.format("%d:%02d", math.floor(timeLeft / 60), math.floor(timeLeft % 60))
        end
        RoundLabel.Set("Mapa: " .. mapName .. " | Vivos: " .. tostring(alive) .. " | Tempo: " .. timeText)
        task.wait(1)
    end
end)

----------------------------------------------------------------------
-- EMOTES
----------------------------------------------------------------------

local EMOTES_OK = {
    "zen", "zombie", "ninja", "floss", "dab", "wave", "cheer", "point", "sit",
}

local EMOTES_TEST = {
    "salute", "rage", "cry", "ghost", "yawn", "spin", "robot", "guitar",
    "hype", "shrug", "clap", "facepalm", "flex", "dance", "bow", "laugh",
    "shy", "thinking", "tpose", "karate", "backflip", "moonwalk",
}

local EmoteCooldown = false
local EmoteLoop = false
local EmoteLoopRunning = false
local EmoteLoopDelay = 1
local EmoteInput

local function EmoteNotify(text, kind)
    if Notify then
        Notify(text, kind)
    else
        print("[MugiHub]", text)
    end
end

local function GetEmoteRemote()
    local remotes = ReplicatedStorage:FindFirstChild("Remotes")
    local misc = remotes and remotes:FindFirstChild("Misc")
    return misc and misc:FindFirstChild("PlayEmote")
end

local function PlayEmote(id)
    if EmoteCooldown then
        return false
    end

    local remote = GetEmoteRemote()
    if not remote then
        EmoteNotify("Remotes.Misc.PlayEmote não encontrado.", "warning")
        return false
    end

    EmoteCooldown = true
    task.delay(0.25, function()
        EmoteCooldown = false
    end)

    if remote:IsA("RemoteEvent") then
        return (pcall(function()
            remote:FireServer(id)
        end))
    end

    return (pcall(function()
        remote:Fire(id)
    end))
end

local function OpenEmoteInput()
    if EmoteInput and EmoteInput.Parent then
        EmoteInput:Destroy()
        EmoteInput = nil
        return
    end

    local inputParent = ActionGui or LocalPlayer:WaitForChild("PlayerGui")

    local frame = Instance.new("Frame")
    frame.Name = "EmoteInput"
    frame.AnchorPoint = Vector2.new(0.5, 1)
    frame.Position = UDim2.fromScale(0.5, 0.94)
    frame.Size = UDim2.fromOffset(250, 40)
    frame.BackgroundColor3 = Color3.fromRGB(24, 28, 40)
    frame.BorderSizePixel = 0
    frame.ZIndex = 70
    frame.Parent = inputParent

    local frameCorner = Instance.new("UICorner")
    frameCorner.CornerRadius = UDim.new(0, 7)
    frameCorner.Parent = frame

    local box = Instance.new("TextBox")
    box.Size = UDim2.new(1, -76, 1, -12)
    box.Position = UDim2.fromOffset(6, 6)
    box.BackgroundColor3 = Color3.fromRGB(36, 42, 58)
    box.BorderSizePixel = 0
    box.Font = Enum.Font.Gotham
    box.PlaceholderText = "id do emote"
    box.Text = ""
    box.TextColor3 = Color3.fromRGB(235, 235, 245)
    box.TextSize = 13
    box.ZIndex = 71
    box.Parent = frame

    local boxCorner = Instance.new("UICorner")
    boxCorner.CornerRadius = UDim.new(0, 5)
    boxCorner.Parent = box

    local play = Instance.new("TextButton")
    play.Size = UDim2.fromOffset(58, 28)
    play.Position = UDim2.new(1, -64, 0.5, -14)
    play.BackgroundColor3 = Color3.fromRGB(52, 92, 70)
    play.BorderSizePixel = 0
    play.Font = Enum.Font.GothamSemibold
    play.Text = "Tocar"
    play.TextColor3 = Color3.fromRGB(230, 245, 235)
    play.TextSize = 12
    play.ZIndex = 71
    play.Parent = frame

    local playCorner = Instance.new("UICorner")
    playCorner.CornerRadius = UDim.new(0, 5)
    playCorner.Parent = play

    local function submit()
        local id = box.Text
        if id ~= "" then
            PlayEmote(id)
            box.Text = ""
        end
    end

    play.MouseButton1Click:Connect(submit)
    box.FocusLost:Connect(function(enter)
        if enter then
            submit()
        end
    end)

    EmoteInput = frame
end

local function ToggleEmoteLoop()
    EmoteLoop = not EmoteLoop
    EmoteNotify("Loop de emotes: " .. (EmoteLoop and "ON" or "OFF"), EmoteLoop and "success" or "info")

    if not EmoteLoop or EmoteLoopRunning then
        return
    end

    EmoteLoopRunning = true
    task.spawn(function()
        while EmoteLoop do
            for _, id in ipairs(EMOTES_OK) do
                if not EmoteLoop then
                    break
                end
                PlayEmote(id)
                task.wait(EmoteLoopDelay)
            end
            task.wait(EmoteLoopDelay)
        end
        EmoteLoopRunning = false
    end)
end

local EmoteSection = Misc:AddSection("Emotes")
for _, id in ipairs(EMOTES_OK) do
    local emoteId = id
    EmoteSection:AddButton({
        Name = emoteId,
        Icon = "target",
        Callback = function()
            PlayEmote(emoteId)
        end,
    })
end
EmoteSection:AddButton({
    Name = "ID personalizado",
    Icon = "copy",
    Hint = "abre o input de id",
    Callback = OpenEmoteInput,
})
EmoteSection:AddButton({
    Name = "Loop de emotes",
    Icon = "refresh-cw",
    Hint = "alterna o loop",
    Callback = ToggleEmoteLoop,
})
EmoteSection:AddSlider({
    Name = "Intervalo do loop",
    Min = 0.4,
    Max = 3,
    Default = 1,
    Increment = 0.1,
    Suffix = " s",
    Callback = function(value)
        EmoteLoopDelay = value
    end,
})

local EmoteTestSection = Misc:AddSection("Emotes não confirmados")
for _, id in ipairs(EMOTES_TEST) do
    local emoteId = id
    EmoteTestSection:AddButton({
        Name = emoteId,
        Icon = "crosshair",
        Callback = function()
            PlayEmote(emoteId)
        end,
    })
end

local EmoteFindSection = Misc:AddSection("Descoberta")
EmoteFindSection:AddButton({
    Name = "Ver emotes que possuis",
    Icon = "eye",
    Callback = function()
        local ok, profile = pcall(function()
            return require(ReplicatedStorage.Modules.ProfileData)
        end)
        if not ok or not profile then
            EmoteNotify("ProfileData indisponível.", "warning")
            return
        end

        local owned = profile.Emotes and profile.Emotes.Owned
        if type(owned) ~= "table" then
            EmoteNotify("Sem lista de emotes possuídos.", "warning")
            return
        end

        local ids = {}
        for id in pairs(owned) do
            table.insert(ids, tostring(id))
        end

        local text = #ids > 0 and table.concat(ids, ", ") or "nenhum"
        print("[MugiHub] owned:", text)
        EmoteNotify("Owned (" .. #ids .. "): " .. text, "info")
    end,
})
EmoteFindSection:AddButton({
    Name = "Dump ids da base",
    Icon = "bar-chart-2",
    Callback = function()
        local database = ReplicatedStorage:FindFirstChild("Database")
        if not database then
            EmoteNotify("Database ausente.", "warning")
            return
        end

        local seen, found = {}, {}
        local function walk(t, depth)
            if depth > 6 or type(t) ~= "table" or seen[t] then
                return
            end
            seen[t] = true
            for key, value in pairs(t) do
                if type(value) == "table" then
                    local category = value.Category or value.category or value.Type or value.type
                    if category == "Emotes" then
                        table.insert(found, tostring(value.ID or value.Id or value.id or key))
                    end
                    walk(value, depth + 1)
                end
            end
        end

        for _, object in ipairs(database:GetDescendants()) do
            if object:IsA("ModuleScript") then
                local ok, data = pcall(require, object)
                if ok then
                    walk(data, 1)
                end
            end
        end

        local text = #found > 0 and table.concat(found, ", ") or "nada"
        print("[MugiHub] ids:", text)
        EmoteNotify("Ids (" .. #found .. "): " .. text, "info")
    end,
})

----------------------------------------------------------------------
-- VISUALS (ESP)
----------------------------------------------------------------------

local Visuals = Window:AddTab({
    Name = "Visuals",
    Icon = "eye",
    Color = "Crimson",
    Description = "ESP por papel: Murderer, Sheriff e Innocent.",
})

local VisualsEnabled = false
local ShowNames = true
local ShowDistance = true
local ShowHealth = true
local ShowHighlights = true
local ShowBoxes = false
local MaxVisualDistance = 1000
local VisualObjects = {}

local RoleColorOptions = {
    ["Vermelho"] = Color3.fromRGB(255, 60, 60),
    ["Azul"] = Color3.fromRGB(70, 150, 255),
    ["Verde"] = Color3.fromRGB(90, 230, 130),
    ["Amarelo"] = Color3.fromRGB(255, 210, 60),
    ["Rosa"] = Color3.fromRGB(255, 105, 200),
    ["Ciano"] = Color3.fromRGB(70, 225, 225),
    ["Laranja"] = Color3.fromRGB(255, 150, 60),
    ["Roxo"] = Color3.fromRGB(180, 110, 255),
    ["Branco"] = Color3.fromRGB(235, 235, 235),
}

local RoleColors = {
    Murderer = RoleColorOptions["Vermelho"],
    Sheriff = RoleColorOptions["Azul"],
    Innocent = RoleColorOptions["Verde"],
    Unknown = Color3.fromRGB(220, 220, 220),
}

local RoleShow = {
    Murderer = true,
    Sheriff = true,
    Innocent = true,
}

----------------------------------------------------------------------
-- DADOS REAIS DO JOGO
-- PlayerDataChanged envia o papel verdadeiro de cada jogador (Murderer,
-- Sheriff, Innocent). Muito mais confiável que inspecionar Backpack.
----------------------------------------------------------------------

local PlayerData = {}

do
    local remotes = ReplicatedStorage:FindFirstChild("Remotes")
    local gameplay = remotes and remotes:FindFirstChild("Gameplay")
    local dataChanged = gameplay and gameplay:FindFirstChild("PlayerDataChanged")
    if dataChanged and dataChanged:IsA("RemoteEvent") then
        dataChanged.OnClientEvent:Connect(function(data)
            if type(data) == "table" then
                PlayerData = data
            end
        end)
    end
end

local function FindRoleValue(player)
    local attribute = player:GetAttribute("Role") or player:GetAttribute("role")
    if type(attribute) == "string" and attribute ~= "" then
        return attribute
    end

    for _, container in ipairs({ player, player:FindFirstChild("Data") }) do
        if container then
            for _, name in ipairs({ "Role", "role", "PlayerRole" }) do
                local value = container:FindFirstChild(name)
                if value and value:IsA("StringValue") and value.Value ~= "" then
                    return value.Value
                end
            end
        end
    end

    return nil
end

local function HasTool(player, toolName)
    local backpack = player:FindFirstChildOfClass("Backpack")
    local character = player.Character
    return (backpack and backpack:FindFirstChild(toolName) ~= nil)
        or (character and character:FindFirstChild(toolName) ~= nil)
end

local function GetMM2Role(player)
    -- 1) Papel real vindo do remote do jogo.
    local data = PlayerData[player.Name]
    if type(data) == "table" then
        local role = data.Role or data.role
        if type(role) == "string" and role ~= "" then
            local normalized = string.lower(role)
            if normalized:find("murder") then
                return "Murderer"
            elseif normalized:find("sheriff") or normalized:find("hero") then
                return "Sheriff"
            elseif normalized:find("innocent") then
                return "Innocent"
            end
        end
    end

    -- 2) Atributos/values locais.
    local explicitRole = FindRoleValue(player)
    if explicitRole then
        local normalized = string.lower(explicitRole)
        if normalized:find("murder") then
            return "Murderer"
        elseif normalized:find("sheriff") then
            return "Sheriff"
        elseif normalized:find("innocent") or normalized:find("hero") then
            return "Innocent"
        end
    end

    if HasTool(player, "Knife") then
        return "Murderer"
    end

    if HasTool(player, "Gun") then
        return "Sheriff"
    end

    return "Innocent"
end

local function GetVisualParent()
    local ok, coreGui = pcall(function()
        return game:GetService("CoreGui")
    end)
    if ok and coreGui then
        return coreGui
    end
    return LocalPlayer:WaitForChild("PlayerGui")
end

local VisualFolder = Instance.new("Folder")
VisualFolder.Name = "MugiHubMM2Visuals"
VisualFolder.Parent = GetVisualParent()

local RainbowOnWin = false
local WinDetected = false
local RainbowHighlight
local RainbowRunService = game:GetService("RunService")

local function SetRainbowHighlight(enabled)
    if not enabled then
        if RainbowHighlight then
            RainbowHighlight:Destroy()
            RainbowHighlight = nil
        end
        return
    end

    local character = LocalPlayer.Character
    if not character then
        return
    end

    if not RainbowHighlight then
        RainbowHighlight = Instance.new("Highlight")
        RainbowHighlight.Name = "RainbowWinHighlight"
        RainbowHighlight.Adornee = character
        RainbowHighlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
        RainbowHighlight.FillTransparency = 0.55
        RainbowHighlight.OutlineTransparency = 0
        RainbowHighlight.Parent = VisualFolder
    else
        RainbowHighlight.Adornee = character
    end
end

RainbowRunService.RenderStepped:Connect(function()
    if RainbowOnWin and WinDetected then
        SetRainbowHighlight(true)
        if RainbowHighlight then
            local hue = (os.clock() % 5) / 5
            RainbowHighlight.FillColor = Color3.fromHSV(hue, 1, 1)
            RainbowHighlight.OutlineColor = Color3.fromHSV((hue + 0.18) % 1, 1, 1)
        end
    end
end)

LocalPlayer.CharacterAdded:Connect(function()
    if RainbowOnWin and WinDetected then
        task.wait(0.5)
        SetRainbowHighlight(true)
    end
end)

local function TextLooksLikeWin(text)
    text = string.lower(tostring(text or ""))
    return text:find("victory")
        or text:find("you win")
        or text:find("you won")
        or text:find("innocents win")
        or text:find("murderer wins")
        or text:find("sheriff wins")
        or text:find("winner")
end

task.spawn(function()
    while true do
        if RainbowOnWin and not WinDetected then
            local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
            if playerGui then
                for _, object in ipairs(playerGui:GetDescendants()) do
                    if (object:IsA("TextLabel") or object:IsA("TextButton"))
                        and TextLooksLikeWin(object.Text)
                    then
                        WinDetected = true
                        break
                    end
                end
            end
        end
        task.wait(0.5)
    end
end)

local function DestroyVisual(player)
    local objects = VisualObjects[player]
    if objects then
        for _, object in pairs(objects) do
            if object and object.Destroy then
                object:Destroy()
            end
        end
        VisualObjects[player] = nil
    end
end

local function CreateVisual(player)
    if player == LocalPlayer or not player.Character then
        return nil
    end

    local character = player.Character
    local head = character:FindFirstChild("Head")
    local root = character:FindFirstChild("HumanoidRootPart")
    if not head or not root then
        return nil
    end

    local highlight = Instance.new("Highlight")
    highlight.Name = "RoleHighlight"
    highlight.Adornee = character
    highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
    highlight.FillTransparency = 0.72
    highlight.OutlineTransparency = 0
    highlight.Parent = VisualFolder

    local box = Instance.new("SelectionBox")
    box.Name = "RoleBox"
    box.Adornee = character
    box.LineThickness = 0.035
    box.SurfaceTransparency = 1
    box.Parent = VisualFolder

    local billboard = Instance.new("BillboardGui")
    billboard.Name = "RoleTag"
    billboard.Adornee = head
    billboard.AlwaysOnTop = true
    billboard.MaxDistance = 1500
    billboard.Size = UDim2.fromOffset(210, 56)
    billboard.StudsOffset = Vector3.new(0, 3.2, 0)
    billboard.Parent = VisualFolder

    local label = Instance.new("TextLabel")
    label.Name = "Info"
    label.BackgroundTransparency = 1
    label.Size = UDim2.fromScale(1, 1)
    label.Font = Enum.Font.GothamBold
    label.TextScaled = false
    label.TextSize = 13
    label.TextStrokeTransparency = 0.25
    label.TextWrapped = true
    label.Parent = billboard

    local objects = {
        Highlight = highlight,
        Box = box,
        Billboard = billboard,
        Label = label,
    }
    VisualObjects[player] = objects
    return objects
end

local function UpdateVisual(player)
    if not VisualsEnabled or player == LocalPlayer then
        return
    end

    local character = player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not character or not humanoid or not root or humanoid.Health <= 0 then
        DestroyVisual(player)
        return
    end

    local localRoot = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
    local distance = localRoot and (localRoot.Position - root.Position).Magnitude or 0
    if distance > MaxVisualDistance then
        DestroyVisual(player)
        return
    end

    local role = GetMM2Role(player)
    if not RoleShow[role] then
        DestroyVisual(player)
        return
    end

    local objects = VisualObjects[player] or CreateVisual(player)
    if not objects then
        return
    end

    local color = RoleColors[role] or RoleColors.Unknown
    local parts = {}

    if ShowNames then
        table.insert(parts, player.DisplayName .. " [" .. role .. "]")
    end

    if ShowDistance and localRoot then
        table.insert(parts, tostring(math.floor(distance)) .. " studs")
    end

    if ShowHealth then
        table.insert(parts, "HP " .. math.floor(humanoid.Health) .. "/" .. math.floor(humanoid.MaxHealth))
    end

    objects.Label.Text = table.concat(parts, "\n")
    objects.Label.TextColor3 = color
    objects.Label.Visible = ShowNames or ShowDistance or ShowHealth
    objects.Billboard.Enabled = objects.Label.Visible
    objects.Highlight.Enabled = ShowHighlights
    objects.Highlight.FillColor = color
    objects.Highlight.OutlineColor = color
    objects.Box.Visible = ShowBoxes
    objects.Box.Color3 = color
end

local function ClearVisuals()
    for player in pairs(VisualObjects) do
        DestroyVisual(player)
    end
end

local function SetVisualsEnabled(enabled)
    VisualsEnabled = enabled
    if not enabled then
        ClearVisuals()
        return
    end
    for _, player in ipairs(Players:GetPlayers()) do
        UpdateVisual(player)
    end
end

task.spawn(function()
    while true do
        if VisualsEnabled then
            for _, player in ipairs(Players:GetPlayers()) do
                UpdateVisual(player)
            end
        end
        task.wait(0.25)
    end
end)

Players.PlayerRemoving:Connect(function(player)
    DestroyVisual(player)
end)

----------------------------------------------------------------------
-- CONTROLES DA ABA VISUALS
-- (a aba era criada mas nenhuma seção era adicionada — por isso vinha
-- vazia/bugada)
----------------------------------------------------------------------

local EspSection = Visuals:AddSection("ESP por papel")
EspSection:AddToggle({
    Name = "ESP ativado",
    Default = false,
    Callback = function(value)
        SetVisualsEnabled(value)
    end,
})
EspSection:AddToggle({
    Name = "Mostrar nomes",
    Default = true,
    Callback = function(value)
        ShowNames = value
    end,
})
EspSection:AddToggle({
    Name = "Mostrar distância",
    Default = true,
    Callback = function(value)
        ShowDistance = value
    end,
})
EspSection:AddToggle({
    Name = "Mostrar vida",
    Default = true,
    Callback = function(value)
        ShowHealth = value
    end,
})
EspSection:AddToggle({
    Name = "Highlight no corpo",
    Default = true,
    Callback = function(value)
        ShowHighlights = value
    end,
})
EspSection:AddToggle({
    Name = "Caixa (box)",
    Default = false,
    Callback = function(value)
        ShowBoxes = value
    end,
})
EspSection:AddSlider({
    Name = "Distância máxima do ESP",
    Min = 100,
    Max = 3000,
    Default = 1000,
    Increment = 50,
    Suffix = " studs",
    Callback = function(value)
        MaxVisualDistance = value
    end,
})

local RoleFilterSection = Visuals:AddSection("Papéis visíveis")
RoleFilterSection:AddToggle({
    Name = "Mostrar Murderer",
    Default = true,
    Callback = function(value)
        RoleShow.Murderer = value
    end,
})
RoleFilterSection:AddToggle({
    Name = "Mostrar Sheriff",
    Default = true,
    Callback = function(value)
        RoleShow.Sheriff = value
    end,
})
RoleFilterSection:AddToggle({
    Name = "Mostrar Innocent",
    Default = true,
    Callback = function(value)
        RoleShow.Innocent = value
    end,
})

local RoleColorSection = Visuals:AddSection("Cores por papel")
local colorNames = {}
for colorName in pairs(RoleColorOptions) do
    table.insert(colorNames, colorName)
end
table.sort(colorNames)
for _, roleName in ipairs({ "Murderer", "Sheriff", "Innocent" }) do
    RoleColorSection:AddDropdown({
        Name = "Cor do " .. roleName,
        Options = colorNames,
        Default = (roleName == "Murderer" and "Vermelho")
            or (roleName == "Sheriff" and "Azul")
            or "Verde",
        Callback = function(value)
            local chosen = type(value) == "table" and value[1] or value
            local color = RoleColorOptions[chosen]
            if color then
                RoleColors[roleName] = color
            end
        end,
    })
end

local WeaponEspSection = Visuals:AddSection("Revolver no chão (GunDrop)")
WeaponEspSection:AddToggle({
    Name = "ESP do revolver",
    Default = false,
    Callback = function(value)
        WeaponESPEnabled = value
        if not value then
            -- limpa sem depender de funções declaradas mais abaixo
            for _, objects in pairs(WeaponESPObjects) do
                for _, object in pairs(objects) do
                    if object and object.Destroy then
                        object:Destroy()
                    end
                end
            end
            table.clear(WeaponESPObjects)
        end
    end,
})
WeaponEspSection:AddSlider({
    Name = "Distância máxima do revolver",
    Min = 100,
    Max = 2000,
    Default = 800,
    Increment = 50,
    Suffix = " studs",
    Callback = function(value)
        MaxWeaponDistance = value
    end,
})

local WinSection = Visuals:AddSection("Vitória")
WinSection:AddToggle({
    Name = "Rainbow ao vencer",
    Default = false,
    Callback = function(value)
        RainbowOnWin = value
        if not value then
            SetRainbowHighlight(false)
        end
    end,
})

----------------------------------------------------------------------
-- ESP DO REVOLVER LARGADO (GunDrop)
-- O revolver largado é um Model "GunDrop" dentro do mapa, com Handle.
----------------------------------------------------------------------

local WeaponESPEnabled = false
local WeaponESPObjects = {}
local MaxWeaponDistance = 800

local function GetMap()
    for _, obj in ipairs(workspace:GetChildren()) do
        if obj:FindFirstChild("CoinContainer") and obj:FindFirstChild("Spawns") then
            return obj
        end
    end
    return nil
end

local function FindGunDrop()
    local map = GetMap()
    if not map then
        return nil
    end
    return map:FindFirstChild("GunDrop")
end

local function GunDropTouchPart(gunDrop)
    return gunDrop:FindFirstChild("Handle")
        or gunDrop:FindFirstChildWhichIsA("BasePart", true)
        or gunDrop
end

local function GunDropPosition(gunDrop)
    local part = gunDrop:FindFirstChildWhichIsA("BasePart", true)
    if part then
        return part.Position
    end
    local ok, pivot = pcall(function()
        return gunDrop:GetPivot().Position
    end)
    if ok then
        return pivot
    end
    return nil
end

local function DestroyWeaponESP(gunDrop)
    local objects = WeaponESPObjects[gunDrop]
    if objects then
        for _, object in pairs(objects) do
            if object and object.Destroy then
                object:Destroy()
            end
        end
        WeaponESPObjects[gunDrop] = nil
    end
end

local function ClearWeaponESP()
    for gunDrop in pairs(WeaponESPObjects) do
        DestroyWeaponESP(gunDrop)
    end
end

local function AddWeaponESP(gunDrop, distance)
    local color = Color3.fromRGB(255, 240, 40)
    local touchPart = GunDropTouchPart(gunDrop)
    local objects = WeaponESPObjects[gunDrop]

    if not objects then
        local highlight = Instance.new("Highlight")
        highlight.Adornee = gunDrop
        highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
        highlight.FillColor = color
        highlight.OutlineColor = color
        highlight.FillTransparency = 0.4
        highlight.Parent = VisualFolder

        local billboard = Instance.new("BillboardGui")
        billboard.Adornee = touchPart
        billboard.AlwaysOnTop = true
        billboard.Size = UDim2.fromOffset(180, 40)
        billboard.StudsOffset = Vector3.new(0, 2, 0)
        billboard.Parent = VisualFolder

        local label = Instance.new("TextLabel")
        label.BackgroundTransparency = 1
        label.Size = UDim2.fromScale(1, 1)
        label.Font = Enum.Font.GothamBold
        label.TextSize = 13
        label.TextColor3 = color
        label.TextStrokeTransparency = 0.3
        label.Parent = billboard

        objects = { Highlight = highlight, Billboard = billboard, Label = label }
        WeaponESPObjects[gunDrop] = objects
    end

    objects.Billboard.Adornee = touchPart
    objects.Label.Text = distance and string.format("REVOLVER [%d studs]", math.floor(distance)) or "REVOLVER"
end

local function UpdateWeaponESP()
    if not WeaponESPEnabled then
        if next(WeaponESPObjects) then
            ClearWeaponESP()
        end
        return
    end

    local character = LocalPlayer.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    local gunDrop = FindGunDrop()

    if not gunDrop then
        ClearWeaponESP()
        return
    end

    for oldGunDrop in pairs(WeaponESPObjects) do
        if oldGunDrop ~= gunDrop then
            DestroyWeaponESP(oldGunDrop)
        end
    end

    local position = GunDropPosition(gunDrop)
    local distance
    if position and root then
        distance = (position - root.Position).Magnitude
        if distance > MaxWeaponDistance then
            DestroyWeaponESP(gunDrop)
            return
        end
    end

    AddWeaponESP(gunDrop, distance)
end

task.spawn(function()
    while true do
        if WeaponESPEnabled then
            pcall(UpdateWeaponESP)
            task.wait(0.3)
        else
            task.wait(0.5)
        end
    end
end)

----------------------------------------------------------------------
-- AVISO / AUTO GRAB DO GUN DROP
----------------------------------------------------------------------

workspace.DescendantAdded:Connect(function(object)
    if object.Name ~= "GunDrop" then
        return
    end

    Notify("Revolver dropado no chão!", "warning")

    if WeaponESPEnabled then
        task.defer(function()
            pcall(UpdateWeaponESP)
        end)
    end

    if AutoGrab then
        task.spawn(function()
            task.wait(1)
            if DoGrabGun then
                DoGrabGun(true)
            end
        end)
    end
end)

workspace.DescendantRemoving:Connect(function(object)
    if object.Name ~= "GunDrop" then
        return
    end
    DestroyWeaponESP(object)
end)

----------------------------------------------------------------------
-- MOVEMENT
----------------------------------------------------------------------

local Movement = Window:AddTab({
    Name = "Movement",
    Icon = "move",
    Color = "Emerald",
    Description = "Velocidade, salto e mobilidade.",
})

local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local MovementEnabled = false
local InfiniteJump = false
local Noclip = false
local WalkSpeed = 16
local JumpPower = 50
local DefaultWalkSpeed = 16
local DefaultJumpPower = 50

local function GetHumanoid()
    local character = LocalPlayer.Character
    return character and character:FindFirstChildOfClass("Humanoid")
end

local function ApplyMovement()
    local humanoid = GetHumanoid()
    if not humanoid then
        return
    end

    if MovementEnabled then
        humanoid.WalkSpeed = WalkSpeed
        humanoid.UseJumpPower = true
        humanoid.JumpPower = JumpPower
    else
        humanoid.WalkSpeed = DefaultWalkSpeed
        humanoid.UseJumpPower = true
        humanoid.JumpPower = DefaultJumpPower
    end
end

local function RestoreCollision()
    local character = LocalPlayer.Character
    if not character then
        return
    end
    for _, part in ipairs(character:GetDescendants()) do
        if part:IsA("BasePart") then
            part.CanCollide = true
        end
    end
end

RunService.Heartbeat:Connect(function()
    if MovementEnabled then
        ApplyMovement()
    end
    if Noclip and LocalPlayer.Character then
        for _, part in ipairs(LocalPlayer.Character:GetDescendants()) do
            if part:IsA("BasePart") then
                part.CanCollide = false
            end
        end
    end
end)

UserInputService.JumpRequest:Connect(function()
    if InfiniteJump and MovementEnabled then
        local humanoid = GetHumanoid()
        if humanoid then
            humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
        end
    end
end)

LocalPlayer.CharacterAdded:Connect(function(character)
    character:WaitForChild("Humanoid", 5)
    task.wait(0.2)
    ApplyMovement()
end)

local MovementSection = Movement:AddSection("Movement")
MovementSection:AddToggle({
    Name = "Movement ativado",
    Default = false,
    Callback = function(value)
        MovementEnabled = value
        if not value then
            Noclip = false
            RestoreCollision()
        end
        ApplyMovement()
    end,
})
MovementSection:AddSlider({
    Name = "WalkSpeed",
    Min = 16,
    Max = 100,
    Default = 16,
    Increment = 1,
    Suffix = "",
    Callback = function(value)
        WalkSpeed = value
        ApplyMovement()
    end,
})
MovementSection:AddSlider({
    Name = "JumpPower",
    Min = 50,
    Max = 150,
    Default = 50,
    Increment = 1,
    Suffix = "",
    Callback = function(value)
        JumpPower = value
        ApplyMovement()
    end,
})
MovementSection:AddToggle({
    Name = "Infinite Jump",
    Default = false,
    Callback = function(value)
        InfiniteJump = value
    end,
})
MovementSection:AddToggle({
    Name = "Noclip",
    Default = false,
    Callback = function(value)
        Noclip = value and MovementEnabled
        if not Noclip then
            RestoreCollision()
        end
    end,
})
MovementSection:AddButton({
    Name = "Restaurar movimento",
    Icon = "rotate-ccw",
    Callback = function()
        MovementEnabled = false
        InfiniteJump = false
        Noclip = false
        WalkSpeed = DefaultWalkSpeed
        JumpPower = DefaultJumpPower
        RestoreCollision()
        ApplyMovement()
        Notify("Velocidade, salto e colisão restaurados.", "success")
    end,
})

----------------------------------------------------------------------
-- COMBAT
----------------------------------------------------------------------

local Combat = Window:AddTab({
    Name = "Combat",
    Icon = "crosshair",
    Color = "Crimson",
    Description = "Targeting, mira visual e ações de combate.",
})

local CombatState = {
    TargetMode = "Murderer",
    Priority = "Mais próximo",
    FovRadius = 220,
    Range = 300,
    IgnoreFriends = true,
    IgnoreDead = true,
}
local IgnoreWalls = false
local SilentAim = false
local ShootOnHit = false
local AimHeight = 1.5
local GrabSilent = true
local FOVCircleEnabled = false
local CrosshairEnabled = false
local FOVCircle
local CrosshairFrame

AutoGrab = false
GrabBusy = false
local AutoShot = false
local AutoThrow = false
local TargetLock = false
local TargetHighlightEnabled = false
local TargetHighlight
local CurrentTarget

local ThrowMode = "Mais próximo"
local ThrowRange = 120
local ThrowDisguise = 0.15
local ThrowBusy = false

local RoleWeight = {
    Murderer = 3,
    Sheriff = 2,
    Innocent = 0,
}

local function GetLocalTool(name)
    local character = LocalPlayer.Character
    local backpack = LocalPlayer:FindFirstChildOfClass("Backpack")
    return (character and character:FindFirstChild(name)) or (backpack and backpack:FindFirstChild(name))
end

local function GetRoot()
    local character = LocalPlayer.Character
    return character and character:FindFirstChild("HumanoidRootPart")
end

local function Equip(name)
    local character = LocalPlayer.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    if not humanoid then
        return nil
    end

    local tool = GetLocalTool(name)
    if not tool then
        return nil
    end

    if tool.Parent ~= character then
        pcall(function()
            humanoid:EquipTool(tool)
        end)
        task.wait(0.08)
    end

    return tool
end

-- Ponto de mira no corpo: base do HumanoidRootPart + offset fixo.
local function AimPosition(player)
    local character = player and player.Character
    if not character then
        return nil
    end

    local root = character:FindFirstChild("HumanoidRootPart")
    if root then
        return root.Position + Vector3.new(0, AimHeight, 0)
    end

    local ok, pivot = pcall(function()
        return character:GetPivot()
    end)
    if ok then
        return pivot.Position + Vector3.new(0, AimHeight, 0)
    end

    return nil
end

-- Mira a câmera no corpo do alvo. O tiro do MM2 sai da câmera,
-- então isso funciona igual no mobile e no PC.
local function AimAt(player)
    local camera = workspace.CurrentCamera
    local position = AimPosition(player)
    if not camera or not position then
        return false
    end

    camera.CFrame = CFrame.lookAt(camera.CFrame.Position, position)
    return true
end

local function PixelDistanceTo(position)
    local camera = workspace.CurrentCamera
    if not camera then
        return math.huge
    end

    local ok, point = pcall(function()
        return camera:WorldToViewportPoint(position)
    end)
    if not ok or not point or point.Z <= 0 then
        return math.huge
    end

    local viewport = camera.ViewportSize
    local center = Vector2.new(viewport.X / 2, viewport.Y / 2)
    return (Vector2.new(point.X, point.Y) - center).Magnitude
end

local WallParams = RaycastParams.new()
pcall(function()
    WallParams.FilterType = Enum.RaycastFilterType.Exclude
end)
WallParams.IgnoreWater = true

local function WallCheck(targetCharacter)
    -- Exclui só o próprio personagem do raycast (padrão do jogo).
    -- Se o primeiro hit pertencer ao alvo, a linha de visão está livre;
    -- se for mapa/qualquer outra coisa, está bloqueada.
    local character = LocalPlayer.Character
    local targetRoot = targetCharacter and targetCharacter:FindFirstChild("HumanoidRootPart")
    if not character or not targetRoot then
        return true
    end

    WallParams.FilterDescendantsInstances = { character }

    local origin = character:FindFirstChild("HumanoidRootPart")
    local from = origin and origin.Position or (targetRoot.Position + Vector3.new(0, 50, 0))
    local result = workspace:Raycast(from, targetRoot.Position - from, WallParams)
    if not result then
        return true
    end
    return result.Instance:IsDescendantOf(targetCharacter)
end

local function IsFriend(player)
    if not CombatState.IgnoreFriends then
        return false
    end
    local ok, isFriend = pcall(function()
        return LocalPlayer:IsFriendsWith(player.UserId)
    end)
    return ok and isFriend
end

local function FindTarget(ignoreFov, ignoreWalls)
    local myRoot = GetRoot()
    if not myRoot or not workspace.CurrentCamera then
        return nil
    end

    local best, bestScore = nil, math.huge

    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= LocalPlayer then
            local character = player.Character
            local humanoid = character and character:FindFirstChildOfClass("Humanoid")
            local root = character and character:FindFirstChild("HumanoidRootPart")

            if character and humanoid and root and (not CombatState.IgnoreDead or humanoid.Health > 0) then
                local role = GetMM2Role(player)
                local mode = CombatState.TargetMode

                if mode == "Qualquer jogador" or role == mode then
                    local distance = (root.Position - myRoot.Position).Magnitude
                    local inFov = ignoreFov or PixelDistanceTo(root.Position) <= CombatState.FovRadius

                    if distance <= CombatState.Range and inFov and not IsFriend(player) then
                        if ignoreWalls or IgnoreWalls or WallCheck(character) then
                            local score
                            if CombatState.Priority == "Menor vida" then
                                score = humanoid.Health + (distance / 1000)
                            elseif CombatState.Priority == "Papel mais perigoso" then
                                score = ((10 - (RoleWeight[role] or 0) * 3) * 100) + distance
                            else
                                score = distance
                            end

                            if score < bestScore then
                                best, bestScore = player, score
                            end
                        end
                    end
                end
            end
        end
    end

    return best
end

-- Alvo só por distância, sem prioridade, usado pelo throw automático.
local function FindThrowTarget(farthest)
    local myRoot = GetRoot()
    if not myRoot then
        return nil
    end

    local best, bestDistance = nil, farthest and -1 or math.huge

    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= LocalPlayer then
            local character = player.Character
            local humanoid = character and character:FindFirstChildOfClass("Humanoid")
            local root = character and character:FindFirstChild("HumanoidRootPart")

            if character and humanoid and root and humanoid.Health > 0 and not IsFriend(player) then
                local role = GetMM2Role(player)
                local mode = CombatState.TargetMode
                if mode == "Qualquer jogador" or role == mode then
                    local distance = (root.Position - myRoot.Position).Magnitude
                    if distance <= ThrowRange then
                        if farthest then
                            if distance > bestDistance then
                                best, bestDistance = player, distance
                            end
                        else
                            if distance < bestDistance then
                                best, bestDistance = player, distance
                            end
                        end
                    end
                end
            end
        end
    end

    return best
end

-- Cache dos botões da GUI: evita varrer a PlayerGui inteira a cada clique.
local ButtonCache = {}

local function FindGuiButton(keyword)
    local cached = ButtonCache[keyword]
    if cached and cached.button and cached.button.Parent and cached.button.Visible
        and (os.clock() - cached.at) < 2
    then
        return cached.button
    end

    local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if not playerGui then
        return nil
    end

    keyword = string.lower(keyword)
    local found
    for _, object in ipairs(playerGui:GetDescendants()) do
        if (object:IsA("TextButton") or object:IsA("ImageButton")) and object.Visible then
            local name = string.lower(object.Name)
            local text = object:IsA("TextButton") and string.lower(object.Text) or ""
            if name:find(keyword) or text:find(keyword) then
                found = object
                break
            end
        end
    end

    ButtonCache[keyword] = { button = found, at = os.clock() }
    return found
end

local function ClickButton(button)
    if type(firesignal) == "function" then
        firesignal(button.MouseButton1Click)
        return true
    end

    local vim = game:GetService("VirtualInputManager")
    local center = button.AbsolutePosition + (button.AbsoluteSize / 2)
    vim:SendMouseButtonEvent(center.X, center.Y, 0, true, game, 0)
    task.wait(0.03)
    vim:SendMouseButtonEvent(center.X, center.Y, 0, false, game, 0)
    return true
end

local function StabOnce(knife)
    -- 1) Remote Stab do MM2 (algumas versões usam "Slash", outras sem args)
    local stabRemote = knife:FindFirstChild("Stab")
    if stabRemote and stabRemote:IsA("RemoteEvent") then
        local ok = pcall(function()
            stabRemote:FireServer("Slash")
        end)
        if ok then
            return
        end
        ok = pcall(function()
            stabRemote:FireServer()
        end)
        if ok then
            return
        end
    end
    -- 2) Fallback: ativa a faca normalmente (clique = facada no MM2)
    pcall(function()
        knife:Activate()
    end)
end

DoStab = function()
    local knife = Equip("Knife")
    if not knife then
        Notify("Faca não encontrada (precisas ser Murderer).", "warning")
        return
    end
    StabOnce(knife)
end

local function IsReloading(gun)
    local flag = gun:FindFirstChild("Reloading") or gun:FindFirstChild("IsReloading")
    if flag and flag:IsA("BoolValue") then
        return flag.Value
    end
    return gun:GetAttribute("Reloading") == true
end

local function HasAmmo(gun)
    local ammo = gun:FindFirstChild("Ammo")
    if ammo and ammo:IsA("ValueBase") then
        local value = tonumber(ammo.Value)
        return value == nil or value > 0
    end
    return true
end

local function CanShoot(gun)
    return gun
        and gun.Parent == LocalPlayer.Character
        and not IsReloading(gun)
        and HasAmmo(gun)
end

-- Predição de posição: compensa velocidade, direção de movimento e ping.
-- Baseado no getPredictedPosition do YARHM, com compensação extra de ping.
local ShootOffset = 2.8
local OffsetToPingMult = 1

local function GetPredictedPosition(target)
    local character = target and target.Character
    if not character then
        return nil
    end

    local torso = character:FindFirstChild("UpperTorso") or character:FindFirstChild("HumanoidRootPart")
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    if not torso or not humanoid then
        return nil
    end

    local ping = LocalPlayer:GetNetworkPing()
    local velocity = torso.AssemblyLinearVelocity
    local moveDir = humanoid.MoveDirection

    local predicted = torso.Position
        + (velocity * Vector3.new(0.75, 0.5, 0.75)) * (ShootOffset / 15)
        + moveDir * ShootOffset
        + Vector3.new(0, AimHeight, 0)

    -- O servidor valida o tiro no passado; adianta pela latência.
    predicted = predicted * ((((ping * 1000) * ((OffsetToPingMult - 1) * 0.01)) + 1))
    predicted += velocity * ping

    return predicted
end

local function GetShootOrigin()
    local character = LocalPlayer.Character
    local hand = character and character:FindFirstChild("RightHand")
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if hand then
        return hand.Position
    end
    return root and root.Position or nil
end

-- Dispara no alvo via RemoteEvent Shoot do Gun (CFrame origem, CFrame alvo).
-- Não trava a câmera, não depende de RenderStepped e funciona igual no
-- mobile. Se o remote não existir, cai no método antigo de mira de câmera.
local function ShootAt(target)
    local gun = Equip("Gun")
    if not gun or not CanShoot(gun) then
        return false
    end

    local originPos = GetShootOrigin()
    local predicted = GetPredictedPosition(target)
    if not originPos or not predicted then
        return false
    end

    local shootRemote = gun:FindFirstChild("Shoot")
    if shootRemote and shootRemote:IsA("RemoteEvent") then
        pcall(function()
            shootRemote:FireServer(CFrame.new(originPos), CFrame.new(predicted))
        end)
        return true
    end

    -- Fallback: mira a câmera no corpo e ativa a arma.
    if not AimAt(target) then
        return false
    end
    RunService.RenderStepped:Wait()
    AimAt(target)
    pcall(function()
        gun:Activate()
    end)
    return true
end

local function DoShot()
    local gun = GetLocalTool("Gun")
    if not gun then
        Notify("Arma não encontrada (precisas ser Sheriff).", "warning")
        return
    end
    if gun.Parent ~= LocalPlayer.Character then
        Equip("Gun")
    end

    local target = FindTarget()
    if not target then
        Notify("Nenhum murderer no FOV.", "info")
        return
    end

    ShootAt(target)
end

local function DoWallbang()
    local gun = GetLocalTool("Gun")
    if not gun then
        Notify("Arma não encontrada (precisas ser Sheriff).", "warning")
        return
    end
    if gun.Parent ~= LocalPlayer.Character then
        Equip("Gun")
    end

    local target = FindTarget(false, true)
    if not target then
        Notify("Nenhum alvo para wallbang.", "info")
        return
    end

    ShootAt(target)
end

-- Throw Knife via RemoteEvent KnifeThrown (CFrame origem, CFrame alvo).
-- Equipa a faca primeiro: a animação de equipar é o disfarce. O delay de
-- disfarce controla quanto da animação aparece antes do arremesso.
-- Se o remote não existir, cai no clique no botão da GUI.
DoThrowKnife = function(silent)
    if ThrowBusy then
        return
    end

    local knife = GetLocalTool("Knife")
    if not knife then
        if not silent then
            Notify("Faca não encontrada (precisas ser Murderer).", "warning")
        end
        return
    end

    ThrowBusy = true
    task.spawn(function()
        if knife.Parent ~= LocalPlayer.Character then
            Equip("Knife")
            local waited = 0
            while knife.Parent ~= LocalPlayer.Character and waited < 0.4 do
                task.wait(0.03)
                waited += 0.03
            end
        end

        local target = FindThrowTarget(ThrowMode == "Mais longe")

        local events = knife:FindFirstChild("Events")
        local throwRemote = events and events:FindFirstChild("KnifeThrown")
        if not throwRemote then
            -- Fallback: procura o botão de throw na GUI e clica.
            local button = FindGuiButton("throw")
            if not button then
                if not silent then
                    Notify("Botão de arremesso não encontrado.", "warning")
                end
                ThrowBusy = false
                return
            end
            if target then
                AimAt(target)
            end
            task.wait(math.max(ThrowDisguise, 0.02))
            ClickButton(button)
            task.wait(0.1)
            ThrowBusy = false
            return
        end

        local originPos = GetShootOrigin()
        if not originPos then
            ThrowBusy = false
            return
        end

        local targetPos
        if target then
            targetPos = GetPredictedPosition(target)
        else
            local camera = workspace.CurrentCamera
            if camera then
                targetPos = camera.CFrame.Position + camera.CFrame.LookVector * 50
            end
        end

        -- Deixa a animação de equipar aparecer antes do arremesso.
        task.wait(math.max(ThrowDisguise, 0.02))

        pcall(function()
            throwRemote:FireServer(CFrame.new(originPos), CFrame.new(targetPos or originPos))
        end)
        task.wait(0.1)
        ThrowBusy = false
    end)
end

local function DoInvisible()
    local button = FindGuiButton("invisib")
    if not button then
        Notify("Botão de invisibilidade não encontrado (só Murderer).", "warning")
        return
    end
    ClickButton(button)
end

----------------------------------------------------------------------
-- GRAB DO REVOLVER
-- GunDrop é um Model no mapa. Toque resolve sem sair do lugar;
-- o MoveTo é só fallback e o pivot é sempre restaurado.
----------------------------------------------------------------------

DoGrabGun = function(silent)
    if GrabBusy then
        return false
    end

    if GetLocalTool("Gun") then
        if not silent then
            Notify("Já tens o revolver.", "info")
        end
        return false
    end

    local gunDrop = FindGunDrop()
    if not gunDrop then
        if not silent then
            Notify("Revolver não está no chão.", "warning")
        end
        return false
    end

    local character = LocalPlayer.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    if not root or not humanoid then
        return false
    end

    GrabBusy = true
    local previousPivot = character:GetPivot()
    local backpack = LocalPlayer:FindFirstChildOfClass("Backpack")
    local got = false

    -- 1) Toque: arma vem até você, sem sair do lugar.
    local touchPart = GunDropTouchPart(gunDrop)
    if firetouchinterest and touchPart then
        pcall(function()
            if gunDrop:IsA("Model") and gunDrop.PrimaryPart then
                gunDrop:PivotTo(root.CFrame)
            elseif gunDrop:IsA("BasePart") then
                gunDrop.CFrame = root.CFrame
            end
        end)
        task.wait(0.12)

        pcall(function()
            firetouchinterest(root, touchPart, 0)
            task.wait(0.05)
            firetouchinterest(root, touchPart, 1)
        end)

        for _ = 1, 15 do
            task.wait(0.1)
            if GetLocalTool("Gun") then
                got = true
                break
            end
        end
    end

    -- 2) Fallback: anda até a arma e espera o Backpack.
    if not got and backpack and not GrabSilent then
        local position = GunDropPosition(gunDrop)
        if position then
            local connection
            connection = backpack.ChildAdded:Connect(function(child)
                if child.Name == "Gun" then
                    got = true
                end
            end)

            pcall(function()
                character:MoveTo(position)
            end)

            local start = os.clock()
            while os.clock() - start < 2.5 do
                if got or GetLocalTool("Gun") then
                    got = true
                    break
                end
                task.wait(0.05)
            end

            if connection then
                connection:Disconnect()
            end
        end
    end

    if character.Parent and previousPivot then
        pcall(function()
            character:PivotTo(previousPivot)
        end)
    end

    GrabBusy = false

    if got then
        Notify("Revolver apanhado.", "success")
    elseif not silent then
        Notify("Não consegui apanhar o revolver.", "warning")
    end

    return got
end

local function SetTargetHighlight(player)
    if not player then
        if TargetHighlight then
            TargetHighlight:Destroy()
            TargetHighlight = nil
        end
        return
    end

    if not TargetHighlight then
        TargetHighlight = Instance.new("Highlight")
        TargetHighlight.Name = "MugiTargetHighlight"
        TargetHighlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
        TargetHighlight.FillTransparency = 0.6
        TargetHighlight.FillColor = Color3.fromRGB(255, 70, 70)
        TargetHighlight.OutlineColor = Color3.fromRGB(255, 130, 130)
        TargetHighlight.Parent = VisualFolder
    end

    TargetHighlight.Adornee = player.Character
end

ToggleAutoStab = function()
    AutoStab = not AutoStab
    Notify("Auto Stab: " .. (AutoStab and "ON" or "OFF"), AutoStab and "success" or "info")
end

local function ToggleAutoShot()
    AutoShot = not AutoShot
    Notify("Auto Shot: " .. (AutoShot and "ON" or "OFF"), AutoShot and "success" or "info")
end

local function ToggleAutoGrab()
    AutoGrab = not AutoGrab
    Notify("Auto Grab Revolver: " .. (AutoGrab and "ON" or "OFF"), AutoGrab and "success" or "info")
end

local function ToggleAutoThrow()
    AutoThrow = not AutoThrow
    Notify("Auto Throw Knife: " .. (AutoThrow and "ON" or "OFF"), AutoThrow and "success" or "info")
end

local function ToggleTargetLock()
    TargetLock = not TargetLock
    Notify("Target Lock: " .. (TargetLock and "ON" or "OFF"), TargetLock and "success" or "info")
end

local function ToggleFovCircle()
    FOVCircleEnabled = not FOVCircleEnabled
    if FOVCircle then
        FOVCircle.Visible = FOVCircleEnabled
    end
    Notify("FOV circle: " .. (FOVCircleEnabled and "ON" or "OFF"), "info")
end

local function ToggleCrosshair()
    CrosshairEnabled = not CrosshairEnabled
    if CrosshairFrame then
        CrosshairFrame.Visible = CrosshairEnabled
    end
    Notify("Crosshair: " .. (CrosshairEnabled and "ON" or "OFF"), "info")
end

-- Alvo mais próximo dentro de um alcance, ignorando FOV e papel.
-- Usado pelo Auto Stab: como Murderer, esfaqueia quem se aproximar.
local function FindNearestInRange(maxRange)
    local myRoot = GetRoot()
    if not myRoot then
        return nil
    end

    local best, bestDistance = nil, math.huge
    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= LocalPlayer then
            local character = player.Character
            local humanoid = character and character:FindFirstChildOfClass("Humanoid")
            local root = character and character:FindFirstChild("HumanoidRootPart")
            if character and humanoid and root and humanoid.Health > 0 and not IsFriend(player) then
                local distance = (root.Position - myRoot.Position).Magnitude
                if distance <= maxRange and distance < bestDistance then
                    best, bestDistance = player, distance
                end
            end
        end
    end
    return best
end

task.spawn(function()
    while true do
        if AutoStab and LocalPlayer.Character then
            local knife = GetLocalTool("Knife")
            if knife then
                local target = FindNearestInRange(StabRange)
                if target then
                    if knife.Parent ~= LocalPlayer.Character then
                        Equip("Knife")
                        local waited = 0
                        while knife.Parent ~= LocalPlayer.Character and waited < 0.5 do
                            task.wait(0.05)
                            waited += 0.05
                        end
                    end
                    if knife.Parent == LocalPlayer.Character then
                        StabOnce(knife)
                    end
                end
            end
        end
        task.wait(0.12)
    end
end)

-- Auto Shot: escolhe o alvo pelo FOV/prioridade e dispara via ShootAt
-- (remote + predição). Não trava a câmera e respeita o cooldown da arma.
task.spawn(function()
    local lastShot = 0
    while true do
        if AutoShot and LocalPlayer.Character then
            local gun = GetLocalTool("Gun")
            if gun and gun.Parent ~= LocalPlayer.Character then
                Equip("Gun")
            end

            if CanShoot(gun) then
                local target = FindTarget()
                if target and os.clock() - lastShot >= 0.11 then
                    lastShot = os.clock()
                    ShootAt(target)
                end
            end
        end
        RunService.RenderStepped:Wait()
    end
end)

task.spawn(function()
    while true do
        if AutoThrow and LocalPlayer.Character and not ThrowBusy then
            if GetLocalTool("Knife") and FindThrowTarget(ThrowMode == "Mais longe") then
                DoThrowKnife(true)
                task.wait(1.2)
            end
        end
        task.wait(0.1)
    end
end)

task.spawn(function()
    while true do
        if AutoGrab and LocalPlayer.Character and not GrabBusy and not GetLocalTool("Gun") then
            if FindGunDrop() then
                DoGrabGun(true)
                task.wait(0.8)
            end
        end
        task.wait(0.5)
    end
end)

task.spawn(function()
    while true do
        if TargetHighlightEnabled or TargetLock then
            CurrentTarget = FindTarget()
            SetTargetHighlight(TargetHighlightEnabled and CurrentTarget or nil)
            if TargetLock and CurrentTarget then
                AimAt(CurrentTarget)
            end
        elseif TargetHighlight then
            SetTargetHighlight(nil)
        end
        RunService.RenderStepped:Wait()
    end
end)

-- Toque/clique na tela também dispara no alvo, útil no mobile.
UserInputService.InputBegan:Connect(function(input, gameProcessed)
    if gameProcessed or not SilentAim then
        return
    end
    if input.UserInputType ~= Enum.UserInputType.MouseButton1
        and input.UserInputType ~= Enum.UserInputType.Touch
    then
        return
    end
    if not GetLocalTool("Gun") then
        return
    end

    local target = FindTarget()
    if target then
        ShootAt(target)
    end
end)

task.spawn(function()
    while true do
        if ShootOnHit and LocalPlayer.Character and UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
            local gun = GetLocalTool("Gun")
            if CanShoot(gun) then
                local target = FindTarget()
                if target then
                    ShootAt(target)
                    task.wait(0.12)
                end
            end
        end
        task.wait(0.05)
    end
end)

local TargetSection = Combat:AddSection("Targeting")
TargetSection:AddDropdown({
    Name = "Target",
    Options = { "Murderer", "Sheriff", "Innocent", "Qualquer jogador" },
    Default = "Murderer",
    Callback = function(value)
        CombatState.TargetMode = type(value) == "table" and value[1] or value
    end,
})
TargetSection:AddDropdown({
    Name = "Prioridade",
    Options = { "Mais próximo", "Menor vida", "Papel mais perigoso" },
    Default = "Mais próximo",
    Callback = function(value)
        CombatState.Priority = type(value) == "table" and value[1] or value
    end,
})
TargetSection:AddSlider({
    Name = "FOV",
    Min = 40,
    Max = 400,
    Default = 220,
    Increment = 10,
    Suffix = " px",
    Callback = function(value)
        CombatState.FovRadius = value
    end,
})
TargetSection:AddSlider({
    Name = "Alcance",
    Min = 25,
    Max = 500,
    Default = 300,
    Increment = 5,
    Suffix = " studs",
    Callback = function(value)
        CombatState.Range = value
    end,
})
TargetSection:AddSlider({
    Name = "Altura da mira",
    Min = 0,
    Max = 3,
    Default = 1.5,
    Increment = 0.1,
    Suffix = " studs",
    Callback = function(value)
        AimHeight = value
    end,
})
TargetSection:AddSlider({
    Name = "Shoot offset (predição)",
    Min = 0,
    Max = 6,
    Default = 2.8,
    Increment = 0.1,
    Suffix = "",
    Callback = function(value)
        ShootOffset = value
    end,
})
TargetSection:AddSlider({
    Name = "Ajuste por ping",
    Min = 1,
    Max = 5,
    Default = 1,
    Increment = 0.5,
    Suffix = " x",
    Callback = function(value)
        OffsetToPingMult = value
    end,
})

local FilterSection = Combat:AddSection("Filtros")
FilterSection:AddToggle({
    Name = "Ignorar amigos",
    Default = true,
    Callback = function(value)
        CombatState.IgnoreFriends = value
    end,
})
FilterSection:AddToggle({
    Name = "Ignorar jogadores mortos",
    Default = true,
    Callback = function(value)
        CombatState.IgnoreDead = value
    end,
})
FilterSection:AddToggle({
    Name = "Ignorar paredes",
    Default = false,
    Callback = function(value)
        IgnoreWalls = value
    end,
})

local AimSection = Combat:AddSection("Aim visual")
AimSection:AddToggle({
    Name = "FOV circle",
    Default = false,
    Callback = function(value)
        FOVCircleEnabled = value
        if FOVCircle then
            FOVCircle.Visible = value
        end
    end,
})
AimSection:AddToggle({
    Name = "Target highlight",
    Default = false,
    Callback = function(value)
        TargetHighlightEnabled = value
        if not value then
            SetTargetHighlight(nil)
        end
    end,
})
AimSection:AddToggle({
    Name = "Crosshair personalizado",
    Default = false,
    Callback = function(value)
        CrosshairEnabled = value
        if CrosshairFrame then
            CrosshairFrame.Visible = value
        end
    end,
})
AimSection:AddToggle({
    Name = "Disparo no toque",
    Default = false,
    Callback = function(value)
        SilentAim = value
    end,
})
AimSection:AddToggle({
    Name = "Shoot on hit",
    Default = false,
    Callback = function(value)
        ShootOnHit = value
    end,
})

local ThrowSection = Combat:AddSection("Throw Knife")
ThrowSection:AddDropdown({
    Name = "Alvo do throw",
    Options = { "Mais próximo", "Mais longe" },
    Default = "Mais próximo",
    Callback = function(value)
        ThrowMode = type(value) == "table" and value[1] or value
    end,
})
ThrowSection:AddSlider({
    Name = "Alcance do throw",
    Min = 20,
    Max = 300,
    Default = 120,
    Increment = 5,
    Suffix = " studs",
    Callback = function(value)
        ThrowRange = value
    end,
})
ThrowSection:AddSlider({
    Name = "Delay de disfarce",
    Min = 0,
    Max = 0.5,
    Default = 0.15,
    Increment = 0.05,
    Suffix = " s",
    Callback = function(value)
        ThrowDisguise = value
    end,
})

local GrabSection = Combat:AddSection("Grab Revolver")
GrabSection:AddToggle({
    Name = "Grab sem teleporte",
    Default = true,
    Hint = "só usa o toque, nunca o MoveTo",
    Callback = function(value)
        GrabSilent = value
    end,
})
GrabSection:AddButton({
    Name = "Grab Revolver",
    Icon = "package",
    Hint = "pega o revolver do chão",
    Callback = function()
        DoGrabGun(false)
    end,
})

local ActionSection = Combat:AddSection("Ações manuais")
ActionSection:AddButton({
    Name = "Shot",
    Icon = "target",
    Hint = "mira no murderer e dispara",
    Callback = function()
        DoShot()
    end,
})
ActionSection:AddButton({
    Name = "Throw Knife",
    Icon = "navigation",
    Hint = "mira e arremessa no alvo escolhido",
    Callback = function()
        DoThrowKnife(false)
    end,
})

local StabCombatSection = Combat:AddSection("Auto Stab")
StabCombatSection:AddButton({
    Name = "Auto Stab",
    Icon = "zap",
    Hint = "alterna automático (esfaqueia quem chegar perto)",
    Callback = function()
        ToggleAutoStab()
    end,
})
StabCombatSection:AddSlider({
    Name = "Stab Range",
    Min = 3,
    Max = 20,
    Default = 8,
    Increment = 1,
    Suffix = " studs",
    Callback = function(value)
        StabRange = value
    end,
})

local AutoSection = Combat:AddSection("Automação")
AutoSection:AddButton({
    Name = "Auto Shot",
    Icon = "zap",
    Hint = "alterna automático",
    Callback = function()
        ToggleAutoShot()
    end,
})
AutoSection:AddButton({
    Name = "Auto Grab Revolver",
    Icon = "crosshair",
    Hint = "alterna automático",
    Callback = function()
        ToggleAutoGrab()
    end,
})
AutoSection:AddButton({
    Name = "Auto Throw Knife",
    Icon = "send",
    Hint = "alterna automático",
    Callback = function()
        ToggleAutoThrow()
    end,
})

----------------------------------------------------------------------
-- GUI EM JOGO (editor arrastável e redimensionável)
----------------------------------------------------------------------

local GUI = Window:AddTab({
    Name = "GUI",
    Icon = "grid",
    Color = "Amber",
    Description = "Botões rápidos e editor da interface em jogo.",
})

ActionGui = Instance.new("ScreenGui")
ActionGui.Name = "MugiHubActionGui"
ActionGui.ResetOnSpawn = false
ActionGui.IgnoreGuiInset = true
ActionGui.DisplayOrder = 9999
ActionGui.Parent = LocalPlayer:WaitForChild("PlayerGui")

FOVCircle = Instance.new("Frame")
FOVCircle.Name = "FOVCircle"
FOVCircle.AnchorPoint = Vector2.new(0.5, 0.5)
FOVCircle.Position = UDim2.fromScale(0.5, 0.5)
FOVCircle.BackgroundTransparency = 1
FOVCircle.Visible = FOVCircleEnabled
FOVCircle.ZIndex = 20
FOVCircle.Parent = ActionGui

local FOVCorner = Instance.new("UICorner")
FOVCorner.CornerRadius = UDim.new(1, 0)
FOVCorner.Parent = FOVCircle

local FOVStroke = Instance.new("UIStroke")
FOVStroke.Color = Color3.fromRGB(255, 255, 255)
FOVStroke.Transparency = 0.2
FOVStroke.Thickness = 1
FOVStroke.Parent = FOVCircle

CrosshairFrame = Instance.new("Frame")
CrosshairFrame.Name = "Crosshair"
CrosshairFrame.AnchorPoint = Vector2.new(0.5, 0.5)
CrosshairFrame.Position = UDim2.fromScale(0.5, 0.5)
CrosshairFrame.Size = UDim2.fromOffset(26, 26)
CrosshairFrame.BackgroundTransparency = 1
CrosshairFrame.Visible = CrosshairEnabled
CrosshairFrame.ZIndex = 21
CrosshairFrame.Parent = ActionGui

local CrosshairVertical = Instance.new("Frame")
CrosshairVertical.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
CrosshairVertical.BorderSizePixel = 0
CrosshairVertical.Position = UDim2.fromScale(0.5, 0)
CrosshairVertical.AnchorPoint = Vector2.new(0.5, 0)
CrosshairVertical.Size = UDim2.fromOffset(2, 26)
CrosshairVertical.Parent = CrosshairFrame

local CrosshairHorizontal = Instance.new("Frame")
CrosshairHorizontal.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
CrosshairHorizontal.BorderSizePixel = 0
CrosshairHorizontal.Position = UDim2.fromScale(0, 0.5)
CrosshairHorizontal.AnchorPoint = Vector2.new(0, 0.5)
CrosshairHorizontal.Size = UDim2.fromOffset(26, 2)
CrosshairHorizontal.Parent = CrosshairFrame

RainbowRunService.RenderStepped:Connect(function()
    if FOVCircle then
        local diameter = math.clamp(CombatState.FovRadius * 2, 40, 1400)
        FOVCircle.Size = UDim2.fromOffset(diameter, diameter)
        FOVCircle.Visible = FOVCircleEnabled
    end
    if CrosshairFrame then
        CrosshairFrame.Visible = CrosshairEnabled
    end
end)

local ActionFrame = Instance.new("Frame")
ActionFrame.Name = "ActionPanel"
ActionFrame.Position = UDim2.fromScale(0, 0)
ActionFrame.Size = UDim2.fromScale(1, 1)
ActionFrame.BackgroundTransparency = 1
ActionFrame.BorderSizePixel = 0
ActionFrame.Visible = true
ActionFrame.ZIndex = 50
ActionFrame.ClipsDescendants = false
ActionFrame.Active = false
ActionFrame.Parent = ActionGui

local ActionTitle = Instance.new("TextLabel")
ActionTitle.Name = "Title"
ActionTitle.BackgroundTransparency = 1
ActionTitle.Size = UDim2.new(1, 0, 0, 20)
ActionTitle.Font = Enum.Font.GothamBold
ActionTitle.Text = "MugiHub GUI (arrasta quando desbloqueado)"
ActionTitle.TextColor3 = Color3.fromRGB(235, 235, 245)
ActionTitle.TextSize = 13
ActionTitle.LayoutOrder = 0
ActionTitle.Visible = false
ActionTitle.ZIndex = 60
ActionTitle.Parent = ActionFrame

local ActionButtons = {}
local ActionOrder = {}
local ButtonHandles = {}
local ButtonSizes = {}
local ButtonPositions = {}
local ButtonSize = 34
local ButtonTransparency = 0.05
local ActionGuiVisible = false
local ActionGuiLocked = true
local ButtonVisibility = {
    Shot = false,
    Wallbang = false,
    Invisible = false,
}

local RefreshActionGui

local QuickEmotes = {
    ["Emote zen"] = "zen",
    ["Emote zombie"] = "zombie",
    ["Emote ninja"] = "ninja",
    ["Emote floss"] = "floss",
    ["Emote dab"] = "dab",
    ["Emote wave"] = "wave",
    ["Emote cheer"] = "cheer",
    ["Emote point"] = "point",
    ["Emote sit"] = "sit",
}

local function ActionCallback(name)
    if name == "Shot" then
        DoShot()
    elseif name == "Wallbang" then
        DoWallbang()
    elseif name == "Invisible" then
        DoInvisible()
    elseif name == "Grab Gun" then
        DoGrabGun(false)
    elseif name == "Throw Knife" then
        DoThrowKnife(false)
    elseif name == "Auto Shot" then
        ToggleAutoShot()
    elseif name == "Auto Grab Gun" then
        ToggleAutoGrab()
    elseif name == "Auto Throw Knife" then
        ToggleAutoThrow()
    elseif name == "Target Lock" then
        ToggleTargetLock()
    elseif name == "FOV" then
        ToggleFovCircle()
    elseif name == "Crosshair" then
        ToggleCrosshair()
    elseif name == "ESP" then
        SetVisualsEnabled(not VisualsEnabled)
    elseif name == "Emote ID" then
        OpenEmoteInput()
    elseif name == "Emote Loop" then
        ToggleEmoteLoop()
    elseif QuickEmotes[name] then
        PlayEmote(QuickEmotes[name])
    end
end

local function ButtonSlot(index)
    return UDim2.fromScale(
        0.72 + (math.floor((index - 1) / 10) * 0.10),
        0.10 + (((index - 1) % 10) * 0.08)
    )
end

local function CreateActionButton(name, order)
    ButtonVisibility[name] = false
    table.insert(ActionOrder, name)
    ButtonSizes[name] = Vector2.new(100, ButtonSize)
    ButtonPositions[name] = ButtonSlot(order)

    local button = Instance.new("TextButton")
    button.Name = name
    button.BackgroundColor3 = Color3.fromRGB(30, 35, 52)
    button.BackgroundTransparency = 0.05
    button.BorderSizePixel = 0
    button.Font = Enum.Font.GothamSemibold
    button.Text = name
    button.TextColor3 = Color3.fromRGB(240, 242, 255)
    button.TextSize = 13
    button.AutoButtonColor = true
    button.ZIndex = 50
    button.Visible = true
    button.Size = UDim2.fromOffset(100, ButtonSize)
    button.Position = ButtonPositions[name]
    button.AnchorPoint = Vector2.new(0.5, 0.5)
    button.LayoutOrder = order
    button.Parent = ActionFrame

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 7)
    corner.Parent = button

    -- Pega de redimensionar.
    local handle = Instance.new("TextButton")
    handle.Name = "ResizeHandle"
    handle.AnchorPoint = Vector2.new(1, 1)
    handle.Position = UDim2.fromScale(1, 1)
    handle.Size = UDim2.fromOffset(18, 18)
    handle.BackgroundTransparency = 1
    handle.Font = Enum.Font.GothamBold
    handle.Text = "↘"
    handle.TextColor3 = Color3.fromRGB(255, 255, 255)
    handle.TextSize = 14
    handle.Visible = not ActionGuiLocked
    handle.ZIndex = 60
    handle.Parent = button

    local resizing = false
    local resizeStart
    local resizeStartSize

    handle.InputBegan:Connect(function(input)
        local isPointer = input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch
        if ActionGuiLocked or not isPointer then
            return
        end

        resizing = true
        resizeStart = input.Position
        resizeStartSize = ButtonSizes[name] or Vector2.new(100, ButtonSize)

        input.Changed:Connect(function()
            if input.UserInputState == Enum.UserInputState.End then
                resizing = false
            end
        end)
    end)

    UserInputService.InputChanged:Connect(function(input)
        if not resizing or ActionGuiLocked then
            return
        end
        if input.UserInputType == Enum.UserInputType.MouseMovement
            or input.UserInputType == Enum.UserInputType.Touch
        then
            local delta = input.Position - resizeStart
            local size = Vector2.new(
                math.clamp(resizeStartSize.X + delta.X, 70, 280),
                math.clamp(resizeStartSize.Y + delta.Y, 22, 80)
            )
            ButtonSizes[name] = size
            button.Size = UDim2.fromOffset(math.floor(size.X), math.floor(size.Y))
        end
    end)

    -- Arrastar o botão individualmente quando desbloqueado.
    local dragging = false
    local dragMoved = false
    local dragStart
    local buttonStart

    button.InputBegan:Connect(function(input)
        local isPointer = input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch
        if ActionGuiLocked or not isPointer then
            return
        end

        dragging = true
        dragMoved = false
        dragStart = input.Position
        buttonStart = button.Position

        input.Changed:Connect(function()
            if input.UserInputState == Enum.UserInputState.End then
                dragging = false
            end
        end)
    end)

    UserInputService.InputChanged:Connect(function(input)
        if not dragging or ActionGuiLocked then
            return
        end
        if input.UserInputType == Enum.UserInputType.MouseMovement
            or input.UserInputType == Enum.UserInputType.Touch
        then
            local delta = input.Position - dragStart
            if not dragMoved and (math.abs(delta.X) > 3 or math.abs(delta.Y) > 3) then
                dragMoved = true
            end
            if dragMoved then
                ButtonPositions[name] = UDim2.new(
                    buttonStart.X.Scale, buttonStart.X.Offset + delta.X,
                    buttonStart.Y.Scale, buttonStart.Y.Offset + delta.Y
                )
                button.Position = ButtonPositions[name]
            end
        end
    end)

    button.MouseButton1Click:Connect(function()
        if dragMoved then
            dragMoved = false
            return
        end
        ActionCallback(name)
    end)

    ActionButtons[name] = button
    ButtonHandles[name] = handle
end

CreateActionButton("Shot", 1)
CreateActionButton("Wallbang", 2)
CreateActionButton("Invisible", 3)
CreateActionButton("Grab Gun", 4)
CreateActionButton("Throw Knife", 5)
CreateActionButton("Auto Shot", 6)
CreateActionButton("Auto Grab Gun", 7)
CreateActionButton("Auto Throw Knife", 8)
CreateActionButton("Target Lock", 9)
CreateActionButton("FOV", 10)
CreateActionButton("Crosshair", 11)
CreateActionButton("ESP", 12)

-- Botões de emote (tocam direto no clique).
local QuickEmoteOrder = 13
for _, id in ipairs(EMOTES_OK) do
    CreateActionButton("Emote " .. id, QuickEmoteOrder)
    QuickEmoteOrder += 1
end
CreateActionButton("Emote ID", QuickEmoteOrder)
QuickEmoteOrder += 1
CreateActionButton("Emote Loop", QuickEmoteOrder)

local function RepositionButtons()
    ActionFrame.Position = UDim2.fromScale(0, 0)
    for index, name in ipairs(ActionOrder) do
        ButtonPositions[name] = ButtonSlot(index)
        if ActionButtons[name] then
            ActionButtons[name].Position = ButtonPositions[name]
        end
    end
end

RefreshActionGui = function()
    ActionGui.Enabled = ActionGuiVisible
    ActionFrame.Active = false
    ActionTitle.Visible = not ActionGuiLocked

    for name, button in pairs(ActionButtons) do
        button.Visible = ButtonVisibility[name]
        local size = ButtonSizes[name] or Vector2.new(100, ButtonSize)
        button.Size = UDim2.fromOffset(math.floor(size.X), math.floor(size.Y))
        button.Position = ButtonPositions[name]
        button.BackgroundTransparency = ButtonTransparency
        if ButtonHandles[name] then
            ButtonHandles[name].Visible = not ActionGuiLocked and button.Visible
        end
    end
end

local draggingPanel = false
local dragStart
local panelStart

ActionTitle.InputBegan:Connect(function(input)
    if ActionGuiLocked or input.UserInputType ~= Enum.UserInputType.MouseButton1 then
        return
    end
    draggingPanel = true
    dragStart = input.Position
    panelStart = ActionFrame.Position
    input.Changed:Connect(function()
        if input.UserInputState == Enum.UserInputState.End then
            draggingPanel = false
        end
    end)
end)

UserInputService.InputChanged:Connect(function(input)
    if not draggingPanel or ActionGuiLocked then
        return
    end
    if input.UserInputType == Enum.UserInputType.MouseMovement then
        local delta = input.Position - dragStart
        ActionFrame.Position = UDim2.new(
            panelStart.X.Scale,
            panelStart.X.Offset + delta.X,
            panelStart.Y.Scale,
            panelStart.Y.Offset + delta.Y
        )
    end
end)

local EditorSection = GUI:AddSection("Editor de botões")
EditorSection:AddToggle({
    Name = "Mostrar botões",
    Default = false,
    Callback = function(value)
        ActionGuiVisible = value
        RefreshActionGui()
    end,
})
EditorSection:AddToggle({
    Name = "Locking",
    Default = true,
    Callback = function(value)
        ActionGuiLocked = value
        RefreshActionGui()
    end,
})
EditorSection:AddSlider({
    Name = "Tamanho dos botões",
    Min = 22,
    Max = 70,
    Default = 34,
    Increment = 1,
    Suffix = " px",
    Callback = function(value)
        ButtonSize = value
        for name in pairs(ButtonSizes) do
            ButtonSizes[name] = Vector2.new(math.max(value * 2.6, 70), value)
        end
        RefreshActionGui()
    end,
})
EditorSection:AddSlider({
    Name = "Transparência dos botões",
    Min = 0,
    Max = 0.8,
    Default = 0.05,
    Increment = 0.05,
    Suffix = "",
    Callback = function(value)
        ButtonTransparency = value
        RefreshActionGui()
    end,
})
EditorSection:AddButton({
    Name = "Reposicionar botões",
    Icon = "corner-up-right",
    Callback = function()
        RepositionButtons()
        Notify("Botões reposicionados.", "success")
    end,
})
EditorSection:AddButton({
    Name = "Tamanho padrão",
    Icon = "rotate-ccw",
    Callback = function()
        for name in pairs(ButtonSizes) do
            ButtonSizes[name] = Vector2.new(100, 34)
        end
        ButtonSize = 34
        RefreshActionGui()
        Notify("Tamanhos restaurados.", "success")
    end,
})

local ButtonsSection = GUI:AddSection("Botões rápidos")
ButtonsSection:AddToggle({
    Name = "Mostrar Shot",
    Default = false,
    Callback = function(value)
        ButtonVisibility.Shot = value
        RefreshActionGui()
    end,
})
ButtonsSection:AddToggle({
    Name = "Mostrar Wallbang",
    Default = false,
    Callback = function(value)
        ButtonVisibility.Wallbang = value
        RefreshActionGui()
    end,
})
ButtonsSection:AddToggle({
    Name = "Mostrar Invisible",
    Default = false,
    Callback = function(value)
        ButtonVisibility.Invisible = value
        RefreshActionGui()
    end,
})
ButtonsSection:AddToggle({
    Name = "Mostrar Grab Gun",
    Default = false,
    Callback = function(value)
        ButtonVisibility["Grab Gun"] = value
        RefreshActionGui()
    end,
})
ButtonsSection:AddToggle({
    Name = "Mostrar Throw Knife",
    Default = false,
    Callback = function(value)
        ButtonVisibility["Throw Knife"] = value
        RefreshActionGui()
    end,
})
ButtonsSection:AddToggle({
    Name = "Mostrar Auto Shot",
    Default = false,
    Callback = function(value)
        ButtonVisibility["Auto Shot"] = value
        RefreshActionGui()
    end,
})
ButtonsSection:AddToggle({
    Name = "Mostrar Auto Grab Gun",
    Default = false,
    Callback = function(value)
        ButtonVisibility["Auto Grab Gun"] = value
        RefreshActionGui()
    end,
})
ButtonsSection:AddToggle({
    Name = "Mostrar Auto Throw Knife",
    Default = false,
    Callback = function(value)
        ButtonVisibility["Auto Throw Knife"] = value
        RefreshActionGui()
    end,
})
ButtonsSection:AddToggle({
    Name = "Mostrar Target Lock",
    Default = false,
    Callback = function(value)
        ButtonVisibility["Target Lock"] = value
        RefreshActionGui()
    end,
})
ButtonsSection:AddToggle({
    Name = "Mostrar FOV",
    Default = false,
    Callback = function(value)
        ButtonVisibility.FOV = value
        RefreshActionGui()
    end,
})
ButtonsSection:AddToggle({
    Name = "Mostrar Crosshair",
    Default = false,
    Callback = function(value)
        ButtonVisibility.Crosshair = value
        RefreshActionGui()
    end,
})
ButtonsSection:AddToggle({
    Name = "Mostrar ESP",
    Default = false,
    Callback = function(value)
        ButtonVisibility.ESP = value
        RefreshActionGui()
    end,
})

-- Toggles dos botões de emote.
local EmoteButtonNames = {}
for _, id in ipairs(EMOTES_OK) do
    table.insert(EmoteButtonNames, "Emote " .. id)
end
table.insert(EmoteButtonNames, "Emote ID")
table.insert(EmoteButtonNames, "Emote Loop")

for _, name in ipairs(EmoteButtonNames) do
    ButtonsSection:AddToggle({
        Name = "Mostrar " .. name,
        Default = false,
        Callback = function(value)
            ButtonVisibility[name] = value
            RefreshActionGui()
        end,
    })
end

RefreshActionGui()

local Settings = Window:AddTab({
    Name = "Settings",
    Icon = "settings",
    Color = "Mono",
    Description = "Aparência da interface.",
})
Settings:AddSection("Appearance"):AddAppearance()
Settings:AddSection("Configs"):AddConfigManager({})

Library:SetNotification({
    Type = "success",
    Content = "MugiHub carregado. Abre a aba Misc.",
    Delay = 4,
})