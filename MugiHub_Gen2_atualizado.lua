--[=[
    MugiHub Gen 2 - Server Tools
    Compatibilidade:
      - Roblox executor com loadstring + request/HttpGet
      - UI: https://github.com/ftgless/MugiGen2
]=]

local Players = game:GetService("Players")
local TeleportService = game:GetService("TeleportService")
local HttpService = game:GetService("HttpService")
local StarterGui = game:GetService("StarterGui")
local Stats = game:GetService("Stats")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local LocalPlayer = Players.LocalPlayer
local PlaceId = game.PlaceId

local ActionGui, CrosshairFrame

----------------------------------------------------------------------
-- LOADER DA UI
----------------------------------------------------------------------

local UI_SOURCES = {
    "https://raw.githubusercontent.com/ftgless/MugiGen2/main/UI",
    "https://cdn.jsdelivr.net/gh/ftgless/MugiGen2@main/UI",
    "https://raw.githack.com/ftgless/MugiGen2/main/UI",
    "https://rawcdn.githack.com/ftgless/MugiGen2/main/UI",
    "https://cdn.statically.io/gh/ftgless/MugiGen2/main/UI",
    "https://raw.githubusercontent.com/ftgless/MugiGen2/master/UI",
    "https://raw.githubusercontent.com/ftgless/Mugi/refs/heads/main/UI",
}

local function NotifyCore(text, duration)
    pcall(StarterGui.SetCore, StarterGui, "SendNotification", {
        Title = "MugiHub",
        Text = tostring(text),
        Duration = duration or 8,
    })
    warn("[MugiHub] " .. tostring(text))
end

local function GetRequest()
    return request
        or http_request
        or (syn and syn.request)
        or (http and http.request)
        or (fluxus and fluxus.request)
end

local function FetchSource(url)
    local requestFn = GetRequest()
    local bodies = {}

    if requestFn then
        local ok, res = pcall(requestFn, { Url = url, Method = "GET" })
        if ok and type(res) == "table" and type(res.Body) == "string" then
            bodies[#bodies + 1] = res.Body
        end
    end

    local ok, body = pcall(game.HttpGet, game, url, true)
    if ok and type(body) == "string" then
        bodies[#bodies + 1] = body
    end

    ok, body = pcall(game.HttpGet, game, url)
    if ok and type(body) == "string" then
        bodies[#bodies + 1] = body
    end

    for _, text in ipairs(bodies) do
        if type(text) == "string" and #text > 100 then
            return text
        end
    end
end

local Library, Window

for _, url in ipairs(UI_SOURCES) do
    warn("[MugiHub] Tentando carregar UI de: " .. url)
    local source = FetchSource(url)
    if source then
        local ok, result = pcall(function()
            local chunk = loadstring or load
            if not chunk then
                return nil
            end
            local fn = chunk(source)
            if not fn then
                return nil
            end
            return fn()
        end)
        if ok and type(result) == "table" then
            local lib = result.Library or (result.CreateWindow and result) or nil
            if type(lib) == "table" and type(lib.CreateWindow) == "function" then
                Library = lib
                warn("[MugiHub] UI carregada com sucesso de: " .. url)
                break
            end
        end
        warn("[MugiHub] UI inválida/incompleta em: " .. url)
    else
        warn("[MugiHub] Sem resposta (fetch falhou) de: " .. url)
    end
end

if not Library then
    NotifyCore("Falha ao carregar a UI de todas as fontes. Abre o console (F9) e copia as linhas [MugiHub] para diagnóstico.", 15)
    return
end

local okWindow, win = pcall(function()
    return Library:CreateWindow({
        Title = "MugiHub",
        Description = "Server Tools",
        SizeUi = UDim2.fromOffset(640, 400),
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
end)

Window = win

if not okWindow or not Window then
    NotifyCore("A UI falhou ao abrir: " .. tostring(Window), 12)
    return
end

----------------------------------------------------------------------
-- REGISTRO DE CONFIG (para o sistema de presets próprio)
-- O AddConfigManager da lib não aplica valores; registramos cada
-- Toggle/Slider/Dropdown aqui e gerimos save/load nós mesmos.
----------------------------------------------------------------------

local ConfigRegistry = {}

local function RegisterConfig(kind, opts)
    if type(opts) ~= "table" or type(opts.Name) ~= "string" or opts.Name == "" then
        return
    end
    if ConfigRegistry[opts.Name] then
        return
    end

    local entry = {
        Kind = kind,
        Default = opts.Default,
        Current = opts.Default,
        Callback = opts.Callback,
        Element = nil,
    }
    local origCb = opts.Callback
    opts.Callback = function(value)
        entry.Current = value
        if type(origCb) == "function" then
            origCb(value)
        end
    end
    ConfigRegistry[opts.Name] = entry
end

local function WrapSectionElements(section)
    if type(section) ~= "table" then
        return section
    end
    for _, kind in ipairs({ "AddToggle", "AddSlider", "AddDropdown" }) do
        local original = section[kind]
        if type(original) == "function" then
            section[kind] = function(self, opts)
                RegisterConfig(kind, opts)
                local element = original(self, opts)
                local entry = type(opts) == "table" and ConfigRegistry[opts.Name] or nil
                if entry then
                    entry.Element = element
                end
                return element
            end
        end
    end
    return section
end

local WindowAddTab = Window.AddTab
Window.AddTab = function(self, tabOpts)
    local tab = WindowAddTab(self, tabOpts)
    if type(tab) == "table" and type(tab.AddSection) == "function" then
        local TabAddSection = tab.AddSection
        tab.AddSection = function(sectionSelf, name)
            return WrapSectionElements(TabAddSection(sectionSelf, name))
        end
    end
    return tab
end

----------------------------------------------------------------------
-- ESTADO COMPARTILHADO (fora dos blocos)
----------------------------------------------------------------------

local Teleporting = false
local RequestCooldown = false
local MaxPages = 5

local DoStab, ToggleAutoStab, DoThrowKnife, DoGrabGun, ShootTarget
local ToggleAutoShot, ToggleAutoGrab, ToggleAutoThrow, ToggleTargetLock, ToggleCrosshair
local AutoGrab, GrabBusy

local StabRange = 8
local StabCooldown = 0.35
local AutoStab = false

local PlayEmote, ToggleEmoteLoop, OpenEmoteInput, HoldForEmote, HasEmoteTrack

local VisualsEnabled = false
local SetVisualsEnabled
local VisualFolder

local RainbowSelfEnabled = false
local RainbowHighlight

local CrosshairEnabled = false
local CombatState

local AirBoost = false

local FindGunDrop, GunDropTouchPart, GunDropPosition

local GetRoundSeconds
local RoundTimerVisible = true

local function Notify(content, kind)
    Library:SetNotification({
        Type = kind or "info",
        Content = content,
        Delay = 4,
    })
end

local function GetJson(url)
    local requestFn = GetRequest()
    local body

    if requestFn then
        local ok, response = pcall(requestFn, {
            Url = url,
            Method = "GET",
            Headers = { ["Content-Type"] = "application/json" },
        })
        if not ok or type(response) ~= "table" then
            return nil, "request falhou"
        end

        local status = tonumber(response.StatusCode or response.Status or 200)
        if status < 200 or status >= 300 then
            return nil, "HTTP " .. tostring(status)
        end
        body = response.Body
    else
        local ok, text = pcall(game.HttpGet, game, url)
        if not ok then
            return nil, "executor sem HTTP request"
        end
        body = text
    end

    local decodedOk, decoded = pcall(HttpService.JSONDecode, HttpService, body)
    if not decodedOk or type(decoded) ~= "table" then
        return nil, "JSON inválido"
    end

    return decoded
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
            local full = (server.playing or 0) >= (server.maxPlayers or math.huge)
            if server.id and server.id ~= game.JobId and not full then
                servers[#servers + 1] = server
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
        local name = string.lower(child.Name)
        if name:find("level") or name == "lvl" then
            return tonumber(child.Value)
        end
    end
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

    if mode == "gringo" then
        Shuffle(servers)
        table.sort(servers, function(a, b)
            return (a.playing or 0) > (b.playing or 0)
        end)
        return servers[math.random(1, math.min(#servers, 10))]
    end

    if mode == "menor" or mode == "baixo" or mode == "alto" then
        table.sort(servers, function(a, b)
            return (a.playing or 0) < (b.playing or 0)
        end)
        return mode == "alto" and servers[#servers] or servers[1]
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

local function GetGuiParent()
    local ok, hui = pcall(function()
        return gethui and gethui()
    end)
    if ok and hui then
        return hui
    end

    ok, hui = pcall(function()
        return game:GetService("CoreGui")
    end)
    if ok and hui then
        return hui
    end

    return LocalPlayer:WaitForChild("PlayerGui")
end

local function SafeParent(instance)
    local ok = pcall(function()
        instance.Parent = GetGuiParent()
    end)
    if not ok or not instance.Parent then
        instance.Parent = LocalPlayer:WaitForChild("PlayerGui")
    end
    return instance
end

local function GetHumanoid()
    return LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
end

local function GetRoot()
    return LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
end

----------------------------------------------------------------------
-- DADOS REAIS DO JOGO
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
end

local function HasTool(player, toolName)
    local backpack = player:FindFirstChildOfClass("Backpack")
    local character = player.Character
    return (backpack and backpack:FindFirstChild(toolName) ~= nil)
        or (character and character:FindFirstChild(toolName) ~= nil)
end

local function GetMM2Role(player)
    local data = PlayerData[player.Name]
    local role = type(data) == "table" and (data.Role or data.role) or FindRoleValue(player)

    if type(role) == "string" then
        local normalized = string.lower(role)
        if normalized:find("murder") then
            return "Murderer"
        elseif normalized:find("sheriff") or normalized:find("hero") then
            return "Sheriff"
        elseif normalized:find("innocent") then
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

----------------------------------------------------------------------
-- ABAS
----------------------------------------------------------------------

local Main = Window:AddTab({
    Name = "Main",
    Icon = "home",
    Color = "Ocean",
    Description = "Funções principais do hub.",
})
local DashboardSection = Main:AddSection("Dashboard")
local DashboardStatus = DashboardSection:AddLabel("A recolher informações da partida...")
local DashboardDetails = DashboardSection:AddLabel("FPS: -- | Ping: -- | Vivos: -- | Papel: --")

local Misc = Window:AddTab({
    Name = "Misc",
    Icon = "shuffle",
    Color = "Violet",
    Description = "Ferramentas de servidor, teleporte e emotes.",
})

local Visuals = Window:AddTab({
    Name = "Visuals",
    Icon = "eye",
    Color = "Crimson",
    Description = "ESP por papel: Murderer, Sheriff e Innocent.",
})

local Combat = Window:AddTab({
    Name = "Combat",
    Icon = "crosshair",
    Color = "Crimson",
    Description = "Targeting automático no Murderer, mira e ações de combate.",
})

local Movement = Window:AddTab({
    Name = "Movement",
    Icon = "move",
    Color = "Emerald",
    Description = "Velocidade, salto e mobilidade.",
})

local Anims = Window:AddTab({
    Name = "Animações",
    Icon = "activity",
    Color = "Amber",
    Description = "Troca as animações de movimento do personagem.",
})

local GUI = Window:AddTab({
    Name = "GUI",
    Icon = "grid",
    Color = "Amber",
    Description = "Botões rápidos e editor da interface em jogo.",
})

local Settings = Window:AddTab({
    Name = "Settings",
    Icon = "settings",
    Color = "Mono",
    Description = "Aparência da interface.",
})

----------------------------------------------------------------------
-- MISC: SERVER HOP / KNIFE / SESSÃO / ROUND TIMER
----------------------------------------------------------------------

local RoundTimeSource = nil

GetRoundSeconds = function()
    local source = RoundTimeSource
    if not source or not source.Parent then
        source = nil
        for _, obj in ipairs(workspace:GetDescendants()) do
            local lower = string.lower(obj.Name)
            if (obj:IsA("BasePart") or obj:IsA("NumberValue") or obj:IsA("IntValue"))
                and (lower:find("roundtimer") or lower:find("roundtime") or lower:find("timer"))
            then
                source = obj
                break
            end
        end
        RoundTimeSource = source
    end

    if not source then
        return nil
    end

    local value = source:GetAttribute("Time") or source:GetAttribute("Value") or source:GetAttribute("Seconds")
    if type(value) ~= "number" and source:IsA("ValueBase") then
        value = tonumber(source.Value)
    end
    if type(value) == "number" and value >= 0 then
        return value
    end
    return nil
end

do
    local ServerSection = Misc:AddSection("Server Hop")
    for _, item in ipairs({
        { "Join em outro server", "shuffle", "servidor aleatório", "outro" },
        { "Join server menor", "minus-circle", "menos jogadores", "menor" },
        { "Join server gringo", "globe", "heurística; região não é exposta pela API", "gringo" },
        { "Join com nível baixo", "trending-down", "aproximação por ocupação", "baixo" },
        { "Join com nível alto", "trending-up", "aproximação por ocupação", "alto" },
    }) do
        ServerSection:AddButton({
            Name = item[1],
            Icon = item[2],
            Hint = item[3],
            Callback = function()
                JoinServer(item[4], item[3])
            end,
        })
    end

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

    KnifeSection:AddButton({
        Name = "Stab",
        Icon = "target",
        Hint = "equipa a faca e esfaqueia o jogador mais próximo",
        Callback = function()
            DoStab()
        end,
    })
    KnifeSection:AddButton({
        Name = "Throw Knife",
        Icon = "navigation",
        Hint = "arremessa a faca no jogador mais próximo com lead",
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

    local SessionSection = Misc:AddSection("Sessão")
    local SessionLabel = SessionSection:AddLabel("FPS: -- | Ping: --")
    local RoundLabel = SessionSection:AddLabel("Mapa: -- | Vivos: --")
    SessionSection:AddToggle({
        Name = "Round timer na tela",
        Default = true,
        Callback = function(value)
            RoundTimerVisible = value
        end,
    })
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
            local okPing, value = pcall(function()
                return Stats.Network.ServerStatsItem["Data Ping"]:GetValueString()
            end)
            if okPing and value then
                ping = tostring(value)
            end
            SessionLabel.Set("FPS: " .. tostring(fps) .. " | Ping: " .. ping)

            local mapName, alive, timeText = "--", 0, "--"
            local map = workspace:FindFirstChild("Map")
            if map then
                for _, child in ipairs(map:GetChildren()) do
                    if child:IsA("Model") or child:IsA("Folder") then
                        mapName = child.Name
                        break
                    end
                end
            end

            for _, player in ipairs(Players:GetPlayers()) do
                local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
                if humanoid and humanoid.Health > 0 then
                    alive += 1
                end
            end

            local timeLeft = GetRoundSeconds()
            if timeLeft then
                timeText = string.format("%d:%02d", math.floor(timeLeft / 60), math.floor(timeLeft % 60))
            end

            RoundLabel.Set("Mapa: " .. mapName .. " | Vivos: " .. tostring(alive) .. " | Tempo: " .. timeText)
            local role = GetMM2Role(LocalPlayer)
            DashboardStatus.Set("Mapa: " .. mapName .. " | Tempo: " .. timeText)
            DashboardDetails.Set("FPS: " .. tostring(fps) .. " | Ping: " .. ping .. " | Vivos: " .. tostring(alive) .. " | Papel: " .. tostring(role))
            task.wait(1)
        end
    end)
end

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

do
    local EmoteCooldown = false
    local EmoteLoop = false
    local EmoteLoopRunning = false
    local EmoteLoopDelay = 1
    local EmoteHoldSeconds = 2.5
    local EmoteInput
    local EmoteAnimCache = {}

    -- o jogo expõe PlayEmote direto no ReplicatedStorage e usa :Fire(name)
    local function GetEmoteRemote()
        local direct = ReplicatedStorage:FindFirstChild("PlayEmote")
        if direct and (direct:IsA("RemoteEvent") or direct:IsA("BindableEvent")) then
            return direct
        end

        local remotes = ReplicatedStorage:FindFirstChild("Remotes")
        local misc = remotes and remotes:FindFirstChild("Misc")
        local fallback = misc and misc:FindFirstChild("PlayEmote")
        if fallback and (fallback:IsA("RemoteEvent") or fallback:IsA("BindableEvent")) then
            return fallback
        end

        for _, object in ipairs(ReplicatedStorage:GetDescendants()) do
            if object:IsA("RemoteEvent") and string.lower(object.Name):find("emote") then
                return object
            end
        end
    end

    local function FireEmote(remote, name)
        local ok = pcall(function()
            remote:Fire(name)
        end)
        if not ok then
            pcall(function()
                remote:FireServer(name)
            end)
        end
    end

    -- fallback local: descobre a animação real do emote na base do jogo
    local function FindEmoteAnimation(name)
        local cached = EmoteAnimCache[name]
        if cached then
            return cached
        end

        local database = ReplicatedStorage:FindFirstChild("Database")
        if not database then
            return nil
        end

        local target = string.lower(name)
        local found

        local function walk(data, depth)
            if found or depth > 7 or type(data) ~= "table" then
                return
            end
            for key, value in pairs(data) do
                if type(value) == "table" then
                    local id = value.ID or value.Id or value.id or key
                    local anim = value.AnimationId or value.Animation or value.Anim or value.AssetId or value.Asset
                    if type(id) == "string" and string.lower(id) == target
                        and (type(anim) == "string" or type(anim) == "number")
                    then
                        found = tostring(anim)
                        return
                    end
                    walk(value, depth + 1)
                elseif type(value) == "string" and type(key) == "string"
                    and string.lower(key) == target and value:match("^%d+$")
                then
                    found = value
                    return
                end
            end
        end

        for _, object in ipairs(database:GetDescendants()) do
            if object:IsA("ModuleScript") then
                local okReq, data = pcall(require, object)
                if okReq then
                    walk(data, 1)
                end
            end
        end

        if found then
            if not found:find("rbxassetid") then
                found = "rbxassetid://" .. found
            end
            EmoteAnimCache[name] = found
        end

        return found
    end

    local function PlayLocalEmote(name)
        local humanoid = GetHumanoid()
        local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
        if not animator then
            return false
        end

        local animId = FindEmoteAnimation(name)
        if not animId then
            return false
        end

        local animation = Instance.new("Animation")
        animation.AnimationId = animId

        local okLoad, track = pcall(function()
            return animator:LoadAnimation(animation)
        end)
        if not okLoad or not track then
            return false
        end

        track.Priority = Enum.AnimationPriority.Action4
        track.Looped = false
        if HoldForEmote then
            HoldForEmote(EmoteHoldSeconds)
        end
        pcall(function()
            track:Play(0.1)
        end)
        return true
    end

    PlayEmote = function(id)
        if EmoteCooldown then
            return false
        end

        local humanoid = GetHumanoid()
        if not humanoid or humanoid.Health <= 0 then
            return false
        end

        EmoteCooldown = true
        task.delay(0.25, function()
            EmoteCooldown = false
        end)

        -- segura as animações de movimento para o emote não ser cortado
        if HoldForEmote then
            HoldForEmote(EmoteHoldSeconds)
        end

        local remote = GetEmoteRemote()
        if remote then
            FireEmote(remote, id)
        end

        -- se o servidor não devolver animação, toca local
        task.spawn(function()
            task.wait(0.4)
            if HasEmoteTrack and HasEmoteTrack() then
                return
            end
            if PlayLocalEmote(id) then
                return
            end
            if not remote then
                Notify("Remote de emote não encontrado neste jogo.", "warning")
            end
        end)

        return true
    end

    OpenEmoteInput = function()
        if EmoteInput and EmoteInput.Parent then
            EmoteInput:Destroy()
            EmoteInput = nil
            return
        end

        local frame = Instance.new("Frame")
        frame.Name = "EmoteInput"
        frame.AnchorPoint = Vector2.new(0.5, 1)
        frame.Position = UDim2.fromScale(0.5, 0.94)
        frame.Size = UDim2.fromOffset(250, 40)
        frame.BackgroundColor3 = Color3.fromRGB(24, 28, 40)
        frame.BorderSizePixel = 0
        frame.ZIndex = 70
        frame.Parent = ActionGui or LocalPlayer:WaitForChild("PlayerGui")
        Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 7)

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
        Instance.new("UICorner", box).CornerRadius = UDim.new(0, 5)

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
        Instance.new("UICorner", play).CornerRadius = UDim.new(0, 5)

        local function submit()
            if box.Text ~= "" then
                PlayEmote(box.Text)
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

    ToggleEmoteLoop = function()
        EmoteLoop = not EmoteLoop
        Notify("Loop de emotes: " .. (EmoteLoop and "ON" or "OFF"), EmoteLoop and "success" or "info")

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

    local function AddEmoteButtons(section, list, icon)
        for _, id in ipairs(list) do
            section:AddButton({
                Name = id,
                Icon = icon,
                Callback = function()
                    PlayEmote(id)
                end,
            })
        end
    end

    local EmoteSection = Misc:AddSection("Emotes")
    AddEmoteButtons(EmoteSection, EMOTES_OK, "target")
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
    EmoteSection:AddSlider({
        Name = "Tempo de hold do emote",
        Min = 0.5,
        Max = 6,
        Default = 2.5,
        Increment = 0.25,
        Suffix = " s",
        Hint = "quanto tempo as animações ficam paradas",
        Callback = function(value)
            EmoteHoldSeconds = value
        end,
    })

    AddEmoteButtons(Misc:AddSection("Emotes não confirmados"), EMOTES_TEST, "crosshair")

    local EmoteFindSection = Misc:AddSection("Descoberta")
    EmoteFindSection:AddButton({
        Name = "Ver emotes que possuis",
        Icon = "eye",
        Callback = function()
            local okProfile, profile = pcall(function()
                return require(ReplicatedStorage.Modules.ProfileData)
            end)
            if not okProfile or not profile then
                Notify("ProfileData indisponível.", "warning")
                return
            end

            local owned = profile.Emotes and profile.Emotes.Owned
            if type(owned) ~= "table" then
                Notify("Sem lista de emotes possuídos.", "warning")
                return
            end

            local ids = {}
            for id in pairs(owned) do
                ids[#ids + 1] = tostring(id)
            end

            local text = #ids > 0 and table.concat(ids, ", ") or "nenhum"
            print("[MugiHub] owned:", text)
            Notify("Owned (" .. #ids .. "): " .. text, "info")
        end,
    })
    EmoteFindSection:AddButton({
        Name = "Dump ids da base",
        Icon = "bar-chart-2",
        Callback = function()
            local database = ReplicatedStorage:FindFirstChild("Database")
            if not database then
                Notify("Database ausente.", "warning")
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
                            found[#found + 1] = tostring(value.ID or value.Id or value.id or key)
                        end
                        walk(value, depth + 1)
                    end
                end
            end

            for _, object in ipairs(database:GetDescendants()) do
                if object:IsA("ModuleScript") then
                    local okReq, data = pcall(require, object)
                    if okReq then
                        walk(data, 1)
                    end
                end
            end

            local text = #found > 0 and table.concat(found, ", ") or "nada"
            print("[MugiHub] ids:", text)
            Notify("Ids (" .. #found .. "): " .. text, "info")
        end,
    })
end

----------------------------------------------------------------------
-- VISUALS (ESP) + ESP DO REVOLVER
----------------------------------------------------------------------

VisualFolder = SafeParent(Instance.new("Folder"))
VisualFolder.Name = "MugiHubMM2Visuals"

do
    local ShowNames = true
    local ShowDistance = true
    local ShowHealth = true
    local ShowHighlights = true
    local ShowBoxes = false
    local MaxVisualDistance = 1000
    local VisualObjects = {}

    local WeaponESPEnabled = false
    local WeaponESPObjects = {}
    local MaxWeaponDistance = 800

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

    -- só o Murderer precisa de estar visível
    local RoleShow = { Murderer = true, Sheriff = false, Innocent = false }

    local function SetRainbowHighlight(enabled)
        if not enabled then
            if RainbowHighlight then
                RainbowHighlight:Destroy()
                RainbowHighlight = nil
            end
            return
        end

        if not LocalPlayer.Character then
            return
        end

        if not RainbowHighlight then
            RainbowHighlight = Instance.new("Highlight")
            RainbowHighlight.Name = "RainbowWinHighlight"
            RainbowHighlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
            RainbowHighlight.FillTransparency = 0.55
            RainbowHighlight.OutlineTransparency = 0
            RainbowHighlight.Parent = VisualFolder
        end

        RainbowHighlight.Adornee = LocalPlayer.Character
    end

    -- reaplica o rainbow no novo personagem após respawn
    LocalPlayer.CharacterAdded:Connect(function(character)
        if not RainbowSelfEnabled then
            return
        end
        task.delay(0.5, function()
            if RainbowSelfEnabled and character.Parent then
                SetRainbowHighlight(true)
                if RainbowHighlight then
                    RainbowHighlight.Adornee = character
                end
            end
        end)
    end)

    local function DestroyVisual(player)
        local objects = VisualObjects[player]
        if objects then
            for _, object in pairs(objects) do
                object:Destroy()
            end
            VisualObjects[player] = nil
        end
    end

    local function CreateVisual(player)
        local character = player.Character
        local head = character and character:FindFirstChild("Head")
        if player == LocalPlayer or not head then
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
        label.TextSize = 13
        label.TextStrokeTransparency = 0.25
        label.TextWrapped = true
        label.Parent = billboard

        local objects = { Highlight = highlight, Box = box, Billboard = billboard, Label = label }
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
        local localRoot = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")

        if not humanoid or not root or humanoid.Health <= 0 then
            DestroyVisual(player)
            return
        end

        local distance = localRoot and (localRoot.Position - root.Position).Magnitude or 0
        local role = GetMM2Role(player)

        if distance > MaxVisualDistance or not RoleShow[role] then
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
            parts[#parts + 1] = player.DisplayName .. " [" .. role .. "]"
        end
        if ShowDistance and localRoot then
            parts[#parts + 1] = tostring(math.floor(distance)) .. " studs"
        end
        if ShowHealth then
            parts[#parts + 1] = "HP " .. math.floor(humanoid.Health) .. "/" .. math.floor(humanoid.MaxHealth)
        end

        objects.Label.Text = table.concat(parts, "\n")
        objects.Label.TextColor3 = color
        objects.Label.Visible = #parts > 0
        objects.Billboard.Enabled = #parts > 0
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

    SetVisualsEnabled = function(enabled)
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

    Players.PlayerRemoving:Connect(DestroyVisual)

    -- controles
    local EspSection = Visuals:AddSection("ESP por papel")
    for _, item in ipairs({
        { "ESP ativado", true, function(value) SetVisualsEnabled(value) end },
        { "Mostrar nomes", true, function(value) ShowNames = value end },
        { "Mostrar distância", true, function(value) ShowDistance = value end },
        { "Mostrar vida", true, function(value) ShowHealth = value end },
        { "Highlight no corpo", true, function(value) ShowHighlights = value end },
        { "Caixa (box)", false, function(value) ShowBoxes = value end },
    }) do
        EspSection:AddToggle({
            Name = item[1],
            Default = item[2],
            Callback = item[3],
        })
    end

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
    for _, roleName in ipairs({ "Murderer", "Sheriff", "Innocent" }) do
        RoleFilterSection:AddToggle({
            Name = "Mostrar " .. roleName,
            Default = RoleShow[roleName],
            Callback = function(value)
                RoleShow[roleName] = value
            end,
        })
    end

    local RoleColorSection = Visuals:AddSection("Cores por papel")
    local colorNames = {}
    for colorName in pairs(RoleColorOptions) do
        colorNames[#colorNames + 1] = colorName
    end
    table.sort(colorNames)

    local RoleDefaultColor = { Murderer = "Vermelho", Sheriff = "Azul", Innocent = "Verde" }
    for roleName, defaultColor in pairs(RoleDefaultColor) do
        RoleColorSection:AddDropdown({
            Name = "Cor do " .. roleName,
            Options = colorNames,
            Default = defaultColor,
            Callback = function(value)
                local color = RoleColorOptions[type(value) == "table" and value[1] or value]
                if color then
                    RoleColors[roleName] = color
                end
            end,
        })
    end

    -- ESP do revolver largado
    local function GetMap()
        for _, obj in ipairs(workspace:GetChildren()) do
            if obj:FindFirstChild("CoinContainer") and obj:FindFirstChild("Spawns") then
                return obj
            end
        end
    end

    FindGunDrop = function()
        local map = GetMap()
        return map and map:FindFirstChild("GunDrop")
    end

    GunDropTouchPart = function(gunDrop)
        return gunDrop:FindFirstChild("Handle")
            or gunDrop:FindFirstChildWhichIsA("BasePart", true)
            or gunDrop
    end

    GunDropPosition = function(gunDrop)
        local part = gunDrop:FindFirstChildWhichIsA("BasePart", true)
        if part then
            return part.Position
        end
        local okPivot, pivot = pcall(function()
            return gunDrop:GetPivot().Position
        end)
        return okPivot and pivot or nil
    end

    local function DestroyWeaponESP(gunDrop)
        local objects = WeaponESPObjects[gunDrop]
        if objects then
            for _, object in pairs(objects) do
                object:Destroy()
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
            return
        end

        local root = GetRoot()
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
        if position and root and (position - root.Position).Magnitude > MaxWeaponDistance then
            DestroyWeaponESP(gunDrop)
            return
        end

        AddWeaponESP(gunDrop, position and root and (position - root.Position).Magnitude)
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

    local WeaponEspSection = Visuals:AddSection("Revolver no chão (GunDrop)")
    WeaponEspSection:AddToggle({
        Name = "ESP do revolver",
        Default = false,
        Callback = function(value)
            WeaponESPEnabled = value
            if not value then
                ClearWeaponESP()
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

    Visuals:AddSection("Destaque"):AddToggle({
        Name = "Rainbow em si mesmo",
        Default = false,
        Callback = function(value)
            RainbowSelfEnabled = value
            SetRainbowHighlight(value)
        end,
    })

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
        if object.Name == "GunDrop" then
            DestroyWeaponESP(object)
        end
    end)

    SetVisualsEnabled(true)
end

----------------------------------------------------------------------
-- MOVEMENT
----------------------------------------------------------------------

do
    local MovementEnabled = false
    local InfiniteJump = false
    local Noclip = false
    local AirBoostPower = 90
    local WalkSpeed = 16
    local JumpPower = 50
    local DefaultWalkSpeed = 16
    local DefaultJumpPower = 50
    local OriginalCollision = {}

    local function SetCollision(state)
        local character = LocalPlayer.Character
        if not character then return end
        if not state then
            for _, part in ipairs(character:GetDescendants()) do
                if part:IsA("BasePart") then
                    if OriginalCollision[part] == nil then
                        OriginalCollision[part] = part.CanCollide
                    end
                    part.CanCollide = false
                end
            end
        else
            for part, canCollide in pairs(OriginalCollision) do
                if part and part.Parent then
                    part.CanCollide = canCollide
                end
            end
            table.clear(OriginalCollision)
        end
    end

    local function ApplyMovement()
        local humanoid = GetHumanoid()
        if not humanoid then
            return
        end

        humanoid.UseJumpPower = true
        humanoid.WalkSpeed = MovementEnabled and WalkSpeed or DefaultWalkSpeed
        humanoid.JumpPower = MovementEnabled and JumpPower or DefaultJumpPower
    end

    local function ApplyAirBoost()
        local root = GetRoot()
        local humanoid = GetHumanoid()
        if not root or not humanoid then
            return
        end

        local move = humanoid.MoveDirection
        if move.Magnitude < 0.05 then
            return
        end

        local flat = Vector3.new(move.X, 0, move.Z)
        if flat.Magnitude < 0.05 then
            return
        end
        flat = flat.Unit * AirBoostPower

        local velocity = root.AssemblyLinearVelocity
        root.AssemblyLinearVelocity = Vector3.new(flat.X, velocity.Y, flat.Z)
    end

    RunService.Heartbeat:Connect(function()
        if MovementEnabled then
            ApplyMovement()
        end
        if Noclip then
            SetCollision(false)
        end
        if AirBoost then
            local humanoid = GetHumanoid()
            if humanoid
                and humanoid.FloorMaterial == Enum.Material.Air
                and humanoid.MoveDirection.Magnitude > 0.05
            then
                ApplyAirBoost()
            end
        end
    end)

    UserInputService.JumpRequest:Connect(function()
        if not MovementEnabled then
            return
        end
        if InfiniteJump then
            local humanoid = GetHumanoid()
            if humanoid then
                humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
            end
        end
        if AirBoost then
            ApplyAirBoost()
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
                SetCollision(true)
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
        Name = "Air Boost",
        Default = false,
        Callback = function(value)
            AirBoost = value
            Notify("Air Boost: " .. (value and "ON" or "OFF"), value and "success" or "info")
        end,
    })
    MovementSection:AddSlider({
        Name = "Velocidade do Air Boost",
        Min = 30,
        Max = 250,
        Default = 90,
        Increment = 5,
        Suffix = " studs/s",
        Callback = function(value)
            AirBoostPower = value
        end,
    })
    MovementSection:AddToggle({
        Name = "Noclip",
        Default = false,
        Callback = function(value)
            Noclip = value and MovementEnabled
            if not Noclip then
                SetCollision(true)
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
            AirBoost = false
            WalkSpeed = DefaultWalkSpeed
            JumpPower = DefaultJumpPower
            AirBoostPower = 90
            SetCollision(true)
            ApplyMovement()
            Notify("Velocidade, salto, boost e colisão restaurados.", "success")
        end,
    })
end

----------------------------------------------------------------------
-- COMBAT
----------------------------------------------------------------------

do
    CombatState = {
        TargetMode = "Murderer",
        Priority = "Mais próximo",
        Range = 400,
        IgnoreFriends = true,
        IgnoreDead = true,
    }

    local IgnoreWalls = false
    local SilentAim = false
    local ShootOnHit = false
    local AimHeight = 1.5
    local GrabNoTeleport = true

    AutoGrab = false
    GrabBusy = false
    local AutoShot = false
    local AutoThrow = false
    local TargetLock = false
    local TargetHighlightEnabled = false
    local TargetHighlight
    local CurrentTarget

    local ShootRange = 1000
    local LeadScale = 1

    local ThrowMode = "Mais próximo"
    local ThrowRange = 150
    local ThrowDisguise = 0.15
    local ThrowSpeed = 150
    local ThrowGravity = 0.35
    local ThrowBusy = false

    local RoleWeight = { Murderer = 3, Sheriff = 2, Innocent = 0 }

    local function GetLocalTool(name)
        local character = LocalPlayer.Character
        local backpack = LocalPlayer:FindFirstChildOfClass("Backpack")
        return (character and character:FindFirstChild(name)) or (backpack and backpack:FindFirstChild(name))
    end

    local function Equip(name)
        local humanoid = GetHumanoid()
        local tool = humanoid and GetLocalTool(name)
        if not tool then
            return nil
        end

        if tool.Parent ~= LocalPlayer.Character then
            pcall(function()
                humanoid:EquipTool(tool)
            end)
            task.wait(0.08)
        end

        return tool
    end

    local function AimPosition(player)
        local character = player and player.Character
        local root = character and character:FindFirstChild("HumanoidRootPart")
        if root then
            return root.Position + Vector3.new(0, AimHeight, 0)
        end

        local okPivot, pivot = pcall(function()
            return character:GetPivot()
        end)
        return okPivot and (pivot.Position + Vector3.new(0, AimHeight, 0)) or nil
    end

    local function AimAt(player)
        local camera = workspace.CurrentCamera
        local position = AimPosition(player)
        if not camera or not position then
            return false
        end

        camera.CFrame = CFrame.lookAt(camera.CFrame.Position, position)
        return true
    end

    local WallParams = RaycastParams.new()
    pcall(function()
        WallParams.FilterType = Enum.RaycastFilterType.Exclude
    end)
    WallParams.IgnoreWater = true

    local function WallCheck(targetCharacter)
        local character = LocalPlayer.Character
        local targetRoot = targetCharacter and targetCharacter:FindFirstChild("HumanoidRootPart")
        local origin = character and character:FindFirstChild("HumanoidRootPart")
        if not origin or not targetRoot then
            return true
        end

        WallParams.FilterDescendantsInstances = { character }
        local result = workspace:Raycast(origin.Position, targetRoot.Position - origin.Position, WallParams)
        return not result or result.Instance:IsDescendantOf(targetCharacter)
    end

    local FriendCache = {}

    local function IsFriend(player)
        if not CombatState.IgnoreFriends then
            return false
        end

        local cached = FriendCache[player.UserId]
        if cached and os.clock() - cached.at < 15 then
            return cached.value
        end

        local okFriend, value = pcall(function()
            return LocalPlayer:IsFriendsWith(player.UserId)
        end)
        value = okFriend and value or false

        FriendCache[player.UserId] = { value = value, at = os.clock() }
        return value
    end

    -- sem FOV: pega sempre o melhor alvo por pontuação (distância / vida / papel)
    local function FindTarget(wallbang, maxDistance)
        local myRoot = GetRoot()
        if not myRoot or not workspace.CurrentCamera then
            return nil
        end

        local limit = maxDistance or CombatState.Range
        local best, bestScore = nil, math.huge

        for _, player in ipairs(Players:GetPlayers()) do
            local character = player.Character
            local humanoid = character and character:FindFirstChildOfClass("Humanoid")
            local root = character and character:FindFirstChild("HumanoidRootPart")

            if player ~= LocalPlayer and humanoid and root
                and (not CombatState.IgnoreDead or humanoid.Health > 0)
            then
                local role = GetMM2Role(player)
                local mode = CombatState.TargetMode
                local distance = (root.Position - myRoot.Position).Magnitude

                if (mode == "Qualquer jogador" or role == mode)
                    and distance <= limit
                    and not IsFriend(player)
                    and (wallbang or IgnoreWalls or WallCheck(character))
                then
                    local score = distance
                    if CombatState.Priority == "Menor vida" then
                        score = humanoid.Health + (distance / 1000)
                    elseif CombatState.Priority == "Papel mais perigoso" then
                        score = ((10 - (RoleWeight[role] or 0) * 3) * 100) + distance
                    end

                    if score < bestScore then
                        best, bestScore = player, score
                    end
                end
            end
        end

        return best
    end

    -- arremesso: sempre a pessoa mais próxima (ou mais longe, se pedido)
    local function FindThrowTarget(farthest)
        local myRoot = GetRoot()
        if not myRoot then
            return nil
        end

        local best, bestDistance = nil, farthest and -1 or math.huge

        for _, player in ipairs(Players:GetPlayers()) do
            local character = player.Character
            local humanoid = character and character:FindFirstChildOfClass("Humanoid")
            local root = character and character:FindFirstChild("HumanoidRootPart")

            if player ~= LocalPlayer and humanoid and root and humanoid.Health > 0 and not IsFriend(player) then
                local distance = (root.Position - myRoot.Position).Magnitude
                if distance <= ThrowRange then
                    if farthest and distance > bestDistance then
                        best, bestDistance = player, distance
                    elseif not farthest and distance < bestDistance then
                        best, bestDistance = player, distance
                    end
                end
            end
        end

        return best
    end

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
            return
        end

        local center = button.AbsolutePosition + (button.AbsoluteSize / 2)
        VirtualInputManager:SendMouseButtonEvent(center.X, center.Y, 0, true, game, 0)
        task.wait(0.03)
        VirtualInputManager:SendMouseButtonEvent(center.X, center.Y, 0, false, game, 0)
    end

    local function StabOnce(knife)
        local stabRemote = knife:FindFirstChild("Stab")
        if stabRemote and stabRemote:IsA("RemoteEvent") then
            local ok = pcall(function()
                stabRemote:FireServer("Slash")
            end)
            if not ok then
                pcall(function()
                    stabRemote:FireServer()
                end)
            end
            return
        end
        pcall(function()
            knife:Activate()
        end)
    end

    local function EquipKnife(waitSeconds)
        local knife = GetLocalTool("Knife")
        if not knife then
            return nil
        end
        if knife.Parent ~= LocalPlayer.Character then
            Equip("Knife")
            local waited = 0
            while knife.Parent ~= LocalPlayer.Character and waited < (waitSeconds or 0.4) do
                task.wait(0.03)
                waited += 0.03
            end
        end
        return knife
    end

    DoStab = function()
        local target = FindTarget(false, StabRange)
        if target then
            AimAt(target)
        end
        local knife = EquipKnife(0.4)
        if not knife then
            Notify("Faca não encontrada (precisas ser Murderer).", "warning")
            return
        end
        if knife.Parent ~= LocalPlayer.Character then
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
        return gun and gun.Parent == LocalPlayer.Character and not IsReloading(gun) and HasAmmo(gun)
    end

    local function GetShootOrigin()
        local character = LocalPlayer.Character
        local hand = character and character:FindFirstChild("RightHand")
        local root = character and character:FindFirstChild("HumanoidRootPart")
        return hand and hand.Position or (root and root.Position)
    end

    -- predição por ping (revolver é hitscan no servidor)
    local function GetPredictedPosition(target)
        local character = target and target.Character
        local torso = character and (character:FindFirstChild("UpperTorso") or character:FindFirstChild("HumanoidRootPart"))
        if not torso then
            return nil
        end

        local ping = LocalPlayer:GetNetworkPing()
        local t = ping * LeadScale + 0.03
        return torso.Position + torso.AssemblyLinearVelocity * t + Vector3.new(0, AimHeight, 0)
    end

    -- predição balística da faca: resolve o tempo de voo por iteração,
    -- convergindo para o ponto de interceptação mesmo com o alvo em movimento
    local function PredictProjectile(target, speed, origin)
        local character = target and target.Character
        local torso = character and (character:FindFirstChild("UpperTorso") or character:FindFirstChild("HumanoidRootPart"))
        if not torso then
            return nil
        end

        local originPos = origin or GetShootOrigin() or torso.Position
        local velocity = torso.AssemblyLinearVelocity
        local ping = LocalPlayer:GetNetworkPing()
        local throwSpeed = math.max(speed or 150, 20)

        -- itera o tempo de voo: estima o ponto futuro e recalcula com a nova distância
        local t = (torso.Position - originPos).Magnitude / throwSpeed
        for _ = 1, 3 do
            local point = torso.Position + velocity * (t + ping)
            t = (point - originPos).Magnitude / throwSpeed
        end

        local totalT = t + ping
        local predicted = torso.Position + velocity * totalT
        predicted += Vector3.new(0, AimHeight + (0.5 * 196.2 * ThrowGravity * totalT * totalT), 0)
        return predicted
    end

    local function ShootAt(target)
        local gun = Equip("Gun")
        if not CanShoot(gun) then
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

    ShootTarget = function(wallbang)
        local gun = GetLocalTool("Gun")
        if not gun then
            Notify("Arma não encontrada (precisas ser Sheriff).", "warning")
            return
        end
        if gun.Parent ~= LocalPlayer.Character then
            Equip("Gun")
        end

        local target = FindTarget(wallbang, wallbang and 5000 or ShootRange)
        if not target then
            Notify(wallbang and "Nenhum alvo para wallbang." or "Nenhum alvo no alcance do tiro.", "info")
            return
        end

        ShootAt(target)
    end

    DoThrowKnife = function(silent)
        if ThrowBusy then
            return
        end

        local target = FindThrowTarget(ThrowMode == "Mais longe")
        if not target then
            if not silent then
                Notify("Nenhum jogador no alcance do arremesso.", "info")
            end
            return
        end

        if not GetLocalTool("Knife") then
            if not silent then
                Notify("Faca não encontrada (precisas ser Murderer).", "warning")
            end
            return
        end

        ThrowBusy = true
        task.spawn(function()
            local knife = EquipKnife(0.5)
            if not knife or knife.Parent ~= LocalPlayer.Character then
                ThrowBusy = false
                return
            end

            local events = knife:FindFirstChild("Events")
            local throwRemote = events and events:FindFirstChild("KnifeThrown")
            local originPos = GetShootOrigin()

            if not throwRemote or not originPos then
                local button = FindGuiButton("throw")
                if not button then
                    if not silent then
                        Notify("Botão de arremesso não encontrado.", "warning")
                    end
                    ThrowBusy = false
                    return
                end
                if not silent then
                    AimAt(target)
                end
                task.wait(math.max(ThrowDisguise, 0.02))
                ClickButton(button)
                task.wait(0.1)
                ThrowBusy = false
                return
            end

            local targetPos = PredictProjectile(target, ThrowSpeed, originPos) or AimPosition(target)
            if not targetPos then
                ThrowBusy = false
                return
            end

            if not silent then
                AimAt(target)
            end
            task.wait(math.max(ThrowDisguise, 0.02))
            pcall(function()
                throwRemote:FireServer(CFrame.new(originPos), CFrame.new(targetPos))
            end)
            task.wait(0.1)
            ThrowBusy = false
        end)
    end

    -- grab do revolver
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
        local backpack = LocalPlayer:FindFirstChildOfClass("Backpack")
        if not root or not backpack then
            return false
        end

        GrabBusy = true
        local previousPivot = character:GetPivot()
        local got = false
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

        if not got and not GrabNoTeleport then
            local position = GunDropPosition(gunDrop)
            if position then
                local connection = backpack.ChildAdded:Connect(function(child)
                    if child.Name == "Gun" then
                        got = true
                    end
                end)

                pcall(function()
                    character:MoveTo(position)
                end)

                local start = os.clock()
                while os.clock() - start < 2.5 and not got do
                    if GetLocalTool("Gun") then
                        got = true
                    end
                    task.wait(0.05)
                end
                connection:Disconnect()
            end
        end

        if character.Parent then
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

    ToggleAutoShot = function()
        AutoShot = not AutoShot
        Notify("Auto Shot: " .. (AutoShot and "ON" or "OFF"), AutoShot and "success" or "info")
    end

    ToggleAutoGrab = function()
        AutoGrab = not AutoGrab
        Notify("Auto Grab Revolver: " .. (AutoGrab and "ON" or "OFF"), AutoGrab and "success" or "info")
    end

    ToggleAutoThrow = function()
        AutoThrow = not AutoThrow
        Notify("Auto Throw Knife: " .. (AutoThrow and "ON" or "OFF"), AutoThrow and "success" or "info")
    end

    ToggleTargetLock = function()
        TargetLock = not TargetLock
        Notify("Target Lock: " .. (TargetLock and "ON" or "OFF"), TargetLock and "success" or "info")
    end

    ToggleCrosshair = function()
        CrosshairEnabled = not CrosshairEnabled
        Notify("Crosshair: " .. (CrosshairEnabled and "ON" or "OFF"), "info")
    end

    local function FindNearestInRange(maxRange)
        local myRoot = GetRoot()
        if not myRoot then
            return nil
        end

        local best, bestDistance = nil, math.huge
        for _, player in ipairs(Players:GetPlayers()) do
            local character = player.Character
            local humanoid = character and character:FindFirstChildOfClass("Humanoid")
            local root = character and character:FindFirstChild("HumanoidRootPart")

            if player ~= LocalPlayer and humanoid and root and humanoid.Health > 0 and not IsFriend(player) then
                local distance = (root.Position - myRoot.Position).Magnitude
                if distance <= maxRange and distance < bestDistance then
                    best, bestDistance = player, distance
                end
            end
        end
        return best
    end

    -- AUTO STAB: alvo mais próximo, aim antes, cooldown entre facadas
    local LastStab = 0
    task.spawn(function()
        while true do
            if AutoStab and LocalPlayer.Character and os.clock() - LastStab >= StabCooldown then
                local humanoid = GetHumanoid()
                if humanoid and humanoid.Health > 0 then
                    local target = FindNearestInRange(StabRange)
                    if target then
                        local knife = EquipKnife(0.35)
                        if knife and knife.Parent == LocalPlayer.Character then
                            AimAt(target)
                            StabOnce(knife)
                            LastStab = os.clock()
                        end
                    end
                end
            end
            task.wait(0.05)
        end
    end)

    task.spawn(function()
        local lastShot = 0
        while true do
            if AutoShot and LocalPlayer.Character then
                local gun = GetLocalTool("Gun")
                if gun and gun.Parent ~= LocalPlayer.Character then
                    Equip("Gun")
                end

                if CanShoot(gun) and os.clock() - lastShot >= 0.14 then
                    local target = FindTarget(false, ShootRange)
                    if target then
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
            if AutoThrow and LocalPlayer.Character and not ThrowBusy
                and GetLocalTool("Knife") and FindThrowTarget(ThrowMode == "Mais longe")
            then
                DoThrowKnife(true)
                task.wait(0.9)
            end
            task.wait(0.1)
        end
    end)

    task.spawn(function()
        while true do
            if AutoGrab and LocalPlayer.Character and not GrabBusy and not GetLocalTool("Gun") and FindGunDrop() then
                DoGrabGun(true)
                task.wait(0.8)
            end
            task.wait(0.5)
        end
    end)

    task.spawn(function()
        while true do
            if TargetHighlightEnabled or TargetLock then
                CurrentTarget = FindTarget(false, CombatState.Range)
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

    UserInputService.InputBegan:Connect(function(input, gameProcessed)
        if gameProcessed or not SilentAim or not GetLocalTool("Gun") then
            return
        end
        if input.UserInputType ~= Enum.UserInputType.MouseButton1
            and input.UserInputType ~= Enum.UserInputType.Touch
        then
            return
        end

        local target = FindTarget(false, ShootRange)
        if target then
            ShootAt(target)
        end
    end)

    task.spawn(function()
        while true do
            if ShootOnHit and LocalPlayer.Character
                and UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1)
            then
                local gun = GetLocalTool("Gun")
                if CanShoot(gun) then
                    local target = FindTarget(false, ShootRange)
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
    for _, item in ipairs({
        { "Alcance", 25, 800, 400, 5, " studs", function(value) CombatState.Range = value end },
        { "Alcance do tiro", 100, 3000, 1000, 50, " studs", function(value) ShootRange = value end },
        { "Altura da mira", 0, 3, 1.5, 0.1, " studs", function(value) AimHeight = value end },
        { "Antecipação por ping", 0, 3, 1, 0.05, " x", function(value) LeadScale = value end },
    }) do
        TargetSection:AddSlider({
            Name = item[1],
            Min = item[2],
            Max = item[3],
            Default = item[4],
            Increment = item[5],
            Suffix = item[6],
            Callback = item[7],
        })
    end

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
        Max = 400,
        Default = 150,
        Increment = 5,
        Suffix = " studs",
        Callback = function(value)
            ThrowRange = value
        end,
    })
    ThrowSection:AddSlider({
        Name = "Velocidade da faca",
        Min = 40,
        Max = 400,
        Default = 150,
        Increment = 10,
        Suffix = " studs/s",
        Hint = "usada no lead do arremesso",
        Callback = function(value)
            ThrowSpeed = value
        end,
    })
    ThrowSection:AddSlider({
        Name = "Compensação de gravidade",
        Min = 0,
        Max = 1.5,
        Default = 0.35,
        Increment = 0.05,
        Callback = function(value)
            ThrowGravity = value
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
            GrabNoTeleport = value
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
            ShootTarget(false)
        end,
    })
    ActionSection:AddButton({
        Name = "Throw Knife",
        Icon = "navigation",
        Hint = "mira e arremessa na pessoa mais próxima",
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
    StabCombatSection:AddSlider({
        Name = "Cooldown da facada",
        Min = 0.15,
        Max = 1,
        Default = 0.35,
        Increment = 0.05,
        Suffix = " s",
        Callback = function(value)
            StabCooldown = value
        end,
    })

    local AutoSection = Combat:AddSection("Automação")
    for _, item in ipairs({
        { "Auto Shot", "zap", ToggleAutoShot },
        { "Auto Grab Revolver", "crosshair", ToggleAutoGrab },
        { "Auto Throw Knife", "send", ToggleAutoThrow },
    }) do
        AutoSection:AddButton({
            Name = item[1],
            Icon = item[2],
            Hint = "alterna automático",
            Callback = item[3],
        })
    end
end

----------------------------------------------------------------------
-- ANIMAÇÕES
----------------------------------------------------------------------

do
    -- ordem dos campos: idle|walk|run|jump|fall|climb|sit|swim|swimidle
    local ANIM_KEYS = { "idle", "walk", "run", "jump", "fall", "climb", "sit", "swim", "swimidle" }

    local ANIM_PACKS = {
        { "Padrão (R15)", "507766666,507766951,507766388|507777826|507767714|507765000|507767968|507765644|507768375|913376220|913402848" },
        { "Astronauta", "891621366,891633237,1047759695|891636393|891636393|891627522|891617961|891609353|891621366|891639666|891663592" },
        { "Bubbly", "910004836,910009958,1018536639|910034870|910025107|910016857|910001910|909997997|910004836|910028158|910030921" },
        { "Cartoon", "742637544,742638445,885477856|742640026|742638842|742637942|742637151|742636889|742637544|742639220|742639812" },
        { "Idoso", "845397899,845400520,901160519|845403856|845386501|845398858|845396048|845392038|845397899|845401742|845403127" },
        { "Cavaleiro", "657595757,657568135,885499184|657552124|657564596|658409194|657600338|658360781|657595757|657560551|657557095" },
        { "Levitação", "616006778,616008087,886862142|616013216|616010382|616008936|616005863|616003713|616006778|616011509|616012453" },
        { "Mago", "707742142,707855907,885508740|707897309|707861613|707853694|707829716|707826056|707742142|707876443|707894699" },
        { "Ninja", "656117400,656118341,886742569|656121766|656118852|656117878|656115606|656114359|656117400|656119721|656121397" },
        { "Pirata", "750781874,750782770,885515365|750785693|750783738|750782230|750780242|750779899|750781874|750784579|750785176" },
        { "Robô", "616088211,616089559,885531463|616095330|616091570|616090535|616087089|616086039|616088211|616092998|616094091" },
        { "Rthro", "2510197257,2510196951,3711062489|2510202577|2510198475|2510197830|2510195892|2510192778|2510197257|2510199791|2510201162" },
        { "Estiloso", "616136790,616138447,886888594|616146177|616140816|616139451|616134815|616133594|616136790|616143378|616144772" },
        { "Super-herói", "616111295,616113536,885535855|616122287|616117076|616115533|616108001|616104706|616111295|616119360|616120861" },
        { "Brinquedo", "782841498,782845736,980952228|782843345|782842708|782847020|782846423|782843869|782841498|782844582|782845186" },
        { "Vampiro", "1083445855,1083450166,1088037547|1083473930|1083462077|1083455352|1083443587|1083439238|1083445855|1083464683|1083467779" },
        { "Lobisomem", "1083195517,1083214717,1099492820|1083178339|1083216690|1083218792|1083189019|1083182000|1083195517|1083222527|1083225406" },
        { "Zumbi", "616158929,616160636,885545458|616168032|616163682|616161997|616157476|616156119|616158929|616165109|616166655" },
    }

    local function ParsePack(text)
        local ids, index = {}, 0
        for part in string.gmatch(text, "[^|]+") do
            index += 1
            local list = {}
            for id in string.gmatch(part, "%d+") do
                list[#list + 1] = id
            end
            ids[ANIM_KEYS[index]] = list
        end
        return ids
    end

    local AnimEnabled = false
    local AnimSelected = 1
    local AnimMoving = "run"
    local AnimHumanoid, Animator, AnimScript
    local AnimTracks, AnimTrackSet, AnimKey = {}, {}, nil
    local AnimHoldUntil = 0
    local AnimBoundCharacter
    local AnimLabel

    local function AnimClear()
        for _, track in pairs(AnimTracks) do
            pcall(function()
                track:Stop(0)
            end)
        end
        AnimTracks, AnimTrackSet, AnimKey = {}, {}, nil
    end

    local function StopAllTracks()
        if not Animator then
            return
        end
        for _, track in ipairs(Animator:GetPlayingAnimationTracks()) do
            pcall(function()
                track:Stop(0)
            end)
        end
    end

    local function AnimGet(key)
        if AnimTracks[key] then
            return AnimTracks[key]
        end

        local ids = ParsePack(ANIM_PACKS[AnimSelected][2])[key]
        if not ids or #ids == 0 then
            return nil, "sem id para " .. tostring(key)
        end

        local animation = Instance.new("Animation")
        animation.AnimationId = "rbxassetid://" .. ids[math.random(1, #ids)]

        local okTrack, track = pcall(function()
            return Animator:LoadAnimation(animation)
        end)
        if not okTrack or not track then
            return nil, animation.AnimationId
        end

        -- Movement: as animações do Animate ficam desligadas, então nada compete
        track.Priority = Enum.AnimationPriority.Movement
        track.Looped = key ~= "jump"
        AnimTracks[key] = track
        AnimTrackSet[track] = true
        return track
    end

    local function AnimPlay(key)
        if not AnimEnabled or not Animator or not key or AnimKey == key then
            return
        end

        local old = AnimTracks[AnimKey]
        if old then
            old:Stop(0.15)
        end
        if key == "idle" then
            AnimTracks.idle = nil
        end

        local track = AnimGet(key)
        if track then
            pcall(function()
                track:Play(0.15)
            end)
        end
        AnimKey = key
    end

    local function AnimDesired()
        if not AnimHumanoid or AnimHumanoid.Health <= 0 then
            return nil
        end

        local state = AnimHumanoid:GetState()

        if state == Enum.HumanoidStateType.Swimming then
            return AnimHumanoid.MoveDirection.Magnitude > 0.05 and "swim" or "swimidle"
        end
        if state == Enum.HumanoidStateType.Climbing then
            return "climb"
        end
        if state == Enum.HumanoidStateType.Freefall then
            return "fall"
        end
        if state == Enum.HumanoidStateType.Jumping then
            return "jump"
        end
        if state == Enum.HumanoidStateType.Seated then
            return "sit"
        end
        if AnimHumanoid.MoveDirection.Magnitude > 0.05 then
            return AnimMoving
        end
        return "idle"
    end

    -- há alguma animação externa (emote) em prioridade alta a tocar?
    local function IsForeignHighPriorityTrack()
        if not Animator then
            return false
        end
        for _, track in ipairs(Animator:GetPlayingAnimationTracks()) do
            if track.IsPlaying and not AnimTrackSet[track] then
                local priority = track.Priority
                if priority == Enum.AnimationPriority.Action
                    or priority == Enum.AnimationPriority.Action2
                    or priority == Enum.AnimationPriority.Action3
                    or priority == Enum.AnimationPriority.Action4
                then
                    return true
                end
            end
        end
        return false
    end

    HasEmoteTrack = function()
        return IsForeignHighPriorityTrack()
    end

    HoldForEmote = function(seconds)
        if not AnimEnabled then
            return
        end

        -- Durante o emote, liberta o Animate do Roblox para o sistema
        -- normal do jogo conseguir iniciar e manter a animação do emote.
        AnimHoldUntil = os.clock() + (seconds or 2.5)
        if AnimKey ~= nil then
            AnimClear()
        end
        if AnimScript then
            AnimScript.Disabled = false
        end
    end

    local function AnimApply(index)
        if not Animator or not AnimHumanoid or not AnimHumanoid.Parent then
            Notify("Personagem ainda não carregou, tenta outra vez.", "warning")
            return
        end

        AnimSelected = index
        AnimEnabled = true
        AnimHoldUntil = 0
        AnimClear()

        if AnimScript and not AnimScript.Disabled then
            AnimScript.Disabled = true
        end
        StopAllTracks()

        local key = AnimDesired() or "idle"
        local track, failedId = AnimGet(key)
        if not track then
            Notify("Falha ao carregar " .. ANIM_PACKS[index][1] .. " (" .. tostring(failedId) .. ").", "warning")
            return
        end

        pcall(function()
            track:Play(0.1)
        end)
        AnimKey = key
        Notify("Animações: " .. ANIM_PACKS[index][1], "success")
    end

    local function AnimRestore()
        AnimEnabled = false
        AnimHoldUntil = 0
        AnimClear()
        StopAllTracks()
        if AnimScript then
            AnimScript.Disabled = false
        end
        Notify("Animações restauradas.", "info")
    end

    local function AnimBind(character)
        AnimClear()
        AnimHumanoid = character:WaitForChild("Humanoid", 10)
        if not AnimHumanoid then
            return
        end

        Animator = AnimHumanoid:FindFirstChildOfClass("Animator")
        if not Animator then
            Animator = Instance.new("Animator")
            Animator.Parent = AnimHumanoid
        end

        AnimScript = character:FindFirstChild("Animate")
        if AnimScript and AnimEnabled then
            AnimScript.Disabled = true
        end

        AnimBoundCharacter = character
    end

    if LocalPlayer.Character then
        task.spawn(AnimBind, LocalPlayer.Character)
    end
    LocalPlayer.CharacterAdded:Connect(function(character)
        task.spawn(AnimBind, character)
    end)

    RunService.Heartbeat:Connect(function()
        if not AnimEnabled then
            return
        end

        if not AnimHumanoid or not Animator or not AnimHumanoid.Parent then
            local character = LocalPlayer.Character
            if character and character ~= AnimBoundCharacter then
                task.spawn(AnimBind, character)
            end
            return
        end

        -- Se uma animação de ação externa estiver ativa, mantém o pacote
        -- personalizado suspenso. Isto evita que o movimento corte o emote.
        local foreignActionPlaying = IsForeignHighPriorityTrack()
        if foreignActionPlaying then
            AnimHoldUntil = math.max(AnimHoldUntil, os.clock() + 0.25)
        end

        if os.clock() < AnimHoldUntil then
            if AnimKey ~= nil then
                AnimClear()
            end
            -- Não desativar o Animate enquanto o emote está a decorrer.
            if AnimScript and AnimScript.Disabled then
                AnimScript.Disabled = false
            end
        else
            -- Retoma o controlo das animações personalizadas apenas depois
            -- de o emote/ação externa terminar.
            if AnimScript and not AnimScript.Disabled then
                AnimScript.Disabled = true
            end
            local wanted = AnimDesired()
            if wanted then
                AnimPlay(wanted)
            end
        end

        if AnimLabel then
            AnimLabel.Set(ANIM_PACKS[AnimSelected][1] .. " | " .. (AnimKey or "-"))
        end
    end)

    AnimLabel = Anims:AddSection("Ativo"):AddLabel("Nenhum pacote")

    local AnimPackSection = Anims:AddSection("Pacotes")
    for index, pack in ipairs(ANIM_PACKS) do
        AnimPackSection:AddButton({
            Name = pack[1],
            Icon = "user",
            Callback = function()
                AnimApply(index)
            end,
        })
    end

    Anims:AddSection("Restaurar"):AddButton({
        Name = "Padrão do jogo",
        Icon = "rotate-ccw",
        Hint = "devolve as animações originais",
        Callback = AnimRestore,
    })
end

----------------------------------------------------------------------
-- GUI EM JOGO + ROUND TIMER
----------------------------------------------------------------------

do
    ActionGui = SafeParent(Instance.new("ScreenGui"))
    ActionGui.Name = "MugiHubActionGui"
    ActionGui.ResetOnSpawn = false
    ActionGui.IgnoreGuiInset = true
    ActionGui.DisplayOrder = 9999

    CrosshairFrame = Instance.new("Frame")
    CrosshairFrame.Name = "Crosshair"
    CrosshairFrame.AnchorPoint = Vector2.new(0.5, 0.5)
    CrosshairFrame.Position = UDim2.fromScale(0.5, 0.5)
    CrosshairFrame.Size = UDim2.fromOffset(26, 26)
    CrosshairFrame.BackgroundTransparency = 1
    CrosshairFrame.ZIndex = 21
    CrosshairFrame.Parent = ActionGui

    local crossV = Instance.new("Frame", CrosshairFrame)
    crossV.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
    crossV.BorderSizePixel = 0
    crossV.AnchorPoint = Vector2.new(0.5, 0)
    crossV.Position = UDim2.fromScale(0.5, 0)
    crossV.Size = UDim2.fromOffset(2, 26)

    local crossH = Instance.new("Frame", CrosshairFrame)
    crossH.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
    crossH.BorderSizePixel = 0
    crossH.AnchorPoint = Vector2.new(0, 0.5)
    crossH.Position = UDim2.fromScale(0, 0.5)
    crossH.Size = UDim2.fromOffset(26, 2)

    local ActionButtons = {}
    local ActionOrder = {}
    local ButtonHandles = {}
    local ButtonSizes = {}
    local ButtonPositions = {}
    local ButtonVisibility = {}
    local ButtonSize = 34
    local ButtonTransparency = 0.3
    local ActionGuiVisible = false
    local ActionGuiLocked = true

    local RefreshActionGui

    RunService.RenderStepped:Connect(function()
        CrosshairFrame.Visible = CrosshairEnabled

        if RainbowHighlight then
            local hue = (os.clock() % 5) / 5
            RainbowHighlight.FillColor = Color3.fromHSV(hue, 1, 1)
            RainbowHighlight.OutlineColor = Color3.fromHSV((hue + 0.18) % 1, 1, 1)
        end
    end)

    local ActionFrame = Instance.new("Frame")
    ActionFrame.Name = "ActionPanel"
    ActionFrame.Size = UDim2.fromScale(1, 1)
    ActionFrame.BackgroundTransparency = 1
    ActionFrame.BorderSizePixel = 0
    ActionFrame.ZIndex = 50
    ActionFrame.Parent = ActionGui

    local ActionTitle = Instance.new("TextLabel")
    ActionTitle.Name = "Title"
    ActionTitle.BackgroundTransparency = 1
    ActionTitle.Size = UDim2.new(1, 0, 0, 20)
    ActionTitle.Font = Enum.Font.GothamBold
    ActionTitle.Text = "MugiHub GUI (arrasta quando desbloqueado)"
    ActionTitle.TextColor3 = Color3.fromRGB(235, 235, 245)
    ActionTitle.TextSize = 13
    ActionTitle.Visible = false
    ActionTitle.ZIndex = 60
    ActionTitle.Parent = ActionFrame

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
            ShootTarget(false)
        elseif name == "Wallbang" then
            ShootTarget(true)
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
        elseif name == "Crosshair" then
            ToggleCrosshair()
        elseif name == "ESP" then
            SetVisualsEnabled(not VisualsEnabled)
        elseif name == "Air Boost" then
            AirBoost = not AirBoost
            Notify("Air Boost: " .. (AirBoost and "ON" or "OFF"), AirBoost and "success" or "info")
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
        ActionOrder[#ActionOrder + 1] = name
        ButtonSizes[name] = Vector2.new(100, ButtonSize)
        ButtonPositions[name] = ButtonSlot(order)

        local button = Instance.new("TextButton")
        button.Name = name
        button.BackgroundColor3 = Color3.fromRGB(8, 10, 16)
        button.BackgroundTransparency = 0.35
        button.BorderSizePixel = 0
        button.Font = Enum.Font.GothamBold
        button.Text = name
        button.TextColor3 = Color3.fromRGB(240, 242, 255)
        button.TextSize = 13
        button.ZIndex = 50
        button.AnchorPoint = Vector2.new(0.5, 0.5)
        button.Size = UDim2.fromOffset(100, ButtonSize)
        button.Position = ButtonPositions[name]
        button.Parent = ActionFrame
        Instance.new("UICorner", button).CornerRadius = UDim.new(0, 7)

        local buttonStroke = Instance.new("UIStroke")
        buttonStroke.Color = Color3.fromRGB(120, 120, 120)
        buttonStroke.Transparency = 0.3
        buttonStroke.Thickness = 1
        buttonStroke.Parent = button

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
        handle.Visible = false
        handle.ZIndex = 60
        handle.Parent = button

        local resizing, resizeStart, resizeStartSize = false, nil, nil

        handle.InputBegan:Connect(function(input)
            if ActionGuiLocked then
                return
            end
            if input.UserInputType == Enum.UserInputType.MouseButton1
                or input.UserInputType == Enum.UserInputType.Touch
            then
                resizing = true
                resizeStart = input.Position
                resizeStartSize = ButtonSizes[name]
                input.Changed:Connect(function()
                    if input.UserInputState == Enum.UserInputState.End then
                        resizing = false
                    end
                end)
            end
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

        local dragging, dragMoved, dragStart, buttonStart = false, false, nil, nil

        button.InputBegan:Connect(function(input)
            if ActionGuiLocked then
                return
            end
            if input.UserInputType == Enum.UserInputType.MouseButton1
                or input.UserInputType == Enum.UserInputType.Touch
            then
                dragging, dragMoved = true, false
                dragStart = input.Position
                buttonStart = button.Position
                input.Changed:Connect(function()
                    if input.UserInputState == Enum.UserInputState.End then
                        dragging = false
                    end
                end)
            end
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

    local ACTION_NAMES = {
        "Shot", "Wallbang", "Grab Gun", "Throw Knife",
        "Auto Shot", "Auto Grab Gun", "Auto Throw Knife", "Target Lock",
        "Crosshair", "ESP",
    }

    for index, name in ipairs(ACTION_NAMES) do
        CreateActionButton(name, index)
    end

    local NextOrder = #ACTION_NAMES + 1
    for _, id in ipairs(EMOTES_OK) do
        CreateActionButton("Emote " .. id, NextOrder)
        NextOrder += 1
    end
    CreateActionButton("Emote ID", NextOrder)
    NextOrder += 1
    CreateActionButton("Emote Loop", NextOrder)
    NextOrder += 1
    CreateActionButton("Air Boost", NextOrder)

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
        ActionTitle.Visible = not ActionGuiLocked

        for name, button in pairs(ActionButtons) do
            button.Visible = ButtonVisibility[name]
            local size = ButtonSizes[name]
            button.Size = UDim2.fromOffset(math.floor(size.X), math.floor(size.Y))
            button.Position = ButtonPositions[name]
            button.BackgroundTransparency = ButtonTransparency
            ButtonHandles[name].Visible = not ActionGuiLocked and button.Visible
        end
    end

    local draggingPanel, dragStart, panelStart = false, nil, nil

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
        if not draggingPanel or ActionGuiLocked or input.UserInputType ~= Enum.UserInputType.MouseMovement then
            return
        end
        local delta = input.Position - dragStart
        ActionFrame.Position = UDim2.new(
            panelStart.X.Scale, panelStart.X.Offset + delta.X,
            panelStart.Y.Scale, panelStart.Y.Offset + delta.Y
        )
    end)

    -- ROUND TIMER na tela
    local TimerGui = SafeParent(Instance.new("ScreenGui"))
    TimerGui.Name = "MugiHubRoundTimer"
    TimerGui.ResetOnSpawn = false
    TimerGui.IgnoreGuiInset = true
    TimerGui.DisplayOrder = 9998

    local TimerLabel = Instance.new("TextLabel")
    TimerLabel.Name = "Timer"
    TimerLabel.AnchorPoint = Vector2.new(0.5, 0)
    TimerLabel.Position = UDim2.new(0.5, 0, 0, 10)
    TimerLabel.Size = UDim2.fromOffset(190, 36)
    TimerLabel.BackgroundColor3 = Color3.fromRGB(8, 10, 16)
    TimerLabel.BackgroundTransparency = 0.35
    TimerLabel.BorderSizePixel = 0
    TimerLabel.Font = Enum.Font.GothamBold
    TimerLabel.Text = "ROUND --:--"
    TimerLabel.TextColor3 = Color3.fromRGB(240, 242, 255)
    TimerLabel.TextSize = 20
    TimerLabel.Parent = TimerGui
    Instance.new("UICorner", TimerLabel).CornerRadius = UDim.new(0, 8)

    task.spawn(function()
        local warned = false
        while true do
            if RoundTimerVisible then
                TimerGui.Enabled = true
                local seconds = GetRoundSeconds()

                if seconds then
                    TimerLabel.Text = string.format("ROUND %d:%02d", math.floor(seconds / 60), math.floor(seconds % 60))
                    if seconds <= 30 then
                        TimerLabel.TextColor3 = Color3.fromRGB(255, 80, 80)
                        if seconds > 0 and not warned then
                            warned = true
                            Notify("30 segundos restantes!", "warning")
                        end
                    else
                        TimerLabel.TextColor3 = Color3.fromRGB(240, 242, 255)
                        warned = false
                    end
                else
                    TimerLabel.Text = "ROUND --:--"
                    TimerLabel.TextColor3 = Color3.fromRGB(240, 242, 255)
                    warned = false
                end
            else
                TimerGui.Enabled = false
            end
            task.wait(0.25)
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
        Default = 0.3,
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
    local QuickButtonNames = {}
    for _, name in ipairs(ACTION_NAMES) do
        QuickButtonNames[#QuickButtonNames + 1] = name
    end
    QuickButtonNames[#QuickButtonNames + 1] = "Air Boost"
    for _, id in ipairs(EMOTES_OK) do
        QuickButtonNames[#QuickButtonNames + 1] = "Emote " .. id
    end
    QuickButtonNames[#QuickButtonNames + 1] = "Emote ID"
    QuickButtonNames[#QuickButtonNames + 1] = "Emote Loop"

    for _, name in ipairs(QuickButtonNames) do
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
end

----------------------------------------------------------------------
-- SETTINGS
----------------------------------------------------------------------

do
    Settings:AddSection("Appearance"):AddAppearance()
    local ResetSection = Settings:AddSection("Reset")
    ResetSection:AddButton({
        Name = "Reset Settings",
        Icon = "rotate-ccw",
        Callback = function()
            local restored = 0
            for _, entry in pairs(ConfigRegistry) do
                if entry.Default ~= nil then
                    pcall(function()
                        if entry.Element and type(entry.Element.Set) == "function" then
                            entry.Element:Set(entry.Default)
                        end
                    end)
                    if type(entry.Callback) == "function" then
                        pcall(entry.Callback, entry.Default)
                    end
                    entry.Current = entry.Default
                    restored += 1
                end
            end
            Notify("Configurações restauradas: " .. tostring(restored) .. ".", "success")
        end,
    })
    -- presets próprios (o AddConfigManager da lib não aplicava os valores)
    local PRESET_FOLDER = "MugiHub/Presets"

    local function EnsurePresetFolder()
        if not (makefolder and isfolder) then return false end
        local ok = pcall(function()
            if not isfolder("MugiHub") then makefolder("MugiHub") end
            if not isfolder(PRESET_FOLDER) then makefolder(PRESET_FOLDER) end
        end)
        local checkOk, exists = pcall(isfolder, PRESET_FOLDER)
        return ok and checkOk and exists == true
    end

    local function PresetPath(slot)
        return PRESET_FOLDER .. "/slot" .. tostring(slot) .. ".json"
    end

    local PRESET_VERSION = 2
    local PRESET_SLOTS = 3

    local function CountPresetItems(data)
        local n = 0
        for _ in pairs(data) do n += 1 end
        return n
    end

    local function PresetFileExists(slot)
        if not isfile then return false end
        local ok, exists = pcall(isfile, PresetPath(slot))
        return ok and exists == true
    end

    local function ReadPreset(slot)
        if not (readfile and isfile) then
            return nil, "Executor sem readfile/isfile."
        end
        if not PresetFileExists(slot) then
            return nil, "Slot " .. tostring(slot) .. " vazio."
        end
        local okRead, raw = pcall(readfile, PresetPath(slot))
        if not okRead or type(raw) ~= "string" or raw == "" then
            return nil, "Não foi possível ler o ficheiro do preset."
        end
        local okDecode, decoded = pcall(HttpService.JSONDecode, HttpService, raw)
        if not okDecode or type(decoded) ~= "table" then
            return nil, "JSON inválido ou preset corrompido."
        end

        -- Compatibilidade com presets antigos, que guardavam as opções na raiz.
        local settings = type(decoded.settings) == "table" and decoded.settings or decoded
        return settings, nil, decoded._meta
    end

    local function SavePreset(slot)
        slot = tonumber(slot)
        if not slot or slot < 1 or slot > PRESET_SLOTS or slot % 1 ~= 0 then
            Notify("Slot de preset inválido.", "error")
            return
        end
        if not (writefile and makefolder and isfolder) then
            Notify("Executor sem suporte completo a ficheiros (writefile/makefolder/isfolder).", "warning")
            return
        end

        local folderOk = EnsurePresetFolder()
        if not folderOk then
            Notify("Não foi possível preparar a pasta dos presets.", "error")
            return
        end

        local settings = {}
        for name, entry in pairs(ConfigRegistry) do
            local value = entry.Current
            local kind = type(value)
            if kind == "string" or kind == "number" or kind == "boolean" then
                if kind ~= "number" or (value == value and value ~= math.huge and value ~= -math.huge) then
                    settings[name] = value
                end
            elseif kind == "table" then
                -- Apenas tabelas serializáveis são aceites; evita falhar o preset inteiro.
                local okValue = pcall(HttpService.JSONEncode, HttpService, value)
                if okValue then settings[name] = value end
            end
        end

        local payload = {
            _meta = {
                version = PRESET_VERSION,
                slot = slot,
                savedAt = os.date("!%Y-%m-%dT%H:%M:%SZ"),
                itemCount = CountPresetItems(settings),
            },
            settings = settings,
        }
        local okEncode, encoded = pcall(HttpService.JSONEncode, HttpService, payload)
        if not okEncode then
            Notify("Falha ao converter as configurações para JSON.", "error")
            return
        end

        local okWrite, writeErr = pcall(writefile, PresetPath(slot), encoded)
        if not okWrite then
            Notify("Falha ao gravar preset: " .. tostring(writeErr), "error")
            return
        end
        Notify(string.format("Preset %d guardado: %d configurações.", slot, CountPresetItems(settings)), "success")
    end

    local function LoadPreset(slot)
        slot = tonumber(slot)
        if not slot or slot < 1 or slot > PRESET_SLOTS or slot % 1 ~= 0 then
            Notify("Slot de preset inválido.", "error")
            return
        end
        local data, err, meta = ReadPreset(slot)
        if not data then
            Notify(err or "Não foi possível carregar o preset.", "warning")
            return
        end

        local applied, missing, failed = 0, 0, 0
        for name, value in pairs(data) do
            local entry = ConfigRegistry[name]
            if entry then
                local valueType = type(value)
                local validType = valueType == "string" or valueType == "number"
                    or valueType == "boolean" or valueType == "table"
                if validType then
                    entry.Current = value
                    local setOk = false
                    if entry.Element and type(entry.Element.Set) == "function" then
                        setOk = pcall(function() entry.Element:Set(value) end)
                    end
                    -- O Set da UI normalmente dispara o callback registado.
                    -- Só invocamos o callback diretamente quando não existe setter funcional.
                    if not setOk then
                        local cbOk = pcall(entry.Callback, value)
                        if not cbOk then failed += 1 end
                    end
                    applied += 1
                else
                    failed += 1
                end
            else
                missing += 1 -- opção removida/renomeada nesta versão do script
            end
        end

        local suffix = meta and meta.savedAt and (" | guardado em " .. tostring(meta.savedAt)) or ""
        Notify(string.format(
            "Preset %d carregado: %d aplicadas, %d desconhecidas, %d inválidas%s.",
            slot, applied, missing, failed, suffix
        ), failed > 0 and "warning" or "success")
    end

    local function DeletePreset(slot)
        slot = tonumber(slot)
        if not slot or slot < 1 or slot > PRESET_SLOTS or slot % 1 ~= 0 then
            Notify("Slot de preset inválido.", "error")
            return
        end
        if not (delfile and isfile) then
            Notify("Executor sem suporte a delfile/isfile.", "warning")
            return
        end
        if not PresetFileExists(slot) then
            Notify("Preset " .. tostring(slot) .. " já está vazio.", "info")
            return
        end
        local okDelete, deleteErr = pcall(delfile, PresetPath(slot))
        if okDelete then
            Notify("Preset " .. tostring(slot) .. " apagado.", "success")
        else
            Notify("Falha ao apagar preset: " .. tostring(deleteErr), "error")
        end
    end

    local PresetsSection = Settings:AddSection("Gestão de presets")
    PresetsSection:AddParagraph({
        "Como funciona",
        "Cada slot guarda uma cópia das opções registadas. Carregar aplica apenas opções que ainda existem nesta versão; presets antigos continuam compatíveis.",
    })
    for slot = 1, PRESET_SLOTS do
        local slotIndex = slot
        local slotSection = Settings:AddSection("Slot " .. tostring(slotIndex))
        slotSection:AddButton({
            Name = "Guardar configurações",
            Icon = "save",
            Callback = function() SavePreset(slotIndex) end,
        })
        slotSection:AddButton({
            Name = "Carregar configurações",
            Icon = "folder-open",
            Callback = function() LoadPreset(slotIndex) end,
        })
        slotSection:AddButton({
            Name = "Apagar preset",
            Icon = "trash-2",
            Callback = function() DeletePreset(slotIndex) end,
        })
    end

    local autoLoadDefault = false
    pcall(function()
        autoLoadDefault = isfile and isfile(PRESET_FOLDER .. "/autoload.txt")
    end)
    PresetsSection:AddToggle({
        Name = "Auto-load slot 1 ao iniciar",
        Default = autoLoadDefault,
        Callback = function(value)
            if not (writefile and delfile and isfile) then
                return
            end
            EnsurePresetFolder()
            if value then
                writefile(PRESET_FOLDER .. "/autoload.txt", "1")
            elseif isfile(PRESET_FOLDER .. "/autoload.txt") then
                delfile(PRESET_FOLDER .. "/autoload.txt")
            end
        end,
    })

    local UiScaleWarned = false
    Settings:AddSection("Tamanho da UI"):AddSlider({
        Name = "Escala da UI",
        Min = 0.5,
        Max = 1.5,
        Default = 1,
        Increment = 0.05,
        Suffix = " x",
        Callback = function(value)
            local ok = pcall(function()
                local frame = Window and Window.Frame
                if not frame then
                    return
                end
                local scale = frame:FindFirstChildOfClass("UIScale")
                if not scale then
                    scale = Instance.new("UIScale")
                    scale.Parent = frame
                end
                scale.Scale = value
            end)
            if not ok and not UiScaleWarned then
                UiScaleWarned = true
                Notify("Esta build da UI não expõe o Frame; o tamanho fixo é o SizeUi (640x400).", "warning")
            end
        end,
    })

    task.delay(1.5, function()
        local okFile, exists = pcall(function()
            return isfile and isfile(PRESET_FOLDER .. "/autoload.txt")
        end)
        if okFile and exists then
            LoadPreset(1)
        end
    end)
end

Library:SetNotification({
    Type = "success",
    Content = "MugiHub Gen 2 carregado. Dashboard na Main.",
    Delay = 4,
})