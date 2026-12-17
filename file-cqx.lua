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

-- Ícone do botão flutuante (bubble) e do cabeçalho da janela.
-- Aceita: link direto de imagem, "rbxassetid://ID" ou nome de ícone da lib.
local BUBBLE_ICON = "https://raw.githubusercontent.com/yoaredev/mugi/main/file_00000000f7b0820e900f85086c342729.png"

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
        Icon = BUBBLE_ICON,
        Bubble = {
            Type = "Draggable",
            Icon = BUBBLE_ICON,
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
-- INVISIBILITY / FLING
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
local function FindPlayerByRole(roleName)
    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= LocalPlayer and GetMM2Role(player) == roleName then
            local character = player.Character
            local humanoid = character and character:FindFirstChildOfClass("Humanoid")
            local root = character and character:FindFirstChild("HumanoidRootPart")
            if humanoid and root and humanoid.Health > 0 then
                return player
            end
        end
    end
    return nil
end

local function SetBlackScreenOverlay(visible, titleText, subText)
    local guiParent = GetGuiParent()
    local existing = guiParent:FindFirstChild("ShadowBlade_BlackOverlay")
    if not visible then
        if existing then
            existing:Destroy()
        end
        return
    end

    if not existing then
        existing = Instance.new("ScreenGui")
        existing.Name = "ShadowBlade_BlackOverlay"
        existing.ResetOnSpawn = false
        existing.IgnoreGuiInset = true
        existing.DisplayOrder = 999999

        local bg = Instance.new("Frame")
        bg.Name = "Background"
        bg.Size = UDim2.fromScale(1, 1)
        bg.Position = UDim2.fromScale(0, 0)
        bg.BackgroundColor3 = Color3.new(0, 0, 0)
        bg.BorderSizePixel = 0
        bg.ZIndex = 100
        bg.Parent = existing

        local title = Instance.new("TextLabel")
        title.Name = "Title"
        title.AnchorPoint = Vector2.new(0.5, 0.5)
        title.Position = UDim2.new(0.5, 0, 0.48, 0)
        title.Size = UDim2.new(0.8, 0, 0, 32)
        title.BackgroundTransparency = 1
        title.Font = Enum.Font.GothamBold
        title.TextColor3 = Color3.fromRGB(245, 245, 250)
        title.TextSize = 20
        title.ZIndex = 101
        title.Parent = bg

        local sub = Instance.new("TextLabel")
        sub.Name = "Sub"
        sub.AnchorPoint = Vector2.new(0.5, 0.5)
        sub.Position = UDim2.new(0.5, 0, 0.53, 0)
        sub.Size = UDim2.new(0.8, 0, 0, 24)
        sub.BackgroundTransparency = 1
        sub.Font = Enum.Font.Gotham
        sub.TextColor3 = Color3.fromRGB(165, 175, 195)
        sub.TextSize = 14
        sub.ZIndex = 101
        sub.Parent = bg

        SafeParent(existing)
    end

    local bg = existing:FindFirstChild("Background")
    if bg then
        local title = bg:FindFirstChild("Title")
        local sub = bg:FindFirstChild("Sub")
        if title then title.Text = tostring(titleText or "A executar...") end
        if sub then sub.Text = tostring(subText or "") end
    end
end

local function FlingTarget(target, onComplete, customReturnCFrame)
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
    local root = character and character:FindFirstChild("HumanoidRootPart")
    local targetCharacter = target.Character
    local targetHumanoid = targetCharacter and targetCharacter:FindFirstChildOfClass("Humanoid")
    local targetRoot = targetCharacter and targetCharacter:FindFirstChild("HumanoidRootPart")
    local targetHead = targetCharacter and targetCharacter:FindFirstChild("Head")
    local targetPart = targetRoot or targetHead

    if not character or not humanoid or not root or humanoid.Health <= 0 or not targetPart or not targetHumanoid or targetHumanoid.Health <= 0 then
        Notify("Não foi possível iniciar o fling: personagem inválido.", "warning")
        if type(onComplete) == "function" then
            task.spawn(onComplete, false)
        end
        return false
    end

    FlingBusy = true
    task.spawn(function()
        local originalCFrame = customReturnCFrame or root.CFrame
        local originalCameraSubject = workspace.CurrentCamera and workspace.CurrentCamera.CameraSubject
        local originalDestroyHeight = workspace.FallenPartsDestroyHeight
        local bodyVelocity, bodyAngularVelocity
        local savedCollisions = {}
        local noclipConn

        local function applySelfNoCollide()
            if not character or not character.Parent then return end
            for _, part in ipairs(character:GetDescendants()) do
                if part:IsA("BasePart") then
                    if savedCollisions[part] == nil then
                        savedCollisions[part] = part.CanCollide
                    end
                    part.CanCollide = false
                end
            end
        end

        local ok, err = pcall(function()
            pcall(function()
                workspace.FallenPartsDestroyHeight = 0 / 0
            end)
            if workspace.FallenPartsDestroyHeight == workspace.FallenPartsDestroyHeight then
                workspace.FallenPartsDestroyHeight = -500000
            end

            if workspace.CurrentCamera then
                workspace.CurrentCamera.CameraSubject = targetPart
            end

            applySelfNoCollide()
            noclipConn = RunService.Stepped:Connect(applySelfNoCollide)

            pcall(function()
                humanoid:SetStateEnabled(Enum.HumanoidStateType.Seated, false)
                humanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
                humanoid:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
                humanoid.PlatformStand = true
            end)

            bodyVelocity = Instance.new("BodyVelocity")
            bodyVelocity.Name = "ShadowBlade_FlingVelocity"
            bodyVelocity.Velocity = Vector3.zero
            bodyVelocity.MaxForce = Vector3.new(9e9, 9e9, 9e9)
            bodyVelocity.P = 1e5
            bodyVelocity.Parent = root

            bodyAngularVelocity = Instance.new("BodyAngularVelocity")
            bodyAngularVelocity.Name = "ShadowBlade_FlingAngularVelocity"
            bodyAngularVelocity.AngularVelocity = Vector3.new(0, 9e5, 0)
            bodyAngularVelocity.MaxTorque = Vector3.new(9e9, 9e9, 9e9)
            bodyAngularVelocity.P = 1e5
            bodyAngularVelocity.Parent = root

            local started = os.clock()
            local spin = 0
            while os.clock() - started < 2.2
                and targetPart.Parent == targetCharacter
                and targetHumanoid.Parent == targetCharacter
                and targetHumanoid.Health > 0
                and humanoid.Health > 0
                and targetHumanoid.Sit == false
                and targetPart.AssemblyLinearVelocity.Magnitude < 450
            do
                spin += 135
                local targetVel = targetPart.AssemblyLinearVelocity
                local horizontalVel = Vector3.new(targetVel.X, 0, targetVel.Z)
                local lead = horizontalVel.Magnitude > 1 and (horizontalVel * 0.14) or (targetHumanoid.MoveDirection * 2.2)
                local basePos = targetPart.Position + lead

                local offsets = {
                    Vector3.new(0, 0.8, 0),
                    Vector3.new(1.6, 0.5, -1.6),
                    Vector3.new(-1.6, 0.5, 1.6),
                    Vector3.new(1.6, 1.0, 1.6),
                    Vector3.new(-1.6, 1.0, -1.6),
                }

                for _, offset in ipairs(offsets) do
                    if not targetPart.Parent or targetHumanoid.Health <= 0 or humanoid.Health <= 0 then
                        break
                    end
                    local desired = CFrame.new(basePos + offset) * CFrame.Angles(math.rad(spin), math.rad(spin * 0.7), 0)
                    root.CFrame = desired
                    root.AssemblyLinearVelocity = Vector3.new(8500, 12000, 8500)
                    root.AssemblyAngularVelocity = Vector3.new(0, 25000, 0)
                    bodyVelocity.Velocity = Vector3.new(8500, 12000, 8500)
                    RunService.Heartbeat:Wait()
                end
            end
        end)

        pcall(function()
            if noclipConn then
                noclipConn:Disconnect()
                noclipConn = nil
            end
            if bodyVelocity then bodyVelocity:Destroy() end
            if bodyAngularVelocity then bodyAngularVelocity:Destroy() end

            for part, canCollide in pairs(savedCollisions) do
                if part and part.Parent then
                    part.CanCollide = canCollide
                end
            end

            if root and root.Parent then
                local safeCFrame = originalCFrame * CFrame.new(0, 1.5, 0)
                for _ = 1, 8 do
                    root.AssemblyLinearVelocity = Vector3.zero
                    root.AssemblyAngularVelocity = Vector3.zero
                    root.CFrame = safeCFrame
                    if character and character.PrimaryPart then
                        character:PivotTo(safeCFrame)
                    end
                    RunService.Heartbeat:Wait()
                end
            end

            if humanoid and humanoid.Parent then
                humanoid.PlatformStand = false
                humanoid:SetStateEnabled(Enum.HumanoidStateType.Seated, true)
                humanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, true)
                humanoid:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, true)
                humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
            end

            if workspace.CurrentCamera and humanoid and humanoid.Parent then
                workspace.CurrentCamera.CameraSubject = originalCameraSubject or humanoid
            end

            pcall(function()
                workspace.FallenPartsDestroyHeight = originalDestroyHeight
            end)
        end)

        FlingBusy = false
        if ok then
            Notify("Fling concluído: " .. target.Name, "success")
        else
            Notify("Fling interrompido: " .. tostring(err), "warning")
        end

        if type(onComplete) == "function" then
            task.spawn(onComplete, ok)
        end
    end)
    return true
end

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

    local backpack = LocalPlayer:FindFirstChildOfClass("Backpack")
    if (character:FindFirstChild("Gun") or (backpack and backpack:FindFirstChild("Gun"))) then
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
    SetBlackScreenOverlay(true, "To Be Sheriff", "A eliminar Sheriff e recolher o revolver...")

    local function finish(success, message, kind)
        pcall(function()
            local curChar = LocalPlayer.Character
            local curRoot = curChar and curChar:FindFirstChild("HumanoidRootPart")
            if curRoot and curRoot.Parent then
                for _ = 1, 5 do
                    curRoot.AssemblyLinearVelocity = Vector3.zero
                    curRoot.AssemblyAngularVelocity = Vector3.zero
                    curRoot.CFrame = savedReturnCFrame * CFrame.new(0, 1, 0)
                    if curChar.PrimaryPart then
                        curChar:PivotTo(savedReturnCFrame * CFrame.new(0, 1, 0))
                    end
                    RunService.Heartbeat:Wait()
                end
            end
        end)
        SetBlackScreenOverlay(false)
        ToBeSheriffBusy = false
        if message then
            Notify(message, kind or (success and "success" or "warning"))
        end
    end

    local function grabAndReturn()
        SetBlackScreenOverlay(true, "To Be Sheriff", "A aguardar e recolher o revolver...")
        local deadline = os.clock() + 5.0
        local gunDrop = FindGunDrop and FindGunDrop()
        while not gunDrop and os.clock() < deadline do
            task.wait(0.08)
            gunDrop = FindGunDrop and FindGunDrop()
        end

        if not gunDrop then
            finish(false, "O revolver não caiu no chão a tempo.", "warning")
            return
        end

        local curChar = LocalPlayer.Character
        local curRoot = curChar and curChar:FindFirstChild("HumanoidRootPart")
        if not curRoot or not curRoot.Parent then
            finish(false, "Personagem indisponível.", "warning")
            return
        end

        local got = false
        local touchPart = GunDropTouchPart and GunDropTouchPart(gunDrop)
        local dropPos = GunDropPosition and GunDropPosition(gunDrop)

        if firetouchinterest and touchPart then
            pcall(function()
                firetouchinterest(curRoot, touchPart, 0)
                task.wait(0.04)
                firetouchinterest(curRoot, touchPart, 1)
            end)
            for _ = 1, 6 do
                task.wait(0.06)
                local bp = LocalPlayer:FindFirstChildOfClass("Backpack")
                if (curChar and curChar:FindFirstChild("Gun")) or (bp and bp:FindFirstChild("Gun")) then
                    got = true
                    break
                end
            end
        end

        if not got and dropPos then
            local tpDeadline = os.clock() + 2.0
            while os.clock() < tpDeadline and not got do
                local currentDrop = FindGunDrop and FindGunDrop()
                local currentPos = (currentDrop and GunDropPosition and GunDropPosition(currentDrop)) or dropPos
                if curRoot and curRoot.Parent and currentPos then
                    local grabCF = CFrame.new(currentPos + Vector3.new(0, 1.2, 0))
                    curRoot.AssemblyLinearVelocity = Vector3.zero
                    curRoot.AssemblyAngularVelocity = Vector3.zero
                    curRoot.CFrame = grabCF
                    if curChar.PrimaryPart then
                        curChar:PivotTo(grabCF)
                    end
                    if firetouchinterest and currentDrop then
                        local tp = GunDropTouchPart and GunDropTouchPart(currentDrop)
                        if tp then
                            pcall(function()
                                firetouchinterest(curRoot, tp, 0)
                                firetouchinterest(curRoot, tp, 1)
                            end)
                        end
                    end
                end
                local bp = LocalPlayer:FindFirstChildOfClass("Backpack")
                if (curChar and curChar:FindFirstChild("Gun")) or (bp and bp:FindFirstChild("Gun")) then
                    got = true
                    break
                end
                RunService.Heartbeat:Wait()
            end
        end

        if got then
            finish(true, "To Be Sheriff concluído! Revolver recolhido.", "success")
        else
            finish(false, "Não foi possível recolher o revolver.", "warning")
        end
    end

    if existingGunDrop then
        task.spawn(grabAndReturn)
    else
        FlingTarget(sheriffTarget, function()
            grabAndReturn()
        end, savedReturnCFrame)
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

local MapSection = Main:AddSection("Mapa Atual")
local MapTitle = MapSection:AddLabel("Mapa: Aguardando partida...")
local MapState = MapSection:AddLabel("Status: Lobby | Tempo: --")
local MapStats = MapSection:AddLabel("Moedas no mapa: 0 | Revolver no chão: Não")
local MapRoles = MapSection:AddLabel("Murderer: -- | Sheriff: --")
local MapSelf = MapSection:AddLabel("Seu papel: -- | Vivos: -- | FPS: -- | Ping: --")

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

            RoundLabel.Set("Mapa: " .. mapName .. " | Vivos: " .. tostring(alive) .. "/" .. tostring(totalPlayers) .. " | Tempo: " .. timeText)
            MapTitle.Set("Mapa: " .. mapName)
            MapState.Set("Status: " .. roundStatus .. " | Tempo: " .. timeText)
            MapStats.Set("Moedas no mapa: " .. tostring(coinsCount) .. " | Revolver no chão: " .. (gunDropped and "SIM" or "Não"))
            MapRoles.Set("Murderer: " .. murdererName .. " | Sheriff: " .. sheriffName)
            MapSelf.Set("Seu papel: " .. tostring(role) .. " | Vivos: " .. tostring(alive) .. "/" .. tostring(totalPlayers) .. " | FPS: " .. tostring(fps) .. " | Ping: " .. ping)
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
        Hint = "fling no Sheriff + auto grab gun com tela preta e retorno",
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
        Range = 400,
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

        local t = (torso.Position - originPos).Magnitude / speed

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
                    end
                end
            end
            RunService.RenderStepped:Wait()
        end
    end)

    local TargetSection = Combat:AddSection("Alvo e mira")
    TargetSection:AddSlider({
        Name = "Alcance do alvo",
        Min = 50,
        Max = 2000,
        Default = 400,
        Increment = 25,
        Suffix = " studs",
        Callback = function(value)
            CombatState.Range = value
        end,
    })
    TargetSection:AddToggle({
        Name = "Ignorar amigos",
        Default = true,
        Callback = function(value)
            CombatState.IgnoreFriends = value
        end,
    })
    TargetSection:AddToggle({
        Name = "Ignorar mortos",
        Default = true,
        Callback = function(value)
            CombatState.IgnoreDead = value
        end,
    })
    TargetSection:AddToggle({
        Name = "Target Lock",
        Default = false,
        Hint = "câmera travada no Murderer mais próximo",
        Callback = ToggleTargetLock,
    })
    TargetSection:AddToggle({
        Name = "Highlight no alvo",
        Default = false,
        Callback = function(value)
            TargetHighlightEnabled = value
            if not value then
                SetTargetHighlight(nil)
            end
        end,
    })
    TargetSection:AddToggle({
        Name = "Crosshair",
        Default = false,
        Hint = "mira fixa no centro da tela",
        Callback = ToggleCrosshair,
    })

    local WeaponSection = Combat:AddSection("Armas")
    WeaponSection:AddButton({
        Name = "Shoot",
        Icon = "crosshair",
        Hint = "dispara no Murderer visível com prediction",
        Callback = function()
            ShootTarget(false)
        end,
    })
    WeaponSection:AddButton({
        Name = "Wallbang",
        Icon = "zap",
        Hint = "dispara através de paredes",
        Callback = function()
            WallbangTarget()
        end,
    })
    WeaponSection:AddButton({
        Name = "Throw Knife",
        Icon = "navigation",
        Callback = function()
            DoThrowKnife(false)
        end,
    })
    WeaponSection:AddButton({
        Name = "Grab Revolver",
        Icon = "hand",
        Hint = "recolhe o revolver do chão",
        Callback = function()
            DoGrabGun(false)
        end,
    })
    WeaponSection:AddButton({
        Name = "To Be Sheriff",
        Icon = "award",
        Callback = function()
            ToBeSheriff()
        end,
    })

    local AutoSection = Combat:AddSection("Automático")
    AutoSection:AddToggle({
        Name = "Auto Stab",
        Default = false,
        Callback = ToggleAutoStab,
    })
    AutoSection:AddToggle({
        Name = "Auto Shot",
        Default = false,
        Callback = ToggleAutoShot,
    })
    AutoSection:AddToggle({
        Name = "Auto Wallbang",
        Default = false,
        Callback = ToggleAutoWallbang,
    })
    AutoSection:AddToggle({
        Name = "Auto Throw Knife",
        Default = false,
        Callback = ToggleAutoThrow,
    })
    AutoSection:AddToggle({
        Name = "Auto Grab Revolver",
        Default = false,
        Callback = ToggleAutoGrab,
    })
    AutoSection:AddToggle({
        Name = "Silent Aim (clique)",
        Default = false,
        Hint = "redireciona o clique no Murderer visível",
        Callback = function(value)
            SilentAim = value
        end,
    })
    AutoSection:AddToggle({
        Name = "Shoot on Hit",
        Default = false,
        Hint = "dispara enquanto seguras o clique",
        Callback = function(value)
            ShootOnHit = value
        end,
    })

    local TuningSection = Combat:AddSection("Ajuste fino")
    TuningSection:AddSlider({
        Name = "Alcance do disparo",
        Min = 100,
        Max = 3000,
        Default = 1000,
        Increment = 50,
        Suffix = " studs",
        Callback = function(value)
            ShootRange = value
        end,
    })
    TuningSection:AddSlider({
        Name = "Velocidade da bala",
        Min = 500,
        Max = 8000,
        Default = 3000,
        Increment = 100,
        Hint = "ajusta a prediction; menor = mais lead",
        Callback = function(value)
            BulletSpeed = value
        end,
    })
    TuningSection:AddSlider({
        Name = "Escala de ping",
        Min = 0,
        Max = 3,
        Default = 1,
        Increment = 0.1,
        Callback = function(value)
            LeadScale = value
        end,
    })
    TuningSection:AddSlider({
        Name = "Alcance do arremesso",
        Min = 30,
        Max = 400,
        Default = 150,
        Increment = 10,
        Suffix = " studs",
        Callback = function(value)
            ThrowRange = value
        end,
    })
    TuningSection:AddSlider({
        Name = "Atraso do arremesso",
        Min = 0,
        Max = 1,
        Default = 0.15,
        Increment = 0.05,
        Suffix = " s",
        Callback = function(value)
            ThrowDisguise = value
        end,
    })
    TuningSection:AddSlider({
        Name = "Velocidade da faca",
        Min = 60,
        Max = 300,
        Default = 150,
        Increment = 10,
        Callback = function(value)
            ThrowSpeed = value
        end,
    })
    TuningSection:AddSlider({
        Name = "Gravidade da faca",
        Min = 0,
        Max = 1,
        Default = 0.35,
        Increment = 0.05,
        Callback = function(value)
            ThrowGravity = value
        end,
    })
    TuningSection:AddSlider({
        Name = "Alcance do stab",
        Min = 4,
        Max = 20,
        Default = 8,
        Increment = 1,
        Suffix = " studs",
        Callback = function(value)
            StabRange = value
        end,
    })
    TuningSection:AddSlider({
        Name = "Cooldown do auto stab",
        Min = 0.1,
        Max = 1.5,
        Default = 0.35,
        Increment = 0.05,
        Suffix = " s",
        Callback = function(value)
            StabCooldown = value
        end,
    })
    TuningSection:AddToggle({
        Name = "Grab sem teleporte",
        Default = true,
        Hint = "usa só firetouchinterest, sem mover o personagem",
        Callback = function(value)
            GrabNoTeleport = value
        end,
    })

    do
        local gui = Instance.new("ScreenGui")
        gui.Name = "ShadowBladeCrosshair"
        gui.ResetOnSpawn = false
        gui.IgnoreGuiInset = true
        gui.DisplayOrder = 5

        local holder = Instance.new("Frame")
        holder.AnchorPoint = Vector2.new(0.5, 0.5)
        holder.Position = UDim2.fromScale(0.5, 0.5)
        holder.Size = UDim2.fromOffset(18, 18)
        holder.BackgroundTransparency = 1
        holder.Parent = gui

        for _, spec in ipairs({
            { UDim2.new(0.5, -1, 0, 0), UDim2.new(0, 2, 0, 6) },
            { UDim2.new(0.5, -1, 1, -6), UDim2.new(0, 2, 0, 6) },
            { UDim2.new(0, 0, 0.5, -1), UDim2.new(0, 6, 0, 2) },
            { UDim2.new(1, -6, 0.5, -1), UDim2.new(0, 6, 0, 2) },
        }) do
            local line = Instance.new("Frame")
            line.Position = spec[1]
            line.Size = spec[2]
            line.BackgroundColor3 = Color3.fromRGB(235, 245, 255)
            line.BorderSizePixel = 0
            line.Parent = holder
        end

        SafeParent(gui)

        task.spawn(function()
            while gui.Parent do
                gui.Enabled = CrosshairEnabled
                task.wait(0.1)
            end
        end)
    end
end

----------------------------------------------------------------------
-- ANIMAÇÕES
----------------------------------------------------------------------

do
    local AnimStates = {
        "idle", "walk", "run", "jump", "fall", "climb", "swim", "swimidle", "sit",
    }

    local AnimIds = {}
    local DefaultIds = {}
    local CapturedDefaults = false
    local AnimsEnabled = false
    local AnimSpeed = 1
    local Suspended = false

    local function GetAnimator()
        local humanoid = GetHumanoid()
        return humanoid and humanoid:FindFirstChildOfClass("Animator")
    end

    local function GetAnimationObject(state)
        local character = LocalPlayer.Character
        local animate = character and character:FindFirstChild("Animate")
        local folder = animate and animate:FindFirstChild(state)
        return folder and folder:FindFirstChildOfClass("Animation")
    end

    local function CaptureDefaults()
        if CapturedDefaults then
            return
        end
        CapturedDefaults = true
        for _, state in ipairs(AnimStates) do
            local animation = GetAnimationObject(state)
            if animation then
                DefaultIds[state] = animation.AnimationId
            end
        end
    end

    local function ApplyAnimations()
        if not AnimsEnabled then
            return
        end
        for state, id in pairs(AnimIds) do
            local animation = GetAnimationObject(state)
            if animation and id and id ~= "" then
                animation.AnimationId = id
            end
        end
    end

    local function RestoreDefaults()
        for state, id in pairs(DefaultIds) do
            local animation = GetAnimationObject(state)
            if animation then
                animation.AnimationId = id
            end
        end
    end

    SuspendCustomAnimations = function(seconds)
        if not AnimsEnabled or Suspended then
            return
        end
        Suspended = true
        RestoreDefaults()
        task.delay(seconds or 8, function()
            Suspended = false
            if AnimsEnabled then
                ApplyAnimations()
            end
        end)
    end

    LocalPlayer.CharacterAdded:Connect(function()
        task.wait(0.6)
        CaptureDefaults()
        if AnimsEnabled then
            ApplyAnimations()
        end
    end)

    task.spawn(function()
        while true do
            if AnimsEnabled and not Suspended and AnimSpeed ~= 1 then
                local animator = GetAnimator()
                if animator then
                    for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
                        pcall(function()
                            track:AdjustSpeed(AnimSpeed)
                        end)
                    end
                end
            end
            task.wait(0.25)
        end
    end)

    local AnimsSection = Anims:AddSection("Animações de movimento")
    AnimsSection:AddToggle({
        Name = "Animações custom ativadas",
        Default = false,
        Callback = function(value)
            AnimsEnabled = value
            if value then
                CaptureDefaults()
                ApplyAnimations()
                Notify("Animações custom: ON", "success")
            else
                RestoreDefaults()
                Notify("Animações custom: OFF", "info")
            end
        end,
    })

    local function AddAnimInput(state, label)
        AnimsSection:AddInput({
            Name = label,
            Placeholder = "rbxassetid://...",
            Default = "",
            Callback = function(value)
                local id = tostring(value)
                if id:find("%d") then
                    if not id:find("rbxassetid://") then
                        id = "rbxassetid://" .. id:gsub("%D", "")
                    end
                    AnimIds[state] = id
                    if AnimsEnabled then
                        ApplyAnimations()
                    end
                end
            end,
        })
    end

    AddAnimInput("idle", "Idle")
    AddAnimInput("walk", "Walk")
    AddAnimInput("run", "Run")
    AddAnimInput("jump", "Jump")
    AddAnimInput("fall", "Fall")
    AddAnimInput("climb", "Climb")
    AddAnimInput("swim", "Swim")
    AddAnimInput("swimidle", "Swim Idle")
    AddAnimInput("sit", "Sit")

    AnimsSection:AddSlider({
        Name = "Velocidade das animações",
        Min = 0.5,
        Max = 3,
        Default = 1,
        Increment = 0.1,
        Suffix = "x",
        Callback = function(value)
            AnimSpeed = value
        end,
    })
    AnimsSection:AddButton({
        Name = "Aplicar agora",
        Icon = "check",
        Callback = function()
            CaptureDefaults()
            ApplyAnimations()
        end,
    })
    AnimsSection:AddButton({
        Name = "Restaurar padrão",
        Icon = "rotate-ccw",
        Callback = function()
            RestoreDefaults()
            Notify("Animações padrão restauradas.", "info")
        end,
    })
end

----------------------------------------------------------------------
-- GUI (botões rápidos + editor da interface)
----------------------------------------------------------------------

do
    local GuiSection = GUI:AddSection("Botões na tela")

    local function BuildActionGui()
        if ActionGui then
            ActionGui:Destroy()
            ActionGui = nil
        end

        local gui = Instance.new("ScreenGui")
        gui.Name = "ShadowBladeActions"
        gui.ResetOnSpawn = false
        gui.DisplayOrder = 20

        local panel = Instance.new("Frame")
        panel.AnchorPoint = Vector2.new(0, 0.5)
        panel.Position = UDim2.fromScale(0.012, 0.5)
        panel.Size = UDim2.fromOffset(112, 208)
        panel.BackgroundColor3 = Color3.fromRGB(18, 20, 28)
        panel.BackgroundTransparency = 0.15
        panel.BorderSizePixel = 0
        panel.Parent = gui
        Instance.new("UICorner", panel).CornerRadius = UDim.new(0, 9)

        local layout = Instance.new("UIListLayout")
        layout.Padding = UDim.new(0, 5)
        layout.SortOrder = Enum.SortOrder.LayoutOrder
        layout.Parent = panel

        local padding = Instance.new("UIPadding")
        padding.PaddingTop = UDim.new(0, 6)
        padding.PaddingLeft = UDim.new(0, 6)
        padding.PaddingRight = UDim.new(0, 6)
        padding.Parent = panel

        local function AddAction(label, callback)
            local button = Instance.new("TextButton")
            button.Size = UDim2.new(1, 0, 0, 30)
            button.BackgroundColor3 = Color3.fromRGB(32, 38, 52)
            button.BorderSizePixel = 0
            button.Font = Enum.Font.GothamSemibold
            button.Text = label
            button.TextColor3 = Color3.fromRGB(228, 234, 246)
            button.TextSize = 12
            button.Parent = panel
            Instance.new("UICorner", button).CornerRadius = UDim.new(0, 6)
            button.MouseButton1Click:Connect(callback)
        end

        AddAction("Stab", function()
            DoStab()
        end)
        AddAction("Throw", function()
            DoThrowKnife(false)
        end)
        AddAction("Shoot", function()
            ShootTarget(false)
        end)
        AddAction("Grab", function()
            DoGrabGun(false)
        end)
        AddAction("Fling", function()
            local target = FindPlayerByRole("Murderer")
            if target then
                FlingTarget(target)
            else
                Notify("Murderer não encontrado.", "warning")
            end
        end)
        AddAction("Sheriff", function()
            ToBeSheriff()
        end)

        local dragging, dragStart, startPos
        panel.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1
                or input.UserInputType == Enum.UserInputType.Touch
            then
                dragging = true
                dragStart = input.Position
                startPos = panel.Position
                input.Changed:Connect(function()
                    if input.UserInputState == Enum.UserInputState.End then
                        dragging = false
                    end
                end)
            end
        end)
        UserInputService.InputChanged:Connect(function(input)
            if not dragging then
                return
            end
            if input.UserInputType == Enum.UserInputType.MouseMovement
                or input.UserInputType == Enum.UserInputType.Touch
            then
                local delta = input.Position - dragStart
                panel.Position = UDim2.new(
                    startPos.X.Scale,
                    startPos.X.Offset + delta.X,
                    startPos.Y.Scale,
                    startPos.Y.Offset + delta.Y
                )
            end
        end)

        SafeParent(gui)
        ActionGui = gui
    end

    GuiSection:AddToggle({
        Name = "Botões na tela",
        Default = false,
        Callback = function(value)
            if value then
                BuildActionGui()
            elseif ActionGui then
                ActionGui:Destroy()
                ActionGui = nil
            end
        end,
    })

    local IconSection = GUI:AddSection("Ícone do botão (bubble)")
    IconSection:AddLabel("Link direto, rbxassetid://ID ou nome de ícone da lib.")
    IconSection:AddInput({
        Name = "Novo ícone",
        Placeholder = "https://... ou rbxassetid://",
        Default = "",
        Callback = function(value)
            if value ~= "" then
                Window:SetBubbleIcon(value)
                Notify("Ícone do botão atualizado.", "success")
            end
        end,
    })
    IconSection:AddButton({
        Name = "Usar o ícone padrão do script",
        Icon = "image",
        Callback = function()
            Window:SetBubbleIcon(BUBBLE_ICON)
        end,
    })

    local WindowSection = GUI:AddSection("Janela")
    WindowSection:AddDropdown({
        Name = "Tipo de botão",
        Options = { "Draggable", "Topbar" },
        Default = "Draggable",
        Callback = function(value)
            Window:SetBubbleType(type(value) == "table" and value[1] or value)
        end,
    })
    WindowSection:AddSlider({
        Name = "Escala da janela",
        Min = 0.5,
        Max = 1.5,
        Default = 0.9,
        Increment = 0.05,
        Callback = function(value)
            Window:SetScale(value)
        end,
    })
    WindowSection:AddButton({
        Name = "Fechar / abrir janela",
        Icon = "minimize",
        Callback = function()
            Window:Toggle()
        end,
    })
    WindowSection:AddButton({
        Name = "Notificação de teste",
        Icon = "bell",
        Callback = function()
            Notify("Notificação de teste do ShadowBlade.", "info")
        end,
    })
end

----------------------------------------------------------------------
-- SETTINGS
----------------------------------------------------------------------

do
    local AppearanceSection = Settings:AddSection("Aparência")
    AppearanceSection:AddAppearance()
    AppearanceSection:AddTileColors({ "Cor da aba" })

    local ThemeSection = Settings:AddSection("Tema")
    ThemeSection:AddThemePicker({ "Tema de destaque" })

    local InfoSection = Settings:AddSection("Info")
    InfoSection:AddParagraph({
        "ShadowBlade",
        "Ações de combate assumem que o jogador tem faca (Murderer) ou revolver (Sheriff). O mapa e os papéis vêm dos remotes do jogo.",
    })
    InfoSection:AddButton({
        Name = "Mostrar versão e JobId",
        Icon = "info",
        Callback = function()
            Notify("v1 · Job " .. tostring(game.JobId):sub(1, 8) .. " · Place " .. tostring(PlaceId), "info")
        end,
    })
end

----------------------------------------------------------------------
-- ROUND TIMER NA TELA
----------------------------------------------------------------------

do
    local gui = Instance.new("ScreenGui")
    gui.Name = "ShadowBladeRoundTimer"
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true
    gui.DisplayOrder = 4

    local label = Instance.new("TextLabel")
    label.AnchorPoint = Vector2.new(0.5, 0)
    label.Position = UDim2.new(0.5, 0, 0, 34)
    label.Size = UDim2.fromOffset(160, 26)
    label.BackgroundTransparency = 1
    label.Font = Enum.Font.GothamBold
    label.TextColor3 = Color3.fromRGB(240, 245, 255)
    label.TextStrokeTransparency = 0.35
    label.TextSize = 18
    label.Text = "--:--"
    label.Parent = gui

    SafeParent(gui)

    task.spawn(function()
        while gui.Parent do
            if RoundTimerVisible then
                gui.Enabled = true
                local seconds = GetRoundSeconds()
                if seconds then
                    label.Text = string.format("%d:%02d", math.floor(seconds / 60), math.floor(seconds % 60))
                else
                    label.Text = "--:--"
                end
            else
                gui.Enabled = false
            end
            task.wait(0.5)
        end
    end)
end

----------------------------------------------------------------------
-- BOOT
----------------------------------------------------------------------

Library:SetNotification({
    Type = "success",
    Content = "ShadowBlade carregado. RightCtrl abre a UI.",
    Delay = 5,
})

task.spawn(function()
    if Library.RescanConfigs then
        local ok = pcall(function()
            Library:RescanConfigs()
        end)
        if not ok then
            warn("[ShadowBlade] RescanConfigs falhou (provavelmente sem writefile).")
        end
    end
end)
