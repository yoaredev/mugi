--[=[
    ShadowBlade Gen 2 - Server Tools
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
local TweenService = game:GetService("TweenService")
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
        Title = "ShadowBlade",
        Text = tostring(text),
        Duration = duration or 8,
    })
    warn("[ShadowBlade] " .. tostring(text))
end

local function GetRequest()
    return request
        or http_request
        or (syn and syn.request)
        or (http and http.request)
        or (fluxus and fluxus.request)
end

local function IsValidLuaSource(text)
    if type(text) ~= "string" or #text < 20 then
        return false
    end
    local trimmed = text:match("^%s*(.-)%s*$") or text
    local lower = string.lower(trimmed)
    if lower:find("^<!doctype%s+html") or lower:find("^<html") then
        return false
    end
    local chunk = loadstring or load
    if not chunk then
        return false
    end
    local fn = chunk(trimmed)
    return type(fn) == "function"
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
        if IsValidLuaSource(text) then
            return text
        end
    end
end

local Library, Window

for _, url in ipairs(UI_SOURCES) do
    warn("[ShadowBlade] Tentando carregar UI de: " .. url)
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
                warn("[ShadowBlade] UI carregada com sucesso de: " .. url)
                break
            end
        end
        warn("[ShadowBlade] UI inválida/incompleta em: " .. url)
    else
        warn("[ShadowBlade] Sem resposta (fetch falhou) de: " .. url)
    end
end

if not Library then
    NotifyCore("Falha ao carregar a UI de todas as fontes. Abre o console (F9) e copia as linhas [ShadowBlade] para diagnóstico.", 15)
    return
end

local okWindow, win = pcall(function()
    return Library:CreateWindow({
        Title = "ShadowBlade",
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
        Theme = "Orchid",
        Style = "Sidebar",
        ButtonStyle = "Card",
        ToggleStyle = "Switch",
    })
end)

Window = (type(win) == "table" and (win.Window or win)) or nil

if not okWindow or not Window or type(Window.AddTab) ~= "function" then
    NotifyCore("A UI falhou ao abrir: " .. tostring(win), 12)
    return
end

if type(Window.Visible) == "boolean" then
    Window.Visible = true
end

----------------------------------------------------------------------
-- REGISTRO DE CONFIG (para o sistema de presets próprio)
----------------------------------------------------------------------

local ConfigRegistry = {}
local ConfigOrder = {}

local function Coerce(kind, value)
    if kind == "AddToggle" then
        return value == true
    elseif kind == "AddSlider" then
        local number = tonumber(value)
        if number == nil or number ~= number then
            return nil
        end
        return number
    elseif kind == "AddDropdown" then
        if type(value) == "table" then
            local list = {}
            for _, item in ipairs(value) do
                if type(item) == "string" then
                    list[#list + 1] = item
                end
            end
            return #list > 0 and list or nil
        end
        return type(value) == "string" and value or nil
    end
    return value
end

local function RegisterConfig(kind, opts)
    if type(opts) ~= "table" or type(opts.Name) ~= "string" or opts.Name == "" then
        return nil
    end

    -- chave única: nomes repetidos deixam de partilhar o mesmo registo
    local key = opts.Name
    local suffix = 2
    while ConfigRegistry[key] do
        key = opts.Name .. " #" .. suffix
        suffix += 1
    end

    local default = opts.Default
    if kind == "AddToggle" then
        default = default == true
    elseif kind == "AddSlider" then
        default = tonumber(default) or 0
    elseif kind == "AddDropdown" then
        default = Coerce(kind, default)
    end

    local entry = {
        Kind = kind,
        Key = key,
        Default = default,
        Current = default,
        Callback = nil,
        Element = nil,
    }

    local origCb = opts.Callback
    opts.Callback = function(value)
        -- só guarda se o tipo for válido; lixo nunca chega ao ficheiro
        local coerced = Coerce(kind, value)
        if coerced ~= nil then
            entry.Current = coerced
        end
        if type(origCb) == "function" then
            origCb(value)
        end
    end
    entry.Callback = origCb

    ConfigRegistry[key] = entry
    ConfigOrder[#ConfigOrder + 1] = key
    return key
end

local function WrapSectionElements(section)
    if type(section) ~= "table" then
        return section
    end
    for _, kind in ipairs({ "AddToggle", "AddSlider", "AddDropdown" }) do
        local original = section[kind]
        if type(original) == "function" then
            section[kind] = function(self, opts)
                local key = RegisterConfig(kind, opts)
                local element = original(self, opts)
                local entry = key and ConfigRegistry[key]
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
-- ESTADO COMPARTILHADO
----------------------------------------------------------------------

local Teleporting = false
local RequestCooldown = false
local MaxPages = 5

local DoStab, ToggleAutoStab, DoThrowKnife, DoGrabGun, ShootTarget
local WallbangTarget, ToggleAutoWallbang
local ToggleAutoShot, ToggleAutoGrab, ToggleAutoThrow, ToggleTargetLock, ToggleCrosshair
local AutoGrab, GrabBusy

local StabRange = 8
local StabCooldown = 0.35
local AutoStab = false

local PlayEmote, ToggleEmoteLoop, OpenEmoteInput, SuspendCustomAnimations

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
local RoundTimerVisible = false

local RefreshActionGui
local ResetActionGuiDefaults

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

-- Cache de papel: em MM2 a faca sai do murderer quando ele a atira e o
-- revolver sai do sheriff quando ele larga o GunDrop. Sem cache o papel
-- deixa de ser detetado e o fling passa a dizer "não encontrado".
local RoleCache = {}

local function RememberRole(player, role)
    if role == "Murderer" or role == "Sheriff" then
        RoleCache[player] = role
    end
end

local function ClearRoleCache()
    table.clear(RoleCache)
end

local function TrackRoleReset(player)
    player.CharacterAdded:Connect(ClearRoleCache)
end

for _, player in ipairs(Players:GetPlayers()) do
    TrackRoleReset(player)
end
Players.PlayerAdded:Connect(TrackRoleReset)
Players.PlayerRemoving:Connect(function(player)
    RoleCache[player] = nil
end)

local function GetMM2Role(player)
    local data = PlayerData[player.Name]
    local role = type(data) == "table" and (data.Role or data.role) or FindRoleValue(player)

    if type(role) == "string" then
        local normalized = string.lower(role)
        if normalized:find("murder") then
            RememberRole(player, "Murderer")
            return "Murderer"
        elseif normalized:find("sheriff") or normalized:find("hero") then
            RememberRole(player, "Sheriff")
            return "Sheriff"
        elseif normalized:find("innocent") then
            if HasTool(player, "Knife") then
                RememberRole(player, "Murderer")
                return "Murderer"
            end
            if HasTool(player, "Gun") then
                RememberRole(player, "Sheriff")
                return "Sheriff"
            end
            return RoleCache[player] or "Innocent"
        end
    end

    if HasTool(player, "Knife") then
        RememberRole(player, "Murderer")
        return "Murderer"
    end
    if HasTool(player, "Gun") then
        RememberRole(player, "Sheriff")
        return "Sheriff"
    end

    return RoleCache[player] or "Innocent"
end

----------------------------------------------------------------------
-- INVISIBILIDADE
----------------------------------------------------------------------

local InvisibleEnabled = false
local InvisibleConnection = nil
local InvisibleOriginalTransparency = {}

local function RestoreInvisibleState()
    if InvisibleConnection then
        pcall(function() InvisibleConnection:Disconnect() end)
        InvisibleConnection = nil
    end

    local character = LocalPlayer.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    if humanoid then
        humanoid.CameraOffset = Vector3.zero
    end

    for part, transparency in pairs(InvisibleOriginalTransparency) do
        if part and part.Parent then
            pcall(function() part.Transparency = transparency end)
        end
    end
    table.clear(InvisibleOriginalTransparency)
end

local function ToggleInvisible(value)
    if type(value) ~= "boolean" then
        value = not InvisibleEnabled
    end
    InvisibleEnabled = value
    RestoreInvisibleState()

    if not value then
        Notify("Invisibilidade: OFF", "info")
        return
    end

    local character = LocalPlayer.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not character or not humanoid or not root or humanoid.Health <= 0 then
        InvisibleEnabled = false
        Notify("Não foi possível ativar invisibilidade: personagem indisponível.", "warning")
        return
    end

    for _, descendant in ipairs(character:GetDescendants()) do
        if descendant:IsA("BasePart") and descendant ~= root then
            InvisibleOriginalTransparency[descendant] = descendant.Transparency
            descendant.Transparency = 0.5
        end
    end

    InvisibleConnection = RunService.Heartbeat:Connect(function()
        if not InvisibleEnabled then
            return
        end
        local currentCharacter = LocalPlayer.Character
        local currentHumanoid = currentCharacter and currentCharacter:FindFirstChildOfClass("Humanoid")
        local currentRoot = currentCharacter and currentCharacter:FindFirstChild("HumanoidRootPart")
        if not currentRoot or not currentHumanoid or currentHumanoid.Health <= 0 or not currentRoot.Parent then
            return
        end

        local savedCFrame = currentRoot.CFrame
        currentRoot.CFrame = savedCFrame * CFrame.new(0, -200000, 0)
        currentHumanoid.CameraOffset = currentRoot.CFrame:ToObjectSpace(CFrame.new(savedCFrame.Position)).Position
        RunService.RenderStepped:Wait()
        if currentRoot and currentRoot.Parent then
            currentRoot.CFrame = savedCFrame
        end
    end)

    Notify("Invisibilidade: ON", "success")
end

LocalPlayer.CharacterAdded:Connect(function()
    if InvisibleEnabled then
        task.wait(0.5)
        ToggleInvisible(true)
    end
end)
LocalPlayer.CharacterRemoving:Connect(function()
    if InvisibleConnection then
        pcall(function() InvisibleConnection:Disconnect() end)
        InvisibleConnection = nil
    end
end)

local FlingBusy = false

-- escolhe o alvo mais próximo do papel pedido (não o primeiro da lista)
local function FindPlayerByRole(roleName)
    local myRoot = GetRoot()
    local best, bestDistance = nil, math.huge
    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= LocalPlayer and GetMM2Role(player) == roleName then
            local character = player.Character
            local humanoid = character and character:FindFirstChildOfClass("Humanoid")
            local root = character and character:FindFirstChild("HumanoidRootPart")
            if humanoid and root and humanoid.Health > 0 then
                local distance = myRoot and (root.Position - myRoot.Position).Magnitude or 0
                if distance < bestDistance then
                    best, bestDistance = player, distance
                end
            end
        end
    end
    return best
end

----------------------------------------------------------------------
-- OVERLAY ANIMADO
----------------------------------------------------------------------

local Overlay = {}
local overlayGui, overlayBg, overlaySub, overlayFill, overlaySpinner
local overlaySpinConn, overlayFillTween, overlayShimmerTween, overlayStrokePulse

local function Tween(obj, info, goal)
    local t = TweenService:Create(obj, info, goal)
    t:Play()
    return t
end

function Overlay.Destroy()
    if overlaySpinConn then
        pcall(function() overlaySpinConn:Disconnect() end)
        overlaySpinConn = nil
    end
    if overlayFillTween then
        pcall(function() overlayFillTween:Cancel() end)
        overlayFillTween = nil
    end
    if overlayShimmerTween then
        pcall(function() overlayShimmerTween:Cancel() end)
        overlayShimmerTween = nil
    end
    if overlayStrokePulse then
        pcall(function() overlayStrokePulse:Cancel() end)
        overlayStrokePulse = nil
    end
    if overlayGui then
        overlayGui:Destroy()
    end
    overlayGui, overlayBg, overlaySub, overlayFill, overlaySpinner = nil, nil, nil, nil, nil
end

function Overlay.Show(titleText, stageText)
    Overlay.Destroy()

    local gui = Instance.new("ScreenGui")
    gui.Name = "ShadowBlade_BlackOverlay"
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true
    gui.DisplayOrder = 999999
    SafeParent(gui)
    overlayGui = gui

    local bg = Instance.new("Frame")
    bg.Size = UDim2.fromScale(1, 1)
    bg.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
    bg.BackgroundTransparency = 1
    bg.BorderSizePixel = 0
    bg.ZIndex = 100
    bg.Parent = gui
    overlayBg = bg

    local shimmer = Instance.new("Frame")
    shimmer.Size = UDim2.new(0.4, 0, 1.7, 0)
    shimmer.Position = UDim2.new(-0.7, 0, -0.35, 0)
    shimmer.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
    shimmer.BorderSizePixel = 0
    shimmer.Rotation = 16
    shimmer.ZIndex = 101
    shimmer.Parent = bg

    local shimmerGradient = Instance.new("UIGradient")
    shimmerGradient.Transparency = NumberSequence.new({
        NumberSequenceKeypoint.new(0, 1),
        NumberSequenceKeypoint.new(0.5, 0.97),
        NumberSequenceKeypoint.new(1, 1),
    })
    shimmerGradient.Parent = shimmer

    local spinner = Instance.new("Frame")
    spinner.AnchorPoint = Vector2.new(0.5, 0.5)
    spinner.Position = UDim2.new(0.5, 0, 0.5, -88)
    spinner.Size = UDim2.fromOffset(58, 58)
    spinner.BackgroundTransparency = 1
    spinner.ZIndex = 103
    spinner.Parent = bg
    overlaySpinner = spinner
    Instance.new("UICorner", spinner).CornerRadius = UDim.new(1, 0)

    local spinnerStroke = Instance.new("UIStroke")
    spinnerStroke.Color = Color3.fromRGB(255, 255, 255)
    spinnerStroke.Thickness = 2.5
    spinnerStroke.Transparency = 0.12
    spinnerStroke.Parent = spinner

    local spinnerGradient = Instance.new("UIGradient")
    spinnerGradient.Transparency = NumberSequence.new({
        NumberSequenceKeypoint.new(0, 0),
        NumberSequenceKeypoint.new(0.55, 0.15),
        NumberSequenceKeypoint.new(1, 1),
    })
    spinnerGradient.Parent = spinnerStroke

    local title = Instance.new("TextLabel")
    title.AnchorPoint = Vector2.new(0.5, 0.5)
    title.Position = UDim2.new(0.5, 0, 0.5, 14)
    title.Size = UDim2.new(0.9, 0, 0, 34)
    title.BackgroundTransparency = 1
    title.Font = Enum.Font.GothamBlack
    title.Text = string.upper(tostring(titleText or "TO BE SHERIFF"))
    title.TextColor3 = Color3.fromRGB(255, 255, 255)
    title.TextSize = 25
    title.TextTransparency = 1
    title.ZIndex = 103
    title.Parent = bg

    local titleStroke = Instance.new("UIStroke")
    titleStroke.Color = Color3.fromRGB(255, 255, 255)
    titleStroke.Thickness = 1
    titleStroke.Transparency = 0.9
    titleStroke.Parent = title

    local line = Instance.new("Frame")
    line.AnchorPoint = Vector2.new(0.5, 0.5)
    line.Position = UDim2.new(0.5, 0, 0.5, 35)
    line.Size = UDim2.new(0, 84, 0, 1)
    line.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
    line.BackgroundTransparency = 1
    line.BorderSizePixel = 0
    line.ZIndex = 103
    line.Parent = bg

    local sub = Instance.new("TextLabel")
    sub.AnchorPoint = Vector2.new(0.5, 0.5)
    sub.Position = UDim2.new(0.5, 0, 0.5, 54)
    sub.Size = UDim2.new(0.9, 0, 0, 20)
    sub.BackgroundTransparency = 1
    sub.Font = Enum.Font.Gotham
    sub.Text = tostring(stageText or "")
    sub.TextColor3 = Color3.fromRGB(180, 180, 186)
    sub.TextSize = 13
    sub.TextTransparency = 1
    sub.ZIndex = 103
    sub.Parent = bg
    overlaySub = sub

    local track = Instance.new("Frame")
    track.AnchorPoint = Vector2.new(0.5, 0.5)
    track.Position = UDim2.new(0.5, 0, 0.5, 80)
    track.Size = UDim2.fromOffset(232, 3)
    track.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
    track.BackgroundTransparency = 0.8
    track.BorderSizePixel = 0
    track.ZIndex = 103
    track.Parent = bg
    Instance.new("UICorner", track).CornerRadius = UDim.new(1, 0)

    local fill = Instance.new("Frame")
    fill.Size = UDim2.fromScale(0, 1)
    fill.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
    fill.BorderSizePixel = 0
    fill.ZIndex = 104
    fill.Parent = track
    overlayFill = fill
    Instance.new("UICorner", fill).CornerRadius = UDim.new(1, 0)

    local brand = Instance.new("TextLabel")
    brand.AnchorPoint = Vector2.new(0.5, 1)
    brand.Position = UDim2.new(0.5, 0, 1, -34)
    brand.Size = UDim2.new(0.9, 0, 0, 16)
    brand.BackgroundTransparency = 1
    brand.Font = Enum.Font.GothamMedium
    brand.Text = "S H A D O W B L A D E"
    brand.TextColor3 = Color3.fromRGB(142, 142, 148)
    brand.TextSize = 11
    brand.TextTransparency = 1
    brand.ZIndex = 103
    brand.Parent = bg

    Tween(bg, TweenInfo.new(0.35), { BackgroundTransparency = 0 })
    Tween(title, TweenInfo.new(0.4), { TextTransparency = 0, Position = UDim2.new(0.5, 0, 0.5, 12) })
    Tween(sub, TweenInfo.new(0.4), { TextTransparency = 0 })
    Tween(line, TweenInfo.new(0.4), { BackgroundTransparency = 0.55 })
    Tween(brand, TweenInfo.new(0.5), { TextTransparency = 0.4 })

    overlayShimmerTween = TweenService:Create(
        shimmer,
        TweenInfo.new(2.6, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1),
        { Position = UDim2.new(1.3, 0, -0.35, 0) }
    )
    overlayShimmerTween:Play()

    overlayStrokePulse = TweenService:Create(
        titleStroke,
        TweenInfo.new(1.1, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
        { Transparency = 0.5 }
    )
    overlayStrokePulse:Play()

    overlaySpinConn = RunService.RenderStepped:Connect(function()
        if overlaySpinner and overlaySpinner.Parent then
            overlaySpinner.Rotation = (os.clock() * 300) % 360
        end
    end)
end

function Overlay.SetStage(text)
    if overlaySub and overlaySub.Parent then
        overlaySub.Text = tostring(text or "")
        overlaySub.TextTransparency = 0.6
        Tween(overlaySub, TweenInfo.new(0.25), { TextTransparency = 0 })
    end
end

function Overlay.SetProgress(alpha)
    if not overlayFill or not overlayFill.Parent then
        return
    end
    if overlayFillTween then
        pcall(function() overlayFillTween:Cancel() end)
    end
    overlayFillTween = TweenService:Create(
        overlayFill,
        TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
        { Size = UDim2.fromScale(math.clamp(alpha, 0, 1), 1) }
    )
    overlayFillTween:Play()
end

function Overlay.Hide()
    if not overlayGui then
        return
    end
    local gui = overlayGui
    if overlaySpinConn then
        pcall(function() overlaySpinConn:Disconnect() end)
        overlaySpinConn = nil
    end
    if overlayBg then
        Tween(overlayBg, TweenInfo.new(0.3), { BackgroundTransparency = 1 })
    end
    for _, obj in ipairs(gui:GetDescendants()) do
        if obj:IsA("TextLabel") then
            Tween(obj, TweenInfo.new(0.25), { TextTransparency = 1 })
        elseif obj:IsA("Frame") then
            Tween(obj, TweenInfo.new(0.25), { BackgroundTransparency = 1 })
        end
    end
    task.delay(0.36, function()
        if overlayGui == gui then
            Overlay.Destroy()
        end
    end)
end

----------------------------------------------------------------------
-- PROTEÇÃO ANTI-MORTE & PONTOS SEGUROS
----------------------------------------------------------------------

local function SetSafePhysics(enabled, savedCollisions)
    local character = LocalPlayer.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")

    if enabled then
        pcall(function()
            workspace.FallenPartsDestroyHeight = 0 / 0
        end)
        if humanoid then
            pcall(function()
                humanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
                humanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
                humanoid:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
                humanoid:SetStateEnabled(Enum.HumanoidStateType.Seated, false)
            end)
        end
        if character and savedCollisions then
            for _, part in ipairs(character:GetDescendants()) do
                if part:IsA("BasePart") then
                    if savedCollisions[part] == nil then
                        savedCollisions[part] = part.CanCollide
                    end
                    part.CanCollide = false
                end
            end
        end
    else
        if savedCollisions then
            for part, canCollide in pairs(savedCollisions) do
                if part and part.Parent then
                    pcall(function()
                        part.CanCollide = canCollide
                    end)
                end
            end
            table.clear(savedCollisions)
        end
        if humanoid and humanoid.Parent then
            pcall(function()
                humanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, true)
                humanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, true)
                humanoid:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, true)
                humanoid:SetStateEnabled(Enum.HumanoidStateType.Seated, true)
                humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
            end)
        end
    end
end

local function GetSafeHideCFrame(fallbackCFrame)
    local basePos = fallbackCFrame and fallbackCFrame.Position or Vector3.zero
    local mapFolder = workspace:FindFirstChild("Map")
    if mapFolder then
        local activeMap = mapFolder:FindFirstChildWhichIsA("Model") or mapFolder:FindFirstChildWhichIsA("Folder")
        if activeMap then
            local ok, pivot = pcall(function()
                return activeMap:GetPivot().Position
            end)
            if ok and pivot then
                basePos = pivot
            end
        end
    end
    return CFrame.new(basePos.X, math.max(basePos.Y, 60) + 260, basePos.Z)
end

-- Ponto longe do murderer: prefere o spawn do mapa mais distante dele.
local function GetFarHideCFrame(avoidPos, fallbackCFrame)
    local activeMap = nil
    local mapFolder = workspace:FindFirstChild("Map")
    if mapFolder then
        activeMap = mapFolder:FindFirstChildWhichIsA("Model") or mapFolder:FindFirstChildWhichIsA("Folder")
    end
    if not activeMap then
        for _, obj in ipairs(workspace:GetChildren()) do
            if obj:FindFirstChild("CoinContainer") and obj:FindFirstChild("Spawns") then
                activeMap = obj
                break
            end
        end
    end

    local bestPos, bestDistance = nil, -1
    if activeMap then
        local spawns = activeMap:FindFirstChild("Spawns")
        if spawns then
            for _, child in ipairs(spawns:GetDescendants()) do
                local part = child:IsA("BasePart") and child or child:FindFirstChildWhichIsA("BasePart", true)
                if part then
                    local distance = avoidPos and (part.Position - avoidPos).Magnitude or 0
                    if distance > bestDistance then
                        bestPos, bestDistance = part.Position, distance
                    end
                end
            end
        end
    end

    if bestPos then
        return CFrame.new(bestPos + Vector3.new(0, 4, 0))
    end

    local base
    if activeMap then
        local okPivot, pivot = pcall(function()
            return activeMap:GetPivot().Position
        end)
        if okPivot and pivot then
            base = pivot
        end
    end
    base = base or (fallbackCFrame and fallbackCFrame.Position) or Vector3.zero

    local direction = Vector3.new(1, 0, 0)
    if avoidPos then
        local flat = Vector3.new(base.X - avoidPos.X, 0, base.Z - avoidPos.Z)
        if flat.Magnitude > 1 then
            direction = flat.Unit
        end
    end

    local spot = base + direction * 130
    return CFrame.new(spot.X, math.max(base.Y, 60) + 6, spot.Z)
end

local function TeleportAndAnchor(cframe, anchored)
    local character = LocalPlayer.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not character or not root or not root.Parent then
        return
    end

    for _, part in ipairs(character:GetDescendants()) do
        if part:IsA("BasePart") then
            part.AssemblyLinearVelocity = Vector3.zero
            part.AssemblyAngularVelocity = Vector3.zero
        end
    end

    root.CFrame = cframe
    if character.PrimaryPart then
        pcall(function()
            character:PivotTo(cframe)
        end)
    end
    root.Anchored = anchored == true
end

-- mata a inércia do boneco local (equivalente ao breakvelocity do IY)
local function BreakVelocity()
    local character = LocalPlayer.Character
    if not character then
        return
    end
    for _, part in ipairs(character:GetDescendants()) do
        if part:IsA("BasePart") then
            pcall(function()
                part.AssemblyLinearVelocity = Vector3.zero
                part.AssemblyAngularVelocity = Vector3.zero
            end)
        end
    end
end

----------------------------------------------------------------------
-- FLING (spin no alvo + void)
--
-- A versão anterior falhava por três motivos concretos:
--   1) escrevia rootPart.CFrame em todos os frames do arranque, e cada
--      escrita zera a velocidade angular -> o boneco nunca chegava a
--      girar durante a janela útil;
--   2) o Humanoid continuava a mandar (sem PlatformStand nem estado
--      Physics), e o mover do humanóide ganhava ao BodyAngularVelocity;
--   3) BodyAngularVelocity com P = math.huge e todas as partes Massless
--      deixava a assembly com massa ~0, logo o alvo (mais pesado) quase
--      não era empurrado.
--
-- Agora: partes locais com densidade 100 e massa normal (assembly
-- pesada, quem voa é o alvo), humanóide em Physics + PlatformStand, root
-- 7x7x7 para garantir contacto, e o encaixe é feito com CFrame + ângulo
-- crescente em cada frame (gira à vista e força depenetração contínua).
-- A fase do void continua a ser a rede de segurança.
--
-- CONFIRMAÇÃO: 400 studs por omissão (1000 nunca era alcançado por giro,
-- só pelo void).
----------------------------------------------------------------------

local function FlingTarget(target, onComplete, customReturnCFrame, options)
    options = options or {}
    if FlingBusy then
        Notify("Fling já está em execução.", "warning")
        return false
    end
    if not target or target == LocalPlayer or not target.Character then
        Notify("Alvo de fling inválido.", "warning")
        if type(onComplete) == "function" then
            task.spawn(onComplete, false)
        end
        return false
    end

    local character = LocalPlayer.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local rootPart = humanoid and humanoid.RootPart or (character and character:FindFirstChild("HumanoidRootPart"))
    local targetCharacter = target.Character
    local targetHumanoid = targetCharacter:FindFirstChildOfClass("Humanoid")
    local targetRoot = targetHumanoid and targetHumanoid.RootPart or targetCharacter:FindFirstChild("HumanoidRootPart")

    if not character or not humanoid or not rootPart or humanoid.Health <= 0 then
        Notify("Personagem local inválido.", "warning")
        if type(onComplete) == "function" then
            task.spawn(onComplete, false)
        end
        return false
    end
    if not targetCharacter:FindFirstChildWhichIsA("BasePart") or not targetHumanoid or targetHumanoid.Health <= 0 then
        Notify("Alvo sem corpo válido.", "warning")
        if type(onComplete) == "function" then
            task.spawn(onComplete, false)
        end
        return false
    end

    FlingBusy = true
    task.spawn(function()
        local hovered = false
        local oldPos = customReturnCFrame or rootPart.CFrame
        local originalCameraSubject = workspace.CurrentCamera and workspace.CurrentCamera.CameraSubject
        local originalDestroyHeight = options.destroyHeight or workspace.FallenPartsDestroyHeight
        if originalDestroyHeight ~= originalDestroyHeight then
            originalDestroyHeight = -500
        end
        local savedCollisions = {}
        local localCollisions = {}
        local targetCollisions = {}
        local collisionsOn = false
        local completed = false
        local launched = false
        local launchedStuds = 0
        local lastTargetPos = targetRoot and targetRoot.Position

        local function SetFlingCollisions(state)
            if state then
                if collisionsOn then
                    return
                end
                collisionsOn = true
                for _, part in ipairs(character:GetDescendants()) do
                    if part:IsA("BasePart") then
                        localCollisions[part] = part.CanCollide
                        part.CanCollide = part ~= rootPart
                    end
                end
                for _, part in ipairs(targetCharacter:GetDescendants()) do
                    if part:IsA("BasePart") then
                        targetCollisions[part] = part.CanCollide
                        part.CanCollide = true
                    end
                end
                return
            end
            if not collisionsOn then
                return
            end
            collisionsOn = false
            for part, value in pairs(localCollisions) do
                if part and part.Parent then
                    pcall(function() part.CanCollide = value end)
                end
            end
            for part, value in pairs(targetCollisions) do
                if part and part.Parent then
                    pcall(function() part.CanCollide = value end)
                end
            end
            table.clear(localCollisions)
            table.clear(targetCollisions)
        end

        local function TargetState()
            local char = target.Character
            if not char then
                return false, nil, nil
            end
            local hum = char:FindFirstChildOfClass("Humanoid")
            local root = char:FindFirstChild("HumanoidRootPart")
            if not hum or not root or hum.Health <= 0 then
                return false, hum, root
            end
            return true, hum, root
        end

        local function TakeNetworkOwnership(char)
            -- CHAVE DO FLING: sem posse da rede, o teleporte para o void
            -- não replica e o servidor devolve o alvo ao lugar.
            if not setnetworkowner then
                return
            end
            pcall(function()
                for _, part in ipairs(char:GetDescendants()) do
                    if part:IsA("BasePart") then
                        pcall(setnetworkowner, part, LocalPlayer)
                    end
                end
            end)
        end

        local function AttemptLaunch()
            local savedPhysical = {}
            local savedMassless = {}
            local savedCollide = {}
            local savedRootSize = rootPart.Size
            local savedPlatformStand = humanoid.PlatformStand
            local savedAutoRotate = humanoid.AutoRotate
            local maxStuds = 0
            local minStuds = options.launchStuds or 400

            local function RestoreBody()
                for part, props in pairs(savedPhysical) do
                    if part and part.Parent then
                        pcall(function() part.CustomPhysicalProperties = props end)
                    end
                end
                for part, massless in pairs(savedMassless) do
                    if part and part.Parent then
                        pcall(function() part.Massless = massless end)
                    end
                end
                for part, collide in pairs(savedCollide) do
                    if part and part.Parent then
                        pcall(function() part.CanCollide = collide end)
                    end
                end
                pcall(function()
                    rootPart.Size = savedRootSize
                    humanoid.PlatformStand = savedPlatformStand
                    humanoid.AutoRotate = savedAutoRotate
                end)
                table.clear(savedPhysical)
                table.clear(savedMassless)
                table.clear(savedCollide)
            end

            local okAttempt, errAttempt = pcall(function()
                local _, _, startRoot = TargetState()
                local launchOrigin = startRoot and startRoot.Position or Vector3.zero

                -- assembly local pesada: densidade 100, sem Massless, para o
                -- contacto arremessar o alvo e não te arrastar a ti
                for _, part in ipairs(character:GetDescendants()) do
                    if part:IsA("BasePart") then
                        savedPhysical[part] = part.CustomPhysicalProperties
                        savedMassless[part] = part.Massless
                        savedCollide[part] = part.CanCollide
                        pcall(function()
                            part.CustomPhysicalProperties = PhysicalProperties.new(100, 0.3, 0.5)
                            part.Massless = false
                            part.CanCollide = false
                            part.AssemblyLinearVelocity = Vector3.zero
                            part.AssemblyAngularVelocity = Vector3.zero
                        end)
                    end
                end

                pcall(function()
                    rootPart.Massless = false
                    rootPart.CanCollide = true
                    rootPart.Size = Vector3.new(7, 7, 7)
                    humanoid.AutoRotate = false
                    humanoid.PlatformStand = true
                    humanoid:ChangeState(Enum.HumanoidStateType.Physics)
                end)

                rootPart.Anchored = false

                local startedAt = tick()
                local deadline = startedAt + (options.maxDuration or 0.9)
                local angle = 0

                while tick() < deadline do
                    local alive = humanoid and humanoid.Parent and humanoid.Health > 0
                    local targetAlive, _, tRoot = TargetState()
                    if not alive or not targetAlive or not tRoot or not tRoot.Parent then
                        break
                    end

                    lastTargetPos = tRoot.Position
                    TakeNetworkOwnership(target.Character)

                    -- encaixe girando: recentra no alvo com um ângulo novo em
                    -- cada frame, logo a depenetração empurra sem parar
                    angle += 1.1
                    pcall(function()
                        rootPart.CFrame = CFrame.new(tRoot.Position) * CFrame.Angles(0, angle, 0)
                        rootPart.AssemblyAngularVelocity = Vector3.new(0, 1e5, 0)
                    end)

                    local position = tRoot.Position
                    local flat = Vector3.new(
                        position.X - launchOrigin.X,
                        0,
                        position.Z - launchOrigin.Z
                    ).Magnitude
                    local studs = flat + math.max(launchOrigin.Y - position.Y, 0)

                    if studs > maxStuds then
                        maxStuds = studs
                    end
                    if tick() - startedAt > 0.3 and maxStuds >= minStuds then
                        break
                    end

                    RunService.Heartbeat:Wait()
                end

                pcall(RestoreBody)

                pcall(function()
                    TeleportAndAnchor(GetSafeHideCFrame(oldPos), true)
                end)
                RunService.Heartbeat:Wait()

                -- só agora restaurar a altura real, com o local já seguro
                workspace.FallenPartsDestroyHeight = originalDestroyHeight

                -- fase 2: void, agora só rede de segurança
                local pushDeadline = tick() + (options.voidHold or 2.5)
                while tick() < pushDeadline do
                    local targetAlive, _, tRoot = TargetState()
                    if not targetAlive or not tRoot or not tRoot.Parent then
                        break
                    end

                    lastTargetPos = tRoot.Position
                    TakeNetworkOwnership(target.Character)

                    pcall(function()
                        tRoot.CFrame = CFrame.new(tRoot.Position.X, -800, tRoot.Position.Z)
                        tRoot.AssemblyLinearVelocity = Vector3.new(0, -3500, 0)
                        tRoot.AssemblyAngularVelocity = Vector3.zero
                    end)

                    local position = tRoot.Position
                    local flat = Vector3.new(
                        position.X - launchOrigin.X,
                        0,
                        position.Z - launchOrigin.Z
                    ).Magnitude
                    local studs = flat + math.max(launchOrigin.Y - position.Y, 0)

                    if studs > maxStuds then
                        maxStuds = studs
                    end
                    if maxStuds >= minStuds then
                        break
                    end

                    RunService.Heartbeat:Wait()
                end
            end)

            pcall(RestoreBody)

            if not okAttempt then
                error(errAttempt)
            end

            local targetAlive = TargetState()
            if not targetAlive then
                return true, maxStuds
            end
            return maxStuds >= minStuds, maxStuds
        end

        local ok, err = pcall(function()
            rootPart.Anchored = false
            SetSafePhysics(true, savedCollisions)
            SetFlingCollisions(true)

            pcall(function()
                if setsimulationradius then
                    setsimulationradius(math.huge, math.huge)
                end
                if sethiddenproperty then
                    sethiddenproperty(LocalPlayer, "SimulationRadius", math.huge)
                    sethiddenproperty(LocalPlayer, "MaxSimulationRadius", math.huge)
                    sethiddenproperty(workspace, "SimulationRadius", math.huge)
                end
                pcall(function()
                    settings().Physics.AllowSleep = false
                    settings().Physics.PhysicsEnvironmentalThrottle = Enum.EnviromentalPhysicsThrottle.Disabled
                end)
            end)

            TakeNetworkOwnership(target.Character)

            local anchorHead = target.Character:FindFirstChild("Head")
            if workspace.CurrentCamera and not options.keepCamera then
                workspace.CurrentCamera.CameraSubject = anchorHead or targetHumanoid
            end

            for attempt = 1, 2 do
                local wentToVoid, studs = AttemptLaunch()
                if studs and studs > launchedStuds then
                    launchedStuds = studs
                end
                launched = launched or wentToVoid
                if wentToVoid then
                    break
                end
            end

            if options.hover then
                local base = lastTargetPos or oldPos.Position
                local hoverY = math.max(base.Y, -100) + (options.hoverHeight or 30)
                TeleportAndAnchor(CFrame.new(base.X, hoverY, base.Z), true)
                hovered = true
            end

            completed = true
        end)

        pcall(function()
            SetFlingCollisions(false)

            if humanoid and humanoid.Parent and humanoid.Health <= 0 then
                pcall(function()
                    humanoid.Health = humanoid.MaxHealth
                end)
            end

            if hovered then
                -- já ancorado acima do alvo
            elseif options.hideCFrame then
                TeleportAndAnchor(options.hideCFrame, true)
            elseif not options.skipReturn then
                local avoidPos = lastTargetPos
                local okFrame, frame = pcall(GetFarHideCFrame, avoidPos, oldPos)
                if okFrame and frame then
                    TeleportAndAnchor(frame, false)
                else
                    TeleportAndAnchor(oldPos * CFrame.new(0, 3, 0), false)
                end
            end

            if not options.keepSafePhysics then
                SetSafePhysics(false, savedCollisions)
                workspace.FallenPartsDestroyHeight = originalDestroyHeight
            end

            if workspace.CurrentCamera and humanoid and humanoid.Parent and not options.keepCamera then
                workspace.CurrentCamera.CameraSubject = originalCameraSubject or humanoid
            end
        end)

        FlingBusy = false

        if not options.silent then
            if ok and completed and launched then
                Notify(string.format(
                    "Fling concluído: %s saiu do mapa (%d studs).",
                    target.Name,
                    math.floor(launchedStuds)
                ), "success")
            elseif ok and completed then
                Notify(string.format(
                    "Fling em %s não confirmou saída (%d/%d studs). Tenta de novo.",
                    target.Name,
                    math.floor(launchedStuds),
                    options.launchStuds or 400
                ), "warning")
            else
                Notify("Fling interrompido: " .. tostring(err), "warning")
            end
        end

        if type(onComplete) == "function" then
            task.spawn(onComplete, ok and completed and launched, savedCollisions, originalDestroyHeight)
        end
    end)

    return true
end

----------------------------------------------------------------------
-- TO BE SHERIFF
----------------------------------------------------------------------

local ToBeSheriffBusy = false
local function ToBeSheriff()
    if ToBeSheriffBusy or FlingBusy then
        Notify("Ação já está em execução.", "warning")
        return false
    end

    local character = LocalPlayer.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not character or not humanoid or not root or humanoid.Health <= 0 then
        Notify("Personagem inválido.", "warning")
        return false
    end

    local function FindGunTool()
        local curChar = LocalPlayer.Character
        local bp = LocalPlayer:FindFirstChildOfClass("Backpack")
        if curChar then
            local t = curChar:FindFirstChild("Gun") or curChar:FindFirstChild("Revolver")
            if t and t:IsA("Tool") then return t end
        end
        if bp then
            local t = bp:FindFirstChild("Gun") or bp:FindFirstChild("Revolver")
            if t and t:IsA("Tool") then return t end
        end
        return nil
    end

    local function EquipGunInHand()
        local curChar = LocalPlayer.Character
        local curHum = curChar and curChar:FindFirstChildOfClass("Humanoid")
        local gun = FindGunTool()
        if gun and curChar then
            if gun.Parent ~= curChar and curHum then
                pcall(function()
                    curHum:EquipTool(gun)
                end)
            end
            return gun.Parent == curChar
        end
        return false
    end

    if FindGunTool() then
        EquipGunInHand()
        Notify("Já tens o revolver.", "info")
        return false
    end

    local sheriffTarget = FindPlayerByRole("Sheriff")
    local murdererTarget = FindPlayerByRole("Murderer")
    local existingGunDrop = FindGunDrop and FindGunDrop()

    if not sheriffTarget and not existingGunDrop then
        Notify("Nem Sheriff nem revolver no chão encontrados.", "warning")
        return false
    end

    ToBeSheriffBusy = true
    local savedReturnCFrame = root.CFrame
    local previousAutoGrab = AutoGrab
    local savedCollisions = {}
    local originalDestroyHeight = workspace.FallenPartsDestroyHeight
    if originalDestroyHeight ~= originalDestroyHeight then
        originalDestroyHeight = -500
    end

    local function murdererPosition()
        local murdererCharacter = murdererTarget and murdererTarget.Character
        local murdererRoot = murdererCharacter and murdererCharacter:FindFirstChild("HumanoidRootPart")
        return murdererRoot and murdererRoot.Position or nil
    end

    local safeHideCFrame = GetFarHideCFrame(murdererPosition(), savedReturnCFrame)

    -- o SetSafePhysics(true) NÃO é chamado aqui: o FlingTarget já o faz
    -- lá dentro, e assim o FallenPartsDestroyHeight lido por ele é o real
    AutoGrab = false

    Overlay.Show("TO BE SHERIFF", "encaixe rápido no sheriff")
    Overlay.SetProgress(0.1)

    local function finish(success, message, kind)
        AutoGrab = previousAutoGrab
        Overlay.SetProgress(1)
        Overlay.SetStage(success and "revolver equipado!" or "finalizado")

        pcall(function()
            local finalFrame = GetFarHideCFrame(murdererPosition(), savedReturnCFrame)
            TeleportAndAnchor(finalFrame, false)
            RunService.Heartbeat:Wait()
            SetSafePhysics(false, savedCollisions)
            workspace.FallenPartsDestroyHeight = originalDestroyHeight
        end)

        task.delay(success and 0.45 or 0.7, function()
            Overlay.Hide()
        end)
        ToBeSheriffBusy = false
        if message then
            Notify(message, kind or (success and "success" or "warning"))
        end
    end

    local function tryCollectGunDrop(gunDrop, curChar, curRoot, returnFrame)
        if not gunDrop or not gunDrop.Parent or not curChar or not curRoot then
            return false
        end

        if FindGunTool() then
            return EquipGunInHand()
        end

        local touchPart = GunDropTouchPart and GunDropTouchPart(gunDrop)
        local dropPos = GunDropPosition and GunDropPosition(gunDrop)

        if firetouchinterest and touchPart and touchPart:IsA("BasePart") then
            pcall(function()
                firetouchinterest(curRoot, touchPart, 0)
                firetouchinterest(curRoot, touchPart, 1)
            end)
            RunService.Heartbeat:Wait()
            if FindGunTool() then
                return EquipGunInHand()
            end
        end

        if dropPos then
            for _ = 1, 4 do
                if FindGunTool() or not gunDrop.Parent then
                    break
                end

                local liveDropPos = GunDropPosition and GunDropPosition(gunDrop) or dropPos
                curRoot.Anchored = false
                curRoot.AssemblyLinearVelocity = Vector3.zero
                curRoot.AssemblyAngularVelocity = Vector3.zero
                curRoot.CFrame = CFrame.new(liveDropPos + Vector3.new(0, 0.5, 0))
                if curChar.PrimaryPart then
                    pcall(function()
                        curChar:PivotTo(CFrame.new(liveDropPos + Vector3.new(0, 0.5, 0)))
                    end)
                end

                if firetouchinterest and touchPart and touchPart:IsA("BasePart") then
                    pcall(function()
                        firetouchinterest(curRoot, touchPart, 0)
                        firetouchinterest(curRoot, touchPart, 1)
                    end)
                end

                RunService.Heartbeat:Wait()
            end

            if returnFrame then
                TeleportAndAnchor(returnFrame, true)
            end
        end

        if FindGunTool() then
            EquipGunInHand()
            return true
        end
        return false
    end

    -- holdFrame = ponto ancorado acima do void, fora do alcance do murderer
    local function waitForDrop(holdFrame)
        Overlay.SetStage("acima do void — aguardando o drop")
        Overlay.SetProgress(0.7)

        local deadline = os.clock() + 15.0
        local step = 0

        while os.clock() < deadline do
            local curChar = LocalPlayer.Character
            local curHum = curChar and curChar:FindFirstChildOfClass("Humanoid")
            local curRoot = curChar and curChar:FindFirstChild("HumanoidRootPart")
            if not curChar or not curHum or not curRoot or curHum.Health <= 0 then
                break
            end

            if FindGunTool() then
                EquipGunInHand()
                finish(true, "To Be Sheriff concluído! Revolver na mão.", "success")
                return
            end

            local gunDrop = FindGunDrop and FindGunDrop()
            if gunDrop then
                Overlay.SetStage("revolver encontrado — coletando...")
                if tryCollectGunDrop(gunDrop, curChar, curRoot, holdFrame) then
                    finish(true, "To Be Sheriff concluído! Revolver na mão.", "success")
                    return
                end
                task.wait(0.1)
            else
                if holdFrame and (curRoot.Position - holdFrame.Position).Magnitude > 6 then
                    TeleportAndAnchor(holdFrame, true)
                end
                RunService.Heartbeat:Wait()
            end

            step += 1
            if step % 30 == 0 then
                Overlay.SetProgress(math.min(0.7 + (step / 30) * 0.015, 0.96))
            end
        end

        if FindGunTool() then
            EquipGunInHand()
            finish(true, "To Be Sheriff concluído! Revolver na mão.", "success")
        else
            finish(false, "Tempo esgotado antes de o revolver dropar.", "warning")
        end
    end

    if existingGunDrop then
        Overlay.SetStage("revolver no chão — coletando agora")
        task.spawn(function()
            waitForDrop(safeHideCFrame)
        end)
    else
        Overlay.SetStage("lançando o Sheriff")
        Overlay.SetProgress(0.3)

        FlingTarget(sheriffTarget, function(success, flingCols)
            if not success then
                finish(false, "Fling não confirmou a saída do Sheriff.", "warning")
                return
            end

            if flingCols then
                for p, cc in pairs(flingCols) do
                    if savedCollisions[p] == nil then
                        savedCollisions[p] = cc
                    end
                end
            end
            SetSafePhysics(true, savedCollisions)

            local holdRoot = GetRoot()
            local holdFrame = holdRoot and holdRoot.CFrame or safeHideCFrame

            if FindGunTool() then
                EquipGunInHand()
                finish(true, "To Be Sheriff concluído! Revolver na mão.", "success")
            else
                waitForDrop(holdFrame)
            end
        end, savedReturnCFrame, {
            maxDuration = 1.4,
            hover = true,
            hoverHeight = 30,
            skipReturn = true,
            keepSafePhysics = true,
            keepCamera = true,
            silent = true,
            destroyHeight = originalDestroyHeight,
            launchStuds = 400,
        })
    end

    return true
end

----------------------------------------------------------------------
-- ABAS
----------------------------------------------------------------------

local Main = Window:AddTab({
    Name = "Main",
    Icon = "home",
    Color = "Orchid",
    Description = "Funções principais do hub.",
})

local BUBBLE_ASSET_FILE = "ShadowBlade/logo_sb.png"
local BUBBLE_LOGO_B64 = ""

local function Base64Decode(data)
    local b = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    data = string.gsub(data, "[^" .. b .. "=]", "")
    return (data:gsub(".", function(x)
        if x == "=" then return "" end
        local r, f = "", (b:find(x) - 1)
        for i = 6, 1, -1 do
            r = r .. (f % 2 ^ i - f % 2 ^ (i - 1) > 0 and "1" or "0")
        end
        return r
    end):gsub("%d%d%d?%d?%d?%d?%d?%d?", function(x)
        if #x ~= 8 then return "" end
        local c = 0
        for i = 1, 8 do
            c = c + (x:sub(i, i) == "1" and 2 ^ (8 - i) or 0)
        end
        return string.char(c)
    end))
end

local function ResolveBubbleAsset()
    if type(BUBBLE_LOGO_B64) ~= "string" or BUBBLE_LOGO_B64 == "" then
        return ""
    end
    local assetFn = getcustomasset or getsynasset
    if type(assetFn) == "function" and type(writefile) == "function" then
        pcall(function()
            if makefolder and isfolder and not isfolder("ShadowBlade") then
                makefolder("ShadowBlade")
            end
            writefile(BUBBLE_ASSET_FILE, Base64Decode(BUBBLE_LOGO_B64))
        end)
        local ok, assetId = pcall(assetFn, BUBBLE_ASSET_FILE)
        if ok and type(assetId) == "string" and assetId ~= "" then
            return assetId
        end
    end
    return ""
end

local function ApplyBubbleImage(imageId)
    if type(imageId) ~= "string" or imageId == "" then
        return
    end
    task.spawn(function()
        for _ = 1, 30 do
            local parent = GetGuiParent()
            for _, obj in ipairs(parent:GetDescendants()) do
                if (obj:IsA("ImageButton") or obj:IsA("TextButton"))
                    and math.abs(obj.AbsoluteSize.X - 46) <= 4
                    and math.abs(obj.AbsoluteSize.Y - 46) <= 4
                then
                    for _, child in ipairs(obj:GetChildren()) do
                        if child:IsA("ImageLabel") or child:IsA("TextLabel") then
                            child.Visible = false
                        end
                    end
                    local img = obj:FindFirstChild("ShadowBladeBubbleIcon") or Instance.new("ImageLabel")
                    img.Name = "ShadowBladeBubbleIcon"
                    img.Size = UDim2.fromScale(1, 1)
                    img.BackgroundTransparency = 1
                    img.Image = imageId
                    img.ScaleType = Enum.ScaleType.Crop
                    img.ZIndex = obj.ZIndex + 2
                    img.Parent = obj
                    if not img:FindFirstChildOfClass("UICorner") then
                        local c = Instance.new("UICorner")
                        c.CornerRadius = UDim.new(1, 0)
                        c.Parent = img
                    end
                    return
                end
            end
            task.wait(0.2)
        end
    end)
end

ApplyBubbleImage(ResolveBubbleAsset())

local MAP_IMAGES = {
    ["Lobby"] = "",
    ["Bank 2"] = "",
    ["Bio Lab"] = "",
    ["Factory"] = "",
    ["Hospital 3"] = "",
    ["Hotel 2"] = "",
    ["House 2"] = "",
    ["Mansion 2"] = "",
    ["Mil-Base"] = "",
    ["NSOffice"] = "",
    ["Office 3"] = "",
    ["Pier"] = "",
    ["Police Station"] = "",
    ["Research Facility"] = "",
    ["Workplace"] = "",
    ["Yacht"] = "",
}

local MapCardSection = Main:AddSection("Mapa Atual")
local MapCardTitle = MapCardSection:AddLabel("Mapa: Aguardando partida...")
local MapCardState = MapCardSection:AddLabel("Status: Lobby | Tempo: --")
local MapCardStats = MapCardSection:AddLabel("Moedas no mapa: 0 | Arma no chão: Não")
local MapCardRoles = MapCardSection:AddLabel("Murderer: -- | Sheriff: --")
local MapCardSelf = MapCardSection:AddLabel("Seu papel: -- | Vivos: -- | FPS: -- | Ping: --")

local MapVisualFrame, MapVisualImage, MapVisualBadge, MapVisualCaption
do
    local parent = GetGuiParent()
    local screenGui = Instance.new("ScreenGui")
    screenGui.Name = "ShadowBladeMapVisualCard"
    screenGui.ResetOnSpawn = false
    screenGui.IgnoreGuiInset = true
    screenGui.DisplayOrder = 9990
    screenGui.Enabled = false
    screenGui.Parent = parent

    local card = Instance.new("Frame")
    card.Name = "MapCard"
    card.AnchorPoint = Vector2.new(1, 0)
    card.Position = UDim2.new(1, -18, 0, 18)
    card.Size = UDim2.fromOffset(230, 138)
    card.BackgroundColor3 = Color3.fromRGB(16, 19, 28)
    card.BackgroundTransparency = 0.08
    card.BorderSizePixel = 0
    card.Parent = screenGui
    Instance.new("UICorner", card).CornerRadius = UDim.new(0, 10)

    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.fromRGB(70, 145, 255)
    stroke.Thickness = 1.2
    stroke.Transparency = 0.35
    stroke.Parent = card

    local img = Instance.new("ImageLabel")
    img.Name = "MapImage"
    img.Size = UDim2.new(1, -12, 0, 82)
    img.Position = UDim2.fromOffset(6, 6)
    img.BackgroundColor3 = Color3.fromRGB(28, 33, 48)
    img.BorderSizePixel = 0
    img.Image = ""
    img.ScaleType = Enum.ScaleType.Crop
    img.Parent = card
    Instance.new("UICorner", img).CornerRadius = UDim.new(0, 7)

    local badge = Instance.new("TextLabel")
    badge.Name = "MapNameBadge"
    badge.AnchorPoint = Vector2.new(0, 1)
    badge.Position = UDim2.new(0, 6, 1, -6)
    badge.Size = UDim2.new(1, 0, 0, 22)
    badge.BackgroundColor3 = Color3.fromRGB(8, 10, 16)
    badge.BackgroundTransparency = 0.25
    badge.Font = Enum.Font.GothamBold
    badge.Text = "MAPA: Lobby"
    badge.TextColor3 = Color3.fromRGB(255, 255, 255)
    badge.TextSize = 12
    badge.Parent = img
    Instance.new("UICorner", badge).CornerRadius = UDim.new(0, 5)

    local caption = Instance.new("TextLabel")
    caption.Name = "MapMeta"
    caption.Position = UDim2.fromOffset(8, 92)
    caption.Size = UDim2.new(1, -16, 0, 40)
    caption.BackgroundTransparency = 1
    caption.Font = Enum.Font.Gotham
    caption.Text = "Aguardando partida..."
    caption.TextColor3 = Color3.fromRGB(205, 214, 232)
    caption.TextSize = 11
    caption.TextXAlignment = Enum.TextXAlignment.Left
    caption.TextYAlignment = Enum.TextYAlignment.Top
    caption.TextWrapped = true
    caption.Parent = card

    MapVisualFrame = screenGui
    MapVisualImage = img
    MapVisualBadge = badge
    MapVisualCaption = caption
end

MapCardSection:AddToggle({
    Name = "Card visual do mapa (com imagem)",
    Default = true,
    Callback = function(value)
        if MapVisualFrame then
            MapVisualFrame.Enabled = value == true
        end
    end,
})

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

    local SessionSection = Misc:AddSection("Sessão")
    local SessionLabel = SessionSection:AddLabel("FPS: -- | Ping: --")
    local RoundLabel = SessionSection:AddLabel("Mapa: -- | Vivos: --")
    SessionSection:AddToggle({
        Name = "Round timer na tela",
        Default = false,
        Callback = function(value)
            RoundTimerVisible = value == true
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
        local lastRoleMapName = nil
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

            local mapName, alive, totalPlayers, timeText = "Lobby / Nenhum", 0, #Players:GetPlayers(), "--"
            local activeMap = nil
            local mapFolder = workspace:FindFirstChild("Map")
            if mapFolder then
                for _, child in ipairs(mapFolder:GetChildren()) do
                    if child:IsA("Model") or child:IsA("Folder") then
                        activeMap = child
                        mapName = child.Name
                        break
                    end
                end
            end
            if not activeMap then
                for _, obj in ipairs(workspace:GetChildren()) do
                    if obj:FindFirstChild("CoinContainer") and obj:FindFirstChild("Spawns") then
                        activeMap = obj
                        mapName = obj.Name
                        break
                    end
                end
            end

            -- round novo = papéis novos: limpa o cache de papel
            if mapName ~= lastRoleMapName then
                lastRoleMapName = mapName
                ClearRoleCache()
            end

            local coinsCount = 0
            local gunDropped = false
            if activeMap then
                local coinContainer = activeMap:FindFirstChild("CoinContainer")
                if coinContainer then
                    for _, c in ipairs(coinContainer:GetChildren()) do
                        if c:IsA("BasePart") or c:IsA("Model") then
                            coinsCount += 1
                        end
                    end
                end
                if activeMap:FindFirstChild("GunDrop") then
                    gunDropped = true
                end
            end

            local murdererName, sheriffName = "--", "--"
            for _, player in ipairs(Players:GetPlayers()) do
                local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
                if humanoid and humanoid.Health > 0 then
                    alive += 1
                end
                local pRole = GetMM2Role(player)
                if pRole == "Murderer" then
                    murdererName = player.DisplayName
                elseif pRole == "Sheriff" then
                    sheriffName = player.DisplayName
                end
            end

            local timeLeft = GetRoundSeconds()
            if timeLeft then
                timeText = string.format("%d:%02d", math.floor(timeLeft / 60), math.floor(timeLeft % 60))
            end

            local roundStatus = activeMap and "Em partida" or "No Lobby"
            local role = GetMM2Role(LocalPlayer)

            local mappedImg = MAP_IMAGES[mapName]
            if not mappedImg or mappedImg == "" then
                for k, v in pairs(MAP_IMAGES) do
                    if v ~= "" and (string.lower(mapName):find(string.lower(k), 1, true) or string.lower(k):find(string.lower(mapName), 1, true)) then
                        mappedImg = v
                        break
                    end
                end
            end

            RoundLabel.Set("Mapa: " .. mapName .. " | Vivos: " .. tostring(alive) .. "/" .. tostring(totalPlayers) .. " | Tempo: " .. timeText)
            MapCardTitle.Set("Mapa: " .. mapName)
            MapCardState.Set("Status: " .. roundStatus .. " | Tempo: " .. timeText)
            MapCardStats.Set("Moedas no mapa: " .. tostring(coinsCount) .. " | Revolver no chão: " .. (gunDropped and "SIM" or "Não"))
            MapCardRoles.Set("Murderer: " .. murdererName .. " | Sheriff: " .. sheriffName)
            MapCardSelf.Set("Seu papel: " .. tostring(role) .. " | Vivos: " .. tostring(alive) .. "/" .. tostring(totalPlayers) .. " | FPS: " .. tostring(fps) .. " | Ping: " .. ping)

            if MapVisualBadge and MapVisualImage and MapVisualCaption then
                MapVisualBadge.Text = "MAPA: " .. mapName
                MapVisualImage.Image = mappedImg or ""
                MapVisualCaption.Text = roundStatus .. " • " .. timeText .. " • Vivos: " .. tostring(alive) .. "/" .. tostring(totalPlayers) .. "\n" .. (mappedImg and mappedImg ~= "" and "Imagem carregada" or "Sem ID em MAP_IMAGES (mostrando identificação)")
            end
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
    local EmoteMaxDuration = 8
    local EmoteInput

    local function GetEmoteRemote()
        local remotes = ReplicatedStorage:FindFirstChild("Remotes")
        local misc = remotes and remotes:FindFirstChild("Misc")
        local remote = misc and misc:FindFirstChild("PlayEmote")
        if remote and (remote:IsA("RemoteEvent") or remote:IsA("BindableEvent")) then
            return remote
        end

        local direct = ReplicatedStorage:FindFirstChild("PlayEmote")
        if direct and (direct:IsA("RemoteEvent") or direct:IsA("BindableEvent")) then
            return direct
        end

        local nested = ReplicatedStorage:FindFirstChild("PlayEmote", true)
        if nested and (nested:IsA("RemoteEvent") or nested:IsA("BindableEvent")) then
            return nested
        end

        return nil
    end

    local function FireEmote(remote, id)
        if not remote then
            return false
        end

        if remote:IsA("RemoteEvent") then
            return pcall(function()
                remote:FireServer(id)
            end)
        elseif remote:IsA("BindableEvent") then
            return pcall(function()
                remote:Fire(id)
            end)
        end

        return false
    end

    PlayEmote = function(id)
        if EmoteCooldown then
            return false
        end

        local humanoid = GetHumanoid()
        if not humanoid or humanoid.Health <= 0 then
            return false
        end

        local remote = GetEmoteRemote()
        if not remote then
            Notify("Remote de emote não encontrado.", "warning")
            return false
        end

        EmoteCooldown = true
        task.delay(0.25, function()
            EmoteCooldown = false
        end)

        if SuspendCustomAnimations then
            SuspendCustomAnimations(EmoteMaxDuration)
        end

        local character = LocalPlayer.Character
        local animateScript = character and character:FindFirstChild("Animate")
        if animateScript and animateScript:IsA("LocalScript") then
            animateScript.Disabled = false
        end

        local ok = FireEmote(remote, id)
        if not ok then
            Notify("Não foi possível enviar o emote: " .. tostring(id), "warning")
            return false
        end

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

    local SelectedEmote = "sit"
    EmoteSection:AddDropdown({
        Name = "Emote Selector",
        Options = EMOTES_OK,
        Default = SelectedEmote,
        Callback = function(value)
            if type(value) == "table" then
                SelectedEmote = value[1] or value.Title or value.Value
            else
                SelectedEmote = value
            end
        end,
    })
    EmoteSection:AddButton({
        Name = "Play Selected Emote",
        Icon = "play",
        Callback = function()
            if SelectedEmote then
                PlayEmote(SelectedEmote)
            end
        end,
    })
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
        Name = "Duração máxima do emote",
        Min = 2,
        Max = 15,
        Default = 8,
        Increment = 0.5,
        Suffix = " s",
        Hint = "tempo máximo com as animações paradas",
        Callback = function(value)
            EmoteMaxDuration = value
        end,
    })
    AddEmoteButtons(Misc:AddSection("Emotes não confirmados"), EMOTES_TEST, "crosshair")

    local FlingSection = Misc:AddSection("Fling por papel")
    FlingSection:AddButton({
        Name = "Fling Murderer",
        Icon = "skull",
        Callback = function()
            local target = FindPlayerByRole("Murderer")
            if target then
                FlingTarget(target)
            else
                Notify("Murderer não encontrado.", "warning")
            end
        end,
    })
    FlingSection:AddButton({
        Name = "Fling Sheriff",
        Icon = "shield",
        Callback = function()
            local target = FindPlayerByRole("Sheriff")
            if target then
                FlingTarget(target)
            else
                Notify("Sheriff não encontrado.", "warning")
            end
        end,
    })
    FlingSection:AddButton({
        Name = "To Be Sheriff",
        Icon = "award",
        Hint = "fling no Sheriff + grab do revolver quando dropar",
        Callback = function()
            ToBeSheriff()
        end,
    })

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
            print("[ShadowBlade] owned:", text)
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
            print("[ShadowBlade] ids:", text)
            Notify("Ids (" .. #found .. "): " .. text, "info")
        end,
    })
end

----------------------------------------------------------------------
-- VISUALS (ESP) + ESP DO REVOLVER + ESP DA FACA + DUAL WIELD
----------------------------------------------------------------------

VisualFolder = SafeParent(Instance.new("Folder"))
VisualFolder.Name = "ShadowBladeMM2Visuals"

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
        VisualsEnabled = enabled == true
        if not VisualsEnabled then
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

    local EspSection = Visuals:AddSection("ESP por papel")
    for _, item in ipairs({
        { "ESP ativado", false, function(value) SetVisualsEnabled(value) end },
        { "Mostrar nomes", true, function(value) ShowNames = value == true end },
        { "Mostrar distância", true, function(value) ShowDistance = value == true end },
        { "Mostrar vida", true, function(value) ShowHealth = value == true end },
        { "Highlight no corpo", true, function(value) ShowHighlights = value == true end },
        { "Caixa (box)", false, function(value) ShowBoxes = value == true end },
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
                RoleShow[roleName] = value == true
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
            WeaponESPEnabled = value == true
            if not WeaponESPEnabled then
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

    ------------------------------------------------------------------
    -- ESP DA FACA ARREMESSADA (só em voo)
    --
    -- O gatilho não pode ser "é uma Tool fora do player" porque isso pega
    -- também as facas paradas no chão. É movimento: a faca só ganha ESP
    -- enquanto a velocidade/deslocamento do Handle passar do limiar, e o
    -- ESP apaga pouco depois de ela pousar.
    ------------------------------------------------------------------

    local KnifeESPEnabled = false
    local KnifeESPObjects = {}
    local KnifeWatching = {}
    local MaxKnifeDistance = 1500
    local KNIFE_NAMES = { Knife = true, KnifeDrop = true }

    local THROWN_SPEED = 12      -- studs/s para contar como arremessada
    local THROWN_LINGER = 0.45   -- segura o ESP depois que ela desacelera
    local THROWN_GRACE = 0.4     -- janela inicial antes de desistir

    local function IsInPlayerContainer(inst)
        for _, player in ipairs(Players:GetPlayers()) do
            local char = player.Character
            local backpack = player:FindFirstChildOfClass("Backpack")
            if (char and inst:IsDescendantOf(char)) or (backpack and inst:IsDescendantOf(backpack)) then
                return true
            end
        end
        return false
    end

    local function KnifePart(knife)
        return knife:FindFirstChild("Handle") or knife:FindFirstChildWhichIsA("BasePart", true)
    end

    local function KnifePosition(knife)
        local part = KnifePart(knife)
        if part then
            return part.Position
        end
        local ok, pivot = pcall(function()
            return knife:GetPivot().Position
        end)
        return ok and pivot or nil
    end

    local function KnifeSpeed(knife)
        local part = KnifePart(knife)
        if not part then
            return 0
        end
        local ok, velocity = pcall(function()
            return part.AssemblyLinearVelocity.Magnitude
        end)
        if ok and velocity then
            return velocity
        end
        local ok2, fallback = pcall(function()
            return part.Velocity.Magnitude
        end)
        return ok2 and fallback or 0
    end

    local function DestroyKnifeESP(knife)
        local objects = KnifeESPObjects[knife]
        if objects then
            for _, object in pairs(objects) do
                if object and object.Parent then
                    object:Destroy()
                end
            end
            KnifeESPObjects[knife] = nil
        end
    end

    local function ClearKnifeESP()
        for knife in pairs(KnifeESPObjects) do
            DestroyKnifeESP(knife)
        end
    end

    local function AddKnifeESP(knife, distance)
        local color = Color3.fromRGB(255, 40, 120)
        local part = KnifePart(knife)
        local objects = KnifeESPObjects[knife]

        if not objects then
            local highlight = Instance.new("Highlight")
            highlight.Adornee = knife
            highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
            highlight.FillColor = color
            highlight.OutlineColor = color
            highlight.FillTransparency = 0.3
            highlight.Parent = VisualFolder

            local billboard = Instance.new("BillboardGui")
            billboard.Adornee = part or knife
            billboard.AlwaysOnTop = true
            billboard.Size = UDim2.fromOffset(190, 38)
            billboard.StudsOffset = Vector3.new(0, 1.6, 0)
            billboard.Parent = VisualFolder

            local label = Instance.new("TextLabel")
            label.BackgroundTransparency = 1
            label.Size = UDim2.fromScale(1, 1)
            label.Font = Enum.Font.GothamBold
            label.TextSize = 13
            label.TextColor3 = color
            label.TextStrokeTransparency = 0.25
            label.Parent = billboard

            objects = { Highlight = highlight, Billboard = billboard, Label = label }
            KnifeESPObjects[knife] = objects
        end

        if part then
            objects.Billboard.Adornee = part
        end

        if distance and distance <= 40 then
            objects.Label.TextColor3 = Color3.fromRGB(255, 235, 60)
            objects.Label.Text = string.format("FACA VINDO [%d]", math.floor(distance))
        elseif distance then
            objects.Label.TextColor3 = color
            objects.Label.Text = string.format("FACA [%d studs]", math.floor(distance))
        else
            objects.Label.Text = "FACA"
        end
    end

    local function WatchKnife(knife)
        if KnifeWatching[knife] then
            return
        end
        KnifeWatching[knife] = true

        task.spawn(function()
            local lastPos = KnifePosition(knife)
            local lastClock = os.clock()
            local flyingUntil = 0
            local graceEnd = tick() + THROWN_GRACE
            local deadline = tick() + 4

            while tick() < deadline do
                if not knife.Parent then
                    break
                end

                local position = KnifePosition(knife)
                local now = os.clock()
                local speed = KnifeSpeed(knife)

                if lastPos and position then
                    local elapsed = math.max(now - lastClock, 0.001)
                    local delta = (position - lastPos).Magnitude / elapsed
                    speed = math.max(speed, delta)
                end

                lastPos = position
                lastClock = now

                if speed >= THROWN_SPEED then
                    flyingUntil = tick() + THROWN_LINGER
                end

                if tick() <= flyingUntil then
                    if KnifeESPEnabled then
                        local root = GetRoot()
                        local distance = (root and position) and (position - root.Position).Magnitude or nil
                        if not distance or distance <= MaxKnifeDistance then
                            AddKnifeESP(knife, distance)
                        end
                    end
                else
                    DestroyKnifeESP(knife)
                    if tick() > graceEnd and tick() > flyingUntil + 0.15 then
                        break
                    end
                end

                RunService.Heartbeat:Wait()
            end

            DestroyKnifeESP(knife)
            KnifeWatching[knife] = nil
        end)
    end

    local function RescanKnives()
        for _, obj in ipairs(workspace:GetDescendants()) do
            if KNIFE_NAMES[obj.Name]
                and (obj:IsA("Tool") or obj:IsA("Model"))
                and not IsInPlayerContainer(obj)
            then
                WatchKnife(obj)
            end
        end
    end

    workspace.DescendantAdded:Connect(function(object)
        if not KnifeESPEnabled then
            return
        end
        if not KNIFE_NAMES[object.Name] or not (object:IsA("Tool") or object:IsA("Model")) then
            return
        end
        if IsInPlayerContainer(object) then
            return
        end
        task.defer(function()
            WatchKnife(object)
        end)
    end)

    workspace.DescendantRemoving:Connect(function(object)
        if KnifeESPObjects[object] then
            DestroyKnifeESP(object)
        end
    end)

    local KnifeEspSection = Visuals:AddSection("Faca arremessada (voo)")
    KnifeEspSection:AddToggle({
        Name = "ESP da faca em voo",
        Default = false,
        Hint = "acende só enquanto a faca está arremessada, inclusive a tua",
        Callback = function(value)
            KnifeESPEnabled = value == true
            if KnifeESPEnabled then
                task.spawn(RescanKnives)
            else
                ClearKnifeESP()
            end
        end,
    })
    KnifeEspSection:AddSlider({
        Name = "Distância máxima da faca",
        Min = 100,
        Max = 3000,
        Default = 1500,
        Increment = 100,
        Suffix = " studs",
        Callback = function(value)
            MaxKnifeDistance = value
        end,
    })

    ------------------------------------------------------------------
    -- DUAL WIELD FALSO (visual, local)
    --
    -- Dual Wield é um efeito de loja guardado no perfil, logo o servidor é
    -- que decide. O que dá para fazer no cliente é reproduzir o visual:
    -- um clone espelhado da faca na mão esquerda. Como no efeito real a
    -- segunda faca também não acerta ninguém, o resultado é igual.
    ------------------------------------------------------------------

    local DualWieldEnabled = false
    local DualWieldWeld, DualWieldClone
    local DualWieldConns = {}

    local function ClearDualWieldParts()
        if DualWieldWeld then
            pcall(function() DualWieldWeld:Destroy() end)
            DualWieldWeld = nil
        end
        if DualWieldClone then
            pcall(function() DualWieldClone:Destroy() end)
            DualWieldClone = nil
        end
    end

    local function StopDualWield()
        for _, conn in ipairs(DualWieldConns) do
            pcall(function() conn:Disconnect() end)
        end
        table.clear(DualWieldConns)
        ClearDualWieldParts()
    end

    local function BuildDualWield()
        ClearDualWieldParts()
        if not DualWieldEnabled then
            return
        end

        local character = LocalPlayer.Character
        local hand = character and (character:FindFirstChild("LeftHand") or character:FindFirstChild("Left Arm"))
        local knife = character and character:FindFirstChild("Knife")
        local handle = knife and knife:FindFirstChild("Handle")
        if not hand or not handle then
            return
        end

        local clone = handle:Clone()
        clone.Name = "DualWieldFake"
        clone.CanCollide = false
        clone.Massless = true
        clone.Anchored = false
        clone.Parent = character

        local weld = Instance.new("Weld")
        weld.Name = "DualWieldWeld"
        weld.Part0 = hand
        weld.Part1 = clone
        weld.C0 = CFrame.new(0, 0, 0) * CFrame.Angles(0, math.pi, 0)
        weld.Parent = clone

        DualWieldClone = clone
        DualWieldWeld = weld
    end

    local function WatchDualWield()
        StopDualWield()
        if not DualWieldEnabled then
            return
        end

        local character = LocalPlayer.Character
        if not character then
            return
        end

        BuildDualWield()

        DualWieldConns[#DualWieldConns + 1] = character.ChildAdded:Connect(function(child)
            if child.Name == "Knife" then
                task.delay(0.2, BuildDualWield)
            end
        end)

        DualWieldConns[#DualWieldConns + 1] = character.ChildRemoved:Connect(function(child)
            if child.Name == "Knife" then
                task.delay(0.05, BuildDualWield)
            end
        end)
    end

    LocalPlayer.CharacterAdded:Connect(function()
        task.delay(0.8, WatchDualWield)
    end)

    local DualWieldSection = Visuals:AddSection("Dual Wield (visual)")
    DualWieldSection:AddToggle({
        Name = "Segunda faca na mão esquerda",
        Default = false,
        Hint = "só tu vês; a faca extra não acerta",
        Callback = function(value)
            DualWieldEnabled = value == true
            if DualWieldEnabled then
                WatchDualWield()
            else
                StopDualWield()
            end
        end,
    })

    Visuals:AddSection("Destaque"):AddToggle({
        Name = "Rainbow em si mesmo",
        Default = false,
        Callback = function(value)
            RainbowSelfEnabled = value == true
            SetRainbowHighlight(RainbowSelfEnabled)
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

    SetVisualsEnabled(false)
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

    local function GetBoostDirection()
        local humanoid = GetHumanoid()
        local camera = workspace.CurrentCamera
        local move = humanoid and humanoid.MoveDirection or Vector3.zero

        if move.Magnitude < 0.05 then
            if not camera then
                return nil
            end
            move = camera.CFrame.LookVector * Vector3.new(1, 0, 1)
        end

        if move.Magnitude < 0.05 then
            return nil
        end

        return move.Unit
    end

    local function ApplyAirBoost(alpha)
        local root = GetRoot()
        local humanoid = GetHumanoid()
        if not root or not humanoid then
            return
        end
        if humanoid.FloorMaterial ~= Enum.Material.Air then
            return
        end

        local direction = GetBoostDirection()
        if not direction then
            return
        end

        local velocity = root.AssemblyLinearVelocity
        local target = Vector3.new(direction.X * AirBoostPower, velocity.Y, direction.Z * AirBoostPower)
        root.AssemblyLinearVelocity = velocity:Lerp(target, math.clamp(alpha, 0, 1))
    end

    RunService.Heartbeat:Connect(function(dt)
        if MovementEnabled then
            ApplyMovement()
        end
        if Noclip then
            SetCollision(false)
        end
        if AirBoost then
            local humanoid = GetHumanoid()
            if humanoid and humanoid.MoveDirection.Magnitude > 0.05 then
                ApplyAirBoost(math.clamp(dt * 14, 0, 1))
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
            ApplyAirBoost(0.65)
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
            MovementEnabled = value == true
            if not MovementEnabled then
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
            InfiniteJump = value == true
        end,
    })
    MovementSection:AddToggle({
        Name = "Air Boost",
        Default = false,
        Callback = function(value)
            AirBoost = value == true
            Notify("Air Boost: " .. (AirBoost and "ON" or "OFF"), AirBoost and "success" or "info")
        end,
    })
    MovementSection:AddSlider({
        Name = "Velocidade do Air Boost",
        Min = 10,
        Max = 100,
        Default = 90,
        Increment = 5,
        Suffix = " studs/s",
        Hint = "empurrão horizontal no ar; segura a direção",
        Callback = function(value)
            AirBoostPower = value
        end,
    })
    MovementSection:AddToggle({
        Name = "Noclip",
        Default = false,
        Callback = function(value)
            Noclip = value == true and MovementEnabled
            if not Noclip then
                SetCollision(true)
            end
        end,
    })
    MovementSection:AddToggle({
        Name = "Invisible",
        Default = false,
        Hint = "ativa o método de invisibilidade da source enviada",
        Callback = function(value)
            ToggleInvisible(value == true)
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
        Range = 1000,
        IgnoreFriends = true,
        IgnoreDead = true,
    }

    local SilentAim = false
    local ShootOnHit = false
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
    local LastShot = 0
    local LeadScale = 1
    local BulletSpeed = 3000

    local ThrowRange = 150
    local ThrowDisguise = 0.15
    local ThrowSpeed = 150
    local ThrowGravity = 0.35
    local ThrowBusy = false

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
        local targetPart = character and (
            character:FindFirstChild("UpperTorso")
            or character:FindFirstChild("Torso")
            or character:FindFirstChild("HumanoidRootPart")
        )
        if targetPart then
            return targetPart.Position
        end

        local okPivot, pivot = pcall(function()
            return character:GetPivot()
        end)
        return okPivot and pivot.Position or nil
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

    ------------------------------------------------------------------
    -- RASTREIO DE MOVIMENTO
    --
    -- O AssemblyLinearVelocity do alvo dá picos absurdos quando ele é
    -- flingado, teleportado ou quando a posse de rede muda. Em vez de ler
    -- a velocidade uma vez no clique, a posição de cada jogador é amostrada
    -- a cada Heartbeat e a velocidade passa por um filtro exponencial.
    ------------------------------------------------------------------
    local VelocityTrack = {}

    local function TargetPart(player)
        local character = player and player.Character
        if not character then
            return nil
        end
        return character:FindFirstChild("UpperTorso")
            or character:FindFirstChild("Torso")
            or character:FindFirstChild("HumanoidRootPart")
    end

    task.spawn(function()
        while true do
            for _, player in ipairs(Players:GetPlayers()) do
                if player ~= LocalPlayer then
                    local part = TargetPart(player)
                    if part then
                        local entry = VelocityTrack[player]
                        local now = os.clock()
                        local position = part.Position

                        if not entry then
                            VelocityTrack[player] = { pos = position, at = now, vel = Vector3.zero }
                        else
                            local dt = now - entry.at
                            if dt >= 0.008 then
                                local instant = (position - entry.pos) / dt
                                -- teto de 400 studs/s: acima disto é teleporte/fling
                                if instant.Magnitude > 400 then
                                    instant = instant.Unit * 400
                                end
                                entry.vel = entry.vel:Lerp(instant, math.clamp(dt * 18, 0.2, 0.85))
                                entry.pos = position
                                entry.at = now
                            end
                        end
                    else
                        VelocityTrack[player] = nil
                    end
                end
            end
            RunService.Heartbeat:Wait()
        end
    end)

    Players.PlayerRemoving:Connect(function(player)
        VelocityTrack[player] = nil
    end)

    local VisibilityParams = RaycastParams.new()
    pcall(function()
        VisibilityParams.FilterType = Enum.RaycastFilterType.Exclude
    end)
    VisibilityParams.IgnoreWater = true

    -- Linha de visão real: sai da cabeça do boneco local (não da câmara, que
    -- fica atrás e é tapada pelo próprio corpo) e testa cabeça, tronco e root.
    -- Não exige que o alvo esteja no ecrã, por isso alvos ao lado deixam de
    -- dar "nenhum alvo visível".
    local function IsTargetVisible(targetCharacter, targetRoot)
        if not targetCharacter then
            return false
        end

        local localCharacter = LocalPlayer.Character
        local localHead = localCharacter and (
            localCharacter:FindFirstChild("Head")
            or localCharacter:FindFirstChild("HumanoidRootPart")
        )
        local origin = localHead and localHead.Position
        if not origin then
            local camera = workspace.CurrentCamera
            origin = camera and camera.CFrame.Position
        end
        if not origin then
            return false
        end

        local filter = { VisualFolder }
        if localCharacter then
            table.insert(filter, localCharacter)
        end
        VisibilityParams.FilterDescendantsInstances = filter

        local points = {
            targetCharacter:FindFirstChild("Head"),
            targetCharacter:FindFirstChild("UpperTorso"),
            targetCharacter:FindFirstChild("Torso"),
            targetRoot,
        }

        for _, part in ipairs(points) do
            if part and part:IsA("BasePart") then
                local result = workspace:Raycast(origin, part.Position - origin, VisibilityParams)
                if not result or result.Instance:IsDescendantOf(targetCharacter) then
                    return true
                end
            end
        end

        return false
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

    -- Três níveis de prioridade: murderer confirmado por papel, portador de
    -- faca, e por fim qualquer jogador visível. Sem os dois primeiros níveis
    -- o botão falhava sempre que a deteção de papel não resolvia.
    local function FindTarget(wallbang, maxDistance)
        local myRoot = GetRoot()
        if not myRoot then
            return nil
        end

        local limit = maxDistance or CombatState.Range
        local best, bestTier, bestDistance = nil, 99, math.huge

        for _, player in ipairs(Players:GetPlayers()) do
            local character = player.Character
            local humanoid = character and character:FindFirstChildOfClass("Humanoid")
            local root = character and character:FindFirstChild("HumanoidRootPart")

            if player ~= LocalPlayer and humanoid and root
                and (not CombatState.IgnoreDead or humanoid.Health > 0)
                and not IsFriend(player)
            then
                local distance = (root.Position - myRoot.Position).Magnitude
                if distance <= limit then
                    local tier
                    if GetMM2Role(player) == "Murderer" then
                        tier = 1
                    elseif HasTool(player, "Knife") then
                        tier = 2
                    else
                        tier = 3
                    end

                    if (wallbang or IsTargetVisible(character, root))
                        and (tier < bestTier or (tier == bestTier and distance < bestDistance))
                    then
                        best, bestTier, bestDistance = player, tier, distance
                    end
                end
            end
        end

        return best
    end

    local function FindThrowTarget()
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
                if distance <= ThrowRange and distance < bestDistance then
                    best, bestDistance = player, distance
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

    local function EquipGun(waitSeconds)
        local gun = GetLocalTool("Gun")
        if not gun then
            return nil
        end
        if gun.Parent ~= LocalPlayer.Character then
            Equip("Gun")
            local waited = 0
            while gun.Parent ~= LocalPlayer.Character and waited < (waitSeconds or 0.5) do
                task.wait(0.03)
                waited += 0.03
            end
        end
        return gun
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

    -- Predição para arma hitscan: só interessa compensar ping + movimento
    -- durante a janela de ping. Usa a velocidade filtrada, trata o alvo no ar
    -- com queda gravítica e limita o lead para um fling não atirar a mira
    -- para fora do mapa.
    local function GetPredictedPosition(player)
        local part = TargetPart(player)
        if not part then
            return nil
        end

        local entry = VelocityTrack[player]
        local velocity = entry and entry.vel or Vector3.zero
        local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
        local airborne = humanoid and humanoid.FloorMaterial == Enum.Material.Air
        local ping = math.clamp(LocalPlayer:GetNetworkPing() * LeadScale, 0, 0.5)

        local lead = velocity * ping
        if airborne and velocity.Y > -5 then
            lead += Vector3.new(0, -0.5 * workspace.Gravity * ping * ping, 0)
        end

        if lead.Magnitude > 30 then
            lead = lead.Unit * 30
        end

        return part.Position + lead
    end

    local function PredictProjectile(target, speed, origin, extraDelay)
        local character = target and target.Character
        local torso = character and (character:FindFirstChild("UpperTorso") or character:FindFirstChild("HumanoidRootPart"))
        local humanoid = character and character:FindFirstChildOfClass("Humanoid")
        if not torso then
            return nil
        end

        local originPos = origin or GetShootOrigin() or torso.Position
        local rawVel = torso.AssemblyLinearVelocity
        local throwSpeed = math.max(speed or ThrowSpeed or 150, 20)
        local ping = (LocalPlayer:GetNetworkPing() * LeadScale) + (extraDelay or 0)

        local inAir = humanoid and humanoid.FloorMaterial == Enum.Material.Air
        local vx, vz = rawVel.X, rawVel.Z
        local vy = inAir and rawVel.Y or 0
        local targetVel = Vector3.new(vx, vy, vz)

        local startTargetPos = torso.Position + targetVel * ping
        if inAir then
            startTargetPos += Vector3.new(0, -0.5 * workspace.Gravity * ping * ping, 0)
        end

        local rel = startTargetPos - originPos
        local a = targetVel:Dot(targetVel) - (throwSpeed * throwSpeed)
        local b = 2 * rel:Dot(targetVel)
        local c = rel:Dot(rel)

        local flightTime
        if math.abs(a) < 1e-4 then
            flightTime = (math.abs(b) > 1e-4) and math.max(-c / b, 0) or (rel.Magnitude / throwSpeed)
        else
            local disc = b * b - 4 * a * c
            if disc >= 0 then
                local sqrtDisc = math.sqrt(disc)
                local t1 = (-b - sqrtDisc) / (2 * a)
                local t2 = (-b + sqrtDisc) / (2 * a)
                if t1 > 0 and t2 > 0 then
                    flightTime = math.min(t1, t2)
                elseif t1 > 0 then
                    flightTime = t1
                elseif t2 > 0 then
                    flightTime = t2
                end
            end
        end

        if not flightTime or flightTime <= 0 or flightTime > 3.5 then
            flightTime = rel.Magnitude / throwSpeed
        end

        local predicted = startTargetPos + targetVel * flightTime
        if inAir then
            local dropY = -0.5 * workspace.Gravity * flightTime * flightTime
            predicted += Vector3.new(0, math.max(dropY, -14), 0)
        end

        local knifeGravity = workspace.Gravity * (ThrowGravity or 0.35)
        predicted += Vector3.new(0, 0.5 * knifeGravity * flightTime * flightTime, 0)

        return predicted
    end

    local function HasClearShot(target, originPos)
        local character = target and target.Character
        local torso = character and (
            character:FindFirstChild("UpperTorso")
            or character:FindFirstChild("Torso")
            or character:FindFirstChild("HumanoidRootPart")
            or character:FindFirstChild("Head")
        )
        if not torso or not originPos then
            return false
        end

        local params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        params.FilterDescendantsInstances = { LocalPlayer.Character }
        params.IgnoreWater = true

        local direction = torso.Position - originPos
        local result = workspace:Raycast(originPos, direction, params)
        return result ~= nil and result.Instance:IsDescendantOf(character)
    end

    -- O remote Shoot do MM2 usa o LOOK VECTOR do primeiro CFrame como
    -- direção do tiro. Passar CFrame.new(origem) (rotação identidade) manda
    -- o tiro sempre para -Z do mundo — era esse o tiro para o lado.
    local function ShootAt(target, wallbang)
        if os.clock() - LastShot < 0.1 then
            return false, "cooldown"
        end

        local gun = EquipGun(0.5)
        if not CanShoot(gun) then
            return false, "arma"
        end

        local originPos = GetShootOrigin()
        local predicted = GetPredictedPosition(target)
        if not originPos or not predicted then
            return false, "predição"
        end

        if not wallbang and not HasClearShot(target, originPos) then
            return false, "bloqueado"
        end

        local originCFrame = CFrame.lookAt(originPos, predicted)
        local shootRemote = gun:FindFirstChild("Shoot")

        if shootRemote and shootRemote:IsA("RemoteEvent") then
            local ok = pcall(function()
                shootRemote:FireServer(originCFrame, CFrame.new(predicted))
            end)
            if ok then
                LastShot = os.clock()
                return true
            end
        end

        -- fallback: mira a câmara e usa o próprio Tool:Activate
        AimAt(target)
        RunService.RenderStepped:Wait()
        AimAt(target)
        local okActivate = pcall(function()
            gun:Activate()
        end)
        if okActivate then
            LastShot = os.clock()
            return true
        end
        return false, "activate"
    end

    ShootTarget = function(wallbang)
        if not GetLocalTool("Gun") then
            Notify("Arma não encontrada (precisas ser Sheriff).", "warning")
            return
        end

        local target = FindTarget(wallbang == true, wallbang and 5000 or ShootRange)
        if not target and not wallbang then
            -- sem linha de visão, tenta o caminho de wallbang antes de desistir
            target = FindTarget(true, 5000)
            if target then
                wallbang = true
            end
        end

        if not target then
            Notify("Nenhum alvo no alcance (nem murderer detetado).", "info")
            return
        end

        -- 3 tentativas com re-leitura de posição: cobre alvo a mexer-se
        -- depressa e o cooldown do próprio remoto
        local lastReason
        for _ = 1, 3 do
            local ok, reason = ShootAt(target, wallbang == true)
            if ok then
                return
            end
            lastReason = reason or lastReason
            task.wait(0.07)
            if not target.Character then
                target = FindTarget(wallbang == true, wallbang and 5000 or ShootRange)
                if not target then
                    break
                end
            end
        end

        if lastReason == "bloqueado" then
            Notify("Alvo tapado por parede — usa Wallbang.", "warning")
        elseif lastReason == "arma" then
            Notify("Arma sem munição ou a recarregar.", "warning")
        else
            Notify("Não foi possível disparar agora.", "warning")
        end
    end

    WallbangTarget = function()
        if os.clock() - LastShot < 0.12 then
            return false
        end
        if not GetLocalTool("Gun") then
            Notify("Arma não encontrada (precisas ser Sheriff).", "warning")
            return false
        end

        local target = FindTarget(true, 5000)
        if not target or not target.Character then
            Notify("Nenhum Murderer encontrado para Wallbang.", "info")
            return false
        end

        local gun = EquipGun(0.5)
        if not CanShoot(gun) then
            return false
        end

        local predicted = GetPredictedPosition(target)
        local root = GetRoot()
        if not predicted or not root then
            return false
        end

        local shootRemote = gun:FindFirstChild("Shoot")
        local knifeLocal = gun:FindFirstChild("KnifeLocal")
        if shootRemote and shootRemote:IsA("RemoteEvent") then
            local ok = pcall(function()
                shootRemote:FireServer(CFrame.lookAt(root.Position, predicted), CFrame.new(predicted))
            end)
            if ok then
                LastShot = os.clock()
                return true
            end
        elseif knifeLocal then
            local createBeam = knifeLocal:FindFirstChild("CreateBeam")
            local remoteFunction = createBeam and createBeam:FindFirstChild("RemoteFunction")
            if remoteFunction and remoteFunction:IsA("RemoteFunction") then
                local ok = pcall(function()
                    remoteFunction:InvokeServer(1, predicted, "AH2")
                end)
                if ok then
                    LastShot = os.clock()
                    return true
                end
            end
        end

        Notify("O remote de Wallbang não está disponível nesta arma/versão do jogo.", "warning")
        return false
    end

    local AutoWallbang = false
    local AutoWallbangThread = nil
    ToggleAutoWallbang = function(value)
        if type(value) == "boolean" then
            AutoWallbang = value
        else
            AutoWallbang = not AutoWallbang
        end

        if AutoWallbangThread then
            pcall(task.cancel, AutoWallbangThread)
            AutoWallbangThread = nil
        end

        if AutoWallbang then
            AutoWallbangThread = task.spawn(function()
                while AutoWallbang do
                    pcall(WallbangTarget)
                    task.wait(0.2)
                end
            end)
        end
        Notify("Auto Wallbang: " .. (AutoWallbang and "ON" or "OFF"), AutoWallbang and "success" or "info")
    end

    local CachedThrowAnimation
    local CachedThrowTrack
    local function PlayAutoThrowAnimation(knife)
        local character = LocalPlayer.Character
        local humanoid = character and character:FindFirstChildOfClass("Humanoid")
        local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
        local client = knife and knife:FindFirstChild("KnifeClient")
        local animation = (client and client:FindFirstChild("ThrowKnife"))
            or (knife and knife:FindFirstChild("ThrowKnife", true))

        if not animator or not animation or not animation:IsA("Animation") then
            return false
        end

        return pcall(function()
            if CachedThrowAnimation ~= animation or not CachedThrowTrack then
                if CachedThrowTrack then
                    CachedThrowTrack:Stop(0)
                end
                CachedThrowAnimation = animation
                CachedThrowTrack = animator:LoadAnimation(animation)
                CachedThrowTrack.Priority = Enum.AnimationPriority.Action
            end

            if CachedThrowTrack.IsPlaying then
                CachedThrowTrack:Stop(0)
            end
            CachedThrowTrack:Play(0.1, 1, 1)
        end)
    end

    DoThrowKnife = function(silent)
        if ThrowBusy then
            return
        end

        local target = FindThrowTarget()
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
                if AutoThrow then
                    PlayAutoThrowAnimation(knife)
                end
                task.wait(math.max(ThrowDisguise, 0.02))
                ClickButton(button)
                task.wait(0.1)
                ThrowBusy = false
                return
            end

            local delayTime = math.max(ThrowDisguise, 0.02)
            local targetPos = PredictProjectile(target, ThrowSpeed, originPos, delayTime) or AimPosition(target)
            if not targetPos then
                ThrowBusy = false
                return
            end

            if not silent then
                AimAt(target)
            end
            if AutoThrow then
                PlayAutoThrowAnimation(knife)
            end
            task.wait(delayTime)
            local currentOrigin = GetShootOrigin() or originPos
            targetPos = PredictProjectile(target, ThrowSpeed, currentOrigin, 0) or targetPos
            pcall(function()
                throwRemote:FireServer(CFrame.new(currentOrigin), CFrame.new(targetPos))
            end)
            task.wait(0.1)
            ThrowBusy = false
        end)
    end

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

            pcall(function()
                firetouchinterest(root, touchPart, 0)
                firetouchinterest(root, touchPart, 1)
            end)

            for _ = 1, 10 do
                if GetLocalTool("Gun") then
                    got = true
                    break
                end
                RunService.Heartbeat:Wait()
                pcall(function()
                    firetouchinterest(root, touchPart, 0)
                    firetouchinterest(root, touchPart, 1)
                end)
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
            TargetHighlight.Name = "ShadowBladeTargetHighlight"
            TargetHighlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
            TargetHighlight.FillTransparency = 0.6
            TargetHighlight.FillColor = Color3.fromRGB(255, 70, 70)
            TargetHighlight.OutlineColor = Color3.fromRGB(255, 130, 130)
            TargetHighlight.Parent = VisualFolder
        end

        TargetHighlight.Adornee = player.Character
    end

    ToggleAutoStab = function(value)
        if type(value) == "boolean" then
            AutoStab = value
        else
            AutoStab = not AutoStab
        end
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
        while true do
            if AutoShot and LocalPlayer.Character then
                local gun = GetLocalTool("Gun")
                if gun and gun.Parent ~= LocalPlayer.Character then
                    Equip("Gun")
                end

                if CanShoot(gun) and os.clock() - LastShot >= 0.14 then
                    local target = FindTarget(false, ShootRange)
                    if target then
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
                and GetLocalTool("Knife") and FindThrowTarget()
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
    TargetSection:AddParagraph({
        "Prediction automática",
        "Prediction balística automática ativada por padrão em todo o mapa. Ajuste apenas a compensação de ping se necessário.",
    })
    TargetSection:AddSlider({
        Name = "Compensação de ping",
        Min = 0,
        Max = 3,
        Default = 1,
        Increment = 0.05,
        Suffix = " x",
        Callback = function(value)
            LeadScale = value
        end,
    })

    local FilterSection = Combat:AddSection("Filtros")
    FilterSection:AddToggle({
        Name = "Ignorar amigos",
        Default = true,
        Callback = function(value)
            CombatState.IgnoreFriends = value == true
        end,
    })
    FilterSection:AddToggle({
        Name = "Ignorar jogadores mortos",
        Default = true,
        Callback = function(value)
            CombatState.IgnoreDead = value == true
        end,
    })

    local AimSection = Combat:AddSection("Aim visual")
    AimSection:AddToggle({
        Name = "Target highlight",
        Default = false,
        Callback = function(value)
            TargetHighlightEnabled = value == true
            if not TargetHighlightEnabled then
                SetTargetHighlight(nil)
            end
        end,
    })
    AimSection:AddToggle({
        Name = "Crosshair personalizado",
        Default = false,
        Callback = function(value)
            CrosshairEnabled = value == true
        end,
    })
    AimSection:AddToggle({
        Name = "Disparo no toque",
        Default = false,
        Callback = function(value)
            SilentAim = value == true
        end,
    })
    AimSection:AddToggle({
        Name = "Shoot on hit",
        Default = false,
        Callback = function(value)
            ShootOnHit = value == true
        end,
    })

    local ThrowSection = Combat:AddSection("Throw Knife")
    ThrowSection:AddParagraph({
        "Prediction automática",
        "O arremesso calcula trajetória, gravidade e lead automaticamente para a pessoa mais próxima.",
    })

    local GrabSection = Combat:AddSection("Grab Revolver")
    GrabSection:AddToggle({
        Name = "Grab sem teleporte",
        Default = true,
        Hint = "só usa o toque, nunca o MoveTo",
        Callback = function(value)
            GrabNoTeleport = value == true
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
    ActionSection:AddButton({
        Name = "Wallbang",
        Icon = "crosshair",
        Hint = "tenta o fluxo de Wallbang separado do Shot normal",
        Callback = function()
            WallbangTarget()
        end,
    })
    ActionSection:AddToggle({
        Name = "Auto Wallbang Murderer",
        Default = false,
        Callback = function(value)
            ToggleAutoWallbang(value == true)
        end,
    })

    ------------------------------------------------------------------
    -- STAB: toggle + sliders + estado, todos no mesmo sítio
    ------------------------------------------------------------------
    local StabCombatSection = Combat:AddSection("Stab")

    local StabStatusLabel

    local function RefreshStabLabel()
        if not StabStatusLabel or type(StabStatusLabel.Set) ~= "function" then
            return
        end
        StabStatusLabel.Set(string.format(
            "Auto Stab: %s | alcance %d studs | cooldown %.2f s",
            AutoStab and "ON" or "OFF",
            math.floor(StabRange),
            StabCooldown
        ))
    end

    local StabToggle = StabCombatSection:AddToggle({
        Name = "Auto Stab",
        Default = AutoStab,
        Hint = "esfaqueia sozinho quando alguém entra no alcance",
        Callback = function(value)
            ToggleAutoStab(value == true)
            RefreshStabLabel()
        end,
    })

    local StabRangeSlider = StabCombatSection:AddSlider({
        Name = "Stab Range",
        Min = 3,
        Max = 20,
        Default = StabRange,
        Increment = 1,
        Suffix = " studs",
        Callback = function(value)
            StabRange = value
            RefreshStabLabel()
        end,
    })

    local StabCooldownSlider = StabCombatSection:AddSlider({
        Name = "Cooldown da facada",
        Min = 0.15,
        Max = 1,
        Default = StabCooldown,
        Increment = 0.05,
        Suffix = " s",
        Callback = function(value)
            StabCooldown = value
            RefreshStabLabel()
        end,
    })

    StabStatusLabel = StabCombatSection:AddLabel("Auto Stab: OFF | alcance 8 studs | cooldown 0.35 s")

    StabCombatSection:AddButton({
        Name = "Restaurar padrão do stab",
        Icon = "rotate-ccw",
        Hint = "volta a 8 studs e 0,35 s",
        Callback = function()
            if StabToggle then StabToggle:Set(false) end
            if StabRangeSlider then StabRangeSlider:Set(8) end
            if StabCooldownSlider then StabCooldownSlider:Set(0.35) end
            AutoStab = false
            StabRange = 8
            StabCooldown = 0.35
            RefreshStabLabel()
            Notify("Stab restaurado: 8 studs / 0,35 s.", "success")
        end,
    })

    RefreshStabLabel()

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
    local AnimBoundCharacter
    local AnimLabel

    local AnimEmoteMode = false
    local AnimEmoteUntil = 0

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

    SuspendCustomAnimations = function(seconds)
        if not AnimEnabled or not Animator then
            return
        end

        AnimEmoteMode = true
        AnimEmoteUntil = os.clock() + (seconds or 8)

        AnimClear()
        if AnimScript then
            AnimScript.Disabled = false
        end
    end

    local function EndSuspend()
        AnimEmoteMode = false
        AnimEmoteUntil = 0
        if AnimScript then
            AnimScript.Disabled = true
        end
        AnimClear()
        StopAllTracks()

        local wanted = AnimDesired()
        if wanted then
            AnimPlay(wanted)
        end
    end

    local function AnimApply(index)
        if not Animator or not AnimHumanoid or not AnimHumanoid.Parent then
            Notify("Personagem ainda não carregou, tenta outra vez.", "warning")
            return
        end

        AnimSelected = index
        AnimEnabled = true
        AnimEmoteMode = false
        AnimEmoteUntil = 0
        AnimClear()

        if AnimScript then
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
        AnimEmoteMode = false
        AnimEmoteUntil = 0
        AnimClear()
        StopAllTracks()
        if AnimScript then
            AnimScript.Disabled = false
        end
        Notify("Animações restauradas.", "info")
    end

    local function AnimBind(character)
        AnimClear()
        AnimEmoteMode = false
        AnimEmoteUntil = 0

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

        if AnimEmoteMode then
            local state = AnimHumanoid:GetState()
            local busy = state == Enum.HumanoidStateType.Jumping
                or state == Enum.HumanoidStateType.Freefall
                or state == Enum.HumanoidStateType.Climbing
                or state == Enum.HumanoidStateType.Swimming
            local moving = AnimHumanoid.MoveDirection.Magnitude > 0.12

            if moving or busy or os.clock() > AnimEmoteUntil then
                EndSuspend()
            else
                if AnimLabel then
                    AnimLabel.Set(ANIM_PACKS[AnimSelected][1] .. " | emote")
                end
                return
            end
        end

        if AnimScript and not AnimScript.Disabled then
            AnimScript.Disabled = true
        end

        local wanted = AnimDesired()
        if wanted then
            AnimPlay(wanted)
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
    ActionGui.Name = "ShadowBladeActionGui"
    ActionGui.ResetOnSpawn = false
    ActionGui.IgnoreGuiInset = true
    ActionGui.DisplayOrder = 9999
    ActionGui.Enabled = false

    CrosshairFrame = Instance.new("Frame")
    CrosshairFrame.Name = "Crosshair"
    CrosshairFrame.AnchorPoint = Vector2.new(0.5, 0.5)
    CrosshairFrame.Position = UDim2.fromScale(0.5, 0.5)
    CrosshairFrame.Size = UDim2.fromOffset(26, 26)
    CrosshairFrame.BackgroundTransparency = 1
    CrosshairFrame.Visible = false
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
    ActionTitle.Text = "ShadowBlade GUI (arrasta quando desbloqueado)"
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
            WallbangTarget()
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
        elseif name == "Invisible" then
            ToggleInvisible()
        elseif name == "Fling Murderer" then
            local target = FindPlayerByRole("Murderer")
            if target then FlingTarget(target) else Notify("Murderer não encontrado.", "warning") end
        elseif name == "Fling Sheriff" then
            local target = FindPlayerByRole("Sheriff")
            if target then FlingTarget(target) else Notify("Sheriff não encontrado.", "warning") end
        elseif name == "To Be Sheriff" then
            ToBeSheriff()
        elseif name == "Auto Wallbang" then
            ToggleAutoWallbang()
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
        button.Visible = false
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
        "Crosshair", "ESP", "Invisible", "Fling Murderer", "Fling Sheriff", "To Be Sheriff", "Auto Wallbang",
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
        ActionTitle.Visible = not ActionGuiLocked and ActionGuiVisible

        for name, button in pairs(ActionButtons) do
            button.Visible = ButtonVisibility[name] == true
            local size = ButtonSizes[name]
            button.Size = UDim2.fromOffset(math.floor(size.X), math.floor(size.Y))
            button.Position = ButtonPositions[name]
            button.BackgroundTransparency = ButtonTransparency
            ButtonHandles[name].Visible = not ActionGuiLocked and button.Visible
        end
    end

    ResetActionGuiDefaults = function()
        ActionGuiVisible = false
        for name in pairs(ButtonVisibility) do
            ButtonVisibility[name] = false
        end
        RefreshActionGui()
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

    local TimerGui = SafeParent(Instance.new("ScreenGui"))
    TimerGui.Name = "ShadowBladeRoundTimer"
    TimerGui.ResetOnSpawn = false
    TimerGui.IgnoreGuiInset = true
    TimerGui.DisplayOrder = 9998
    TimerGui.Enabled = false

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
            ActionGuiVisible = value == true
            RefreshActionGui()
        end,
    })
    EditorSection:AddToggle({
        Name = "Locking",
        Default = true,
        Callback = function(value)
            ActionGuiLocked = value == true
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
                ButtonVisibility[name] = value == true
                RefreshActionGui()
            end,
        })
    end

    ResetActionGuiDefaults()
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
            for _, key in ipairs(ConfigOrder) do
                local entry = ConfigRegistry[key]
                if entry and entry.Default ~= nil then
                    if entry.Element and type(entry.Element.Set) == "function" then
                        pcall(function()
                            entry.Element:Set(entry.Default)
                        end)
                    elseif type(entry.Callback) == "function" then
                        pcall(entry.Callback, entry.Default)
                    end
                    entry.Current = entry.Default
                    restored += 1
                end
            end
            if RefreshActionGui then
                pcall(RefreshActionGui)
            end
            Notify("Configurações restauradas: " .. tostring(restored) .. ".", "success")
        end,
    })
    local PRESET_FOLDER = "ShadowBlade/Presets"

    local function EnsurePresetFolder()
        if not (makefolder and isfolder) then return false end
        local ok = pcall(function()
            if not isfolder("ShadowBlade") then makefolder("ShadowBlade") end
            if not isfolder(PRESET_FOLDER) then makefolder(PRESET_FOLDER) end
        end)
        local checkOk, exists = pcall(isfolder, PRESET_FOLDER)
        return ok and checkOk and exists == true
    end

    local function PresetPath(slot)
        return PRESET_FOLDER .. "/slot" .. tostring(slot) .. ".json"
    end

    local PRESET_VERSION = 3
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

        -- snapshot puro: não toca em elementos nem em callbacks
        local settings = {}
        local savedCount = 0
        for _, key in ipairs(ConfigOrder) do
            local entry = ConfigRegistry[key]
            if entry and entry.Current ~= nil then
                local value = entry.Current
                local kind = type(value)
                local valid = kind == "string" or kind == "boolean"
                    or (kind == "number" and value == value)
                if not valid and kind == "table" then
                    local okValue = pcall(HttpService.JSONEncode, HttpService, value)
                    valid = okValue
                end
                if valid then
                    settings[key] = value
                    savedCount += 1
                end
            end
        end

        local payload = {
            _meta = {
                version = PRESET_VERSION,
                slot = slot,
                savedAt = os.date("!%Y-%m-%dT%H:%M:%SZ"),
                itemCount = savedCount,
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
        Notify(string.format("Preset %d guardado: %d configurações.", slot, savedCount), "success")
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

        -- estado limpo antes de aplicar: só fica ligado o que o preset mandar
        if ResetActionGuiDefaults then
            ResetActionGuiDefaults()
        end

        local applied, missing, failed = 0, 0, 0
        for key, value in pairs(data) do
            local entry = ConfigRegistry[key]
            if entry then
                local coerced = Coerce(entry.Kind, value)
                if coerced ~= nil then
                    entry.Current = coerced
                    local okApply = false
                    if entry.Element and type(entry.Element.Set) == "function" then
                        okApply = pcall(function()
                            entry.Element:Set(coerced)
                        end)
                    elseif type(entry.Callback) == "function" then
                        okApply = pcall(entry.Callback, coerced)
                    end
                    if okApply then
                        applied += 1
                    else
                        failed += 1
                    end
                else
                    failed += 1
                end
            else
                missing += 1
            end
        end

        if RefreshActionGui then
            pcall(RefreshActionGui)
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
            if value == true then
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
    Content = "ShadowBlade Gen 2 carregado. Dashboard na Main.",
    Delay = 4,
})
