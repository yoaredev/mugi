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
local BUBBLE_LOGO_B64 = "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DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNRFCFJEhzHgSiKkCQJjuNAFEVIkgTHcSCKIiRJguM4EEURkiTBcRyIoghJkuA4DkRRhCRJcBwHoihCkiQ4jgNR
