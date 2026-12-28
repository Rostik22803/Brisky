-- Ocel-Hub | Mobile (Delta) Monochrome Edition
-- Grounded in dump: Scripts_78470747221715 (2).rbxlx

local env = (getgenv and getgenv()) or _G
if type(env.__OCEL_HUB_UNLOAD) == "function" then
    pcall(env.__OCEL_HUB_UNLOAD)
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local TeleportService = game:GetService("TeleportService")
local VirtualUser = game:GetService("VirtualUser")

local LocalPlayer = Players.LocalPlayer
local Camera = workspace.CurrentCamera

-- ============================================================================
-- STATE & CONFIG
-- ============================================================================
local Config = {
    -- Combat
    SilentAim = false,
    CameraAimbot = false,
    MeleeAura = false,
    AutoSwingMelee = false,
    Triggerbot = false,
    HitboxExpander = false,
    HitboxSize = 6,
    HitboxTransparency = 0.75,
    HitboxPart = "Head", -- "Head" | "HumanoidRootPart"

    TargetMode = "Players", -- "Players" | "Sentinels" | "Both"
    AimPart = "Head", -- "Head" | "HumanoidRootPart" | "Closest"
    AimFOV = 160,
    ShowFOV = true,
    AimSmooth = 5,
    WallCheck = true,
    TeamCheck = true,
    IgnoreAdminInvis = true,
    BulletPrediction = true,
    BulletDropComp = true,
    MeleeRange = 18,

    -- Weapon Mods
    NoRecoil = false,
    NoSpread = false,
    InstantADS = false,
    ForceAuto = false,
    RapidFire = false,
    FireRateMult = 1.35,
    FastReload = false,
    NoBulletDropLocal = false,

    -- Player ESP
    EspEnabled = false,
    EspBoxes = true,
    EspHealth = true,
    EspNames = true,
    EspWeapon = true,
    EspDistance = true,
    EspTracers = false,
    EspChams = false,
    EspTeamCheck = true,
    EspMaxDist = 1200,

    -- World ESP
    WorldLootBoxes = false,
    WorldDroppedItems = false,
    WorldContainers = false,
    WorldOres = false,
    WorldSentinels = false,
    WorldHelicopters = false,
    WorldMaxDist = 650,

    -- Movement
    SpeedEnabled = false,
    SpeedValue = 32,
    SpeedMode = "CFrame", -- "CFrame" | "WalkSpeed"
    InfJump = false,
    FlyEnabled = false,
    FlySpeed = 65,
    Noclip = false,
    AntiAimSpin = false,
    AntiAimSpeed = 35,
    FallClamp = false,

    -- Misc
    CustomFOVEnabled = false,
    CustomFOV = 90,
    Fullbright = false,
    AntiAFK = true,
    QuickBarEnabled = true,
}

local State = {
    Unloaded = false,
    MenuOpen = true,
    ActiveTab = "COMBAT",
    Connections = {},
    PlayerEsp = {},
    ChamsMap = {},
    WorldTracked = {},
    WorldPool = {},
    OriginalWeapons = {}, -- [ModuleScript] = saved fields
    OriginalHitboxes = {}, -- [BasePart] = {Size, Transparency, CanCollide, Massless}
    OriginalCollision = {}, -- [BasePart] = bool
    OriginalLighting = nil,
    LastTriggerShot = 0,
    LastMeleeSwing = 0,
    SpinAngle = 0,
    CurrentSilentTarget = nil,
}

local function addConn(sig, fn)
    local conn = sig:Connect(fn)
    table.insert(State.Connections, conn)
    return conn
end

-- ============================================================================
-- SAFE EXECUTOR HELPERS
-- ============================================================================
local function getGuiParent()
    if type(gethui) == "function" then
        local ok, res = pcall(gethui)
        if ok and typeof(res) == "Instance" then
            return res
        end
    end
    local okCore, core = pcall(function()
        return game:GetService("CoreGui")
    end)
    if okCore and typeof(core) == "Instance" then
        return core
    end
    return LocalPlayer:WaitForChild("PlayerGui")
end

local hasHookMetamethod = (type(hookmetamethod) == "function")
local hasGetNamecallMethod = (type(getnamecallmethod) == "function")
local hasCheckCaller = (type(checkcaller) == "function")

-- ============================================================================
-- GAME-SPECIFIC HELPERS (FROM DUMP)
-- ============================================================================
local TEAM_ATTRS = { "TeamId", "ClanId", "TeamID", "ClanID" }

local function isFriendlyPlayer(plr)
    if not plr or plr == LocalPlayer then
        return true
    end
    if not Config.TeamCheck then
        return false
    end
    if LocalPlayer.Team ~= nil and plr.Team == LocalPlayer.Team then
        return true
    end
    for _, attr in ipairs(TEAM_ATTRS) do
        local a = LocalPlayer:GetAttribute(attr)
        local b = plr:GetAttribute(attr)
        if a ~= nil and b ~= nil and tostring(a) ~= "" and tostring(a) == tostring(b) then
            return true
        end
    end
    return false
end

local function isAdminInvisible(plr)
    return plr and plr:GetAttribute("AdminInvisible") == true
end

local function isIgnoredForBullets(inst)
    local cur = inst
    while cur and cur ~= workspace do
        if CollectionService:HasTag(cur, "IgnoreBullets") or cur:GetAttribute("IgnoreBullets") == true then
            return true
        end
        cur = cur.Parent
    end
    return false
end

local function getEquippedTool()
    local char = LocalPlayer.Character
    if not char then
        return nil
    end
    for _, child in ipairs(char:GetChildren()) do
        if child:IsA("Tool") then
            return child
        end
    end
    return nil
end

local function getToolSettingsModule(tool)
    if not tool then
        return nil
    end
    local tierRaw = tonumber(tool:GetAttribute("WeaponTier")) or 1
    local tier = math.clamp(math.floor(tierRaw), 1, 3)
    return tool:FindFirstChild("Settings" .. tostring(tier))
        or tool:FindFirstChild("Settings1")
        or tool:FindFirstChild("Settings")
end

local function snapshotOriginalWeapon(mod, tbl)
    if State.OriginalWeapons[mod] then
        return State.OriginalWeapons[mod]
    end
    local snap = {
        RecoilYawMult = tbl.RecoilYawMult,
        RecoilPitchMult = tbl.RecoilPitchMult,
        RecoilStrength = tbl.RecoilStrength,
        RecoilImpulseMultiplier = tbl.RecoilImpulseMultiplier,
        HipSpreadDegrees = tbl.HipSpreadDegrees,
        ADSSpreadDegrees = tbl.ADSSpreadDegrees,
        HipSpreadIncreasePerShot = tbl.HipSpreadIncreasePerShot,
        ADSSpreadIncreasePerShot = tbl.ADSSpreadIncreasePerShot,
        SpreadIncreasePerShot = tbl.SpreadIncreasePerShot,
        SpreadMaxDegrees = tbl.SpreadMaxDegrees,
        ADSTime = tbl.ADSTime,
        FireMode = tbl.FireMode,
        AvailableFireModes = tbl.AvailableFireModes,
        FireRateRPM = tbl.FireRateRPM,
        SemiFireRateRPM = tbl.SemiFireRateRPM,
        ReloadTime = tbl.ReloadTime,
        BulletDrop = tbl.BulletDrop,
        BulletSpeed = tbl.BulletSpeed,
        BulletGravityMult = tbl.BulletGravityMult,
        BulletDropStartDistance = tbl.BulletDropStartDistance,
        BulletDropStartFraction = tbl.BulletDropStartFraction,
        MaxDistance = tbl.MaxDistance,
    }
    State.OriginalWeapons[mod] = snap
    return snap
end

local function applyModsToModule(mod, tbl)
    local orig = snapshotOriginalWeapon(mod, tbl)

    if Config.NoRecoil then
        tbl.RecoilYawMult = 0
        tbl.RecoilPitchMult = 0
        if tbl.RecoilStrength ~= nil then tbl.RecoilStrength = 0 end
        if tbl.RecoilImpulseMultiplier ~= nil then tbl.RecoilImpulseMultiplier = 0 end
    else
        tbl.RecoilYawMult = orig.RecoilYawMult
        tbl.RecoilPitchMult = orig.RecoilPitchMult
        tbl.RecoilStrength = orig.RecoilStrength
        tbl.RecoilImpulseMultiplier = orig.RecoilImpulseMultiplier
    end

    if Config.NoSpread then
        tbl.HipSpreadDegrees = 0
        tbl.ADSSpreadDegrees = 0
        tbl.HipSpreadIncreasePerShot = 0
        tbl.ADSSpreadIncreasePerShot = 0
        if tbl.SpreadIncreasePerShot ~= nil then tbl.SpreadIncreasePerShot = 0 end
        tbl.SpreadMaxDegrees = 0
    else
        tbl.HipSpreadDegrees = orig.HipSpreadDegrees
        tbl.ADSSpreadDegrees = orig.ADSSpreadDegrees
        tbl.HipSpreadIncreasePerShot = orig.HipSpreadIncreasePerShot
        tbl.ADSSpreadIncreasePerShot = orig.ADSSpreadIncreasePerShot
        tbl.SpreadIncreasePerShot = orig.SpreadIncreasePerShot
        tbl.SpreadMaxDegrees = orig.SpreadMaxDegrees
    end

    if Config.InstantADS then
        tbl.ADSTime = 0.01
    else
        tbl.ADSTime = orig.ADSTime
    end

    if Config.ForceAuto then
        tbl.FireMode = "Auto"
        tbl.AvailableFireModes = { "Auto", "Semi", "Burst" }
    else
        tbl.FireMode = orig.FireMode
        tbl.AvailableFireModes = orig.AvailableFireModes
    end

    if Config.RapidFire then
        if type(orig.FireRateRPM) == "number" then
            tbl.FireRateRPM = orig.FireRateRPM * Config.FireRateMult
        end
        if type(orig.SemiFireRateRPM) == "number" then
            tbl.SemiFireRateRPM = orig.SemiFireRateRPM * Config.FireRateMult
        end
    else
        tbl.FireRateRPM = orig.FireRateRPM
        tbl.SemiFireRateRPM = orig.SemiFireRateRPM
    end

    if Config.FastReload and type(orig.ReloadTime) == "number" then
        tbl.ReloadTime = 0.05
    else
        tbl.ReloadTime = orig.ReloadTime
    end

    if Config.NoBulletDropLocal then
        tbl.BulletDrop = false
    else
        tbl.BulletDrop = orig.BulletDrop
    end

    return tbl, orig
end

local function applyWeaponModsToTool(tool)
    local mod = getToolSettingsModule(tool)
    if not mod or not mod:IsA("ModuleScript") then
        return nil, nil
    end
    local ok, tbl = pcall(require, mod)
    if not ok or type(tbl) ~= "table" then
        return nil, nil
    end
    return applyModsToModule(mod, tbl)
end

local function syncAllCachedWeapons()
    for mod in pairs(State.OriginalWeapons) do
        local ok, tbl = pcall(require, mod)
        if ok and type(tbl) == "table" then
            applyModsToModule(mod, tbl)
        end
    end
end

local function restoreAllWeapons()
    for mod, orig in pairs(State.OriginalWeapons) do
        local ok, tbl = pcall(require, mod)
        if ok and type(tbl) == "table" then
            for k, v in pairs(orig) do
                tbl[k] = v
            end
        end
    end
end

-- ============================================================================
-- TARGETING & BALLISTIC SOLVER (EXACT CLIENTGUN DROP MATH)
-- ============================================================================
local function hasLineOfSight(origin, targetPos, targetModel)
    if not Config.WallCheck then
        return true
    end
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    local exclude = {}
    if LocalPlayer.Character then
        table.insert(exclude, LocalPlayer.Character)
    end
    if Camera then
        table.insert(exclude, Camera)
    end
    params.FilterDescendantsInstances = exclude
    params.IgnoreWater = true

    local dir = targetPos - origin
    for _ = 1, 5 do
        local res = workspace:Raycast(origin, dir, params)
        if not res then
            return true
        end
        if targetModel and res.Instance:IsDescendantOf(targetModel) then
            return true
        end
        if isIgnoredForBullets(res.Instance) then
            params:AddToFilter(res.Instance)
        else
            return false
        end
    end
    return false
end

local function getCharacterPart(char, preferred)
    if not char then
        return nil
    end
    if preferred == "Closest" and Camera then
        local center = Camera.ViewportSize * 0.5
        local bestPart = nil
        local bestDist = math.huge
        for _, name in ipairs({ "Head", "UpperTorso", "Torso", "HumanoidRootPart" }) do
            local p = char:FindFirstChild(name)
            if p and p:IsA("BasePart") then
                local sp, onScreen = Camera:WorldToViewportPoint(p.Position)
                if onScreen and sp.Z > 0 then
                    local d = (Vector2.new(sp.X, sp.Y) - center).Magnitude
                    if d < bestDist then
                        bestDist = d
                        bestPart = p
                    end
                end
            end
        end
        if bestPart then
            return bestPart
        end
    end
    return char:FindFirstChild(preferred)
        or char:FindFirstChild("Head")
        or char:FindFirstChild("Torso")
        or char:FindFirstChild("UpperTorso")
        or char:FindFirstChild("HumanoidRootPart")
end

local function getSentinelTargetPart(model)
    if not model or not model:IsDescendantOf(workspace) then
        return nil, nil
    end
    if model:GetAttribute("SentinelDead") == true then
        return nil, nil
    end
    local hum = model:FindFirstChildOfClass("Humanoid")
    if hum then
        if hum.Health <= 0 then
            return nil, nil
        end
        local part = getCharacterPart(model, Config.AimPart)
        return part, nil
    end
    -- Drone Sentinel (BodyHitBox + XXPropHitBox from ClientSettingsConfig)
    local bodyBox = model:FindFirstChild("BodyHitBox", true)
    for _, prefix in ipairs({ "FL", "FR", "BL", "BR" }) do
        local hp = tonumber(model:GetAttribute(prefix .. "PropHealth")) or 0
        if hp > 0 then
            local propPart = model:FindFirstChild(prefix .. "PropHitBox", true)
            if propPart and propPart:IsA("BasePart") then
                local dronePose = (bodyBox and bodyBox:IsA("BasePart")) and { model = model, pose = bodyBox.CFrame } or nil
                return propPart, dronePose
            end
        end
    end
    if bodyBox and bodyBox:IsA("BasePart") then
        return bodyBox, { model = model, pose = bodyBox.CFrame }
    end
    return nil, nil
end

local function getBestAimTarget(fovOverride)
    Camera = workspace.CurrentCamera
    if not Camera then
        return nil
    end
    local vp = Camera.ViewportSize
    local center = Vector2.new(vp.X * 0.5, vp.Y * 0.5)
    local camPos = Camera.CFrame.Position
    local maxFov = fovOverride or Config.AimFOV

    local best = nil
    local bestScore = maxFov

    local function consider(model, part, velPart, dronePose)
        if not part or not part:IsA("BasePart") then
            return
        end
        local sp, onScreen = Camera:WorldToViewportPoint(part.Position)
        if not onScreen or sp.Z <= 0 then
            return
        end
        local screenDist = (Vector2.new(sp.X, sp.Y) - center).Magnitude
        if screenDist > bestScore then
            return
        end
        if not hasLineOfSight(camPos, part.Position, model) then
            return
        end
        bestScore = screenDist
        local vel = Vector3.zero
        if velPart and velPart:IsA("BasePart") then
            vel = velPart.AssemblyLinearVelocity
        else
            vel = part.AssemblyLinearVelocity
        end
        best = {
            Model = model,
            Part = part,
            Velocity = vel,
            DronePose = dronePose,
            ScreenDist = screenDist,
            WorldDist = (part.Position - camPos).Magnitude,
        }
    end

    if Config.TargetMode == "Players" or Config.TargetMode == "Both" then
        for _, plr in ipairs(Players:GetPlayers()) do
            if isFriendlyPlayer(plr) then
                continue
            end
            if Config.IgnoreAdminInvis and isAdminInvisible(plr) then
                continue
            end
            local char = plr.Character
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            if char and hum and hum.Health > 0 then
                local part = getCharacterPart(char, Config.AimPart)
                local hrp = char:FindFirstChild("HumanoidRootPart")
                consider(char, part, hrp or part, nil)
            end
        end
    end

    if Config.TargetMode == "Sentinels" or Config.TargetMode == "Both" then
        for _, model in ipairs(CollectionService:GetTagged("BriskRuntimeSentinel")) do
            if model:IsA("Model") then
                local part, dronePose = getSentinelTargetPart(model)
                if part then
                    local velPart = model:FindFirstChild("HumanoidRootPart") or model:FindFirstChild("BodyHitBox", true) or part
                    consider(model, part, velPart, dronePose)
                end
            end
        end
    end

    return best
end

local function computeBallisticAimPoint(origin, target, tool)
    local targetPos = target.Part.Position
    local targetVel = target.Velocity or Vector3.zero

    local mod = getToolSettingsModule(tool)
    local orig = mod and State.OriginalWeapons[mod]
    if not orig and mod then
        local ok, tbl = pcall(require, mod)
        if ok and type(tbl) == "table" then
            orig = snapshotOriginalWeapon(mod, tbl)
        end
    end

    if not orig then
        return targetPos
    end

    local speed = tonumber(orig.BulletSpeed)
    if not speed or speed <= 0 then
        return targetPos
    end

    local maxDist = tonumber(orig.MaxDistance) or 600
    if tool and (tool:GetAttribute("LoadedAmmoItemId") == "ExploAmmo_556" or tool:GetAttribute("AmmoItemId") == "ExploAmmo_556") then
        maxDist = maxDist * 0.5
    end

    local predicted = targetPos
    local t = (targetPos - origin).Magnitude / speed

    if Config.BulletPrediction then
        for _ = 1, 3 do
            predicted = targetPos + targetVel * t
            t = (predicted - origin).Magnitude / speed
        end
    end

    if Config.BulletDropComp and orig.BulletDrop == true then
        local gravMult = tonumber(orig.BulletGravityMult) or 1
        local dropStartDist = orig.BulletDropStartDistance
        if type(dropStartDist) ~= "number" then
            local frac = tonumber(orig.BulletDropStartFraction) or 0
            if frac > 1 then
                frac = frac / 100
            end
            dropStartDist = maxDist * math.clamp(frac, 0, 1)
        end
        local dropStartTime = math.clamp(dropStartDist, 0, maxDist) / math.max(speed, 1)
        local dropTime = math.max(0, t - dropStartTime)
        local dropY = 0.5 * (workspace.Gravity * gravMult) * (dropTime * dropTime)
        predicted = predicted + Vector3.new(0, dropY, 0)
    end

    return predicted
end

-- ============================================================================
-- MELEE AURA TARGET FINDER (HAMMER)
-- ============================================================================
local function getBestMeleeTarget(origin)
    local bestDist = Config.MeleeRange
    local bestPos = nil

    for _, plr in ipairs(Players:GetPlayers()) do
        if not isFriendlyPlayer(plr) and not (Config.IgnoreAdminInvis and isAdminInvisible(plr)) then
            local char = plr.Character
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            local part = char and (char:FindFirstChild("Head") or char:FindFirstChild("HumanoidRootPart"))
            if hum and hum.Health > 0 and part then
                local d = (part.Position - origin).Magnitude
                if d < bestDist then
                    bestDist = d
                    bestPos = part.Position
                end
            end
        end
    end

    if not bestPos then
        for _, model in ipairs(CollectionService:GetTagged("BriskRuntimeSentinel")) do
            if model:IsA("Model") then
                local part = getSentinelTargetPart(model)
                if part then
                    local d = (part.Position - origin).Magnitude
                    if d < bestDist then
                        bestDist = d
                        bestPos = part.Position
                    end
                end
            end
        end
    end

    return bestPos
end

-- ============================================================================
-- SILENT AIM HOOK (GunFire & HammerMeleeRemote)
-- ============================================================================
local oldNamecall = nil
if hasHookMetamethod and hasGetNamecallMethod then
    local okHook, prev = pcall(function()
        return hookmetamethod(game, "__namecall", function(self, ...)
            if State.Unloaded then
                return oldNamecall(self, ...)
            end
            if hasCheckCaller and checkcaller() then
                return oldNamecall(self, ...)
            end
            local method = getnamecallmethod()
            if method == "FireServer" and typeof(self) == "Instance" and self.Parent == ReplicatedStorage then
                if self.Name == "GunFire" and Config.SilentAim then
                    local argc = select("#", ...)
                    local args = { ... }
                    local origin = args[2]
                    if typeof(origin) == "Vector3" then
                        local target = getBestAimTarget(Config.AimFOV)
                        State.CurrentSilentTarget = target
                        if target and target.Part then
                            local tool = getEquippedTool()
                            local aimPoint = computeBallisticAimPoint(origin, target, tool)
                            local delta = aimPoint - origin
                            if delta.Magnitude > 0.01 then
                                args[3] = delta.Unit
                                if target.DronePose then
                                    args[9] = target.DronePose
                                else
                                    args[9] = nil
                                end
                                return oldNamecall(self, table.unpack(args, 1, math.max(argc, 9)))
                            end
                        end
                    end
                elseif self.Name == "HammerMeleeRemote" and Config.MeleeAura then
                    local argc = select("#", ...)
                    local args = { ... }
                    local origin = args[2]
                    if typeof(origin) == "Vector3" then
                        local bestPos = getBestMeleeTarget(origin)
                        if bestPos then
                            local delta = bestPos - origin
                            if delta.Magnitude > 0.01 then
                                args[3] = delta.Unit
                                return oldNamecall(self, table.unpack(args, 1, math.max(argc, 3)))
                            end
                        end
                    end
                end
            end
            return oldNamecall(self, ...)
        end)
    end)
    if okHook then
        oldNamecall = prev
    end
end

-- ============================================================================
-- HITBOX EXPANDER
-- ============================================================================
local function restoreHitbox(part)
    local orig = State.OriginalHitboxes[part]
    if orig and part and part.Parent then
        part.Size = orig.Size
        part.Transparency = orig.Transparency
        part.CanCollide = orig.CanCollide
        part.Massless = orig.Massless
    end
    State.OriginalHitboxes[part] = nil
end

local function restoreAllHitboxes()
    local list = {}
    for part in pairs(State.OriginalHitboxes) do
        table.insert(list, part)
    end
    for _, part in ipairs(list) do
        restoreHitbox(part)
    end
end

local function updateHitboxes()
    if not Config.HitboxExpander then
        if next(State.OriginalHitboxes) ~= nil then
            restoreAllHitboxes()
        end
        return
    end

    local activeParts = {}
    for _, plr in ipairs(Players:GetPlayers()) do
        if isFriendlyPlayer(plr) or (Config.IgnoreAdminInvis and isAdminInvisible(plr)) then
            continue
        end
        local char = plr.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if char and hum and hum.Health > 0 then
            local part = char:FindFirstChild(Config.HitboxPart) or char:FindFirstChild("HumanoidRootPart")
            if part and part:IsA("BasePart") then
                activeParts[part] = true
                if not State.OriginalHitboxes[part] then
                    State.OriginalHitboxes[part] = {
                        Size = part.Size,
                        Transparency = part.Transparency,
                        CanCollide = part.CanCollide,
                        Massless = part.Massless,
                    }
                end
                local s = Config.HitboxSize
                part.Size = Vector3.new(s, s, s)
                part.Transparency = Config.HitboxTransparency
                part.CanCollide = false
                part.Massless = true
            end
        end
    end

    for part in pairs(State.OriginalHitboxes) do
        if not activeParts[part] or not part.Parent then
            restoreHitbox(part)
        end
    end
end

-- ============================================================================
-- MONOCHROME OVERLAY GUI (FOV CIRCLE + ESP LAYER)
-- ============================================================================
local GuiParent = getGuiParent()
local OverlayGui = Instance.new("ScreenGui")
OverlayGui.Name = "OcelHub_Overlay"
OverlayGui.IgnoreGuiInset = true
OverlayGui.ResetOnSpawn = false
OverlayGui.DisplayOrder = 999990
OverlayGui.Parent = GuiParent

local FovFrame = Instance.new("Frame")
FovFrame.Name = "FovCircle"
FovFrame.AnchorPoint = Vector2.new(0.5, 0.5)
FovFrame.Position = UDim2.fromScale(0.5, 0.5)
FovFrame.BackgroundTransparency = 1
FovFrame.Visible = false
FovFrame.Parent = OverlayGui

local FovCorner = Instance.new("UICorner")
FovCorner.CornerRadius = UDim.new(1, 0)
FovCorner.Parent = FovFrame

local FovStroke = Instance.new("UIStroke")
FovStroke.Color = Color3.fromRGB(255, 255, 255)
FovStroke.Thickness = 1.2
FovStroke.Transparency = 0.25
FovStroke.Parent = FovFrame

local EspFolder = Instance.new("Folder")
EspFolder.Name = "PlayerESP"
EspFolder.Parent = OverlayGui

local WorldFolder = Instance.new("Folder")
WorldFolder.Name = "WorldESP"
WorldFolder.Parent = OverlayGui

-- Pre-allocate 60 world ESP labels (zero allocations in RenderStepped)
for i = 1, 60 do
    local lbl = Instance.new("TextLabel")
    lbl.Name = "W_" .. i
    lbl.BackgroundTransparency = 1
    lbl.Size = UDim2.fromOffset(180, 18)
    lbl.AnchorPoint = Vector2.new(0.5, 0.5)
    lbl.Font = Enum.Font.Code
    lbl.TextSize = 11
    lbl.TextColor3 = Color3.fromRGB(245, 245, 245)
    lbl.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
    lbl.TextStrokeTransparency = 0.15
    lbl.Visible = false
    lbl.Parent = WorldFolder
    State.WorldPool[i] = lbl
end

local function createPlayerEspEntry(plr)
    local holder = Instance.new("Folder")
    holder.Name = "P_" .. plr.UserId
    holder.Parent = EspFolder

    local box = Instance.new("Frame")
    box.BackgroundTransparency = 1
    box.BorderSizePixel = 0
    box.Visible = false
    box.Parent = holder

    local boxStroke = Instance.new("UIStroke")
    boxStroke.Color = Color3.fromRGB(255, 255, 255)
    boxStroke.Thickness = 1.2
    boxStroke.Parent = box

    local hpBg = Instance.new("Frame")
    hpBg.BackgroundColor3 = Color3.fromRGB(15, 15, 15)
    hpBg.BorderSizePixel = 0
    hpBg.Visible = false
    hpBg.Parent = holder

    local hpFill = Instance.new("Frame")
    hpFill.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
    hpFill.BorderSizePixel = 0
    hpFill.AnchorPoint = Vector2.new(0, 1)
    hpFill.Position = UDim2.fromScale(0, 1)
    hpFill.Size = UDim2.fromScale(1, 1)
    hpFill.Parent = hpBg

    local nameLbl = Instance.new("TextLabel")
    nameLbl.BackgroundTransparency = 1
    nameLbl.AnchorPoint = Vector2.new(0.5, 1)
    nameLbl.Size = UDim2.fromOffset(200, 16)
    nameLbl.Font = Enum.Font.Code
    nameLbl.TextSize = 11
    nameLbl.TextColor3 = Color3.fromRGB(255, 255, 255)
    nameLbl.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
    nameLbl.TextStrokeTransparency = 0.1
    nameLbl.Visible = false
    nameLbl.Parent = holder

    local infoLbl = Instance.new("TextLabel")
    infoLbl.BackgroundTransparency = 1
    infoLbl.AnchorPoint = Vector2.new(0.5, 0)
    infoLbl.Size = UDim2.fromOffset(200, 16)
    infoLbl.Font = Enum.Font.Code
    infoLbl.TextSize = 10
    infoLbl.TextColor3 = Color3.fromRGB(205, 205, 212)
    infoLbl.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
    infoLbl.TextStrokeTransparency = 0.15
    infoLbl.Visible = false
    infoLbl.Parent = holder

    local tracer = Instance.new("Frame")
    tracer.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
    tracer.BackgroundTransparency = 0.3
    tracer.BorderSizePixel = 0
    tracer.AnchorPoint = Vector2.new(0.5, 0.5)
    tracer.Visible = false
    tracer.Parent = holder

    local entry = {
        Holder = holder,
        Box = box,
        HpBg = hpBg,
        HpFill = hpFill,
        NameLbl = nameLbl,
        InfoLbl = infoLbl,
        Tracer = tracer,
    }
    State.PlayerEsp[plr] = entry
    return entry
end

local function hidePlayerEspEntry(entry)
    entry.Box.Visible = false
    entry.HpBg.Visible = false
    entry.NameLbl.Visible = false
    entry.InfoLbl.Visible = false
    entry.Tracer.Visible = false
end

local function removeChams(plr)
    local h = State.ChamsMap[plr]
    if h then
        pcall(function() h:Destroy() end)
        State.ChamsMap[plr] = nil
    end
end

local function removePlayerEsp(plr)
    local entry = State.PlayerEsp[plr]
    if entry then
        pcall(function() entry.Holder:Destroy() end)
        State.PlayerEsp[plr] = nil
    end
    removeChams(plr)
end

for _, plr in ipairs(Players:GetPlayers()) do
    if plr ~= LocalPlayer then
        createPlayerEspEntry(plr)
    end
end
addConn(Players.PlayerAdded, function(plr)
    if plr ~= LocalPlayer then
        createPlayerEspEntry(plr)
    end
end)
addConn(Players.PlayerRemoving, removePlayerEsp)

-- ============================================================================
-- WORLD OBJECT TRACKER (EVENT-DRIVEN FROM DUMP TAGS & FOLDERS)
-- ============================================================================
local function getWorldPos(inst)
    if inst:IsA("BasePart") then
        return inst.Position
    elseif inst:IsA("Model") then
        local pp = inst.PrimaryPart or inst:FindFirstChildWhichIsA("BasePart")
        if pp then
            return pp.Position
        end
    end
    return nil
end

local function trackWorldItem(inst, category, label)
    if inst and inst.Parent then
        State.WorldTracked[inst] = { Category = category, Label = label }
    end
end

local function untrackWorldItem(inst)
    State.WorldTracked[inst] = nil
end

local function classifyTagged(inst, tag)
    if tag == "MonumentLootBox" then
        return "LootBox", "[CRATE] " .. (inst:GetAttribute("ContainerTitle") or inst:GetAttribute("DisplayName") or inst.Name)
    elseif tag == "InventoryPickup" then
        local itemId = inst:GetAttribute("PickupItemId") or inst:GetAttribute("ItemId") or inst.Name
        return "Dropped", "[DROP] " .. tostring(itemId)
    elseif tag == "InventoryContainer" then
        local title = inst:GetAttribute("ContainerTitle") or inst:GetAttribute("DisplayName") or inst.Name
        return "Container", "[BOX] " .. tostring(title)
    elseif tag == "BriskRuntimeSentinel" then
        return "Sentinel", "[SENTINEL]"
    elseif tag == "BriskHelicopter" then
        return "Heli", "[HELI]"
    end
    return nil, nil
end

for _, tag in ipairs({ "MonumentLootBox", "InventoryPickup", "InventoryContainer", "BriskRuntimeSentinel", "BriskHelicopter" }) do
    for _, inst in ipairs(CollectionService:GetTagged(tag)) do
        local cat, lbl = classifyTagged(inst, tag)
        if cat then trackWorldItem(inst, cat, lbl) end
    end
    addConn(CollectionService:GetInstanceAddedSignal(tag), function(inst)
        local cat, lbl = classifyTagged(inst, tag)
        if cat then trackWorldItem(inst, cat, lbl) end
    end)
    addConn(CollectionService:GetInstanceRemovedSignal(tag), untrackWorldItem)
end

local function registerHarvestable(inst)
    local n = inst.Name
    if n == "IronOre" then
        trackWorldItem(inst, "Ore", "[IRON]")
    elseif n == "NitrateOre" then
        trackWorldItem(inst, "Ore", "[NITRATE]")
    elseif n == "Stone" then
        trackWorldItem(inst, "Ore", "[STONE]")
    end
end

local harvestFolder = workspace:FindFirstChild("SpawnedHarvestables")
if harvestFolder then
    for _, ch in ipairs(harvestFolder:GetChildren()) do
        registerHarvestable(ch)
    end
    addConn(harvestFolder.ChildAdded, registerHarvestable)
    addConn(harvestFolder.ChildRemoved, untrackWorldItem)
end

-- ============================================================================
-- MOVEMENT (FLY / NOCLIP / INF JUMP / ANTI-AIM)
-- ============================================================================
local function restoreNoclip()
    for part, origCollide in pairs(State.OriginalCollision) do
        if part and part.Parent then
            part.CanCollide = origCollide
        end
    end
    table.clear(State.OriginalCollision)
end

local FlyBodyVel = nil
local FlyBodyGyro = nil
local function cleanupFly()
    if FlyBodyVel then pcall(function() FlyBodyVel:Destroy() end) FlyBodyVel = nil end
    if FlyBodyGyro then pcall(function() FlyBodyGyro:Destroy() end) FlyBodyGyro = nil end
    local char = LocalPlayer.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if hum then
        hum.PlatformStand = false
    end
end

addConn(UserInputService.JumpRequest, function()
    if State.Unloaded or not Config.InfJump then
        return
    end
    local char = LocalPlayer.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if hum and hum.Health > 0 then
        hum:ChangeState(Enum.HumanoidStateType.Jumping)
    end
end)

addConn(RunService.Stepped, function()
    if State.Unloaded then
        return
    end
    local char = LocalPlayer.Character
    if not char then
        return
    end
    if Config.Noclip then
        for _, d in ipairs(char:GetDescendants()) do
            if d:IsA("BasePart") then
                if State.OriginalCollision[d] == nil then
                    State.OriginalCollision[d] = d.CanCollide
                end
                d.CanCollide = false
            end
        end
    elseif next(State.OriginalCollision) ~= nil then
        restoreNoclip()
    end
end)

-- ============================================================================
-- FULLBRIGHT & LIGHTING
-- ============================================================================
local function applyFullbright(enabled)
    if enabled then
        if not State.OriginalLighting then
            State.OriginalLighting = {
                Brightness = Lighting.Brightness,
                ClockTime = Lighting.ClockTime,
                FogEnd = Lighting.FogEnd,
                GlobalShadows = Lighting.GlobalShadows,
                Ambient = Lighting.Ambient,
                OutdoorAmbient = Lighting.OutdoorAmbient,
            }
        end
        Lighting.Brightness = 2
        Lighting.ClockTime = 14
        Lighting.FogEnd = 100000
        Lighting.GlobalShadows = false
        Lighting.Ambient = Color3.fromRGB(190, 190, 190)
        Lighting.OutdoorAmbient = Color3.fromRGB(190, 190, 190)
    elseif State.OriginalLighting then
        for k, v in pairs(State.OriginalLighting) do
            Lighting[k] = v
        end
        State.OriginalLighting = nil
    end
end

-- Anti-AFK
addConn(LocalPlayer.Idled, function()
    if not State.Unloaded and Config.AntiAFK then
        pcall(function()
            VirtualUser:CaptureController()
            VirtualUser:ClickButton2(Vector2.new())
        end)
    end
end)

-- ============================================================================
-- MAIN RENDER & HEARTBEAT LOOPS
-- ============================================================================
addConn(RunService.RenderStepped, function(dt)
    if State.Unloaded then
        return
    end
    Camera = workspace.CurrentCamera
    if not Camera then
        return
    end

    -- FOV Circle
    if Config.ShowFOV and (Config.SilentAim or Config.CameraAimbot or Config.Triggerbot) then
        FovFrame.Size = UDim2.fromOffset(Config.AimFOV * 2, Config.AimFOV * 2)
        FovFrame.Visible = true
    else
        FovFrame.Visible = false
    end

    -- Custom Camera FOV
    if Config.CustomFOVEnabled then
        Camera.FieldOfView = Config.CustomFOV
    end

    -- Camera Aimbot
    if Config.CameraAimbot then
        local target = getBestAimTarget(Config.AimFOV)
        if target and target.Part then
            local aimPoint = computeBallisticAimPoint(Camera.CFrame.Position, target, getEquippedTool())
            local desiredCF = CFrame.lookAt(Camera.CFrame.Position, aimPoint)
            local alpha = math.clamp(1 / math.max(Config.AimSmooth, 1), 0.05, 1)
            Camera.CFrame = Camera.CFrame:Lerp(desiredCF, alpha)
        end
    end

    -- Triggerbot (auto-activate equipped gun if target inside small center cone)
    if Config.Triggerbot then
        local tool = getEquippedTool()
        if tool and tool:FindFirstChild("ClientGun") then
            local target = getBestAimTarget(28)
            if target and (os.clock() - State.LastTriggerShot) > 0.08 then
                State.LastTriggerShot = os.clock()
                pcall(function() tool:Activate() end)
            end
        end
    end

    -- Auto-Swing Melee
    if Config.AutoSwingMelee then
        local tool = getEquippedTool()
        if tool and tool:FindFirstChild("HammerClient") then
            local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            if hrp and getBestMeleeTarget(hrp.Position) and (os.clock() - State.LastMeleeSwing) > 0.28 then
                State.LastMeleeSwing = os.clock()
                pcall(function() tool:Activate() end)
            end
        end
    end

    -- Player ESP + Chams
    local vp = Camera.ViewportSize
    local camPos = Camera.CFrame.Position
    for plr, entry in pairs(State.PlayerEsp) do
        local char = plr.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        local head = char and char:FindFirstChild("Head")

        local friendly = Config.EspTeamCheck and isFriendlyPlayer(plr)
        local shouldShow = Config.EspEnabled and char and hum and hrp and hum.Health > 0 and not friendly

        if shouldShow then
            local dist = (hrp.Position - camPos).Magnitude
            if dist <= Config.EspMaxDist then
                -- Chams
                if Config.EspChams then
                    local hl = State.ChamsMap[plr]
                    if not hl or hl.Parent ~= char then
                        removeChams(plr)
                        hl = Instance.new("Highlight")
                        hl.Name = "OcelChams"
                        hl.FillColor = Color3.fromRGB(255, 255, 255)
                        hl.OutlineColor = Color3.fromRGB(255, 255, 255)
                        hl.FillTransparency = 0.72
                        hl.OutlineTransparency = 0
                        hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
                        hl.Adornee = char
                        hl.Parent = char
                        State.ChamsMap[plr] = hl
                    end
                else
                    removeChams(plr)
                end

                local topWorld = (head and head.Position or hrp.Position) + Vector3.new(0, 1.1, 0)
                local botWorld = hrp.Position - Vector3.new(0, 3.0, 0)
                local topSP, topVis = Camera:WorldToViewportPoint(topWorld)
                local botSP, botVis = Camera:WorldToViewportPoint(botWorld)

                if (topVis or botVis) and topSP.Z > 0 and botSP.Z > 0 then
                    local boxH = math.max(12, math.abs(botSP.Y - topSP.Y))
                    local boxW = math.max(8, boxH * 0.56)
                    local centerX = topSP.X
                    local topY = math.min(topSP.Y, botSP.Y)

                    if Config.EspBoxes then
                        entry.Box.Position = UDim2.fromOffset(centerX - boxW * 0.5, topY)
                        entry.Box.Size = UDim2.fromOffset(boxW, boxH)
                        entry.Box.Visible = true
                    else
                        entry.Box.Visible = false
                    end

                    if Config.EspHealth then
                        local pct = math.clamp(hum.Health / math.max(hum.MaxHealth, 1), 0, 1)
                        entry.HpBg.Position = UDim2.fromOffset(centerX - boxW * 0.5 - 5, topY)
                        entry.HpBg.Size = UDim2.fromOffset(3, boxH)
                        entry.HpFill.Size = UDim2.fromScale(1, pct)
                        entry.HpBg.Visible = true
                    else
                        entry.HpBg.Visible = false
                    end

                    if Config.EspNames or Config.EspWeapon then
                        local parts = {}
                        if Config.EspNames then
                            local tag = isAdminInvisible(plr) and "[INVIS] " or ""
                            table.insert(parts, tag .. plr.Name)
                        end
                        if Config.EspWeapon then
                            local held = char:FindFirstChildOfClass("Tool")
                            if held then
                                table.insert(parts, "[" .. held.Name .. "]")
                            end
                        end
                        entry.NameLbl.Text = table.concat(parts, " ")
                        entry.NameLbl.Position = UDim2.fromOffset(centerX, topY - 2)
                        entry.NameLbl.Visible = true
                    else
                        entry.NameLbl.Visible = false
                    end

                    if Config.EspDistance then
                        entry.InfoLbl.Text = string.format("%dm | %d HP", math.floor(dist), math.floor(hum.Health))
                        entry.InfoLbl.Position = UDim2.fromOffset(centerX, topY + boxH + 2)
                        entry.InfoLbl.Visible = true
                    else
                        entry.InfoLbl.Visible = false
                    end

                    if Config.EspTracers then
                        local p1 = Vector2.new(vp.X * 0.5, vp.Y)
                        local p2 = Vector2.new(centerX, topY + boxH)
                        local delta = p2 - p1
                        local len = delta.Magnitude
                        entry.Tracer.Position = UDim2.fromOffset((p1.X + p2.X) * 0.5, (p1.Y + p2.Y) * 0.5)
                        entry.Tracer.Size = UDim2.fromOffset(len, 1)
                        entry.Tracer.Rotation = math.deg(math.atan2(delta.Y, delta.X))
                        entry.Tracer.Visible = true
                    else
                        entry.Tracer.Visible = false
                    end
                else
                    hidePlayerEspEntry(entry)
                end
            else
                hidePlayerEspEntry(entry)
                removeChams(plr)
            end
        else
            hidePlayerEspEntry(entry)
            removeChams(plr)
        end
    end

    -- World ESP (Pooled)
    local anyWorld = Config.WorldLootBoxes or Config.WorldDroppedItems or Config.WorldContainers
        or Config.WorldOres or Config.WorldSentinels or Config.WorldHelicopters
    local poolIdx = 0
    if anyWorld then
        for inst, meta in pairs(State.WorldTracked) do
            if not inst.Parent then
                State.WorldTracked[inst] = nil
                continue
            end
            local cat = meta.Category
            local allowed = (cat == "LootBox" and Config.WorldLootBoxes)
                or (cat == "Dropped" and Config.WorldDroppedItems)
                or (cat == "Container" and Config.WorldContainers)
                or (cat == "Ore" and Config.WorldOres)
                or (cat == "Sentinel" and Config.WorldSentinels and inst:GetAttribute("SentinelDead") ~= true)
                or (cat == "Heli" and Config.WorldHelicopters)
            if allowed then
                local pos = getWorldPos(inst)
                if pos then
                    local dist = (pos - camPos).Magnitude
                    if dist <= Config.WorldMaxDist then
                        local sp, onScreen = Camera:WorldToViewportPoint(pos)
                        if onScreen and sp.Z > 0 then
                            poolIdx = poolIdx + 1
                            if poolIdx > #State.WorldPool then
                                break
                            end
                            local lbl = State.WorldPool[poolIdx]
                            lbl.Text = string.format("%s [%dm]", meta.Label, math.floor(dist))
                            lbl.Position = UDim2.fromOffset(sp.X, sp.Y)
                            lbl.Visible = true
                        end
                    end
                end
            end
        end
    end
    for i = poolIdx + 1, #State.WorldPool do
        State.WorldPool[i].Visible = false
    end
end)

addConn(RunService.Heartbeat, function(dt)
    if State.Unloaded then
        return
    end
    -- Apply weapon mods to currently held tool
    local tool = getEquippedTool()
    if tool then
        applyWeaponModsToTool(tool)
    end

    -- Hitbox expander
    updateHitboxes()

    local char = LocalPlayer.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    if not (char and hum and hrp and hum.Health > 0) then
        cleanupFly()
        return
    end

    -- Speed Hack
    if Config.SpeedEnabled then
        if Config.SpeedMode == "WalkSpeed" then
            hum.WalkSpeed = Config.SpeedValue
        elseif Config.SpeedMode == "CFrame" and hum.MoveDirection.Magnitude > 0.05 then
            local extra = math.max(0, Config.SpeedValue - hum.WalkSpeed)
            hrp.CFrame = hrp.CFrame + (hum.MoveDirection.Unit * extra * dt)
        end
    end

    -- Mobile-Friendly Fly (steers with thumbstick MoveDirection relative to Camera)
    if Config.FlyEnabled then
        if not FlyBodyVel or FlyBodyVel.Parent ~= hrp then
            cleanupFly()
            FlyBodyVel = Instance.new("BodyVelocity")
            FlyBodyVel.MaxForce = Vector3.new(9e4, 9e4, 9e4)
            FlyBodyVel.Velocity = Vector3.zero
            FlyBodyVel.Parent = hrp

            FlyBodyGyro = Instance.new("BodyGyro")
            FlyBodyGyro.MaxTorque = Vector3.new(9e4, 9e4, 9e4)
            FlyBodyGyro.P = 9e4
            FlyBodyGyro.CFrame = hrp.CFrame
            FlyBodyGyro.Parent = hrp
        end
        hum.PlatformStand = true
        Camera = workspace.CurrentCamera
        if Camera then
            FlyBodyGyro.CFrame = Camera.CFrame
            local moveDir = hum.MoveDirection
            if moveDir.Magnitude > 0.05 then
                -- Project MoveDirection onto camera horizontal plane to get forward/strafe weights
                local flatLook = Vector3.new(Camera.CFrame.LookVector.X, 0, Camera.CFrame.LookVector.Z)
                local flatRight = Vector3.new(Camera.CFrame.RightVector.X, 0, Camera.CFrame.RightVector.Z)
                local fwdDot = flatLook.Magnitude > 0.01 and moveDir:Dot(flatLook.Unit) or 0
                local rightDot = flatRight.Magnitude > 0.01 and moveDir:Dot(flatRight.Unit) or 0
                local flyVec = (Camera.CFrame.LookVector * fwdDot) + (Camera.CFrame.RightVector * rightDot)
                if flyVec.Magnitude > 0.01 then
                    FlyBodyVel.Velocity = flyVec.Unit * Config.FlySpeed
                else
                    FlyBodyVel.Velocity = Vector3.zero
                end
            else
                FlyBodyVel.Velocity = Vector3.zero
            end
        end
    elseif FlyBodyVel then
        cleanupFly()
    end

    -- Anti-Aim Spin (HvH)
    if Config.AntiAimSpin and not Config.FlyEnabled then
        hum.AutoRotate = false
        State.SpinAngle = (State.SpinAngle + Config.AntiAimSpeed * dt * 10) % 360
        hrp.CFrame = CFrame.new(hrp.Position) * CFrame.Angles(0, math.rad(State.SpinAngle), 0)
    elseif not hum.AutoRotate then
        hum.AutoRotate = true
    end

    -- Soft Fall Velocity Clamp
    if Config.FallClamp then
        local v = hrp.AssemblyLinearVelocity
        if v.Y < -55 then
            hrp.AssemblyLinearVelocity = Vector3.new(v.X, -55, v.Z)
        end
    end
end)

-- ============================================================================
-- MONOCHROME MOBILE UI (OCEL-HUB)
-- ============================================================================
local MONO = {
    Bg = Color3.fromRGB(10, 10, 12),
    Panel = Color3.fromRGB(16, 16, 20),
    Card = Color3.fromRGB(24, 24, 29),
    CardHover = Color3.fromRGB(34, 34, 40),
    Border = Color3.fromRGB(54, 54, 62),
    White = Color3.fromRGB(255, 255, 255),
    Text = Color3.fromRGB(242, 242, 246),
    Muted = Color3.fromRGB(145, 145, 155),
    DarkText = Color3.fromRGB(10, 10, 12),
}

local MenuGui = Instance.new("ScreenGui")
MenuGui.Name = "OcelHub_Menu"
MenuGui.IgnoreGuiInset = true
MenuGui.ResetOnSpawn = false
MenuGui.DisplayOrder = 999999
MenuGui.Parent = GuiParent

local UiScale = Instance.new("UIScale")
UiScale.Parent = MenuGui

local function updateUiScale()
    Camera = workspace.CurrentCamera
    if not Camera then return end
    local vp = Camera.ViewportSize
    local s = math.min(vp.X / 520, vp.Y / 360)
    UiScale.Scale = math.clamp(s, 0.72, 1.15)
end
updateUiScale()
if Camera then
    addConn(Camera:GetPropertyChangedSignal("ViewportSize"), updateUiScale)
end

local function makeCorner(parent, r)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, r or 6)
    c.Parent = parent
    return c
end

local function makeStroke(parent, color, thickness)
    local s = Instance.new("UIStroke")
    s.Color = color or MONO.Border
    s.Thickness = thickness or 1
    s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    s.Parent = parent
    return s
end

local function makeDraggable(dragHandle, targetFrame, onTapOnly)
    local activeInput = nil
    local dragStart = nil
    local startPos = nil
    local moved = false

    addConn(dragHandle.InputBegan, function(input)
        if not activeInput and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
            activeInput = input
            moved = false
            dragStart = input.Position
            startPos = targetFrame.Position
        end
    end)

    addConn(UserInputService.InputChanged, function(input)
        if not activeInput then return end
        local isTouch = input.UserInputType == Enum.UserInputType.Touch
        local isMouse = input.UserInputType == Enum.UserInputType.MouseMovement and activeInput.UserInputType == Enum.UserInputType.MouseButton1
        if (isTouch and input == activeInput) or isMouse then
            local delta = input.Position - dragStart
            if delta.Magnitude > 8 then
                moved = true
            end
            local sc = UiScale.Scale
            targetFrame.Position = UDim2.new(
                startPos.X.Scale,
                startPos.X.Offset + delta.X / sc,
                startPos.Y.Scale,
                startPos.Y.Offset + delta.Y / sc
            )
        end
    end)

    addConn(UserInputService.InputEnded, function(input)
        if activeInput and (input == activeInput or (activeInput.UserInputType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseButton1)) then
            activeInput = nil
            if not moved and onTapOnly then
                onTapOnly()
            end
        end
    end)
end

-- Main Window
local MainFrame = Instance.new("Frame")
MainFrame.Name = "MainWindow"
MainFrame.Size = UDim2.fromOffset(470, 315)
MainFrame.Position = UDim2.new(0.5, -235, 0.5, -157)
MainFrame.BackgroundColor3 = MONO.Bg
MainFrame.BorderSizePixel = 0
MainFrame.Parent = MenuGui
makeCorner(MainFrame, 8)
makeStroke(MainFrame, MONO.Border, 1.2)

-- Top Header
local Header = Instance.new("Frame")
Header.Size = UDim2.new(1, 0, 0, 36)
Header.BackgroundColor3 = MONO.Panel
Header.BorderSizePixel = 0
Header.Parent = MainFrame
makeCorner(Header, 8)

local HeaderFix = Instance.new("Frame")
HeaderFix.Size = UDim2.new(1, 0, 0, 8)
HeaderFix.Position = UDim2.new(0, 0, 1, -8)
HeaderFix.BackgroundColor3 = MONO.Panel
HeaderFix.BorderSizePixel = 0
HeaderFix.Parent = Header

local TitleLbl = Instance.new("TextLabel")
TitleLbl.BackgroundTransparency = 1
TitleLbl.Position = UDim2.fromOffset(12, 0)
TitleLbl.Size = UDim2.new(0.6, 0, 1, 0)
TitleLbl.Font = Enum.Font.GothamBold
TitleLbl.TextSize = 14
TitleLbl.TextColor3 = MONO.White
TitleLbl.TextXAlignment = Enum.TextXAlignment.Left
TitleLbl.Text = "OCEL-HUB | MONOCHROME"
TitleLbl.Parent = Header

local SubTag = Instance.new("TextLabel")
SubTag.BackgroundTransparency = 1
SubTag.Position = UDim2.new(0.55, 0, 0, 0)
SubTag.Size = UDim2.new(0.32, 0, 1, 0)
SubTag.Font = Enum.Font.Code
SubTag.TextSize = 11
SubTag.TextColor3 = MONO.Muted
SubTag.TextXAlignment = Enum.TextXAlignment.Right
SubTag.Text = hasHookMetamethod and "DELTA HOOK OK" or "NO HOOK API"
SubTag.Parent = Header

local HideBtn = Instance.new("TextButton")
HideBtn.Size = UDim2.fromOffset(26, 24)
HideBtn.Position = UDim2.new(1, -32, 0.5, -12)
HideBtn.BackgroundColor3 = MONO.Card
HideBtn.Font = Enum.Font.GothamBold
HideBtn.TextSize = 12
HideBtn.TextColor3 = MONO.White
HideBtn.Text = "—"
HideBtn.Parent = Header
makeCorner(HideBtn, 5)
makeStroke(HideBtn, MONO.Border, 1)

makeDraggable(Header, MainFrame, nil)

-- Floating OCEL Pill (toggle menu)
local TogglePill = Instance.new("TextButton")
TogglePill.Name = "OcelTogglePill"
TogglePill.Size = UDim2.fromOffset(66, 30)
TogglePill.Position = UDim2.fromOffset(14, 54)
TogglePill.BackgroundColor3 = MONO.Bg
TogglePill.Font = Enum.Font.GothamBold
TogglePill.TextSize = 12
TogglePill.TextColor3 = MONO.White
TogglePill.Text = "OCEL"
TogglePill.AutoButtonColor = false
TogglePill.Parent = MenuGui
makeCorner(TogglePill, 15)
makeStroke(TogglePill, MONO.White, 1.3)

local function setMenuOpen(open)
    State.MenuOpen = open
    MainFrame.Visible = open
end

makeDraggable(TogglePill, TogglePill, function()
    setMenuOpen(not State.MenuOpen)
end)
addConn(HideBtn.MouseButton1Click, function()
    setMenuOpen(false)
end)

-- Mobile Quick-Action Strip
local QuickBar = Instance.new("Frame")
QuickBar.Name = "QuickBar"
QuickBar.Size = UDim2.fromOffset(252, 28)
QuickBar.Position = UDim2.new(0.5, -126, 0, 12)
QuickBar.BackgroundColor3 = MONO.Bg
QuickBar.BackgroundTransparency = 0.15
QuickBar.Parent = MenuGui
makeCorner(QuickBar, 14)
makeStroke(QuickBar, MONO.Border, 1)

local qbLayout = Instance.new("UIListLayout")
qbLayout.FillDirection = Enum.FillDirection.Horizontal
qbLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
qbLayout.VerticalAlignment = Enum.VerticalAlignment.Center
qbLayout.Padding = UDim.new(0, 4)
qbLayout.Parent = QuickBar

local QuickDrag = Instance.new("TextLabel")
QuickDrag.Size = UDim2.fromOffset(18, 22)
QuickDrag.BackgroundTransparency = 1
QuickDrag.Font = Enum.Font.Code
QuickDrag.TextSize = 11
QuickDrag.TextColor3 = MONO.Muted
QuickDrag.Text = "::"
QuickDrag.Active = true
QuickDrag.Parent = QuickBar
makeDraggable(QuickDrag, QuickBar, nil)

local QuickRefreshers = {}
local function makeQuickBtn(label, configKey)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.fromOffset(52, 22)
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 10
    btn.Text = label
    btn.AutoButtonColor = false
    btn.Parent = QuickBar
    makeCorner(btn, 10)
    local st = makeStroke(btn, MONO.Border, 1)

    local function sync()
        local on = Config[configKey] == true
        btn.BackgroundColor3 = on and MONO.White or MONO.Card
        btn.TextColor3 = on and MONO.DarkText or MONO.Muted
        st.Color = on and MONO.White or MONO.Border
    end
    sync()
    table.insert(QuickRefreshers, sync)

    addConn(btn.MouseButton1Click, function()
        Config[configKey] = not Config[configKey]
        for _, fn in ipairs(QuickRefreshers) do fn() end
    end)
end
makeQuickBtn("SILENT", "SilentAim")
makeQuickBtn("AIM", "CameraAimbot")
makeQuickBtn("SPEED", "SpeedEnabled")
makeQuickBtn("FLY", "FlyEnabled")

-- Left Sidebar Tabs
local Sidebar = Instance.new("Frame")
Sidebar.Position = UDim2.fromOffset(8, 44)
Sidebar.Size = UDim2.new(0, 102, 1, -52)
Sidebar.BackgroundColor3 = MONO.Panel
Sidebar.BorderSizePixel = 0
Sidebar.Parent = MainFrame
makeCorner(Sidebar, 6)
makeStroke(Sidebar, MONO.Border, 1)

local SideLayout = Instance.new("UIListLayout")
SideLayout.Padding = UDim.new(0, 5)
SideLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
SideLayout.Parent = Sidebar

local SidePad = Instance.new("UIPadding")
SidePad.PaddingTop = UDim.new(0, 8)
SidePad.PaddingLeft = UDim.new(0, 6)
SidePad.PaddingRight = UDim.new(0, 6)
SidePad.Parent = Sidebar

-- Right Content Area
local ContentHost = Instance.new("Frame")
ContentHost.Position = UDim2.fromOffset(118, 44)
ContentHost.Size = UDim2.new(1, -126, 1, -52)
ContentHost.BackgroundColor3 = MONO.Panel
ContentHost.BorderSizePixel = 0
ContentHost.Parent = MainFrame
makeCorner(ContentHost, 6)
makeStroke(ContentHost, MONO.Border, 1)

local TabPages = {}
local TabButtons = {}

local function selectTab(name)
    State.ActiveTab = name
    for tName, page in pairs(TabPages) do
        page.Visible = (tName == name)
    end
    for tName, info in pairs(TabButtons) do
        local active = (tName == name)
        info.Btn.BackgroundColor3 = active and MONO.White or MONO.Card
        info.Btn.TextColor3 = active and MONO.DarkText or MONO.Muted
        info.Stroke.Color = active and MONO.White or MONO.Border
    end
end

local function createTab(name)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, 0, 0, 32)
    btn.BackgroundColor3 = MONO.Card
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 11
    btn.Text = name
    btn.AutoButtonColor = false
    btn.Parent = Sidebar
    makeCorner(btn, 5)
    local st = makeStroke(btn, MONO.Border, 1)

    local page = Instance.new("ScrollingFrame")
    page.Size = UDim2.fromScale(1, 1)
    page.BackgroundTransparency = 1
    page.BorderSizePixel = 0
    page.ScrollBarThickness = 3
    page.ScrollBarImageColor3 = MONO.White
    page.AutomaticCanvasSize = Enum.AutomaticSize.Y
    page.CanvasSize = UDim2.fromOffset(0, 0)
    page.Visible = false
    page.Parent = ContentHost

    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0, 6)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Parent = page

    local pad = Instance.new("UIPadding")
    pad.PaddingTop = UDim.new(0, 8)
    pad.PaddingBottom = UDim.new(0, 10)
    pad.PaddingLeft = UDim.new(0, 8)
    pad.PaddingRight = UDim.new(0, 10)
    pad.Parent = page

    TabPages[name] = page
    TabButtons[name] = { Btn = btn, Stroke = st }

    addConn(btn.MouseButton1Click, function()
        selectTab(name)
    end)

    return page
end

-- ============================================================================
-- UI WIDGET BUILDERS
-- ============================================================================
local function addSection(page, title)
    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, 0, 0, 18)
    lbl.BackgroundTransparency = 1
    lbl.Font = Enum.Font.Code
    lbl.TextSize = 11
    lbl.TextColor3 = MONO.Muted
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.Text = "// " .. string.upper(title)
    lbl.Parent = page
end

local function addToggle(page, label, configKey, onChanged)
    local row = Instance.new("TextButton")
    row.Size = UDim2.new(1, 0, 0, 34)
    row.BackgroundColor3 = MONO.Card
    row.AutoButtonColor = false
    row.Text = ""
    row.Parent = page
    makeCorner(row, 5)
    local rowStroke = makeStroke(row, MONO.Border, 1)

    local lbl = Instance.new("TextLabel")
    lbl.BackgroundTransparency = 1
    lbl.Position = UDim2.fromOffset(10, 0)
    lbl.Size = UDim2.new(1, -64, 1, 0)
    lbl.Font = Enum.Font.GothamMedium
    lbl.TextSize = 12
    lbl.TextColor3 = MONO.Text
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.Text = label
    lbl.Parent = row

    local pill = Instance.new("Frame")
    pill.Size = UDim2.fromOffset(38, 18)
    pill.Position = UDim2.new(1, -48, 0.5, -9)
    pill.BorderSizePixel = 0
    pill.Parent = row
    makeCorner(pill, 9)
    local pillStroke = makeStroke(pill, MONO.Border, 1)

    local knob = Instance.new("Frame")
    knob.Size = UDim2.fromOffset(14, 14)
    knob.BorderSizePixel = 0
    knob.Parent = pill
    makeCorner(knob, 7)

    local function sync()
        local on = Config[configKey] == true
        pill.BackgroundColor3 = on and MONO.White or MONO.Bg
        pillStroke.Color = on and MONO.White or MONO.Border
        knob.BackgroundColor3 = on and MONO.DarkText or MONO.Muted
        knob.Position = on and UDim2.fromOffset(22, 2) or UDim2.fromOffset(2, 2)
        rowStroke.Color = on and MONO.White or MONO.Border
    end
    sync()
    table.insert(QuickRefreshers, sync)

    addConn(row.MouseButton1Click, function()
        Config[configKey] = not Config[configKey]
        for _, fn in ipairs(QuickRefreshers) do fn() end
        if onChanged then
            onChanged(Config[configKey])
        end
    end)
end

local function addSlider(page, label, configKey, minVal, maxVal, step)
    local card = Instance.new("Frame")
    card.Size = UDim2.new(1, 0, 0, 48)
    card.BackgroundColor3 = MONO.Card
    card.Parent = page
    makeCorner(card, 5)
    makeStroke(card, MONO.Border, 1)

    local lbl = Instance.new("TextLabel")
    lbl.BackgroundTransparency = 1
    lbl.Position = UDim2.fromOffset(10, 4)
    lbl.Size = UDim2.new(0.65, 0, 0, 18)
    lbl.Font = Enum.Font.GothamMedium
    lbl.TextSize = 12
    lbl.TextColor3 = MONO.Text
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.Text = label
    lbl.Parent = card

    local valLbl = Instance.new("TextLabel")
    valLbl.BackgroundTransparency = 1
    valLbl.Position = UDim2.new(0.65, 0, 0, 4)
    valLbl.Size = UDim2.new(0.35, -10, 0, 18)
    valLbl.Font = Enum.Font.Code
    valLbl.TextSize = 11
    valLbl.TextColor3 = MONO.White
    valLbl.TextXAlignment = Enum.TextXAlignment.Right
    valLbl.Parent = card

    local bar = Instance.new("Frame")
    bar.Position = UDim2.new(0, 10, 0, 30)
    bar.Size = UDim2.new(1, -20, 0, 8)
    bar.BackgroundColor3 = MONO.Bg
    bar.BorderSizePixel = 0
    bar.Parent = card
    makeCorner(bar, 4)
    makeStroke(bar, MONO.Border, 1)

    local fill = Instance.new("Frame")
    fill.BackgroundColor3 = MONO.White
    fill.BorderSizePixel = 0
    fill.Parent = bar
    makeCorner(fill, 4)

    local function setFromValue(v)
        local rounded = math.floor((v / step) + 0.5) * step
        rounded = math.clamp(rounded, minVal, maxVal)
        Config[configKey] = rounded
        local pct = (rounded - minVal) / math.max(maxVal - minVal, 0.0001)
        fill.Size = UDim2.fromScale(pct, 1)
        if step < 1 then
            valLbl.Text = string.format("%.2f", rounded)
        else
            valLbl.Text = tostring(rounded)
        end
    end
    setFromValue(Config[configKey])

    local activeInput = nil
    local function updateFromInput(posX)
        local absPos = bar.AbsolutePosition.X
        local absSize = math.max(bar.AbsoluteSize.X, 1)
        local alpha = math.clamp((posX - absPos) / absSize, 0, 1)
        setFromValue(minVal + (maxVal - minVal) * alpha)
    end

    addConn(bar.InputBegan, function(input)
        if not activeInput and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
            activeInput = input
            page.ScrollingEnabled = false
            updateFromInput(input.Position.X)
        end
    end)
    addConn(UserInputService.InputChanged, function(input)
        if not activeInput then return end
        local isTouch = input.UserInputType == Enum.UserInputType.Touch
        local isMouse = input.UserInputType == Enum.UserInputType.MouseMovement and activeInput.UserInputType == Enum.UserInputType.MouseButton1
        if (isTouch and input == activeInput) or isMouse then
            updateFromInput(input.Position.X)
        end
    end)
    addConn(UserInputService.InputEnded, function(input)
        if activeInput and (input == activeInput or (activeInput.UserInputType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseButton1)) then
            activeInput = nil
            page.ScrollingEnabled = true
        end
    end)
end

local function addSelector(page, label, configKey, options)
    local row = Instance.new("TextButton")
    row.Size = UDim2.new(1, 0, 0, 34)
    row.BackgroundColor3 = MONO.Card
    row.AutoButtonColor = false
    row.Text = ""
    row.Parent = page
    makeCorner(row, 5)
    makeStroke(row, MONO.Border, 1)

    local lbl = Instance.new("TextLabel")
    lbl.BackgroundTransparency = 1
    lbl.Position = UDim2.fromOffset(10, 0)
    lbl.Size = UDim2.new(0.55, 0, 1, 0)
    lbl.Font = Enum.Font.GothamMedium
    lbl.TextSize = 12
    lbl.TextColor3 = MONO.Text
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.Text = label
    lbl.Parent = row

    local val = Instance.new("TextLabel")
    val.BackgroundTransparency = 1
    val.Position = UDim2.new(0.55, 0, 0, 0)
    val.Size = UDim2.new(0.45, -10, 1, 0)
    val.Font = Enum.Font.Code
    val.TextSize = 11
    val.TextColor3 = MONO.White
    val.TextXAlignment = Enum.TextXAlignment.Right
    val.Text = "< " .. tostring(Config[configKey]) .. " >"
    val.Parent = row

    addConn(row.MouseButton1Click, function()
        local cur = Config[configKey]
        local idx = 1
        for i, opt in ipairs(options) do
            if opt == cur then
                idx = i
                break
            end
        end
        local nextOpt = options[(idx % #options) + 1]
        Config[configKey] = nextOpt
        val.Text = "< " .. tostring(nextOpt) .. " >"
    end)
end

local function addActionButton(page, label, callback)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, 0, 0, 34)
    btn.BackgroundColor3 = MONO.CardHover
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 12
    btn.TextColor3 = MONO.White
    btn.Text = label
    btn.Parent = page
    makeCorner(btn, 5)
    makeStroke(btn, MONO.White, 1)

    addConn(btn.MouseButton1Click, callback)
end

-- ============================================================================
-- POPULATE TABS
-- ============================================================================
local tabCombat = createTab("COMBAT")
local tabWeapon = createTab("WEAPON")
local tabEsp = createTab("ESP")
local tabWorld = createTab("WORLD")
local tabMove = createTab("MOVE")
local tabMisc = createTab("MISC")

-- COMBAT
addSection(tabCombat, "Aim & Rage")
addToggle(tabCombat, "Silent Aim (GunFire Hook)", "SilentAim")
addToggle(tabCombat, "Camera Aimbot (Touch/ADS)", "CameraAimbot")
addToggle(tabCombat, "Melee Aura (Hammer Hook)", "MeleeAura")
addToggle(tabCombat, "Auto-Swing Melee", "AutoSwingMelee")
addToggle(tabCombat, "Triggerbot", "Triggerbot")
addSection(tabCombat, "Hitbox Expander")
addToggle(tabCombat, "Expand Enemy Hitbox", "HitboxExpander", function(on)
    if not on then restoreAllHitboxes() end
end)
addSelector(tabCombat, "Hitbox Part", "HitboxPart", { "Head", "HumanoidRootPart" })
addSlider(tabCombat, "Hitbox Size", "HitboxSize", 2, 18, 1)
addSlider(tabCombat, "Hitbox Transparency", "HitboxTransparency", 0, 1, 0.05)
addSection(tabCombat, "Targeting & Ballistics")
addSelector(tabCombat, "Target Type", "TargetMode", { "Players", "Sentinels", "Both" })
addSelector(tabCombat, "Aim Bone", "AimPart", { "Head", "HumanoidRootPart", "Closest" })
addSlider(tabCombat, "FOV Radius (px)", "AimFOV", 30, 500, 5)
addToggle(tabCombat, "Show FOV Circle", "ShowFOV")
addSlider(tabCombat, "Camera Smooth", "AimSmooth", 1, 20, 1)
addToggle(tabCombat, "Wall Check (IgnoreBullets)", "WallCheck")
addToggle(tabCombat, "Team / Clan Check", "TeamCheck")
addToggle(tabCombat, "Ignore Admin Invisible", "IgnoreAdminInvis")
addToggle(tabCombat, "Velocity Prediction", "BulletPrediction")
addToggle(tabCombat, "Bullet Drop Compensation", "BulletDropComp")
addSlider(tabCombat, "Melee Aura Range", "MeleeRange", 6, 30, 1)

-- WEAPON
addSection(tabWeapon, "Settings Module Mods")
addToggle(tabWeapon, "No Recoil", "NoRecoil", syncAllCachedWeapons)
addToggle(tabWeapon, "No Spread (Client)", "NoSpread", syncAllCachedWeapons)
addToggle(tabWeapon, "Instant ADS", "InstantADS", syncAllCachedWeapons)
addToggle(tabWeapon, "Unlock Full Auto", "ForceAuto", syncAllCachedWeapons)
addToggle(tabWeapon, "Rapid Fire (RPM Mult)", "RapidFire", syncAllCachedWeapons)
addSlider(tabWeapon, "FireRate Multiplier", "FireRateMult", 1, 2.5, 0.05)
addToggle(tabWeapon, "Fast Reload (Client)", "FastReload", syncAllCachedWeapons)
addToggle(tabWeapon, "Disable Local Bullet Drop", "NoBulletDropLocal", syncAllCachedWeapons)

-- PLAYER ESP
addSection(tabEsp, "Player Visuals")
addToggle(tabEsp, "Enable Player ESP", "EspEnabled")
addToggle(tabEsp, "2D Box", "EspBoxes")
addToggle(tabEsp, "Health Bar", "EspHealth")
addToggle(tabEsp, "Name & Admin Tag", "EspNames")
addToggle(tabEsp, "Equipped Weapon", "EspWeapon")
addToggle(tabEsp, "Distance & HP Text", "EspDistance")
addToggle(tabEsp, "Tracers", "EspTracers")
addToggle(tabEsp, "Chams (Highlight)", "EspChams")
addToggle(tabEsp, "Hide Teammates / Clan", "EspTeamCheck")
addSlider(tabEsp, "Max Distance", "EspMaxDist", 100, 2500, 50)

-- WORLD ESP
addSection(tabWorld, "Loot & Entities")
addToggle(tabWorld, "Monument Loot Boxes", "WorldLootBoxes")
addToggle(tabWorld, "Dropped Items (Pickups)", "WorldDroppedItems")
addToggle(tabWorld, "Containers & Loot Bags", "WorldContainers")
addToggle(tabWorld, "Ores (Iron / Nitrate / Stone)", "WorldOres")
addToggle(tabWorld, "Sentinels (Troops / Drones)", "WorldSentinels")
addToggle(tabWorld, "Helicopters", "WorldHelicopters")
addSlider(tabWorld, "World ESP Range", "WorldMaxDist", 100, 1500, 25)

-- MOVEMENT
addSection(tabMove, "Speed & Mobility")
addToggle(tabMove, "Speed Hack", "SpeedEnabled")
addSelector(tabMove, "Speed Mode", "SpeedMode", { "CFrame", "WalkSpeed" })
addSlider(tabMove, "Speed Value", "SpeedValue", 16, 85, 1)
addToggle(tabMove, "Infinite Jump", "InfJump")
addToggle(tabMove, "Mobile Fly (Thumbstick)", "FlyEnabled", function(on)
    if not on then cleanupFly() end
end)
addSlider(tabMove, "Fly Speed", "FlySpeed", 20, 180, 5)
addToggle(tabMove, "Noclip", "Noclip", function(on)
    if not on then restoreNoclip() end
end)
addSection(tabMove, "HvH / Survival")
addToggle(tabMove, "Anti-Aim Spin", "AntiAimSpin")
addSlider(tabMove, "Spin Speed", "AntiAimSpeed", 10, 100, 5)
addToggle(tabMove, "Fall Velocity Clamp", "FallClamp")

-- MISC
addSection(tabMisc, "Camera & Environment")
addToggle(tabMisc, "Custom Camera FOV", "CustomFOVEnabled", function(on)
    if not on and Camera then Camera.FieldOfView = 70 end
end)
addSlider(tabMisc, "FOV Angle", "CustomFOV", 70, 120, 1)
addToggle(tabMisc, "Fullbright", "Fullbright", applyFullbright)
addToggle(tabMisc, "Show Mobile Quick-Bar", "QuickBarEnabled", function(on)
    QuickBar.Visible = on
end)
addToggle(tabMisc, "Anti-AFK", "AntiAFK")
addSection(tabMisc, "Session Actions")
addActionButton(tabMisc, "FPS Boost (Strip Heavy FX)", function()
    Lighting.GlobalShadows = false
    for _, d in ipairs(workspace:GetDescendants()) do
        if d:IsA("ParticleEmitter") or d:IsA("Trail") or d:IsA("Smoke") or d:IsA("Fire") then
            d.Enabled = false
        end
    end
end)
addActionButton(tabMisc, "Rejoin Current Server", function()
    TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId, LocalPlayer)
end)
addActionButton(tabMisc, "Unload Ocel-Hub (Clean Exit)", function()
    if type(env.__OCEL_HUB_UNLOAD) == "function" then
        env.__OCEL_HUB_UNLOAD()
    end
end)

selectTab("COMBAT")

-- ============================================================================
-- CLEAN SHUTDOWN PATH
-- ============================================================================
env.__OCEL_HUB_UNLOAD = function()
    if State.Unloaded then
        return
    end
    State.Unloaded = true

    for _, conn in ipairs(State.Connections) do
        pcall(function() conn:Disconnect() end)
    end
    table.clear(State.Connections)

    pcall(restoreAllHitboxes)
    pcall(restoreAllWeapons)
    pcall(restoreNoclip)
    pcall(cleanupFly)
    pcall(function() applyFullbright(false) end)

    local char = LocalPlayer.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if hum then
        hum.AutoRotate = true
    end
    if Config.CustomFOVEnabled and workspace.CurrentCamera then
        workspace.CurrentCamera.FieldOfView = 70
    end

    for plr in pairs(State.ChamsMap) do
        removeChams(plr)
    end
    pcall(function() OverlayGui:Destroy() end)
    pcall(function() MenuGui:Destroy() end)
    env.__OCEL_HUB_UNLOAD = nil
end
