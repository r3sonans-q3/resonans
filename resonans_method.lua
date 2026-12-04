--[[
    RESONANS METHOD — Blade Ball
    Меню: F4 | Auto Parry / Spam / Ability / Ball ESP / Anti-Void / Anti-AFK
    Меню 620x500: градиент-шапка с котом, лес на фоне, тумблеры-пилюли,
    квадратики цвета в VISUAL. Устойчиво к executor'ам без Drawing
    (ESP переходит на BillboardGui), поиск мяча по имени + кэш.
    Новое: ETA по регрессии траектории (квадратичный фит наименьших
    квадратов), автосохранение конфига ResonansMethod.json,
    картинки меню с диска/GitHub (getcustomasset), Fullbright в MISC.
]]

local Players     = game:GetService("Players")
local RunService  = game:GetService("RunService")
local UIS         = game:GetService("UserInputService")
local WS          = game:GetService("Workspace")
local Tween       = game:GetService("TweenService")
local VirtualUser = game:GetService("VirtualUser")
local Lighting    = game:GetService("Lighting")
local HttpService = game:GetService("HttpService")

local VIM = nil
pcall(function() VIM = game:GetService("VirtualInputManager") end)

local LocalPlayer = Players.LocalPlayer
local Camera      = WS.CurrentCamera

local cfg = {
    Menu = {
        Key      = Enum.KeyCode.F4,
        CatId    = 0,      -- ID картинки кота на Roblox (0 = чёрная заглушка)
        ForestId = 0,      -- ID картинки леса на Roblox (0 = тёмный фон)
    },
    Parry = {
        Enabled  = false,                      -- всё выключено при инжекте
        Reaction = 0.12,                       -- секунд до долёта: когда паррим
        Method   = "Key",                      -- Key | Mouse | Both
        Key      = Enum.KeyCode.F,
        Cooldown = 0.08,
    },
    Spam    = { Enabled = false, Distance = 15, Interval = 0.15 },
    Ability = { Enabled = false, Key = Enum.KeyCode.Q, Range = 40, Interval = 1.0 },
    Visual  = { Highlight = false, Speed = false, Dist = false, ETA = false, Line = false, Target = false },
    Colors  = {
        Line   = Color3.fromRGB(255, 255, 255),
        Speed  = Color3.fromRGB(255, 255, 255),
        Dist   = Color3.fromRGB(190, 190, 190),
        ETA    = Color3.fromRGB(255, 255, 255),
        Target = Color3.fromRGB(160, 160, 160),
        HLFill = Color3.fromRGB(255, 255, 255),
    },
    Misc    = { AntiVoid = false, AntiAFK = false, Alert = false, Fullbright = false },
}

local lastParry, lastAbility, lastSpam, lastAlert = 0, 0, 0, 0
local parryCount = 0

------------------------------------------------------------
-- ПАЛИТРА / ТВИНЫ / ХЕЛПЕРЫ
------------------------------------------------------------
local PALETTE = {
    Color3.fromRGB(255, 255, 255), Color3.fromRGB(10, 10, 10),
    Color3.fromRGB(255, 70, 70),   Color3.fromRGB(80, 255, 130),
    Color3.fromRGB(90, 150, 255),  Color3.fromRGB(255, 230, 90),
    Color3.fromRGB(255, 150, 60),  Color3.fromRGB(0, 220, 255),
    Color3.fromRGB(255, 110, 220), Color3.fromRGB(150, 150, 150),
}

local C = {
    Shell   = Color3.fromRGB(10, 10, 10),
    Row     = Color3.fromRGB(14, 14, 14),
    Border  = Color3.fromRGB(43, 43, 43),
    SwOff   = Color3.fromRGB(58, 58, 58),
    SwKnob  = Color3.fromRGB(153, 153, 153),
    On      = Color3.fromRGB(242, 242, 242),
    Text    = Color3.fromRGB(232, 232, 232),
    Dim     = Color3.fromRGB(150, 150, 150),
    White   = Color3.fromRGB(245, 245, 245),
    Black   = Color3.fromRGB(10, 10, 10),
    Track   = Color3.fromRGB(51, 51, 51),
}

local function tween(obj, props, dur, style, dir)
    local t = Tween:Create(obj,
        TweenInfo.new(dur or 0.15, style or Enum.EasingStyle.Quad,
            dir or Enum.EasingDirection.Out), props)
    t:Play()
    return t
end

local function new(cls, props, parent)
    local o = Instance.new(cls)
    for k, v in pairs(props) do o[k] = v end
    o.Parent = parent
    return o
end

local function char()
    local c = LocalPlayer.Character
    return c and c:FindFirstChild("HumanoidRootPart") and c
end
local function hrp() local c = char() return c and c:FindFirstChild("HumanoidRootPart") end

------------------------------------------------------------
-- МЯЧ: кэш + устойчивый поиск (Part ИЛИ Model, глубокий обход)
------------------------------------------------------------
local ballRef, lastScan = nil, 0

local function resolveBall(inst)
    if not inst then return nil end
    if inst:IsA("BasePart") then return inst end
    if inst:IsA("Model") then
        return inst.PrimaryPart or inst:FindFirstChildWhichIsA("BasePart", true)
    end
    return nil
end

local function findBall(now)
    if ballRef and ballRef.Parent then return ballRef end
    ballRef = nil
    if now - lastScan < 0.4 then return nil end    -- не долбим GetDescendants каждый кадр
    lastScan = now

    for _, n in ipairs({ "Ball", "ball", "BLBall", "BladeBall" }) do
        local r = resolveBall(WS:FindFirstChild(n))
        if r then ballRef = r return r end
    end
    for _, o in ipairs(WS:GetDescendants()) do
        if (o:IsA("BasePart") or o:IsA("Model")) and o.Name:lower():find("ball") then
            local r = resolveBall(o)
            if r and r:IsDescendantOf(WS) then ballRef = r return r end
        end
    end
    return nil
end

------------------------------------------------------------
-- ТОЧНЫЙ ETA: кольцевой буфер позиций + аппроксимация
-- наименьшими квадратами p(t) = c0 + c1*t + c2*t^2
------------------------------------------------------------
local SNAP_MAX = 48
local snaps, snapN, snapHead = {}, 0, 0
local fc0, fc1, fc2 = Vector3.zero, Vector3.zero, Vector3.zero
local fitOK = false

local speed = 0                 -- сглаженная скорость (запасной вариант ETA)
local lastPos, lastT, lastBall = nil, 0, nil

local function snapPush(t, p)
    snapHead = snapHead % SNAP_MAX + 1
    snaps[snapHead] = { t = t, p = p }
    if snapN < SNAP_MAX then snapN = snapN + 1 end
end

local function snapAt(i) -- 0 = старый ... snapN-1 = новый
    return snaps[(snapHead - snapN + i) % SNAP_MAX + 1]
end

local function snapClear()
    snapN, snapHead, fitOK = 0, 0, false
end

-- 3x3 СЛАУ, правая часть — Vector3 (Гаусс с выбором ведущего)
local function solve3v(A, b)
    for i = 1, 3 do
        local piv, best = i, math.abs(A[i][i])
        for j = i + 1, 3 do
            local m = math.abs(A[j][i])
            if m > best then best, piv = m, j end
        end
        if best < 1e-8 then return nil end
        if piv ~= i then
            A[i], A[piv] = A[piv], A[i]
            b[i], b[piv] = b[piv], b[i]
        end
        for j = i + 1, 3 do
            local f = A[j][i] / A[i][i]
            if f ~= 0 then
                for k = i, 3 do A[j][k] = A[j][k] - f * A[i][k] end
                b[j] = b[j] - b[i] * f
            end
        end
    end
    local x = {}
    for i = 3, 1, -1 do
        local s = b[i]
        for k = i + 1, 3 do s = s - A[i][k] * x[k] end
        x[i] = s / A[i][i]
    end
    return x
end

-- квадратичный фит по последним ~0.2 секундам (u нормирован в [-1, 0])
local function fitMotion()
    if snapN < 5 then fitOK = false return end
    local t0 = snapAt(snapN - 1).t
    local win = 0.2
    local n, s1, s2, s3, s4 = 0, 0, 0, 0, 0
    local r0, r1, r2 = Vector3.zero, Vector3.zero, Vector3.zero
    for i = snapN - 1, 0, -1 do
        local s = snapAt(i)
        if t0 - s.t > win and n >= 5 then break end
        local u = (s.t - t0) / win
        local u2 = u * u
        n  = n + 1
        s1 = s1 + u
        s2 = s2 + u2
        s3 = s3 + u2 * u
        s4 = s4 + u2 * u2
        r0 = r0 + s.p
        r1 = r1 + s.p * u
        r2 = r2 + s.p * u2
    end
    if n < 5 then fitOK = false return end
    local c = solve3v({
        { n,  s1, s2 },
        { s1, s2, s3 },
        { s2, s3, s4 },
    }, { r0, r1, r2 })
    if not c then fitOK = false return end
    fc0 = c[1]
    fc1 = c[2] / win            -- скорость, studs/s
    fc2 = c[3] / (win * win)    -- коэффициент при t² (это ½а)
    fitOK = true
end

local function sampleBall(b, now)
    if lastBall ~= b or now - lastT > 0.25 then
        snapClear()
        lastBall = b
        speed = b.AssemblyLinearVelocity.Magnitude
        lastPos, lastT = b.Position, now
        snapPush(now, b.Position)
        return
    end
    local rv = b.AssemblyLinearVelocity
    -- резкий разворот (мяч паррят): старая регрессия врёт — начинаем заново
    if fitOK and rv.Magnitude > 5 and fc1.Magnitude > 5
        and fc1.Unit:Dot(rv.Unit) < 0.3 then
        snapClear()
        speed = rv.Magnitude
    end
    if rv.Magnitude > 1 then
        speed = speed * 0.7 + rv.Magnitude * 0.3
    elseif lastPos then
        local dt = now - lastT
        if dt > 0 then
            speed = speed * 0.7 + ((b.Position - lastPos).Magnitude / dt) * 0.3
        end
    end
    snapPush(now, b.Position)
    fitMotion()
    lastPos, lastT = b.Position, now
end

local HIT_R = 4 -- на каком расстоянии считаем "мяч долетел"
local function ballETA(now, myPos)
    if fitOK then
        local prev = (fc0 - myPos).Magnitude
        for t = 0.01, 2.5, 0.01 do
            local d = (fc0 + fc1 * t + fc2 * t * t - myPos).Magnitude
            if d <= HIT_R then return t end
            if d > prev and t >= 0.15 then break end -- ушёл — не долетит
            prev = d
        end
        return 999
    end
    if speed > 1 and lastPos then
        return (lastPos - myPos).Magnitude / speed
    end
    return 999
end

local function ballTarget(b)
    local t = b:GetAttribute("Target") or b:FindFirstChild("Target")
    if typeof(t) == "Instance" then return t.Name end
    if typeof(t) == "string" then return t end
    return nil
end

------------------------------------------------------------
-- ВВОД ПАРРИ: VIM -> keypress/mouse1click (запасные пути)
------------------------------------------------------------
local inputMode = "—"                            -- какой способ ввода реально работает

local function pressKey(kc)
    -- 1) VirtualInputManager
    if VIM then
        local ok = pcall(function()
            VIM:SendKeyEvent(true, kc, false, game)
            VIM:SendKeyEvent(false, kc, false, game)
        end)
        if ok then inputMode = "vim" return true end
    end
    -- 2) нативный keypress/keyrelease (нужен код клавиши)
    if keypress and keyrelease then
        inputMode = "keypress"
        task.spawn(function()
            pcall(function()
                keypress(kc.Value)
                task.wait(0.05)
                keyrelease(kc.Value)
            end)
        end)
        return true
    end
    -- 3) последний запасной вариант — клик мышью (в Blade Ball паррит и он)
    if mouse1click then
        pcall(mouse1click)
        inputMode = "mouse"
        return true
    end
    inputMode = "нет"
    return false
end

local function fireParry()
    local m = cfg.Parry.Method
    parryCount = parryCount + 1
    if m == "Key" or m == "Both" then
        pressKey(cfg.Parry.Key)
    end
    if m == "Mouse" or m == "Both" then
        if mouse1click then
            pcall(mouse1click)
        elseif VIM then
            pcall(function()
                VIM:SendMouseButtonEvent(0, 0, 0, true, game, 1)
                VIM:SendMouseButtonEvent(0, 0, 0, false, game, 1)
            end)
        end
    end
    if cfg.Misc.Alert and tick() - lastAlert > 0.4 then
        lastAlert = tick()
        task.spawn(function()
            pcall(function()
                local s = Instance.new("Sound")
                s.SoundId = "rbxasset://sounds/electronicpingshort.wav"
                s.Volume = 0.6
                s.Parent = WS
                s:Play()
                game:GetService("Debris"):AddItem(s, 1)
            end)
        end)
    end
end

------------------------------------------------------------
-- КОНФИГ: автосохранение настроек (writefile + JSON)
------------------------------------------------------------
local CONFIG_FILE = "ResonansMethod.json"
local hasFileIO = type(writefile) == "function" and type(readfile) == "function"

local function colorToTbl(c)
    return { math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5) }
end

local function tblToColor(t, fb)
    if type(t) == "table" and type(t[1]) == "number"
        and type(t[2]) == "number" and type(t[3]) == "number" then
        return Color3.fromRGB(
            math.clamp(math.floor(t[1] + 0.5), 0, 255),
            math.clamp(math.floor(t[2] + 0.5), 0, 255),
            math.clamp(math.floor(t[3] + 0.5), 0, 255))
    end
    return fb
end

local function saveConfig()
    if not hasFileIO then return end
    local data = {
        Parry = {
            Enabled = cfg.Parry.Enabled, Reaction = cfg.Parry.Reaction,
            Method = cfg.Parry.Method, Key = cfg.Parry.Key.Name,
            Cooldown = cfg.Parry.Cooldown,
        },
        Spam = {
            Enabled = cfg.Spam.Enabled, Distance = cfg.Spam.Distance,
            Interval = cfg.Spam.Interval,
        },
        Ability = {
            Enabled = cfg.Ability.Enabled, Key = cfg.Ability.Key.Name,
            Range = cfg.Ability.Range, Interval = cfg.Ability.Interval,
        },
        Visual = {}, Colors = {}, Misc = {},
    }
    for k, v in pairs(cfg.Visual) do data.Visual[k] = v end
    for k, v in pairs(cfg.Colors) do data.Colors[k] = colorToTbl(v) end
    for k, v in pairs(cfg.Misc) do data.Misc[k] = v end
    pcall(function()
        writefile(CONFIG_FILE, HttpService:JSONEncode(data))
    end)
end

local function loadConfig()
    if not hasFileIO then return false end
    local ok, raw = pcall(readfile, CONFIG_FILE)
    if not ok or type(raw) ~= "string" or raw == "" then return false end
    local ok2, s = pcall(function() return HttpService:JSONDecode(raw) end)
    if not ok2 or type(s) ~= "table" then return false end

    local function num(v, cur) return type(v) == "number" and v or cur end
    local function bool(v, cur) return type(v) == "boolean" and v or cur end
    local function keyOf(name)
        if type(name) ~= "string" then return nil end
        local ok, k = pcall(function() return Enum.KeyCode[name] end)
        if ok then return k end
        return nil
    end

    if type(s.Parry) == "table" then
        local t = s.Parry
        cfg.Parry.Enabled  = bool(t.Enabled, cfg.Parry.Enabled)
        cfg.Parry.Reaction = math.clamp(num(t.Reaction, cfg.Parry.Reaction), 0.05, 0.30)
        if t.Method == "Key" or t.Method == "Mouse" or t.Method == "Both" then
            cfg.Parry.Method = t.Method
        end
        local k = keyOf(t.Key)
        if k then cfg.Parry.Key = k end
        cfg.Parry.Cooldown = math.max(0.01, num(t.Cooldown, cfg.Parry.Cooldown))
    end
    if type(s.Spam) == "table" then
        cfg.Spam.Enabled  = bool(s.Spam.Enabled, cfg.Spam.Enabled)
        cfg.Spam.Distance = math.clamp(num(s.Spam.Distance, cfg.Spam.Distance), 5, 40)
        cfg.Spam.Interval = math.max(0.05, num(s.Spam.Interval, cfg.Spam.Interval))
    end
    if type(s.Ability) == "table" then
        local t = s.Ability
        cfg.Ability.Enabled = bool(t.Enabled, cfg.Ability.Enabled)
        local k = keyOf(t.Key)
        if k then cfg.Ability.Key = k end
        cfg.Ability.Range = math.max(1, num(t.Range, cfg.Ability.Range))
        cfg.Ability.Interval = math.max(0.1, num(t.Interval, cfg.Ability.Interval))
    end
    if type(s.Visual) == "table" then
        for k, v in pairs(s.Visual) do
            if cfg.Visual[k] ~= nil and type(v) == "boolean" then cfg.Visual[k] = v end
        end
    end
    if type(s.Colors) == "table" then
        for k, v in pairs(s.Colors) do
            if cfg.Colors[k] ~= nil then cfg.Colors[k] = tblToColor(v, cfg.Colors[k]) end
        end
    end
    if type(s.Misc) == "table" then
        for k, v in pairs(s.Misc) do
            if cfg.Misc[k] ~= nil and type(v) == "boolean" then cfg.Misc[k] = v end
        end
    end
    return true
end

loadConfig()

-- отложенное сохранение: слайдер дёргает set() на каждый пиксель
local saveTimer = nil
local function queueSave()
    if not hasFileIO then return end
    if saveTimer then pcall(task.cancel, saveTimer) end
    saveTimer = task.delay(0.5, function()
        saveTimer = nil
        saveConfig()
    end)
end

------------------------------------------------------------
-- FULLBRIGHT (MISC): сохраняем оригинальное освещение
------------------------------------------------------------
local lightOrig = {
    Brightness     = Lighting.Brightness,
    ClockTime      = Lighting.ClockTime,
    GlobalShadows  = Lighting.GlobalShadows,
    Ambient        = Lighting.Ambient,
    OutdoorAmbient = Lighting.OutdoorAmbient,
}
local fullbrightOn = false
local function applyFullbright(on)
    fullbrightOn = on
    pcall(function()
        if on then
            Lighting.Brightness     = 2
            Lighting.ClockTime      = 14
            Lighting.GlobalShadows  = false
            Lighting.Ambient        = Color3.fromRGB(128, 128, 128)
            Lighting.OutdoorAmbient = Color3.fromRGB(128, 128, 128)
        else
            Lighting.Brightness     = lightOrig.Brightness
            Lighting.ClockTime      = lightOrig.ClockTime
            Lighting.GlobalShadows  = lightOrig.GlobalShadows
            Lighting.Ambient        = lightOrig.Ambient
            Lighting.OutdoorAmbient = lightOrig.OutdoorAmbient
        end
    end)
end
applyFullbright(cfg.Misc.Fullbright)

------------------------------------------------------------
-- КАРТИНКИ МЕНЮ: диск -> GitHub raw -> Roblox ID -> заглушка
------------------------------------------------------------
local RAW_BASE = "https://raw.githubusercontent.com/r3sonans-q3/resonans/main/assets/"

local function httpGet(url)
    local ok, data = pcall(function() return game:HttpGet(url) end)
    if ok and type(data) == "string" then return data end
    local req = nil
    pcall(function() req = rawget(getfenv(), "request") end)
    req = req or (syn and syn.request) or (http and http.request)
        or (fluxus and fluxus.request) or (getgenv and getgenv().request)
    if type(req) == "function" then
        local ok2, res = pcall(req, { Url = url, Method = "GET" })
        if ok2 and type(res) == "table" and type(res.Body) == "string" then
            return res.Body
        end
    end
    return nil
end

local function isImage(data)
    if type(data) ~= "string" or #data < 100 then return false end
    return data:sub(1, 8) == string.char(137, 80, 78, 71, 13, 10, 26, 10)
        or data:sub(1, 3) == string.char(255, 216, 255)
end

local function resolveAsset(file, id)
    if type(getcustomasset) == "function" and type(isfile) == "function" then
        local okHas, has = pcall(isfile, file)
        if okHas and has then
            -- уже лежит на диске — используем
            local okA, path = pcall(getcustomasset, file)
            if okA and type(path) == "string" and path ~= "" then return path end
        elseif okHas and not has and type(writefile) == "function" then
            -- качиваем один раз из репозитория
            local data = httpGet(RAW_BASE .. file)
            if isImage(data) and pcall(writefile, file, data) then
                local okA, path = pcall(getcustomasset, file)
                if okA and type(path) == "string" and path ~= "" then return path end
            end
        end
    end
    if type(id) == "number" and id > 0 then
        return "rbxassetid://" .. id
    end
    return nil
end

local forestPath = resolveAsset("forest.png", cfg.Menu.ForestId)
local catPath    = resolveAsset("cat.png",    cfg.Menu.CatId)

------------------------------------------------------------
-- МЕНЮ
------------------------------------------------------------
local gui = new("ScreenGui", {
    Name = "ResonansMethod", ResetOnSpawn = false,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, (gethui and gethui() or game:GetService("CoreGui")))

local scale = new("UIScale", { Scale = 0.94 }, gui)

local W, H = 620, 500
local main = new("Frame", {
    Size = UDim2.new(0, W, 0, H),
    Position = UDim2.new(0.5, -W/2, 0.5, -H/2),
    BackgroundColor3 = C.Shell, BorderSizePixel = 0, Visible = false,
    ClipsDescendants = true,
}, gui)
new("UIStroke", { Color = Color3.fromRGB(46, 46, 46), Thickness = 1 }, main)
new("UICorner", { CornerRadius = UDim.new(0, 16) }, main)

-- фон: лес на всё меню + затемнение
new("ImageLabel", {
    Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1,
    Image = forestPath or "",
    ScaleType = Enum.ScaleType.Crop, ZIndex = 1,
}, main)
new("Frame", {
    Size = UDim2.new(1, 0, 1, 0), BackgroundColor3 = Color3.new(0, 0, 0),
    BackgroundTransparency = 0.6, BorderSizePixel = 0, ZIndex = 2,
}, main)

-- шапка: градиент слева белый -> справа чёрный, кот перед названием
local title = new("Frame", {
    Size = UDim2.new(1, 0, 0, 46), BackgroundColor3 = Color3.new(1, 1, 1),
    BorderSizePixel = 0, ZIndex = 4,
}, main)
new("UIGradient", {
    Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0.00, Color3.fromRGB(244, 244, 244)),
        ColorSequenceKeypoint.new(0.55, Color3.fromRGB(244, 244, 244)),
        ColorSequenceKeypoint.new(0.80, Color3.fromRGB(106, 106, 106)),
        ColorSequenceKeypoint.new(1.00, Color3.fromRGB(10, 10, 10)),
    }),
}, title)
new("Frame", {
    Size = UDim2.new(1, 0, 0, 2), Position = UDim2.new(0, 0, 1, -2),
    BackgroundColor3 = C.Black, BorderSizePixel = 0, ZIndex = 5,
}, title)

if catPath then
    new("ImageLabel", {
        Size = UDim2.new(0, 32, 0, 32), Position = UDim2.new(0, 12, 0.5, -16),
        BackgroundTransparency = 1, ZIndex = 5,
        Image = catPath,
        ScaleType = Enum.ScaleType.Fit,
    }, title)
else
    new("Frame", {
        Size = UDim2.new(0, 32, 0, 32), Position = UDim2.new(0, 12, 0.5, -16),
        BackgroundColor3 = C.Black, ZIndex = 5,
    }, title)
end

local titleText = new("TextLabel", {
    Size = UDim2.new(1, -150, 1, 0), Position = UDim2.new(0, 52, 0, 0),
    BackgroundTransparency = 1, Text = "RESONANS METHOD",
    TextColor3 = C.Black, Font = Enum.Font.GothamBlack, TextSize = 15,
    TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 5,
}, title)
new("UIStroke", { Color = Color3.fromRGB(119, 119, 119), Thickness = 1, Transparency = 0.4 }, titleText)

new("TextLabel", {
    Size = UDim2.new(0, 44, 0, 18), Position = UDim2.new(1, -56, 0.5, -9),
    BackgroundTransparency = 1, Text = "BETA",
    TextColor3 = Color3.fromRGB(204, 204, 204), Font = Enum.Font.GothamBold,
    TextSize = 10, ZIndex = 5,
}, title)

-- вкладки
local tabs, pages = {}, {}
local tabNames = { "MAIN", "VISUAL", "MISC" }
for i, name in ipairs(tabNames) do
    local active = (i == 1)
    local t = new("TextButton", {
        Size = UDim2.new(1/3, -4, 0, 26),
        Position = UDim2.new((i-1)/3, (i == 1) and 4 or 0, 0, 54),
        BackgroundColor3 = active and C.On or Color3.fromRGB(18, 18, 18),
        Text = name, TextColor3 = active and C.Black or C.Dim,
        Font = Enum.Font.GothamBold, TextSize = 12, BorderSizePixel = 0,
        AutoButtonColor = false, ZIndex = 4,
    }, main)
    new("UICorner", { CornerRadius = UDim.new(0, 6) }, t)

    local page = new("ScrollingFrame", {
        Size = UDim2.new(1, -16, 0, 404), Position = UDim2.new(0, 8, 0, 88),
        BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 4,
        CanvasSize = UDim2.new(0, 0, 0, 0), AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollBarThickness = 3, Visible = active,
    }, main)
    new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, page)

    tabs[i], pages[i] = t, page

    t.MouseEnter:Connect(function()
        if t.BackgroundColor3 ~= C.On then
            tween(t, { BackgroundColor3 = Color3.fromRGB(38, 38, 38) }, 0.12)
            tween(t, { TextColor3 = C.Text }, 0.12)
        end
    end)
    t.MouseLeave:Connect(function()
        if t.BackgroundColor3 ~= C.On then
            tween(t, { BackgroundColor3 = Color3.fromRGB(18, 18, 18) }, 0.12)
            tween(t, { TextColor3 = C.Dim }, 0.12)
        end
    end)

    t.MouseButton1Click:Connect(function()
        for j, pg in ipairs(pages) do
            local on = (j == i)
            pg.Visible = on
            if on then
                pg.Position = UDim2.new(0, 8, 0, 96)
                tween(pg, { Position = UDim2.new(0, 8, 0, 88) }, 0.22, Enum.EasingStyle.Back)
            end
        end
        for j, tb in ipairs(tabs) do
            local on = (j == i)
            tween(tb, { BackgroundColor3 = on and C.On or Color3.fromRGB(18, 18, 18) }, 0.18)
            tween(tb, { TextColor3   = on and C.Black or C.Dim  }, 0.18)
        end
    end)
end

local order = {}
local function nextOrder(page)
    order[page] = (order[page] or 0) + 1
    return order[page]
end

local function section(page, text)
    new("TextLabel", {
        Size = UDim2.new(1, 0, 0, 18), BackgroundTransparency = 1,
        Text = "— " .. string.upper(text), TextColor3 = Color3.fromRGB(207, 207, 207),
        Font = Enum.Font.GothamBold, TextSize = 10,
        TextXAlignment = Enum.TextXAlignment.Left, TextStrokeTransparency = 0.6,
        LayoutOrder = nextOrder(page),
    }, page)
end

-- палитра цвета
local picker = new("Frame", {
    Size = UDim2.new(0, 132, 0, 56), BackgroundColor3 = Color3.fromRGB(20, 20, 20),
    BorderSizePixel = 0, Visible = false, ZIndex = 30,
}, gui)
new("UIStroke", { Color = Color3.fromRGB(85, 85, 85), Thickness = 1 }, picker)
new("UIListLayout", {
    FillDirection = Enum.FillDirection.Horizontal, Wraps = true,
    Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder,
}, picker)

local pickHover = false
picker.MouseEnter:Connect(function() pickHover = true end)
picker.MouseLeave:Connect(function() pickHover = false end)
UIS.InputBegan:Connect(function(input, gpe)
    if gpe then return end
    if input.UserInputType == Enum.UserInputType.MouseButton1
        and picker.Visible and not pickHover then
        picker.Visible = false
    end
end)

local function openPicker(sq, key)
    local pos = sq.AbsolutePosition
    picker.Position = UDim2.new(0, math.max(8, math.min(pos.X - 60, gui.AbsoluteSize.X - 140)),
                                0, pos.Y + 24)
    for _, child in ipairs(picker:GetChildren()) do
        if child:IsA("TextButton") then child:Destroy() end
    end
    for i, col in ipairs(PALETTE) do
        local s = new("TextButton", {
            Size = UDim2.new(0, 18, 0, 18), BackgroundColor3 = col,
            Text = "", BorderSizePixel = 0, LayoutOrder = i, ZIndex = 31,
        }, picker)
        new("UICorner", { CornerRadius = UDim.new(0, 3) }, s)
        s.MouseButton1Click:Connect(function()
            cfg.Colors[key] = col
            sq.BackgroundColor3 = col
            picker.Visible = false
            queueSave()
        end)
    end
    picker.Visible = true
end

-- строка + тумблер-пилюля (+ опционально квадратик цвета)
local function toggle(page, label, get, set, colorKey)
    local row = new("Frame", {
        Size = UDim2.new(1, 0, 0, 30), BackgroundColor3 = C.Row,
        BorderSizePixel = 0, LayoutOrder = nextOrder(page), ZIndex = 4,
    }, page)
    new("UICorner", { CornerRadius = UDim.new(0, 6) }, row)
    new("UIStroke", { Color = C.Border, Thickness = 1 }, row)

    new("TextLabel", {
        Size = UDim2.new(1, -110, 1, 0), Position = UDim2.new(0, 12, 0, 0),
        BackgroundTransparency = 1, Text = label, TextColor3 = C.Text,
        Font = Enum.Font.Gotham, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 5,
    }, row)

    if colorKey then
        local sq = new("TextButton", {
            Size = UDim2.new(0, 18, 0, 18), Position = UDim2.new(1, -74, 0.5, -9),
            BackgroundColor3 = cfg.Colors[colorKey], Text = "",
            BorderSizePixel = 0, AutoButtonColor = false, ZIndex = 5,
        }, row)
        new("UICorner", { CornerRadius = UDim.new(0, 3) }, sq)
        new("UIStroke", { Color = Color3.fromRGB(102, 102, 102), Thickness = 1 }, sq)
        sq.MouseButton1Click:Connect(function() openPicker(sq, colorKey) end)
    end

    local sw = new("TextButton", {
        Size = UDim2.new(0, 40, 0, 18),
        Position = UDim2.new(1, -48, 0.5, -9),
        BackgroundColor3 = get() and C.On or C.SwOff,
        Text = "", BorderSizePixel = 0, AutoButtonColor = false, ZIndex = 5,
    }, row)
    new("UICorner", { CornerRadius = UDim.new(1, 0) }, sw)
    local knob = new("Frame", {
        Size = UDim2.new(0, 14, 0, 14),
        Position = get() and UDim2.new(0, 23, 0, 1) or UDim2.new(0, 1, 0, 1),
        BackgroundColor3 = get() and C.Black or C.SwKnob, ZIndex = 6,
    }, sw)
    new("UICorner", { CornerRadius = UDim.new(1, 0) }, knob)
    new("UIStroke", { Color = get() and C.White or Color3.fromRGB(85, 85, 85), Thickness = 1 }, knob)

    local function render(anim)
        local on = get()
        local d = anim and 0.25 or 0
        local st = anim and Enum.EasingStyle.Back or Enum.EasingStyle.Quad
        tween(sw,   { BackgroundColor3 = on and C.On or C.SwOff }, d, st)
        tween(knob, { Position = on and UDim2.new(0, 23, 0, 1) or UDim2.new(0, 1, 0, 1) }, d, st)
        tween(knob, { BackgroundColor3 = on and C.Black or C.SwKnob }, d, st)
    end

    sw.MouseEnter:Connect(function()
        tween(sw, { BackgroundColor3 = get() and C.White or Color3.fromRGB(75, 75, 75) }, 0.12)
    end)
    sw.MouseLeave:Connect(function()
        tween(sw, { BackgroundColor3 = get() and C.On or C.SwOff }, 0.12)
    end)
    sw.MouseButton1Click:Connect(function()
        set(not get())
        render(true)
        queueSave()
    end)
end

-- слайдер (закруглённый): при перетаскивании — мгновенно, твины только на отпускании
local function slider(page, label, min, max, step, get, set)
    local f = new("Frame", {
        Size = UDim2.new(1, 0, 0, 40), BackgroundColor3 = C.Row,
        BorderSizePixel = 0, LayoutOrder = nextOrder(page), ZIndex = 4,
    }, page)
    new("UICorner", { CornerRadius = UDim.new(0, 6) }, f)
    new("UIStroke", { Color = C.Border, Thickness = 1 }, f)

    new("TextLabel", {
        Size = UDim2.new(1, -70, 0, 16), Position = UDim2.new(0, 12, 0, 5),
        BackgroundTransparency = 1, Text = label, TextColor3 = C.Text,
        Font = Enum.Font.Gotham, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 5,
    }, f)
    local val = new("TextLabel", {
        Size = UDim2.new(0, 60, 0, 16), Position = UDim2.new(1, -72, 0, 5),
        BackgroundTransparency = 1, TextColor3 = C.White,
        Font = Enum.Font.GothamBold, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Right,
        ZIndex = 5,
    }, f)

    local track = new("Frame", {
        Size = UDim2.new(1, -24, 0, 6), Position = UDim2.new(0, 12, 0, 27),
        BackgroundColor3 = C.Track, BorderSizePixel = 0, ClipsDescendants = true, ZIndex = 5,
    }, f)
    new("UICorner", { CornerRadius = UDim.new(1, 0) }, track)
    local fill = new("Frame", {
        Size = UDim2.new(0.5, 0, 1, 0), BackgroundColor3 = C.White, BorderSizePixel = 0, ZIndex = 6,
    }, track)
    new("UICorner", { CornerRadius = UDim.new(1, 0) }, fill)

    -- невидимая зона нажатия повыше трека: мышь ловится легко
    local hit = new("TextButton", {
        Size = UDim2.new(1, -24, 0, 18), Position = UDim2.new(0, 12, 0, 21),
        BackgroundTransparency = 1, Text = "",
        AutoButtonColor = false, ZIndex = 7,
    }, f)

    local function valText(v)
        return step < 1 and string.format("%.2f", v) or string.format("%d", v)
    end

    local function ratio(v)
        return math.clamp((v - min) / (max - min), 0, 1)
    end

    local function apply(anim)
        local v = get()
        if anim then
            tween(fill, { Size = UDim2.new(ratio(v), 0, 1, 0) }, 0.12)
        else
            fill.Size = UDim2.new(ratio(v), 0, 1, 0)
        end
        val.Text = valText(v)
    end

    local dragging = false

    local function setFromX(x)
        local r = math.clamp((x - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
        local v = min + r * (max - min)
        v = math.floor(v / step + 0.5) * step
        v = math.clamp(v, min, max)
        v = tonumber(valText(v)) or v
        set(v)
        queueSave()
        -- мгновенно, без твинов: иначе заливка отстаёт и дёргается
        fill.Size = UDim2.new(ratio(v), 0, 1, 0)
        val.Text = valText(v)
    end

    hit.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = true
            tween(track, { BackgroundColor3 = Color3.fromRGB(70, 70, 70) }, 0.1)
            setFromX(input.Position.X)
        end
    end)
    UIS.InputChanged:Connect(function(input)
        if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
            setFromX(input.Position.X)
        end
    end)
    UIS.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 and dragging then
            dragging = false
            tween(track, { BackgroundColor3 = C.Track }, 0.15)
            apply(true)                             -- финальный подгон твином
        end
    end)
    apply(false)
end

-- строка с кнопкой-переключателем значения
local function cycleButton(page, label, get, set, values)
    local row = new("Frame", {
        Size = UDim2.new(1, 0, 0, 30), BackgroundColor3 = C.Row,
        BorderSizePixel = 0, LayoutOrder = nextOrder(page), ZIndex = 4,
    }, page)
    new("UICorner", { CornerRadius = UDim.new(0, 6) }, row)
    new("UIStroke", { Color = C.Border, Thickness = 1 }, row)

    new("TextLabel", {
        Size = UDim2.new(1, -100, 1, 0), Position = UDim2.new(0, 12, 0, 0),
        BackgroundTransparency = 1, Text = label, TextColor3 = C.Text,
        Font = Enum.Font.Gotham, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 5,
    }, row)

    local btn = new("TextButton", {
        Size = UDim2.new(0, 74, 0, 20), Position = UDim2.new(1, -84, 0.5, -10),
        BackgroundColor3 = C.On, Text = get():upper(), TextColor3 = C.Black,
        Font = Enum.Font.GothamBold, TextSize = 11, BorderSizePixel = 0,
        AutoButtonColor = false, ZIndex = 5,
    }, row)
    new("UICorner", { CornerRadius = UDim.new(0, 4) }, btn)
    new("UIStroke", { Color = C.White, Thickness = 1 }, btn)

    local lastFire = 0
    local function fire()
        local now = tick()
        if now - lastFire < 0.2 then return end     -- защита от двойного срабатывания
        lastFire = now
        local idx = 0
        for i, v in ipairs(values) do
            if v == get() then idx = i break end
        end
        local nv = values[idx % #values + 1]
        set(nv)
        btn.Text = nv:upper()
        queueSave()
        tween(btn, { BackgroundColor3 = C.White }, 0.05)
        tween(btn, { BackgroundColor3 = C.On }, 0.25, Enum.EasingStyle.Back)
    end
    btn.MouseButton1Click:Connect(fire)
    btn.InputBegan:Connect(function(input)          -- запасной отклик по нажатию
        if input.UserInputType == Enum.UserInputType.MouseButton1 then fire() end
    end)
end

-- --- MAIN ---
local p = pages[1]
section(p, "Auto Parry")
toggle(p, "Enable Parry", function() return cfg.Parry.Enabled end,
    function(v) cfg.Parry.Enabled = v end)
slider(p, "Reaction Time", 0.05, 0.30, 0.01,
    function() return cfg.Parry.Reaction end,
    function(v) cfg.Parry.Reaction = v end)
cycleButton(p, "Parry Method",
    function() return cfg.Parry.Method end,
    function(v) cfg.Parry.Method = v end,
    { "Key", "Mouse", "Both" })

section(p, "Spam")
toggle(p, "Auto Spam", function() return cfg.Spam.Enabled end,
    function(v) cfg.Spam.Enabled = v end)
slider(p, "Spam Distance", 5, 40, 1,
    function() return cfg.Spam.Distance end,
    function(v) cfg.Spam.Distance = v end)

section(p, "Ability")
toggle(p, "Auto Ability", function() return cfg.Ability.Enabled end,
    function(v) cfg.Ability.Enabled = v end)

-- --- VISUAL ---
p = pages[2]
section(p, "Ball ESP")
toggle(p, "Highlight", function() return cfg.Visual.Highlight end,
    function(v) cfg.Visual.Highlight = v end, "HLFill")
toggle(p, "Speed", function() return cfg.Visual.Speed end,
    function(v) cfg.Visual.Speed = v end, "Speed")
toggle(p, "Distance", function() return cfg.Visual.Dist end,
    function(v) cfg.Visual.Dist = v end, "Dist")
toggle(p, "ETA (time to hit)", function() return cfg.Visual.ETA end,
    function(v) cfg.Visual.ETA = v end, "ETA")
toggle(p, "Trajectory Line", function() return cfg.Visual.Line end,
    function(v) cfg.Visual.Line = v end, "Line")
toggle(p, "Show Target", function() return cfg.Visual.Target end,
    function(v) cfg.Visual.Target = v end, "Target")

-- --- MISC ---
p = pages[3]
section(p, "World")
toggle(p, "Fullbright", function() return cfg.Misc.Fullbright end,
    function(v)
        cfg.Misc.Fullbright = v
        applyFullbright(v)
    end)
section(p, "Safety")
toggle(p, "Anti Void", function() return cfg.Misc.AntiVoid end,
    function(v) cfg.Misc.AntiVoid = v end)
toggle(p, "Anti AFK", function() return cfg.Misc.AntiAFK end,
    function(v) cfg.Misc.AntiAFK = v end)
toggle(p, "Parry Alert Sound", function() return cfg.Misc.Alert end,
    function(v) cfg.Misc.Alert = v end)

new("TextLabel", {
    Size = UDim2.new(1, 0, 0, 22), BackgroundTransparency = 1,
    Text = "F4 — toggle menu", TextColor3 = Color3.fromRGB(140, 140, 140),
    Font = Enum.Font.Gotham, TextSize = 11, LayoutOrder = nextOrder(pages[3]),
    ZIndex = 5,
}, pages[3])

-- статус-строка: мяч / ESP / счётчик парри (диагностика прямо в меню)
local statusLbl = new("TextLabel", {
    Size = UDim2.new(1, 0, 0, 34), BackgroundTransparency = 1,
    Text = "status: ожидание...", TextColor3 = Color3.fromRGB(160, 160, 160),
    Font = Enum.Font.Gotham, TextSize = 11,
    TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true,
    LayoutOrder = nextOrder(pages[3]), ZIndex = 5,
}, pages[3])

-- перетаскивание за шапку (пиксельные дельты — раньше падало с ошибкой)
do
    local dragging, startMouse, startPos = false, nil, nil
    title.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = true
            startMouse = Vector2.new(input.Position.X, input.Position.Y)
            startPos = main.Position
        end
    end)
    UIS.InputChanged:Connect(function(input)
        if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
            main.Position = UDim2.new(
                0, startPos.X.Offset + (input.Position.X - startMouse.X),
                0, startPos.Y.Offset + (input.Position.Y - startMouse.Y))
        end
    end)
    UIS.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then dragging = false end
    end)
end

-- открытие/закрытие: защита от гонки при быстром F4
local menuOpen = false
local function setMenu(open)
    menuOpen = open
    if not open then saveConfig() end     -- настройки не теряются при закрытии
    main.Visible = true
    if open then
        scale.Scale = 0.94
        tween(scale, { Scale = 1 }, 0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
        main.BackgroundTransparency = 0.35
        tween(main, { BackgroundTransparency = 0 }, 0.2)
    else
        tween(scale, { Scale = 0.95 }, 0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
        tween(main, { BackgroundTransparency = 0.4 }, 0.15)
        task.delay(0.17, function()
            if not menuOpen then main.Visible = false end
        end)
    end
end

UIS.InputBegan:Connect(function(input, gpe)
    if not gpe and input.KeyCode == cfg.Menu.Key then
        setMenu(not menuOpen)
    end
end)

------------------------------------------------------------
-- ESP: Drawing (если executor поддерживает) иначе BillboardGui
------------------------------------------------------------
local hasDrawing, draw = pcall(function()
    local d = {
        line  = Drawing.new("Line"),
        speed = Drawing.new("Text"),
        dist  = Drawing.new("Text"),
        eta   = Drawing.new("Text"),
        tgt   = Drawing.new("Text"),
    }
    for _, v in pairs(d) do
        v.Outline = true
        v.Font = 2
        v.Visible = false
    end
    d.line.Thickness = 2
    d.speed.Size, d.dist.Size, d.eta.Size, d.tgt.Size = 16, 14, 13, 13
    return d
end)
if not hasDrawing then draw = nil end
local espMode = draw and "drawing" or "billboard"

-- запасной ESP: подписи прямо на мяче (работает везде)
local bb = nil
local function ensureBB(b)
    if bb and bb.gui.Parent == b then return bb end
    if bb then pcall(function() bb.gui:Destroy() end) end
    local g = Instance.new("BillboardGui")
    g.Name = "ResonansESP"
    g.Size = UDim2.new(0, 170, 0, 64)
    g.StudsOffset = Vector3.new(0, 3, 0)
    g.AlwaysOnTop = true
    g.MaxDistance = 500
    local t = { gui = g }
    local names = { "speed", "dist", "eta", "tgt" }
    local ys = { 0, 16, 32, 48 }
    for i, n in ipairs(names) do
        local l = Instance.new("TextLabel")
        l.Size = UDim2.new(1, 0, 0, 15)
        l.Position = UDim2.new(0, 0, 0, ys[i])
        l.BackgroundTransparency = 1
        l.Font = Enum.Font.GothamBold
        l.TextSize = 13
        l.TextStrokeColor3 = Color3.new(0, 0, 0)
        l.TextStrokeTransparency = 0.25
        l.Parent = g
        t[n] = l
    end
    g.Parent = b
    bb = t
    return t
end

-- хайлайт
local hl = nil
local function updateHighlight(b)
    if cfg.Visual.Highlight and b then
        if not hl or hl.Parent ~= b then
            if hl then hl:Destroy() end
            hl = Instance.new("Highlight")
            hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
            hl.OutlineTransparency = 0.2
            hl.Parent = b
        end
        hl.FillColor = cfg.Colors.HLFill
        hl.OutlineColor = Color3.fromRGB(0, 0, 0)
        hl.FillTransparency = 0.8
    elseif hl then
        hl:Destroy()
        hl = nil
    end
end

------------------------------------------------------------
-- ANTI-AFK
------------------------------------------------------------
LocalPlayer.Idled:Connect(function()
    if not cfg.Misc.AntiAFK then return end
    pcall(function()
        VirtualUser:CaptureController()
        VirtualUser:ClickButton2(Vector2.new(0, 0))
    end)
end)

------------------------------------------------------------
-- ЦИКЛ
------------------------------------------------------------
local lastStatus = 0

RunService.RenderStepped:Connect(function()
    local now = tick()
    Camera = Camera or WS.CurrentCamera
    local b = findBall(now)
    local myHrp = hrp()

    -- анти-void
    if cfg.Misc.AntiVoid and myHrp and myHrp.Position.Y < -120 then
        local sp = WS:FindFirstChildOfClass("SpawnLocation")
        if sp then
            myHrp.CFrame = sp.CFrame + Vector3.new(0, 5, 0)
        else
            myHrp.CFrame = CFrame.new(0, 60, 0)
        end
    end

    -- статус в меню (MISC)
    if statusLbl and now - lastStatus > 0.3 then
        lastStatus = now
        statusLbl.Text = string.format("ball: %s | esp: %s | input: %s | parry: %d | cfg: %s",
            b and b.Name or "НЕ НАЙДЕН", espMode, inputMode, parryCount,
            hasFileIO and "ok" or "—")
        if fullbrightOn then applyFullbright(true) end -- освещение могут сбросить
    end

    if not (b and myHrp and Camera) then
        if draw then for _, d in pairs(draw) do d.Visible = false end end
        if bb then pcall(function() bb.gui:Destroy() end) bb = nil end
        updateHighlight(nil)
        return
    end

    -- метрики: ETA предсказывается по траектории из регрессии
    sampleBall(b, now)
    local v = speed
    local dist = (b.Position - myHrp.Position).Magnitude
    local eta = ballETA(now, myHrp.Position)
    local vel = fitOK and fc1 or b.AssemblyLinearVelocity
    local incoming = vel.Magnitude > 1
        and (myHrp.Position - b.Position).Unit:Dot(vel.Unit) > 0.55

    updateHighlight(b)

    -- авто-парри: ETA либо близкая дистанция (запасной вариант)
    if cfg.Parry.Enabled and incoming
        and (eta <= cfg.Parry.Reaction or dist < 6)
        and eta > 0.01
        and now - lastParry >= cfg.Parry.Cooldown then
        lastParry = now
        fireParry()
    end

    -- спам-парри
    if cfg.Spam.Enabled and dist <= cfg.Spam.Distance and incoming
        and now - lastSpam >= cfg.Spam.Interval then
        lastSpam = now
        fireParry()
    end

    -- авто-способность
    if cfg.Ability.Enabled and incoming and dist <= cfg.Ability.Range
        and now - lastAbility >= cfg.Ability.Interval then
        lastAbility = now
        pressKey(cfg.Ability.Key)
    end

    local sp, on = Camera:WorldToViewportPoint(b.Position)
    local vis = on and sp.Z > 0

    if draw then
        -- цвета — каждый кадр
        draw.line.Color   = cfg.Colors.Line
        draw.speed.Color  = cfg.Colors.Speed
        draw.dist.Color   = cfg.Colors.Dist
        draw.eta.Color    = cfg.Colors.ETA
        draw.tgt.Color    = cfg.Colors.Target

        draw.line.Visible = cfg.Visual.Line and vis
        draw.speed.Visible = cfg.Visual.Speed and vis
        draw.dist.Visible = cfg.Visual.Dist and vis
        draw.eta.Visible = cfg.Visual.ETA and vis
        draw.tgt.Visible = cfg.Visual.Target and vis

        if vis then
            local c = Vector2.new(Camera.ViewportSize.X / 2, Camera.ViewportSize.Y / 2)
            local p2 = Vector2.new(sp.X, sp.Y)
            draw.line.From, draw.line.To = c, p2

            draw.speed.Text = string.format("%.1f studs/s", v)
            draw.speed.Position = Vector2.new(p2.X - draw.speed.Size.X / 2, p2.Y - 44)

            draw.dist.Text = string.format("%.0fm", dist)
            draw.dist.Position = Vector2.new(p2.X - draw.dist.Size.X / 2, p2.Y - 28)

            draw.eta.Text = string.format("%.2fs", math.min(eta, 9.99))
            draw.eta.Position = Vector2.new(p2.X - draw.eta.Size.X / 2, p2.Y + 14)

            local t = ballTarget(b)
            draw.tgt.Text = t and ("-> " .. t) or ""
            draw.tgt.Position = Vector2.new(p2.X - draw.tgt.Size.X / 2, p2.Y + 30)
        end
    else
        -- запасной ESP на мяче
        local e = ensureBB(b)
        e.speed.Visible = cfg.Visual.Speed
        e.speed.Text = string.format("%.1f studs/s", v)
        e.speed.TextColor3 = cfg.Colors.Speed

        e.dist.Visible = cfg.Visual.Dist
        e.dist.Text = string.format("%.0fm", dist)
        e.dist.TextColor3 = cfg.Colors.Dist

        e.eta.Visible = cfg.Visual.ETA
        e.eta.Text = string.format("%.2fs", math.min(eta, 9.99))
        e.eta.TextColor3 = cfg.Colors.ETA

        local t = ballTarget(b)
        e.tgt.Visible = cfg.Visual.Target and t ~= nil
        e.tgt.Text = t and ("-> " .. t) or ""
        e.tgt.TextColor3 = cfg.Colors.Target
    end
end)

print("[Resonans Method] loaded — F4 | esp: " .. espMode)
