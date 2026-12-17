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

-- Fling seguro: ancora o root e varre a CFrame em volta do alvo.
-- Ancorado, o personagem não é arremessado pela física, não sai do mapa
-- e não morre no void; o alvo é quem leva o empurrão.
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

    if not character or not humanoid or not root or humanoid.Health <= 0
        or not targetPart or not targetHumanoid or targetHumanoid.Health <= 0
    then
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
        local savedCollisions = {}
        local savedHealth = humanoid.Health
        local noclipConn
        local ok, err = true, nil

        local function applySelfNoCollide()
            if not character or not character.Parent then return end
            for _, part in ipairs(character:GetDescendants()) do
                if part:IsA("BasePart") and part ~= root then
                    if savedCollisions[part] == nil then
                        savedCollisions[part] = part.CanCollide
                    end
                    part.CanCollide = false
                end
            end
        end

        ok, err = pcall(function()
            pcall(function()
                workspace.FallenPartsDestroyHeight = -500000
            end)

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
                root.Anchored = true
            end)

            local started = os.clock()
            local spin = 0
            while os.clock() - started < 1.1
                and targetPart.Parent == targetCharacter
                and targetHumanoid.Parent == targetCharacter
                and targetHumanoid.Health > 0
                and humanoid.Health > 0
                and targetHumanoid.Sit == false
            do
                spin += 145
                local targetVel = targetPart.AssemblyLinearVelocity
                local horizontalVel = Vector3.new(targetVel.X, 0, targetVel.Z)
                local lead = horizontalVel.Magnitude > 1
                    and (horizontalVel * 0.12)
                    or (targetHumanoid.MoveDirection * 3)
                local basePos = targetPart.Position + lead

                local offsets = {
                    Vector3.new(0, 1.2, 0),
                    Vector3.new(3.4, 0.6, -3.4),
                    Vector3.new(-3.4, 1.4, 3.4),
                    Vector3.new(3.4, 2.0, 3.4),
                    Vector3.new(-3.4, 2.6, -3.4),
                    Vector3.new(0, 3.4, 0),
                }

                for _, offset in ipairs(offsets) do
                    if not targetPart.Parent or targetHumanoid.Health <= 0 or humanoid.Health <= 0 then
                        break
                    end
                    root.CFrame = CFrame.new(basePos + offset)
                        * CFrame.Angles(math.rad(spin), math.rad(spin * 0.7), 0)
                    RunService.Heartbeat:Wait()
                end
            end
        end)

        pcall(function()
            if noclipConn then
                noclipConn:Disconnect()
                noclipConn = nil
            end

            for part, canCollide in pairs(savedCollisions) do
                if part and part.Parent then
                    part.CanCollide = canCollide
                end
            end

            if root and root.Parent then
                local safeCFrame = originalCFrame * CFrame.new(0, 1.5, 0)
                root.AssemblyLinearVelocity = Vector3.zero
                root.AssemblyAngularVelocity = Vector3.zero
                root.CFrame = safeCFrame
                if character and character.PrimaryPart then
                    character:PivotTo(safeCFrame)
                end
                root.Anchored = false
                for _ = 1, 3 do
                    root.AssemblyLinearVelocity = Vector3.zero
                    root.AssemblyAngularVelocity = Vector3.zero
                    root.CFrame = safeCFrame
                    RunService.Heartbeat:Wait()
                end
            end

            if humanoid and humanoid.Parent then
                humanoid.PlatformStand = false
                humanoid:SetStateEnabled(Enum.HumanoidStateType.Seated, true)
                humanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, true)
                humanoid:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, true)
                humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)

                -- devolve a vida caso o fling tenha causado dano
                if humanoid.Health > 0 and humanoid.Health < savedHealth then
                    humanoid.Health = math.min(savedHealth, humanoid.MaxHealth)
                end
            end

            if workspace.CurrentCamera and humanoid and humanoid.Parent then
                workspace.CurrentCamera.CameraSubject = originalCameraSubject or humanoid
            end

            -- o destroy height só volta depois, para nenhuma parte atrasada ser apagada
            task.delay(1.5, function()
                pcall(function()
                    workspace.FallenPartsDestroyHeight = originalDestroyHeight
                end)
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

    -- grab instantâneo: reage ao GunDrop no mesmo frame, sem polling de 0.08s
    local function grabAndReturn()
        SetBlackScreenOverlay(true, "To Be Sheriff", "A recolher o revolver...")

        local curChar = LocalPlayer.Character
        local curRoot = curChar and curChar:FindFirstChild("HumanoidRootPart")
        if not curRoot or not curRoot.Parent then
            finish(false, "Personagem indisponível.", "warning")
            return
        end

        local function hasGun()
            local bp = LocalPlayer:FindFirstChildOfClass("Backpack")
            if curChar and curChar:FindFirstChild("Gun") then
                return true
            end
            return bp ~= nil and bp:FindFirstChild("Gun") ~= nil
        end

        local function tryGrab()
            local gunDrop = FindGunDrop and FindGunDrop()
            if not gunDrop then
                return
            end

            local dropPos = GunDropPosition and GunDropPosition(gunDrop)
            if dropPos and curRoot.Parent then
                local grabCF = CFrame.new(dropPos + Vector3.new(0, 1.2, 0))
                curRoot.AssemblyLinearVelocity = Vector3.zero
                curRoot.AssemblyAngularVelocity = Vector3.zero
                curRoot.CFrame = grabCF
                if curChar.PrimaryPart then
                    curChar:PivotTo(grabCF)
                end
            end

            local touchPart = GunDropTouchPart and GunDropTouchPart(gunDrop)
            if firetouchinterest and touchPart then
                pcall(function()
                    firetouchinterest(curRoot, touchPart, 0)
                    firetouchinterest(curRoot, touchPart, 1)
                end)
            end
        end

        local conn = workspace.DescendantAdded:Connect(function(object)
            if object.Name == "GunDrop" then
                tryGrab()
            end
        end)

        tryGrab()

        local got = false
        local deadline = os.clock() + 3
        while os.clock() < deadline do
            if hasGun() then
                got = true
                break
            end
            tryGrab()
            RunService.Heartbeat:Wait()
        end
        conn:Disconnect()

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
            -- se o sheriff sobreviveu, tenta mais uma vez antes de desistir
            local h = sheriffTarget.Character and sheriffTarget.Character:FindFirstChildOfClass("Humanoid")
            local dropNow = FindGunDrop and FindGunDrop()
            if h and h.Health > 0 and not dropNow then
                FlingTarget(sheriffTarget, function()
                    grabAndReturn()
                end, savedReturnCFrame)
            else
                grabAndReturn()
            end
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
-- Imagem do botão flutuante (Bubble) integrada automaticamente via getcustomasset
local BUBBLE_ASSET_FILE = "ShadowBlade/logo_sb.png"
local BUBBLE_LOGO_B64 = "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YmIix44do2XLlowePZq+ffuyZs0aGjRowK1bt0hKSqJevXqsWrWKsWPHsnjxYgYNGsSGDRuYMGECZcqUYdSoUcyaNYvatWuzbNkyf0aNGkVycjJz5syhTZs2TJs2jZ49e7JmzRqGDBnCihUraNSoEUeOHCEhIYF9+/bx4sULPDw8ePfuHf7+/uzbt48OHTowYsQIevbsybp162jUqBFXrlyhTp06LF68mJEjR7Js2TIGDhzIxo0bGT9+PKVLl2b06NHMnDmTWrVqsXTpUvr3709SUhIzZ86gTZs2TJ06lR49erB69WqGDBnC8uXLady4MYcPHyYhIYG9e/fy/PlzPDw8ePv2LQEBAVy5coU6deqwZMkSRowYwfLlyxk4cCAbNmxgwoQJlClThlGjRjFr1ixq167NsmXL6N+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+nUaNGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7s2/fPjp06MCIESPo2bMn69ato1GjRly5coU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo0acLw4cPp1asX69ato1GjRly9epU6deqwePFiRo4cybJlyxg4cCAbN27Ezc0NKSkJT09P3r17h5+fH3v37qVjx46MGDGCXr16sW7dOho2bMjVq1epU6cOixcvZuTIkSxfvpyBAweyceNGxo8fT5kyZRg9ejQzZ86kVq1aLF26lP79+5OUlMSMGTOIiYnh6dOnBAQE8PjxY5o2bcqwYcPo1asX69ato1GjRly9epXatWuzZMkSRowYwfLlyxk4cCAbNmxg/PjxlC5dmtGjRzNz5kxq1arF0qVL6d+/P0lJScyYMYM2bdowbdo0evbsyerVqxkyZAjLly+ncePGHDlyhISEBPbt28eLFy/w8PDg3bt3+Pv7c+PGDZo
