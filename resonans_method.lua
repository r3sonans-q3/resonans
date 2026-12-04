--[[
    RESONANS METHOD — Blade Ball script
    Меню: F4    Auto Parry / Spam / Ability / Ball ESP / Anti-Void / Anti-AFK
    Меню: 620x500, градиент-шапка с котом, лес на фоне, тумблеры-пилюли,
    квадратики выбора цвета в VISUAL, цвета применяются каждый кадр.
]]

local Players    = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS        = game:GetService("UserInputService")
local VIM        = game:GetService("VirtualInputManager")
local WS         = game:GetService("Workspace")
local Tween      = game:GetService("TweenService")
local VirtualUser= game:GetService("VirtualUser")

local LocalPlayer = Players.LocalPlayer
local Camera      = WS.CurrentCamera

local cfg = {
    Menu = {
        Key      = Enum.KeyCode.F4,
        CatId    = 0,      -- ID картинки кота на Roblox (0 = чёрная заглушка)
        ForestId = 0,      -- ID картинки леса на Roblox (0 = тёмный фон)
    },
    Parry = {
        Enabled  = true,
        Reaction = 0.12,                       -- секунд до долёта: когда паррим
        Method   = "Key",                      -- Key | Mouse | Both
        Key      = Enum.KeyCode.F,
        Cooldown = 0.08,
    },
    Spam    = { Enabled = false, Distance = 15, Interval = 0.15 },
    Ability = { Enabled = false, Key = Enum.KeyCode.Q, Range = 40, Interval = 1.0 },
    Visual  = { Highlight = true, Speed = true, Dist = true, ETA = true, Line = true, Target = true },
    Colors  = {                                -- цвета визуалов (меняются из меню)
        Line   = Color3.fromRGB(255, 255, 255),
        Speed  = Color3.fromRGB(255, 255, 255),
        Dist   = Color3.fromRGB(190, 190, 190),
        ETA    = Color3.fromRGB(255, 255, 255),
        Target = Color3.fromRGB(160, 160, 160),
        HLFill = Color3.fromRGB(255, 255, 255),
    },
    Misc    = { AntiVoid = true, AntiAFK = true, Alert = true },
}

local lastParry, lastAbility, lastSpam = 0, 0, 0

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
    RowHover= Color3.fromRGB(24, 24, 24),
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
-- МЯЧ / ПАРРИ
------------------------------------------------------------
local ballRef = nil
local function findBall()
    if ballRef and ballRef.Parent then return ballRef end
    ballRef = nil
    for _, o in ipairs(WS:GetChildren()) do
        if o:IsA("BasePart") and o.Name:lower():find("ball") then
            ballRef = o
            return o
        end
    end
    return nil
end

local lastPos, lastT, speed = nil, 0, 0
local function ballSpeed(b, now)
    local mag = b.AssemblyLinearVelocity.Magnitude
    if mag > 1 then
        speed = speed * 0.7 + mag * 0.3
    elseif lastPos then
        local dt = now - lastT
        if dt > 0 then
            speed = speed * 0.7 + ((b.Position - lastPos).Magnitude / dt) * 0.3
        end
    end
    lastPos, lastT = b.Position, now
    return speed
end

local function ballTarget(b)
    local t = b:GetAttribute("Target") or b:FindFirstChild("Target")
    if typeof(t) == "Instance" then return t.Name end
    if typeof(t) == "string" then return t end
    return nil
end

local function fireParry()
    local m = cfg.Parry.Method
    if m == "Key" or m == "Both" then
        VIM:SendKeyEvent(true, cfg.Parry.Key, false, game)
        VIM:SendKeyEvent(false, cfg.Parry.Key, false, game)
    end
    if (m == "Mouse" or m == "Both") and mouse1click then
        mouse1click()
    end
    if cfg.Misc.Alert then
        local s = Instance.new("Sound")
        s.SoundId = "rbxasset://sounds/electronicpingshort.wav"
        s.Volume = 0.6
        s.Parent = WS
        s:Play()
        game:GetService("Debris"):AddItem(s, 1)
    end
end

------------------------------------------------------------
-- МЕНЮ
------------------------------------------------------------
local gui = new("ScreenGui", {
    Name = "ResonansMethod", ResetOnSpawn = false,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, (gethui and gethui() or game:GetService("CoreGui")))

local scale = new("UIScale", { Scale = 0.94 }, gui)

local W, H = 620, 500                            -- корпус всегда одного размера
local main = new("Frame", {
    Size = UDim2.new(0, W, 0, H),
    Position = UDim2.new(0.5, -W/2, 0.5, -H/2),
    BackgroundColor3 = C.Shell, BorderSizePixel = 0, Visible = false,
    ClipsDescendants = true,                     -- срезает углы у содержимого
}, gui)
new("UIStroke", { Color = Color3.fromRGB(46, 46, 46), Thickness = 1 }, main)
new("UICorner", { CornerRadius = UDim.new(0, 16) }, main)

-- фон: лес на всё меню + затемнение
local bgImg = new("ImageLabel", {
    Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1,
    Image = cfg.Menu.ForestId > 0 and ("rbxassetid://" .. cfg.Menu.ForestId) or "",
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

if cfg.Menu.CatId > 0 then
    new("ImageLabel", {
        Size = UDim2.new(0, 32, 0, 32), Position = UDim2.new(0, 12, 0.5, -16),
        BackgroundTransparency = 1, ZIndex = 5,
        Image = "rbxassetid://" .. cfg.Menu.CatId,
        ScaleType = Enum.ScaleType.Fit,
    }, title)
else
    new("Frame", {                              -- заглушка вместо кота
        Size = UDim2.new(0, 32, 0, 32), Position = UDim2.new(0, 12, 0.5, -16),
        BackgroundColor3 = C.Black, ZIndex = 5,
    }, title)
end

new("TextLabel", {
    Size = UDim2.new(1, -150, 1, 0), Position = UDim2.new(0, 52, 0, 0),
    BackgroundTransparency = 1, Text = "RESONANS METHOD",
    TextColor3 = C.Black, Font = Enum.Font.GothamBlack, TextSize = 15,
    TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 5,
}, title)
new("TextLabel", {
    Size = UDim2.new(0, 44, 0, 18), Position = UDim2.new(1, -56, 0.5, -9),
    BackgroundTransparency = 1, Text = "BETA",
    TextColor3 = Color3.fromRGB(204, 204, 204), Font = Enum.Font.GothamBold,
    TextSize = 10, ZIndex = 5,
}, title)
new("UIStroke", { Color = Color3.fromRGB(119, 119, 119), Thickness = 1 },
    title:FindFirstChild("TextLabel"))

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
        for j, p in ipairs(pages) do
            local on = (j == i)
            p.Visible = on
            if on then
                p.Position = UDim2.new(0, 8, 0, 96)
                tween(p, { Position = UDim2.new(0, 8, 0, 88) }, 0.22, Enum.EasingStyle.Back)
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

    if colorKey then                             -- квадратик перед тумблером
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
    new("UICorner", { CornerRadius = UDim.new(1, 0) }, sw)      -- пилюля
    local knob = new("Frame", {
        Size = UDim2.new(0, 14, 0, 14),
        Position = get() and UDim2.new(0, 23, 0, 1) or UDim2.new(0, 1, 0, 1),
        BackgroundColor3 = get() and C.Black or C.SwKnob, ZIndex = 6,
    }, sw)
    new("UICorner", { CornerRadius = UDim.new(1, 0) }, knob)    -- кружок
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
    end)
end

-- слайдер (закруглённый)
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

    local function render(anim)
        local v = get()
        local r = math.clamp((v - min) / (max - min), 0, 1)
        if anim then tween(fill, { Size = UDim2.new(r, 0, 1, 0) }, 0.12)
        else fill.Size = UDim2.new(r, 0, 1, 0) end
        val.Text = string.format(step < 1 and "%.2f" or "%d", v)
    end

    local dragging = false
    local function setFromX(x)
        local r = math.clamp((x - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
        local v = min + r * (max - min)
        v = math.floor(v / step + 0.5) * step
        set(tonumber(string.format(step < 1 and "%.2f" or "%d", math.clamp(v, min, max))))
        render(true)
    end
    track.InputBegan:Connect(function(input)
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
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = false
            tween(track, { BackgroundColor3 = C.Track }, 0.15)
        end
    end)
    render(false)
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

    btn.MouseButton1Click:Connect(function()
        local i = (table.find(values, get()) or 0) % #values + 1
        set(values[i])
        btn.Text = values[i]:upper()
        tween(btn, { BackgroundColor3 = C.White }, 0)
        tween(btn, { BackgroundColor3 = C.On }, 0.25, Enum.EasingStyle.Back)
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

-- --- VISUAL (каждая строка с квадратиком цвета) ---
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

-- перетаскивание за шапку
do
    local dragging, offset
    title.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = true
            offset = input.Position - main.Position
        end
    end)
    UIS.InputChanged:Connect(function(input)
        if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
            main.Position = UDim2.new(0, input.Position.X - offset.X, 0, input.Position.Y - offset.Y)
        end
    end)
    UIS.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then dragging = false end
    end)
end

-- открытие/закрытие: поп + фейд (размер корпуса не меняется)
local function setMenu(open)
    main.Visible = true
    if open then
        scale.Scale = 0.94
        tween(scale, { Scale = 1 }, 0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
        main.BackgroundTransparency = 0.35
        tween(main, { BackgroundTransparency = 0 }, 0.2)
    else
        local t = tween(scale, { Scale = 0.95 }, 0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
        t.Completed:Connect(function()
            if open then return end
            main.Visible = false
        end)
        tween(main, { BackgroundTransparency = 0.4 }, 0.15)
    end
end

UIS.InputBegan:Connect(function(input, gpe)
    if not gpe and input.KeyCode == cfg.Menu.Key then
        setMenu(not main.Visible)
    end
end)

------------------------------------------------------------
-- ОВЕРЛЕЙ (Drawing)
------------------------------------------------------------
local draw = {
    line = Drawing.new("Line"),
    speed = Drawing.new("Text"),
    dist  = Drawing.new("Text"),
    eta   = Drawing.new("Text"),
    tgt   = Drawing.new("Text"),
}
for _, d in pairs(draw) do
    d.Outline = true
    d.Font = 2
    d.Visible = false
end
draw.line.Thickness = 2
draw.speed.Size, draw.dist.Size, draw.eta.Size, draw.tgt.Size = 16, 14, 13, 13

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
-- ЦИКЛ
------------------------------------------------------------
VirtualUser = VirtualUser
LocalPlayer.Idled:Connect(function()
    if not cfg.Misc.AntiAFK then return end
    VirtualUser:Button2Down(Vector2.new(0, 0), Camera.CFrame)
    task.wait(1)
    VirtualUser:Button2Up(Vector2.new(0, 0), Camera.CFrame)
end)

RunService.RenderStepped:Connect(function()
    local now = tick()
    local b = findBall()
    local myHrp = hrp()

    -- анти-void
    if cfg.Misc.AntiVoid and myHrp and myHrp.Position.Y < -120 then
        local spawn = WS:FindFirstChildOfClass("SpawnLocation")
        if spawn then myHrp.CFrame = spawn.CFrame + Vector3.new(0, 5, 0) end
    end

    if not (b and myHrp) then
        updateHighlight(nil)
        for _, d in pairs(draw) do d.Visible = false end
        return
    end

    -- метрики
    local v = ballSpeed(b, now)
    local dist = (b.Position - myHrp.Position).Magnitude
    local eta = (v > 1) and (dist / v) or 999
    local vel = b.AssemblyLinearVelocity
    local incoming = vel.Magnitude > 1 and (myHrp.Position - b.Position).Unit:Dot(vel.Unit) > 0.55

    updateHighlight(b)

    -- авто-парри
    if cfg.Parry.Enabled and incoming and eta <= cfg.Parry.Reaction and eta > 0.01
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
        VIM:SendKeyEvent(true, cfg.Ability.Key, false, game)
        VIM:SendKeyEvent(false, cfg.Ability.Key, false, game)
    end

    -- цвета визуалов — каждый кадр
    draw.line.Color   = cfg.Colors.Line
    draw.speed.Color  = cfg.Colors.Speed
    draw.dist.Color   = cfg.Colors.Dist
    draw.eta.Color    = cfg.Colors.ETA
    draw.tgt.Color    = cfg.Colors.Target

    -- оверлей
    local sp, on = Camera:WorldToViewportPoint(b.Position)
    local vis = on and sp.Z > 0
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
end)

print("[Resonans Method] loaded — F4")
