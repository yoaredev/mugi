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
        Theme = "Ocean",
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

local WindowAddTab = Window.AddTab<｜begin▁of▁sentence｜>#ShadowBlade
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

-- Cache de papel: em MM2 a faca sai do murderer quando ele a atira e o
-- revolver sai do sheriff quando ele larga o GunDrop. Sem cache, o papel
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
-- INVISIBILITY / ROLE FLING (referência: source enviado)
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
-- OVERLAY ANIMADO (preto, branco e cinza)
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
        NumberSequenceKeypoint.new(0.5, 0.9),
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

    Tween(bg, TweenInfo.new(0.35), { BackgroundTransparency = 0.04 })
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

local function SetBlackScreenOverlay(visible, titleText, subText)
    if visible then
        Overlay.Show(titleText, subText)
    else
        Overlay.Hide()
    end
end

----------------------------------------------------------------------
-- PROTEÇÃO ANTI-MORTE & ESCONDERIJO SEGURO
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

----------------------------------------------------------------------
-- FLING (impulso físico real + colisão forçada)
--
-- O SetSafePhysics desliga CanCollide em todas as partes do boneco e o
-- HumanoidRootPart do alvo já vem sem colisão. Sem colisão não existe
-- impulso de despenetração e o alvo nunca voa: o boneco local só fica
-- atravessado dentro da faca. Aqui a colisão é ligada nos dois corpos,
-- o boneco é re-teleportado para cima do alvo a cada Heartbeat e recebe
-- velocidade gigante, e a saída é antecipada (alvo lançado, morto ou
-- caído) para reduzir o tempo exposto à faca.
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
    local targetHead = targetCharacter:FindFirstChild("Head")
    local accessory = targetCharacter:FindFirstChildOfClass("Accessory")
    local handle = accessory and accessory:FindFirstChild("Handle")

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
        local oldPos = customReturnCFrame or rootPart.CFrame
        local originalCameraSubject = workspace.CurrentCamera and workspace.CurrentCamera.CameraSubject
        local originalDestroyHeight = workspace.FallenPartsDestroyHeight
        local savedCollisions = {}
        local localCollisions = {}
        local targetCollisions = {}
        local collisionsOn = false
        local bodyVelocity, bodyAngularVelocity
        local physicsConn
        local completed = false

        local function SetFlingCollisions(state)
            if state then
                if collisionsOn then
                    return
                end
                collisionsOn = true
                for _, part in ipairs(character:GetDescendants()) do
                    if part:IsA("BasePart") then
                        localCollisions[part] = part.CanCollide
                        part.CanCollide = true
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

        local ok, err = pcall(function()
            rootPart.Anchored = false
            SetSafePhysics(true, savedCollisions)
            SetFlingCollisions(true)

            -- posse de rede: sem isto o impulso local não replica
            pcall(function()
                if setsimulationradius then
                    setsimulationradius(math.huge, math.huge)
                end
                if sethiddenproperty then
                    sethiddenproperty(LocalPlayer, "SimulationRadius", math.huge)
                    sethiddenproperty(LocalPlayer, "MaxSimulationRadius", math.huge)
                    sethiddenproperty(workspace, "SimulationRadius", math.huge)
                end
            end)

            local anchorPart = (targetRoot and targetHead and (targetRoot.Position - targetHead.Position).Magnitude > 5)
                and targetHead
                or targetRoot
                or targetHead
                or handle
            if not anchorPart then
                error("sem parte de referência")
            end

            if workspace.CurrentCamera and not options.keepCamera then
                workspace.CurrentCamera.CameraSubject = targetHead or handle or targetHumanoid or anchorPart
            end

            bodyVelocity = Instance.new("BodyVelocity")
            bodyVelocity.Name = "ShadowBlade_FlingVelocity"
            bodyVelocity.Velocity = Vector3.new(22000, 32000, 22000)
            bodyVelocity.MaxForce = Vector3.new(math.huge, math.huge, math.huge)
            bodyVelocity.P = math.huge
            bodyVelocity.Parent = rootPart

            bodyAngularVelocity = Instance.new("BodyAngularVelocity")
            bodyAngularVelocity.Name = "ShadowBlade_SpinVelocity"
            bodyAngularVelocity.AngularVelocity = Vector3.new(0, 99999, 0)
            bodyAngularVelocity.MaxTorque = Vector3.new(math.huge, math.huge, math.huge)
            bodyAngularVelocity.P = math.huge
            bodyAngularVelocity.Parent = rootPart

            local angle = 0
            local stepIndex = 0
            local offsets = {
                CFrame.new(0, 0.8, 0),
                CFrame.new(0, -0.8, 0),
                CFrame.new(1.1, 0.5, -1.1),
                CFrame.new(-1.1, -0.5, 1.1),
                CFrame.new(0, 0, 1.2),
                CFrame.new(0, 0, -1.2),
            }

            physicsConn = RunService.Heartbeat:Connect(function()
                if not rootPart or not rootPart.Parent or not anchorPart or not anchorPart.Parent then
                    return
                end
                if rootPart.Position.Y < -220 then
                    rootPart.AssemblyLinearVelocity = Vector3.zero
                    rootPart.AssemblyAngularVelocity = Vector3.zero
                    rootPart.CFrame = oldPos * CFrame.new(0, 6, 0)
                    return
                end

                local targetPos = anchorPart.Position
                if targetPos.Y < -180 then
                    return
                end

                stepIndex = (stepIndex % #offsets) + 1
                angle = (angle + 135) % 360

                -- lead curto e limitado: com o alvo a 20000 studs/s o
                -- cálculo antigo (vel * 0.14) saltava milhares de studs e
                -- perdia o contacto logo na primeira frame
                local vel = anchorPart.AssemblyLinearVelocity
                local moveLead = Vector3.new(vel.X, 0, vel.Z) * 0.06
                if moveLead.Magnitude > 5 then
                    moveLead = moveLead.Unit * 5
                end
                if targetHumanoid then
                    moveLead += targetHumanoid.MoveDirection * 1.2
                end

                local cf = CFrame.new(targetPos + moveLead) * offsets[stepIndex] * CFrame.Angles(math.rad(angle), math.rad(angle * 2), math.rad(angle))
                rootPart.CFrame = cf

                local flingVec = Vector3.new(
                    math.cos(math.rad(angle)) * 22000,
                    32000,
                    math.sin(math.rad(angle)) * 22000
                )
                rootPart.AssemblyLinearVelocity = flingVec
                rootPart.AssemblyAngularVelocity = Vector3.new(35000, 35000, 35000)
                if bodyVelocity and bodyVelocity.Parent then
                    bodyVelocity.Velocity = flingVec
                end

                -- empurra o alvo também; só pega se a posse de rede já for nossa
                pcall(function()
                    anchorPart.AssemblyLinearVelocity = flingVec * 0.8
                end)
            end)

            local startedAt = tick()
            local deadline = startedAt + (options.maxDuration or 1.3)
            while tick() < deadline do
                RunService.Heartbeat:Wait()

                if not (anchorPart and anchorPart.Parent) then
                    break
                end
                local alive = humanoid and humanoid.Parent and humanoid.Health > 0
                    and targetHumanoid and targetHumanoid.Parent and targetHumanoid.Health > 0
                if not alive or anchorPart.Parent ~= targetCharacter then
                    break
                end

                local speed = anchorPart.AssemblyLinearVelocity.Magnitude
                if tick() - startedAt > 0.22 and speed > 250 then
                    break
                end
                if anchorPart.Position.Y < -80 then
                    break
                end
            end

            completed = true
        end)

        pcall(function()
            if physicsConn then
                physicsConn:Disconnect()
                physicsConn = nil
            end
            if bodyVelocity then bodyVelocity:Destroy() end
            if bodyAngularVelocity then bodyAngularVelocity:Destroy() end

            SetFlingCollisions(false)

            if options.hideCFrame then
                TeleportAndAnchor(options.hideCFrame, true)
            elseif not options.skipReturn then
                TeleportAndAnchor(oldPos * CFrame.new(0, 3, 0), true)
                RunService.Heartbeat:Wait()
                TeleportAndAnchor(oldPos * CFrame.new(0, 3, 0), false)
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
            if ok and completed then
                Notify("Fling concluído: " .. target.Name, "success")
            else
                Notify("Fling interrompido: " .. tostring(err), "warning")
            end
        end

        if type(onComplete) == "function" then
            task.spawn(onComplete, ok and completed, savedCollisions, originalDestroyHeight)
        end
    end)

    return true
end

----------------------------------------------------------------------
-- TO BE SHERIFF (Fling Void -> Esconderijo Seguro -> Grab Real + Equip)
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
    local existingGunDrop = FindGunDrop and FindGunDrop()

    if not sheriffTarget and not existingGunDrop then
        Notify("Nem Sheriff nem revolver no chão encontrados.", "warning")
        return false
    end

    ToBeSheriffBusy = true
    local savedReturnCFrame = root.CFrame
    local safeHideCFrame = GetSafeHideCFrame(savedReturnCFrame)
    local previousAutoGrab = AutoGrab
    local savedCollisions = {}
    local originalDestroyHeight = workspace.FallenPartsDestroyHeight

    -- Desliga o AutoGrab genérico durante a rotina para evitar conflito de teleporte
    AutoGrab = false

    SetSafePhysics(true, savedCollisions)

    Overlay.Show("TO BE SHERIFF", "iniciando proteção e alvo")
    Overlay.SetProgress(0.1)

    local function finish(success, message, kind)
        AutoGrab = previousAutoGrab
        Overlay.SetProgress(1)
        Overlay.SetStage(success and "revolver equipado!" or "finalizado")

        pcall(function()
            -- se a faca acertou durante o fling a vida fica a 0; devolve-a
            -- antes de reativar o estado Dead, senão morres e perdes a arma
            local curChar = LocalPlayer.Character
            local curHum = curChar and curChar:FindFirstChildOfClass("Humanoid")
            if curHum and curHum.Health <= 0 then
                pcall(function()
                    curHum.Health = curHum.MaxHealth
                end)
            end

            TeleportAndAnchor(savedReturnCFrame * CFrame.new(0, 3, 0), true)
            RunService.Heartbeat:Wait()
            TeleportAndAnchor(savedReturnCFrame * CFrame.new(0, 3, 0), false)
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

    -- Afunda o sheriff para baixo do mapa. Com FallenPartsDestroyHeight
    -- local em NaN a queda é lenta, então a morte e o drop só saíam aos
    -- 18 s; aqui o corpo é forçado a Y = -300, cai em ~0,3 s e dropa.
    local function pushToVoid(player)
        task.spawn(function()
            for _ = 1, 25 do
                local targetCharacter = player.Character
                local targetHumanoid = targetCharacter and targetCharacter:FindFirstChildOfClass("Humanoid")
                local targetRoot = targetCharacter and targetCharacter:FindFirstChild("HumanoidRootPart")
                if not targetRoot or not targetHumanoid or targetHumanoid.Health <= 0 then
                    return
                end
                local position = targetRoot.Position
                pcall(function()
                    targetRoot.CFrame = CFrame.new(position.X, math.min(position.Y, -300), position.Z)
                    targetRoot.AssemblyLinearVelocity = Vector3.new(0, -1500, 0)
                end)
                RunService.Heartbeat:Wait()
            end
        end)
    end

    -- Coleta real validada pelo servidor (Gun/Revolver no Backpack ou Character)
    local function tryCollectGunDrop(gunDrop, curChar, curRoot)
        if not gunDrop or not gunDrop.Parent or not curChar or not curRoot then
            return false
        end

        if FindGunTool() then
            return EquipGunInHand()
        end

        local touchPart = GunDropTouchPart and GunDropTouchPart(gunDrop)
        local dropPos = GunDropPosition and GunDropPosition(gunDrop)

        -- 1. Tenta firetouchinterest primeiro sem sair do esconderijo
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

        -- 2. Teleporta fisicamente sobre o GunDrop por alguns frames para o servidor registrar o Touched real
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

            -- Volta imediatamente ao esconderijo seguro
            TeleportAndAnchor(safeHideCFrame, true)
        end

        if FindGunTool() then
            EquipGunInHand()
            return true
        end
        return false
    end

    local function waitInSafeSpotAndGrab()
        TeleportAndAnchor(safeHideCFrame, true)
        Overlay.SetStage("escondido em local seguro — aguardando revolver")
        Overlay.SetProgress(0.65)

        local deadline = os.clock() + 12.0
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
                if tryCollectGunDrop(gunDrop, curChar, curRoot) then
                    finish(true, "To Be Sheriff concluído! Revolver na mão.", "success")
                    return
                end
                task.wait(0.12)
            else
                if (curRoot.Position - safeHideCFrame.Position).Magnitude > 8 then
                    TeleportAndAnchor(safeHideCFrame, true)
                else
                    curRoot.Anchored = true
                    curRoot.AssemblyLinearVelocity = Vector3.zero
                end
                RunService.Heartbeat:Wait()
            end

            step += 1
            if step % 20 == 0 then
                Overlay.SetProgress(math.min(0.65 + (step / 20) * 0.02, 0.96))
            end
        end

        if FindGunTool() then
            EquipGunInHand()
            finish(true, "To Be Sheriff concluído! Revolver na mão.", "success")
        else
            finish(false, "Tempo esgotado antes de coletar o revolver.", "warning")
        end
    end

    if existingGunDrop then
        Overlay.SetStage("revolver no chão — coletando agora")
        task.spawn(waitInSafeSpotAndGrab)
    else
        Overlay.SetStage("lançando o Sheriff pro void")
        Overlay.SetProgress(0.3)

        FlingTarget(sheriffTarget, function(_, flingCols)
            if flingCols then
                for p, cc in pairs(flingCols) do
                    if savedCollisions[p] == nil then
                        savedCollisions[p] = cc
                    end
                end
            end
            SetSafePhysics(true, savedCollisions)
            TeleportAndAnchor(safeHideCFrame, true)

            if sheriffTarget.Character then
                pushToVoid(sheriffTarget)
            end

            if FindGunTool() then
                EquipGunInHand()
                finish(true, "To Be Sheriff concluído! Revolver na mão.", "success")
            else
                waitInSafeSpotAndGrab()
            end
        end, savedReturnCFrame, {
            maxDuration = 1.2,
            skipReturn = true,
            hideCFrame = safeHideCFrame,
            keepSafePhysics = true,
            keepCamera = true,
            silent = true,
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
    Color = "Ocean",
    Description = "Funções principais do hub.",
})
-- Imagem do botão flutuante (Bubble) integrada automaticamente via getcustomasset
local BUBBLE_ASSET_FILE = "ShadowBlade/logo_sb.png"
local BUBBLE_LOGO_B64 = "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"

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

-- Tabela de imagens dos mapas (preencha com "rbxassetid://ID" ou caminho local via getcustomasset)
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

-- Card visual com imagem real do mapa e etiqueta identificando qual mapa é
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
            MapVisualFrame.Enabled = value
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
        Default = false,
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

        -- Algumas versões do MM2 deixam PlayEmote aninhado noutro container.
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
        Hint = "fling no Sheriff + auto grab gun com overlay animado e retorno",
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
-- VISUALS (ESP) + ESP DO REVOLVER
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

    local EspSection = Visuals:AddSection("ESP por papel")
    for _, item in ipairs({
        { "ESP ativado", false, function(value) SetVisualsEnabled(value) end },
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

    -- direção do boost: input de movimento e, se estiver parado no ar,
    -- a direção da câmera (permite impulsionar sem segurar WASD)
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

    -- empurrão horizontal no ar: interpola até a velocidade alvo em vez de
    -- sobrescrever o vetor, então o momentum não morre e o Y fica intacto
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
            Noclip = value and MovementEnabled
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
            ToggleInvisible(value)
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
    local BulletSpeed = 3000 -- velocidade fixa; o ponto de interceptação é calculado automaticamente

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

    local VisibilityParams = RaycastParams.new()
    pcall(function()
        VisibilityParams.FilterType = Enum.RaycastFilterType.Exclude
    end)
    VisibilityParams.IgnoreWater = true

    -- Aceita qualquer ponto da viewport, inclusive os cantos; não existe FOV
    -- circular ao redor do centro da tela. Também confirma que nada bloqueia a visão.
    local function IsTargetVisible(targetCharacter)
        local camera = workspace.CurrentCamera
        if not camera or not targetCharacter then
            return false
        end

        local localCharacter = LocalPlayer.Character
        VisibilityParams.FilterDescendantsInstances = localCharacter and { localCharacter } or {}

        local cameraPosition = camera.CFrame.Position
        local visibleParts = {
            targetCharacter:FindFirstChild("Head"),
            targetCharacter:FindFirstChild("UpperTorso"),
            targetCharacter:FindFirstChild("HumanoidRootPart"),
        }

        for _, part in ipairs(visibleParts) do
            if part and part:IsA("BasePart") then
                local viewportPosition, onScreen = camera:WorldToViewportPoint(part.Position)
                if onScreen and viewportPosition.Z > 0 then
                    local direction = part.Position - cameraPosition
                    local result = workspace:Raycast(cameraPosition, direction, VisibilityParams)
                    if not result or result.Instance:IsDescendantOf(targetCharacter) then
                        return true
                    end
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

    local function FindTarget(wallbang, maxDistance)
        local myRoot = GetRoot()
        if not myRoot or not workspace.CurrentCamera then
            return nil
        end

        local limit = maxDistance or CombatState.Range
        local best, bestDistance = nil, math.huge

        for _, player in ipairs(Players:GetPlayers()) do
            local character = player.Character
            local humanoid = character and character:FindFirstChildOfClass("Humanoid")
            local root = character and character:FindFirstChild("HumanoidRootPart")

            if player ~= LocalPlayer and humanoid and root
                and (not CombatState.IgnoreDead or humanoid.Health > 0)
                and GetMM2Role(player) == "Murderer"
                and not IsFriend(player)
                and (wallbang or IsTargetVisible(character))
            then
                local distance = (root.Position - myRoot.Position).Magnitude
                if distance <= limit and distance < bestDistance then
                    best, bestDistance = player, distance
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

    -- mesmo padrão do EquipKnife: equipa e espera o tool chegar ao personagem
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

    -- Interceptação balística real: resolve o ponto onde a bala encontra o alvo
    -- assumindo movimento linear (pos + vel*t) e velocidade de bala constante.
    -- Método: estimativa inicial do tempo de voo + iterações de Newton até
    -- convergir, incluindo compensação de ping. Funciona com o alvo no ar,
    -- porque a velocidade Y do alvo entra no cálculo.
    local function GetPredictedPosition(target)
        local character = target and target.Character
        local torso = character and (character:FindFirstChild("UpperTorso") or character:FindFirstChild("HumanoidRootPart"))
        if not torso then
            return nil
        end

        local originPos = GetShootOrigin() or torso.Position
        local velocity = torso.AssemblyLinearVelocity
        local speed = math.max(BulletSpeed, 1)
        local ping = LocalPlayer:GetNetworkPing() * LeadScale + 0.02

        -- tempo de voo inicial (distância / velocidade da bala)
        local t = (torso.Position - originPos).Magnitude / speed

        -- itera o ponto de interceptação: cada passo recalcula o tempo de voo
        -- até a posição prevista do alvo (converge em 4-5 passos)
        for _ = 1, 6 do
            local point = torso.Position + velocity * (t + ping)
            t = (point - originPos).Magnitude / speed
        end

        local totalT = t + ping
        return torso.Position + velocity * totalT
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

    -- Confirma a linha de tiro a partir da arma, não da câmera.
    -- O teste usa a posição atual do alvo para evitar que a prediction
    -- faça o raio terminar num ponto onde o personagem ainda não está.
    local function HasClearShot(target, originPos)
        local character = target and target.Character
        local torso = character and (
            character:FindFirstChild("UpperTorso")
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

    local function ShootAt(target, wallbang)
        if os.clock() - LastShot < 0.12 then
            return false
        end

        local gun = EquipGun(0.5)
        if not CanShoot(gun) then
            return false
        end

        local originPos = GetShootOrigin()
        local predicted = GetPredictedPosition(target)
        if not originPos or not predicted then
            return false
        end

        -- Disparo normal exige caminho físico livre. Wallbang ignora
        -- apenas esta validação local; a aceitação continua dependente do servidor.
        if not wallbang and not HasClearShot(target, originPos) then
            return false
        end

        local shootRemote = gun:FindFirstChild("Shoot")
        LastShot = os.clock()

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
        if not GetLocalTool("Gun") then
            Notify("Arma não encontrada (precisas ser Sheriff).", "warning")
            return
        end

        local target = FindTarget(wallbang, wallbang and 5000 or ShootRange)
        if not target then
            Notify(wallbang and "Nenhum alvo para wallbang." or "Nenhum alvo visível no alcance.", "info")
            return
        end

        ShootAt(target, wallbang == true)
    end


    -- Wallbang separado do Shot normal: usa o fluxo remoto observado no source
    -- enviado. A lógica de ShootTarget(false) permanece intacta.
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
                -- Convenção distinta usada pelo source de referência para Wallbang.
                shootRemote:FireServer(CFrame.new(predicted), CFrame.new(root.Position))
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

    -- Reproduz apenas a animação visual quando o Auto Throw envia o lançamento.
    local CachedThrowAnimation
    local CachedThrowTrack
    local function PlayAutoThrowAnimation(knife)
        local character = LocalPlayer.Character
        local humanoid = character and character:FindFirstChildOfClass("Humanoid")
        local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
        local client = knife and knife:FindFirstChild("KnifeClient")
        local animation = client and client:FindFirstChild("ThrowKnife")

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
            task.wait(delayTime)
            local currentOrigin = GetShootOrigin() or originPos
            targetPos = PredictProjectile(target, ThrowSpeed, currentOrigin, 0) or targetPos
            local throwSent = pcall(function()
                throwRemote:FireServer(CFrame.new(currentOrigin), CFrame.new(targetPos))
            end)
            if throwSent and AutoThrow then
                PlayAutoThrowAnimation(knife)
            end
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
            ToggleAutoWallbang(value)
        end,
    })

    local StabCombatSection = Combat:AddSection("Auto Stab")
    StabCombatSection:AddToggle({
        Name = "Auto Stab",
        Default = AutoStab,
        Hint = "ON/OFF — esfaqueia automaticamente quando alguém entra no alcance",
        Callback = function(value)
            ToggleAutoStab(value)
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
    local AnimBoundCharacter
    local AnimLabel

    -- modo emote: o pack fica só no idle, para o emote tocar por cima
    -- e cair no idle do pack quando terminar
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

    -- entra no modo emote: para completamente as animações customizadas do pack
    -- e reativa o Animate padrão para que o emote do MM2 toque sem ser bloqueado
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
                    if not setOk then
                        local cbOk = pcall(entry.Callback, value)
                        if not cbOk then failed += 1 end
                    end
                    applied += 1
                else
                    failed += 1
                end
            else
                missing += 1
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
    Content = "ShadowBlade Gen 2 carregado. Dashboard na Main.",
    Delay = 4,
})
