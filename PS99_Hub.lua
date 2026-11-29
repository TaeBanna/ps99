--[[
    Pet Simulator 99 Hub V3 - Squishy Trading (Update 104)
    ชื่อภายในของ event ในเกม: MysteryStore
    ครั้งแรกทุกระบบปิด หลังจากนั้นโหลดค่าจาก config (แยกตามบัญชี)
    โหมดอัตโนมัติ: เข้า event > ฟาร์ม > รวมกล่อง > รอที่จุดขาย > ลูกค้าขอ Epic+ > เติมชั้น
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local LocalPlayer = Players.LocalPlayer
local Env = (getgenv and getgenv()) or _G

-- ปิด hub ตัวเก่าก่อนรันซ้ำ
if Env.PS99HubStop then pcall(Env.PS99HubStop) end

-- =====================================
-- UI Library
-- =====================================
local function loadUI()
    for _, path in ipairs({"github/MyCustomUILibrary.lua", "MyCustomUILibrary.lua"}) do
        local ok, src = pcall(function() return readfile(path) end)
        if ok and src then
            local fn = loadstring(src)
            if fn then return fn() end
        end
    end
    local ok, src = pcall(function()
        return game:HttpGet("https://raw.githubusercontent.com/TaeBanna/uibar/refs/heads/main/MyCustomUILibrary.lua")
    end)
    local fn = ok and loadstring(src)
    return fn and fn()
end

local MyUI = loadUI()
if not MyUI then
    warn("[PS99 Hub] โหลด UI Library ไม่สำเร็จ")
    return
end

-- =====================================
-- Game modules
-- =====================================
local Library = ReplicatedStorage:WaitForChild("Library", 15)
local G = {}
do
    local paths = {
        Network = "Client/Network", Instancing = "Client/InstancingCmds",
        Plots = "Client/PlotCmds/ClientPlot", Upgrades = "Client/EventUpgradeCmds",
        AutoFarm = "Client/AutoFarmCmds", Lootbox = "Client/LootboxCmds",
        Store = "Client/MysteryStoreCmds", Breakables = "Client/BreakableCmds", Items = "Items",
        Types = "Types/MysteryStore", Boxes = "Types/MysteryStore/Boxes",
        DecorTypes = "Types/MysteryStore/Decor", Decor = "Util/MysteryStoreDecor",
        Buttons = "Util/MysteryStoreButtons", Combine = "Util/MysteryStoreCombine",
        Tracks = "Util/MysteryStoreUpgrades", UpgradeDir = "Directory/EventUpgrades",
    }
    local missing = {}
    for key, path in pairs(paths) do
        local node = Library
        for part in path:gmatch("[^/]+") do
            node = node and node:FindFirstChild(part)
        end
        local ok, mod = pcall(function() return require(node) end)
        if ok then G[key] = mod else table.insert(missing, path) end
    end
    if #missing > 0 then
        local msg = "Module หาย (event จบหรือเกมอัปเดต): " .. table.concat(missing, ", ")
        warn("[PS99 Hub] " .. msg)
        pcall(function() MyUI:Notify("PS99 Hub", msg, 10, "Error") end)
        return
    end
end

local T = G.Types
local BOX_COUNT = #G.Boxes.BOXES

-- =====================================
-- State
-- =====================================
local State = {
    Master = false, Farm = false, FarmTap = false, TapRate = 16, Restock = false,
    Combine = false, MaxCombine = BOX_COUNT - 1,
    Keep1 = 0, Keep2 = 0, Keep3 = 10, Keep4 = 10, -- จำนวนที่ไม่เอาไปรวม
    Stock3 = true, Stock4 = true, Stock5 = true, ClearLow = true, StandOnPad = true,
    Upgrade = false, Level = false, ReserveCoins = 0,
    Decor = false, Gift = false, AutoEnter = false,
    LowFx = false, No3D = false,
}
for _, track in ipairs(G.Tracks.TRACKS) do State["Track" .. track] = true end

-- =====================================
-- Config
-- =====================================
local HttpService = game:GetService("HttpService")
local CONFIG_DIR = "PS99Hub"
local CONFIG_FILE = CONFIG_DIR .. "/squishy_" .. LocalPlayer.UserId .. ".json"
local Defaults = table.clone(State)
local dirty = false

local function saveConfig()
    dirty = false
    local ok, err = pcall(function()
        if not isfolder(CONFIG_DIR) then makefolder(CONFIG_DIR) end
        writefile(CONFIG_FILE, HttpService:JSONEncode(State))
    end)
    if not ok then warn("[PS99 Hub] save config: " .. tostring(err)) end
    return ok
end

local function setState(key, value)
    State[key] = value
    dirty = true
end

pcall(function()
    if not isfile(CONFIG_FILE) then return end
    for key, value in pairs(HttpService:JSONDecode(readfile(CONFIG_FILE))) do
        -- รับเฉพาะ key ที่รู้จักและชนิดตรงกัน
        if type(value) == type(Defaults[key]) then State[key] = value end
    end
end)
State.TapRate = math.clamp(State.TapRate, 8, 20) -- เซิร์ฟเวอร์รับราว 6 ครั้ง/วิ ส่งเกินนี้ไม่ได้ผลเพิ่ม
State.MaxCombine = math.clamp(math.floor(State.MaxCombine), 1, BOX_COUNT - 1)

-- โหมดอัตโนมัติเปิดระบบเหล่านี้ให้ทั้งหมด
local function on(key)
    return State.Master or State[key]
end

local alive = true
local moving = false
local farmStarted = false
local threads = {}

local function every(seconds, fn, label)
    table.insert(threads, task.spawn(function()
        local lastErr
        while alive do
            local ok, err = pcall(fn)
            if not ok and err ~= lastErr then -- ไม่ spam error เดิม
                lastErr = err
                warn("[PS99 Hub] " .. label .. ": " .. tostring(err))
            end
            task.wait(seconds)
        end
    end))
end

-- module ของเกมลดสิทธิ์ thread ลง ต้องคืนก่อนแตะ UI ใน CoreGui
local function uiThread()
    local set = setthreadidentity or set_thread_identity
    if set then pcall(set, 8) end
end

local labelText = {}
local function setLabel(label, text)
    if labelText[label] == text then return end -- ไม่แตะ UI ถ้าข้อความเดิม
    labelText[label] = text
    uiThread()
    label:Set(text)
end

local function notify(title, text, kind)
    uiThread()
    MyUI:Notify(title, text, 3, kind)
end

-- =====================================
-- Helpers
-- =====================================
local function inEvent()
    local inst = G.Instancing.Get()
    return inst ~= nil and inst.instanceID == T.INSTANCE_ID
end

local function myPlot()
    local plot = inEvent() and G.Plots.GetLocal(T.PLOT_DIR)
    if plot and not plot:IsDestroyed() then return plot end
    return nil
end

local function root()
    local char = LocalPlayer.Character
    return char and char:FindFirstChild("HumanoidRootPart")
end

local function coins()
    return G.Items.Currency(T.COIN):CountAny() or 0
end

local function canSpend(cost)
    return coins() - cost >= State.ReserveCoins
end

-- ข้ามไอเทมที่ผู้เล่นล็อกไว้
local function stacks(item)
    local out = {}
    for _, v in pairs(item:FindAny() or {}) do
        if not v:IsLocked() then table.insert(out, v) end
    end
    return out
end

local function total(item)
    local n = 0
    for _, v in ipairs(stacks(item)) do n = n + v:GetAmount() end
    return n
end

local function boxCount(i)
    return total(G.Items.Lootbox(G.Boxes.BOXES[i].Id))
end

local function storeLevel(plot)
    return G.Buttons.Level(plot:Save(T.VAR.Level))
end

local function boothSlots()
    return math.min(12, 6 + G.Upgrades.GetTier(G.Tracks.Id("BoothSlots")))
end

local function boothUsed(plot)
    local n = 0
    for _, slot in pairs(plot:Save(T.VAR.Booth) or {}) do
        if type(slot) == "table" and type(slot.Id) == "string" then n = n + 1 end
    end
    return n
end

local function boxLocks()
    local inst = G.Store.Instance()
    local saved = inst and inst:GetSavedValue(T.OWN.BoxLocks)
    return type(saved) == "table" and saved or {}
end

local wantsCache, wantsAt = {}, 0
local function wantedRungs(plot)
    local now = os.clock()
    if now - wantsAt > 0.4 then
        wantsAt = now
        local booth = G.Store.Feature("Booth")
        wantsCache = booth and booth.WantedRungs(plot) or {}
    end
    return wantsCache
end

local function moveTo(position)
    local hrp, char = root(), LocalPlayer.Character
    if not hrp then return end
    hrp.AssemblyLinearVelocity = Vector3.zero
    char:PivotTo(CFrame.new(position + Vector3.new(0, 4, 0)))
end

local partCache = {}
local function plotPart(plot, name)
    local model = plot:GetModel()
    local cached = partCache[name]
    if cached and model and cached:IsDescendantOf(model) then return cached end
    local found = model and model:FindFirstChild(name, true)
    if found and not found:IsA("BasePart") then
        found = found:FindFirstChildWhichIsA("BasePart", true)
    end
    partCache[name] = found
    return found
end

local function farmPosition(plot)
    local model = plot:GetModel()
    local area = model and model:FindFirstChild("BreakArea")
    local zones = area and area:FindFirstChild("BREAK_ZONES")
    local zone = zones and zones:FindFirstChildWhichIsA("BasePart", true)
    if not zone then return nil end
    return zone.Position - Vector3.new(0, zone.Size.Y / 2, 0)
end

-- หลังสั่งล็อก เซิร์ฟเวอร์ยังเติมกล่องนั้นต่ออีกราว 10 วิ ช่วงนี้ห้ามยืนบน pad
local LOCK_DELAY = 12
local lockHoldUntil = 0
local function lockPending()
    return os.clock() < lockHoldUntil
end

local function standOnPad()
    return State.StandOnPad and not lockPending()
end

-- จุดขาย: กลาง Stock Pad หรือข้าง pad ถ้าปิด StandOnPad
local function sellPosition(plot)
    local pad = plotPart(plot, "StockPad")
    if not pad then return nil end
    local farm = not standOnPad() and farmPosition(plot)
    if not farm then return pad.Position end
    local dir = (farm - pad.Position) * Vector3.new(1, 0, 1)
    return pad.Position + dir.Unit * 8 -- ชิดขอบ pad (กว้างข้างละ 5)
end

-- ล็อก Rare และปลดล็อกระดับที่เลือก ให้เกมเติมเฉพาะที่ต้องการ
-- เรียกก่อนขึ้น pad ทุกครั้ง กัน Rare หลุดขึ้นชั้นตอนเพิ่งเข้า event
local function applyLocks(plot)
    local saved = boxLocks()
    for i = T.LOCKABLE_FROM, BOX_COUNT do
        local want
        if i >= 3 then want = not State["Stock" .. i] elseif State.ClearLow then want = true end
        if want ~= nil and T.BoxLocked(saved, i) ~= want then
            local ok = plot:Invoke(T.NET.LockBox, i, want)
            if ok == true and want then lockHoldUntil = os.clock() + LOCK_DELAY end
            task.wait(0.3)
        end
    end
end

local function goSell()
    local plot = on("Restock") and not moving and myPlot()
    local spot = plot and sellPosition(plot)
    if spot then moveTo(spot) end
end

local function stopFarm()
    if farmStarted then
        farmStarted = false
        pcall(G.AutoFarm.Disable)
    end
end

local function enterEvent()
    if inEvent() or G.Instancing.IsBusy() then return end
    if not G.Instancing.DoesMeetRequirement(T.INSTANCE_ID) then
        notify("Squishy Trading", "ยังไม่ผ่านเงื่อนไขเข้า event", "Warning")
        return
    end
    G.Instancing.Enter(T.INSTANCE_ID)
end

-- =====================================
-- โหมดลื่น (คืนค่าเดิมทั้งหมดเมื่อปิด)
-- =====================================
local Lighting = game:GetService("Lighting")
local FX = { ParticleEmitter = true, Trail = true, Beam = true, Smoke = true, Fire = true, Sparkles = true }
local fxOff, fxConn, shadowsWere = {}, nil, nil

local function hideFx(obj)
    if FX[obj.ClassName] and obj.Enabled then
        fxOff[obj] = true
        obj.Enabled = false
    end
end

-- ทิ้งรายการที่ถูกลบจากฉากแล้ว ไม่ให้ค้างในหน่วยความจำ
every(30, function()
    for obj in pairs(fxOff) do
        if not obj:IsDescendantOf(game) then fxOff[obj] = nil end
    end
end, "FxPrune")

local lowFxRun = 0
local function setLowFx(enabled)
    lowFxRun = lowFxRun + 1
    local run = lowFxRun
    if enabled then
        if fxConn then return end
        shadowsWere = Lighting.GlobalShadows
        Lighting.GlobalShadows = false
        fxConn = workspace.DescendantAdded:Connect(hideFx)
        task.spawn(function()
            for i, obj in ipairs(workspace:GetDescendants()) do
                if run ~= lowFxRun then return end
                hideFx(obj)
                if i % 2000 == 0 then task.wait() end -- แบ่งงาน ไม่ให้ค้าง
            end
        end)
    elseif fxConn then
        fxConn:Disconnect()
        fxConn = nil
        Lighting.GlobalShadows = shadowsWere
        for obj in pairs(fxOff) do pcall(function() obj.Enabled = true end) end
        table.clear(fxOff)
    end
end

local function setNo3D(enabled)
    pcall(function() game:GetService("RunService"):Set3dRenderingEnabled(not enabled) end)
end

-- =====================================
-- UI
-- =====================================
uiThread()
local Window = MyUI:CreateWindow({
    Name = "PS99 • Squishy Trading",
    Subtitle = "V3 • Update 104",
    ToggleKey = Enum.KeyCode.RightControl,
    MobileButton = true,
})

local ICON = "rbxassetid://6031265976"

local function toggle(tab, key, name, desc, onOff)
    return tab:CreateToggle({
        Name = name, Description = desc, CurrentValue = State[key],
        Callback = function(v)
            setState(key, v)
            if onOff then onOff(v) end
        end,
    })
end

-- ---------- Tab: สถานะ ----------
local Main = Window:CreateTab("🏪 สถานะ", ICON)
Main:CreateSection("โหมดอัตโนมัติ")
local MasterToggle = toggle(Main, "Master", "เริ่มทำงานอัตโนมัติทั้งหมด", "เข้า event > ฟาร์ม > รวมกล่อง > เติม Epic+ ตามลูกค้า", function(v)
    if not v and not State.Farm then stopFarm() end
end)
local ActionLabel = Main:CreateLabel("ว่าง")
Main:CreateSection("ร้านของฉัน")
local StatusLabel = Main:CreateLabel("กำลังอ่านข้อมูล...")
local CoinLabel = Main:CreateLabel("-")
local BoxLabel = Main:CreateLabel("-")
local WantLabel = Main:CreateLabel("-")
Main:CreateSection("เดินทาง")
local AutoEnterToggle
Main:CreateButton({ Name = "เข้า Squishy Trading", Callback = enterEvent })
Main:CreateButton({ Name = "ออกจาก event", Callback = function()
    -- กันโหมดอัตโนมัติพากลับเข้าไปทันที
    MasterToggle:Set(false)
    AutoEnterToggle:Set(false)
    if inEvent() then G.Instancing.Leave() end
end })
AutoEnterToggle = toggle(Main, "AutoEnter", "เข้า event อัตโนมัติ", "ถ้าหลุดออกมาจะเข้าใหม่ให้")

-- ---------- Tab: ฟาร์ม ----------
local Farm = Window:CreateTab("📦 ฟาร์ม", ICON)
Farm:CreateSection("หากล่อง")
toggle(Farm, "Farm", "Auto Farm", "ใช้ระบบ Auto Farm ของเกมในร้านตัวเอง", function(v)
    if not v and not State.Master then stopFarm() end
end)
toggle(Farm, "FarmTap", "Auto Tap สุ่มหลายเป้า", "สุ่มวนตีทุกชิ้นในร้านเรา ไม่ต้องมี gamepass")
Farm:CreateSlider({
    Name = "ความเร็ว Tap (ครั้ง/วิ)", Range = {8, 20}, Step = 1, CurrentValue = State.TapRate,
    Callback = function(v) setState("TapRate", v) end,
})
Farm:CreateSection("เติมของขึ้นชั้น")
toggle(Farm, "Restock", "Auto Restock ตามลูกค้า", "รอที่จุดขาย ลูกค้าขอกล่องที่เลือกแล้วเติมทันที")
for i = 3, BOX_COUNT do
    toggle(Farm, "Stock" .. i, "• เติม " .. G.Boxes.BOXES[i].Name)
end
toggle(Farm, "StandOnPad", "ยืนบน Stock Pad ตลอด", "ปิด = ยืนข้าง pad แล้วก้าวขึ้นเฉพาะตอนเติม", function() goSell() end)
toggle(Farm, "ClearLow", "ไม่ขาย Basic / Rare", "ขึ้นชั้นเมื่อไรกดเอาออกทันที", function() goSell() end)

-- ---------- Tab: กล่อง ----------
local Box = Window:CreateTab("🎁 กล่อง", ICON)
Box:CreateSection("รวมกล่อง")
toggle(Box, "Combine", "Auto Combine", "รวมกล่องเดียวกันเป็นระดับถัดไป")
for i = 1, BOX_COUNT - 1 do
    Box:CreateSlider({
        Name = "เก็บ " .. G.Boxes.BOXES[i].Name .. " ไว้ (ไม่รวม)", Range = {0, 200}, Step = 1,
        CurrentValue = State["Keep" .. i],
        Callback = function(v) setState("Keep" .. i, v) end,
    })
end
local targets = {}
for i = 2, BOX_COUNT do table.insert(targets, G.Boxes.BOXES[i].Name) end
Box:CreateDropdown({
    Name = "รวมสูงสุดถึง", Options = targets, CurrentOption = targets[State.MaxCombine],
    Callback = function(name)
        local idx = table.find(targets, name)
        if idx then setState("MaxCombine", idx) end
    end,
})
Box:CreateSection("อนุญาตให้ขึ้นชั้นขาย")
local lockStatus = Box:CreateLabel("-")
for i = T.LOCKABLE_FROM, BOX_COUNT do
    local box = G.Boxes.BOXES[i]
    Box:CreateButton({
        Name = "ล็อก / ปลดล็อก " .. box.Name,
        Callback = function()
            local plot = myPlot()
            if not plot then return notify("กล่อง", "ต้องอยู่ในร้านก่อน", "Warning") end
            local lock = not T.BoxLocked(boxLocks(), i)
            local ok, why = plot:Invoke(T.NET.LockBox, i, lock)
            notify(box.Name, ok == true and (lock and "ล็อกแล้ว" or "ปลดล็อกแล้ว") or tostring(why), ok == true and "Success" or "Error")
        end,
    })
end
Box:CreateSection("ของขวัญ")
toggle(Box, "Gift", "เปิด Squishy Gift อัตโนมัติ", "เปิดทีละ 1 และข้ามชิ้นที่ล็อกไว้")

-- ---------- Tab: อัปเกรด ----------
local Up = Window:CreateTab("⬆️ อัปเกรด", ICON)
Up:CreateSection("งบประมาณ")
Up:CreateInput({
    Name = "เก็บ Store Coins ไว้อย่างน้อย", PlaceholderText = "0", Default = tostring(State.ReserveCoins),
    Callback = function(text)
        local n = tonumber((tostring(text):gsub(",", "")))
        if n and n >= 0 then setState("ReserveCoins", n) end
    end,
})
Up:CreateSection("ซื้ออัตโนมัติ (ใช้เหรียญจริง)")
toggle(Up, "Level", "ซื้อ Level ร้าน", "ซื้อ level ถัดไปเมื่อเหรียญพอ")
toggle(Up, "Upgrade", "ซื้อ Upgrade", "เลือกตัวที่ถูกที่สุดก่อน")
for _, track in ipairs(G.Tracks.TRACKS) do
    toggle(Up, "Track" .. track, "• " .. track)
end
Up:CreateSection("ของตกแต่ง")
toggle(Up, "Decor", "วาง Decor ดีสุดอัตโนมัติ", "วางเฉพาะชิ้นที่มีในกระเป๋า")

-- ---------- Tab: ตั้งค่า ----------
local Set = Window:CreateTab("⚙️ ตั้งค่า", ICON)
Set:CreateSection("ความลื่น")
toggle(Set, "LowFx", "โหมดลื่น", "ปิดเงาและเอฟเฟกต์ในฉาก", setLowFx)
toggle(Set, "No3D", "ปิดภาพ 3D (ลื่นสุด / AFK)", "จอเกมจะว่าง แต่ฟาร์มและขายต่อ", setNo3D)
Set:CreateSection("Config")
Set:CreateLabel("บันทึกอัตโนมัติที่ workspace/" .. CONFIG_FILE)
Set:CreateButton({ Name = "บันทึก Config ตอนนี้", Callback = function()
    local ok = saveConfig()
    notify("Config", ok and "บันทึกแล้ว" or "บันทึกไม่ได้", ok and "Success" or "Error")
end })
Set:CreateButton({ Name = "คืนค่าเริ่มต้น (ปิด Hub แล้วรันใหม่)", Callback = function()
    for key, value in pairs(Defaults) do State[key] = value end
    saveConfig()
    Env.PS99HubStop()
end })
Set:CreateButton({ Name = "ปิด Hub", Callback = function() Env.PS99HubStop() end })

-- =====================================
-- Workers
-- =====================================
every(2, function()
    local plot = myPlot()
    if plot then
        setLabel(StatusLabel, ("Level %d/%d  •  ชั้นวาง %d/%d"):format(storeLevel(plot), #T.LEVELS, boothUsed(plot), boothSlots()))
    else
        setLabel(StatusLabel, inEvent() and "รอโหลดร้าน..." or "ยังไม่ได้อยู่ใน event")
    end
    setLabel(CoinLabel, "Store Coins: " .. tostring(coins()))

    local counts, locks, wants = {}, {}, {}
    local saved = boxLocks()
    for i, box in ipairs(G.Boxes.BOXES) do
        table.insert(counts, box.Rarity .. " " .. boxCount(i))
        if T.BoxLocked(saved, i) then table.insert(locks, box.Rarity) end
    end
    setLabel(BoxLabel, table.concat(counts, " | "))
    setLabel(lockStatus, plot and ("ล็อกอยู่: " .. (#locks > 0 and table.concat(locks, ", ") or "ไม่มี")) or "เข้าร้านเพื่อดูสถานะล็อก")

    if plot then
        for i in pairs(wantedRungs(plot)) do
            local box = G.Boxes.BOXES[i]
            if box then table.insert(wants, box.Rarity) end
        end
    end
    setLabel(WantLabel, "ลูกค้าต้องการ: " .. (#wants > 0 and table.concat(wants, ", ") or "-"))
end, "Status")

every(1, function()
    if dirty then saveConfig() end
end, "Config")

every(5, function()
    if on("AutoEnter") and not moving then enterEvent() end
end, "AutoEnter")

every(1, function()
    if not on("Farm") or moving then return end
    local plot = myPlot()
    if not plot or not root() then
        farmStarted = false
        return
    end
    if farmStarted and G.AutoFarm.IsEnabled() then return end

    local pos = farmPosition(plot)
    if not pos then return end
    moving = true
    local ok, err = pcall(function()
        setLabel(ActionLabel, "ไปจุดฟาร์ม")
        moveTo(pos)
        task.wait(1)
        -- เกมจำจุดฟาร์มจากตำแหน่งตอนเปิด จึงต้องเปิดใหม่ที่นี่
        if G.AutoFarm.IsEnabled() then
            G.AutoFarm.Disable()
            task.wait(0.5)
        end
        G.AutoFarm.Enable()
        local deadline = os.clock() + 4
        while not G.AutoFarm.IsEnabled() and os.clock() < deadline do task.wait(0.1) end
        if not G.AutoFarm.IsEnabled() then return end
        farmStarted = true
        if on("Restock") and myPlot() then
            applyLocks(plot)
            local spot = sellPosition(plot)
            if spot then moveTo(spot) end
            setLabel(ActionLabel, "ฟาร์มอยู่ • รอลูกค้าที่จุดขาย")
        else
            setLabel(ActionLabel, "กำลังฟาร์ม")
        end
    end)
    moving = false
    if not ok then error(err) end
end, "Farm")

-- กรองเป้าแบบเดียวกับ Auto Tapper ของเกม แต่ไล่ตีแบบสุ่มจนครบทุกชิ้นแล้วสับใหม่
local tapRandom = Random.new()
local tapQueue, tapBudget, tapLast, tapRefill = {}, 0, os.clock(), 0

local function refillTaps(origin, plot)
    local area = "MysteryStoreZone_" .. plot:GetId() -- ไม่ตีของร้านเพื่อนบ้าน
    local config = G.Instancing.GetInstanceConfig()
    local range = config and (config.AutoTapMaxDistance or config.MaxClickDistance) or 150
    for _, class in ipairs({"Chest", "Normal"}) do
        for _, model in pairs(G.Breakables.AllByInstanceAndClass(class)) do
            if model:GetAttribute("AreaID") == area
                and not model:GetAttribute("ManualDamage") and not model:GetAttribute("DisableDamage")
                and (model:GetPivot().Position - origin).Magnitude < range then
                table.insert(tapQueue, model)
            end
        end
    end
    tapRandom:Shuffle(tapQueue)
end

every(0.05, function()
    local now = os.clock()
    local elapsed = math.min(now - tapLast, 0.2)
    tapLast = now
    if not State.FarmTap then return end
    local plot, hrp = myPlot(), root()
    if not plot or not hrp then
        table.clear(tapQueue)
        return
    end
    tapBudget = tapBudget + State.TapRate * elapsed
    if #tapQueue == 0 and now - tapRefill > 0.25 then
        tapRefill = now
        refillTaps(hrp.Position, plot)
    end
    while tapBudget >= 1 and #tapQueue > 0 do
        local model = table.remove(tapQueue)
        local uid = model.Parent and model:GetAttribute("BreakableUID")
        if uid then
            tapBudget = tapBudget - 1
            G.Network.UnreliableFire("Breakables_PlayerDealDamage", uid)
        end
    end
    tapBudget = math.min(tapBudget, 5) -- ไม่สะสมแล้วยิงรัวทีเดียว
end, "Tap")

-- นับกล่องแต่ละระดับที่อยู่บนชั้น
local function boothCounts(plot)
    local out = {}
    for _, slot in pairs(plot:Save(T.VAR.Booth) or {}) do
        local rung = type(slot) == "table" and G.Boxes.Index(slot.Id)
        if rung then out[rung] = (out[rung] or 0) + 1 end
    end
    return out
end

-- กล่องที่ลูกค้าขอ + เราเลือกเติม + มีในกระเป๋า + ยังไม่มีบนชั้น
local function neededBoxes(plot)
    local wants, out = wantedRungs(plot), {}
    if next(wants) == nil then return out end
    local held = boothCounts(plot)
    for rung in pairs(wants) do
        if State["Stock" .. rung] and not held[rung] and boxCount(rung) > 0 then
            table.insert(out, rung)
        end
    end
    table.sort(out)
    return out
end

local wasHolding = false
every(1, function()
    if not on("Restock") then return end
    local plot = myPlot()
    if not plot then return end
    applyLocks(plot)
    local holding = lockPending()
    if holding ~= wasHolding and not moving then
        wasHolding = holding
        local spot = sellPosition(plot) -- ก้าวออกตอนรอล็อก แล้วกลับขึ้น pad เมื่อมีผล
        if spot then moveTo(spot) end
    end
end, "Locks")

-- เอา Basic/Rare ออกรัว ๆ: 0.25 วิ/ครั้ง คือเร็วสุดที่เซิร์ฟเวอร์ไม่ตอบ "too fast"
-- ยิงแบบไม่รอคำตอบ และพักช่องที่เพิ่งกดหรือลูกค้ากำลังซื้อไว้ก่อน
local UNSTOCK_GAP = 0.25
local slotWait, lastUnstock = {}, 0
every(0.05, function()
    if not State.ClearLow or not on("Restock") then return end
    local now = os.clock()
    if now - lastUnstock < UNSTOCK_GAP then return end
    local plot = myPlot()
    local booth = plot and plot:Save(T.VAR.Booth)
    if type(booth) ~= "table" then return end
    for key, slot in pairs(booth) do
        local rung = type(slot) == "table" and G.Boxes.Index(slot.Id)
        if rung and rung < 3 and (slotWait[key] or 0) <= now then
            lastUnstock = now
            slotWait[key] = now + 0.6
            task.spawn(function()
                local called, ok = pcall(plot.Invoke, plot, T.NET.UnstockBox, tonumber(key))
                slotWait[key] = os.clock() + ((called and ok == true) and 0.1 or 0.5)
            end)
            return
        end
    end
end, "ClearLow")

local retryAt = 0
every(0.5, function()
    if not on("Restock") or lockPending() or os.clock() < retryAt then return end
    local plot = myPlot()
    local pad = plot and plotPart(plot, "StockPad")
    local need = pad and root() and neededBoxes(plot) or {}
    if #need == 0 then return end

    local names = {}
    for _, rung in ipairs(need) do table.insert(names, G.Boxes.BOXES[rung].Rarity) end
    moving = true
    local done = false
    local ok, err = pcall(function()
        setLabel(ActionLabel, "กำลังเติม " .. table.concat(names, ", "))
        applyLocks(plot)
        if lockPending() then return end
        moveTo(pad.Position)
        local deadline = os.clock() + 8
        while alive and on("Restock") and myPlot() and os.clock() < deadline do
            task.wait(0.1)
            if #neededBoxes(plot) == 0 then
                done = true
                break
            end
        end
        if not myPlot() then return end
        local spot = sellPosition(plot) -- อยู่ที่จุดขายต่อ ไม่กลับไปจุดฟาร์ม
        if spot then moveTo(spot) end
    end)
    moving = false
    if not done then retryAt = os.clock() + 5 end
    pcall(setLabel, ActionLabel, "รอลูกค้าที่จุดขาย")
    if not ok then error(err) end
end, "Restock")

every(3, function()
    if not on("Combine") then return end
    local plot = myPlot()
    if not plot then return end
    for i = 1, math.min(State.MaxCombine, BOX_COUNT - 1) do
        local ratio = G.Combine.Ratio(i)
        if ratio > 0 then
            local spare = boxCount(i) - State["Keep" .. i]
            for _, item in ipairs(stacks(G.Items.Lootbox(G.Boxes.BOXES[i].Id))) do
                local sets = math.min(math.floor(math.min(spare, item:GetAmount()) / ratio), G.Combine.MAX_SETS)
                if sets > 0 and on("Combine") then
                    if plot:Invoke(T.NET.CombineBoxes, item:GetUID(), sets) ~= true then break end
                    spare = spare - sets * ratio
                    task.wait(0.5)
                end
            end
        end
    end
end, "Combine")

every(3, function()
    local plot = myPlot()
    if not plot then return end
    if State.Level then
        local nextLevel = storeLevel(plot) + 1
        local ok, _, _, price = G.Buttons.CanBuy(nextLevel - 1, nextLevel)
        if ok and canSpend(price) then
            if plot:Invoke(T.NET.BuyLevel, nextLevel) == true then
                notify("Level ร้าน", "ซื้อ Level " .. nextLevel .. " แล้ว", "Success")
            end
            return
        end
    end
    if State.Upgrade then
        local pick, cost
        for _, track in ipairs(G.Tracks.TRACKS) do
            local id = G.Tracks.Id(track)
            local dir = State["Track" .. track] and G.UpgradeDir[id]
            local item = dir and dir.TierCosts[G.Upgrades.GetTier(id) + 1]
            local price = item and item:GetAmount()
            if price and (not cost or price < cost) then pick, cost = id, price end
        end
        if pick and canSpend(cost) and G.Upgrades.Purchase(pick) then
            notify("Upgrade", pick:gsub("MysteryStore", "") .. " +1", "Success")
        end
    end
end, "Upgrade")

every(10, function()
    if not State.Decor then return end
    local plot = myPlot()
    if not plot then return end
    local placed = G.Decor.Placed(plot)
    for tier = #G.DecorTypes.TIERS, 1, -1 do
        for _, id in ipairs(G.DecorTypes.OfTier(tier)) do
            local left = total(G.Items.Misc(id))
            while left > 0 and State.Decor do
                -- หาแท่นว่าง หรือแท่นที่ของด้อยที่สุด
                local slot, worst = nil, tier
                for i = 1, G.Decor.Count(plot) do
                    local piece = placed[i] and G.DecorTypes.Piece(placed[i])
                    local have = piece and piece.Tier or 0
                    if have < worst then slot, worst = i, have end
                end
                if not slot then break end
                if plot:Invoke(T.NET.PlaceDecor, slot, id) ~= true then return end
                placed[slot] = id
                left = left - 1
                task.wait(0.5)
            end
        end
    end
end, "Decor")

every(4, function()
    if not State.Gift then return end
    local gift = stacks(G.Items.Lootbox("Squishy Gift"))[1]
    if gift then G.Lootbox.Open(gift, 1) end
end, "Gift")

-- =====================================
-- Cleanup
-- =====================================
local function cleanup()
    if not alive then return end
    if dirty then saveConfig() end
    alive = false
    stopFarm()
    setLowFx(false)
    if State.No3D then setNo3D(false) end
    local current = coroutine.running()
    for _, th in ipairs(threads) do
        if th ~= current then pcall(task.cancel, th) end
    end
    Env.PS99HubStop = nil
end

if State.LowFx then setLowFx(true) end
if State.No3D then setNo3D(true) end

MyUI:OnUnload(cleanup)
Env.PS99HubStop = function()
    cleanup()
    uiThread()
    MyUI:Unload()
end

notify("PS99 Hub V3", "พร้อมใช้งาน • RightControl เปิด/ปิดเมนู", "Success")
