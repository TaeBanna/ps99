-- Pixel Survivors Nocturne | Delta | Solo + Coop | Instant Kill v4 (multi-hook)
-- Stop: getgenv().StopXPMagnet()
assert(game.PlaceId == 78985652277148, "Open Pixel Survivors Nocturne first")
local env = getgenv()

local sim = require(game:GetService("ReplicatedStorage").Shared.Sim.Game)
assert(type(sim.updGems) == "function" and type(sim.hitEnemy) == "function" and not table.isfrozen(sim), "Unsupported game version")

local gui = Instance.new("ScreenGui")
gui.Name = "PSMagnetSolo"
gui.ResetOnSpawn = false
gui.DisplayOrder = 150
local panel = Instance.new("Frame")
local skillKey = "Holy Aura"
local guardKey = "No Damage"
local keys = {"XP", "Coins", "Chest", "Instant Kill", skillKey, guardKey}
local height = 48 + 44 * (#keys + 1)
panel.Size = UDim2.fromOffset(184, height)
panel.Position = UDim2.new(0, 12, 0.5, -height / 2)
panel.BackgroundColor3 = Color3.fromRGB(19, 23, 32)
panel.Parent = gui
Instance.new("UICorner", panel)

local function button(label, x, y, w, h)
    local b = Instance.new("TextButton")
    b.Position = UDim2.fromOffset(x, y)
    b.Size = UDim2.fromOffset(w, h)
    b.Text = label
    b.Font = Enum.Font.GothamBold
    b.TextSize = 14
    b.BackgroundColor3 = Color3.fromRGB(43, 50, 64)
    b.TextColor3 = Color3.new(1, 1, 1)
    b.Parent = panel
    Instance.new("UICorner", b)
    return b
end

local title = button("SOLO/COOP", 6, 4, 94, 34)
title.BackgroundTransparency = 1
local fold = button("-", 104, 4, 34, 34)
local close = button("X", 142, 4, 34, 34)

local status = { pulled = 0, coins = 0, chests = 0, XP = true, Coins = true, Chest = true }
status["Instant Kill"] = false
status[skillKey] = false
status[guardKey] = false
status.blockedHits = 0
status.killed = 0
status.ikAttempts = 0

local previous = env.PSXPMagnet
if previous then
    for _, key in ipairs(keys) do
        if type(previous[key]) == "boolean" then status[key] = previous[key] end
    end
end

local rows = {}
local syncDamage
local restoreSkills
local trackOnly = button("Track only", 8, 44 + 44 * #keys, 168, 40)

local function showMode()
    for _, key in ipairs(keys) do
        if status[key] then
            trackOnly.Text = "Turn all off"
            return
        end
    end
    trackOnly.Text = "Tracking only"
end

local function paint(key)
    local b = rows[key]
    b.Text = key .. (status[key] and "      ON" or "      OFF")
    b.BackgroundColor3 = status[key] and Color3.fromRGB(15, 118, 100) or Color3.fromRGB(43, 50, 64)
end

for i, key in ipairs(keys) do
    local row = button("", 8, 44 + (i-1)*44, 168, 40)
    rows[key] = row
    paint(key)
    row.Activated:Connect(function()
        status[key] = not status[key]
        if key == skillKey and not status[key] then restoreSkills() end
        if key == "Instant Kill" or key == guardKey then syncDamage() end
        paint(key)
        showMode()
    end)
end

trackOnly.Activated:Connect(function()
    for _, key in ipairs(keys) do
        status[key] = false
        paint(key)
    end
    restoreSkills()
    syncDamage()
    showMode()
end)
showMode()

fold.Activated:Connect(function()
    local show = not rows.XP.Visible
    trackOnly.Visible = show
    for _, row in pairs(rows) do row.Visible = show end
    panel.Size = UDim2.fromOffset(184, show and height or 42)
    fold.Text = show and "-" or "+"
end)

local input = game:GetService("UserInputService")
local drag, start, origin
local function stopDrag()
    drag, start, origin = nil, nil, nil
end
local release = input.InputEnded:Connect(function(i)
    if drag and (i == drag or (i.UserInputType == Enum.UserInputType.MouseButton1 and drag.UserInputType == i.UserInputType)) then
        stopDrag()
    end
end)
local blur = input.WindowFocusReleased:Connect(stopDrag)
title.InputBegan:Connect(function(i)
    if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
        drag, start, origin = i, i.Position, panel.AbsolutePosition - gui.AbsolutePosition
    end
end)
local move = input.InputChanged:Connect(function(i)
    if not drag then return end
    if drag.UserInputState == Enum.UserInputState.End or drag.UserInputState == Enum.UserInputState.Cancel then return stopDrag() end
    if drag.UserInputType == Enum.UserInputType.MouseButton1 then
        if not input:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then return stopDrag() end
        if i.UserInputType ~= Enum.UserInputType.MouseMovement then return end
    elseif i ~= drag then
        return
    end
    local d = i.Position - start
    local limit = gui.AbsoluteSize - panel.AbsoluteSize
    panel.Position = UDim2.fromOffset(math.clamp(origin.X+d.X,0,math.max(0,limit.X)), math.clamp(origin.Y+d.Y,0,math.max(0,limit.Y)))
end)

if env.StopXPMagnet then env.StopXPMagnet() end
local update = sim.updGems
local updateCoop = sim.updGemsCoop
env.PSXPMagnet = status

local playerGui = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")
local roundState, roundTime, round
local resume = previous and previous.round
local resumePlayer = previous and previous.roundPlayer
status.lastRound = previous and previous.lastRound
status.history = previous and previous.history or {}

local function recordMode(current, now)
    local mask = 0
    for i, key in ipairs(keys) do
        if status[key] then mask += 2 ^ (i - 1) end
    end
    if current.modeMask == mask then return end
    current.modeMask = mask
    current.modes = current.modes or {}
    local enabled = {}
    for _, key in ipairs(keys) do
        if status[key] then table.insert(enabled, key) end
    end
    table.insert(current.modes, {time = now, enabled = #enabled > 0 and table.concat(enabled, ", ") or "none"})
end

local function readTotals(current, player)
    if not player then return end
    if type(player.kills) == "number" then current.playerKills = player.kills end
    if type(player.bossKills) == "number" then current.playerBosses = player.bossKills end
end

local function trackRound(state)
    local now = state.time or 0
    if state ~= roundState or now < roundTime then
        roundState = state
        if resume and not resume.classXP and resumePlayer == state.player
            and now >= (resume.lastTime or resume.startedAt) then
            round = resume
            round.modeMask = nil
        else
            round = { startedAt = now, kills = 0, bosses = 0 }
        end
        resume = nil
        resumePlayer = nil
        status.roundPlayer = state.player
        status.round = round
    end
    roundTime = now
    round.lastTime = now
    recordMode(round, now)
    readTotals(round, state.player)
    return round
end

local function watchResults(label)
    if not round or not label:IsA("TextLabel") then return end
    if label.Text ~= "Bosses Defeated" and not label.Text:find("Class XP", 1, true) then return end
    local current = round
    if current.reading then return end
    current.reading = true
    task.spawn(function()
        local amount, stable = nil, 0
        for tickIndex = 1, 24 do
            task.wait(0.25)
            if env.PSXPMagnet ~= status then return end
            local root = playerGui:FindFirstChild("PixelSurvivors")
            if not root then break end
            local sample
            for _, item in ipairs(root:GetDescendants()) do
                if item:IsA("TextLabel") and item.Visible then
                    sample = item.Text:match("Class XP%s*%+([%d,]+)")
                    if sample then break end
                end
            end
            if sample then
                stable = sample == amount and stable + 1 or 0
                amount = sample
                if tickIndex >= 8 and stable >= 4 then break end
            elseif amount then
                break
            end
        end
        current.reading = nil
        if not amount then return end
        local xp = tonumber((amount:gsub(",", "")))
        if not xp or current.classXP == xp then return end
        current.classXP = xp
        status.lastRound = current
        if status.history[#status.history] ~= current then
            table.insert(status.history, current)
            if #status.history > 20 then table.remove(status.history, 1) end
        end
        for _, mode in ipairs(current.modes or {}) do
            print(("[XP Magnet] %.1fs enabled: %s"):format(mode.time, mode.enabled))
        end
        print(("[XP Magnet] Player kills %s | Bosses %s | Instant Kill %d since %.1fs | Class XP +%s")
            :format(tostring(current.playerKills or "?"), tostring(current.playerBosses or "?"),
                current.kills, current.startedAt, amount))
    end)
end
local results = playerGui.DescendantAdded:Connect(watchResults)

local hitEnemy = sim.hitEnemy
local dmgMul = sim.dmgMul

local function coop(state)
    return type(state) == "table"
        and (not not state.coop or (type(state.players) == "table" and #state.players > 1))
end

local function solo(state)
    return state.player and not coop(state)
end

-- ===== Instant Kill Core =====
local function isBoss(state, e)
    if type(e) ~= "table" then return false end
    if e.boss or e.isBoss then return true end
    for _, boss in pairs(state.bosses or {}) do
        if boss == e or (e.id ~= nil and (boss == e.id or (type(boss) == "table" and boss.id == e.id))) then
            return true
        end
    end
    return false
end

local function alive(e)
    return type(e) == "table" and not e.dead and type(e.hp) == "number" and e.hp > 0
end

local function finishHit(state, e, damage, ...)
    local current = trackRound(state)
    local boss = isBoss(state, e)
    local elite = e.elite or e.phaseElite
    local wasDead = e.dead
    local res

    -- Step 1: ลองยิงด้วย damage มหาศาลก่อน
    local bigDmg = math.max(damage, (type(e.hp) == "number" and e.hp > 0) and (math.ceil(e.hp) * 10000) or 9999999)
    res = table.pack(hitEnemy(state, e, bigDmg, ...))

    -- Step 2: ถ้ายังไม่ตาย ยิงซ้ำแบบเว้นจังหวะ
    local tries = 0
    while alive(e) and tries < 6 do
        tries += 1
        task.wait(0.02)
        if not alive(e) then break end
        res = table.pack(hitEnemy(state, e, math.ceil(e.hp) * 10000, ...))
        readTotals(current, state.player)
    end

    -- Step 3: Fallback บังคับตายตรงๆ (แก้ hp/dead ใน table)
    if alive(e) and status["Instant Kill"] then
        e.hp = 0
        e.dead = true
        -- ถ้ามี field อื่นที่เกมใช้เช็ค
        if type(e.hpMax) == "number" then e.hpMax = 0 end
        if type(state.kills) == "number" then state.kills += 1 end
    end

    readTotals(current, state.player)
    if (e.dead or (type(e.hp) == "number" and e.hp <= 0)) and not wasDead then
        status.killed += 1
        current.kills += 1
        if boss then current.bosses += 1 end
        if elite then current.elites = (current.elites or 0) + 1 end
    end
    return res and table.unpack(res, 1, res.n) or nil
end

local function instantKill(state, e, damage, ...)
    status.ikAttempts += 1
    if status.ikAttempts <= 5 then
        print(("[IK] #%d | state=%s | e=%s | hp=%s | dmg=%s")
            :format(status.ikAttempts, tostring(type(state)), tostring(type(e)),
                tostring(type(e) == "table" and e.hp), tostring(damage)))
    end

    if status["Instant Kill"] and type(state) == "table"
        and alive(e) and type(damage) == "number" and damage > 0 then
        return finishHit(state, e, damage, ...)
    end
    return hitEnemy(state, e, damage, ...)
end

-- ===== Hook dmgMul ด้วย (ถ้ามี) =====
-- dmgMul ใช้คูณดาเมจก่อน hitEnemy → ถ้า hook ตรงนี้จะได้ผลกว่า
local dmgMulHooked
if type(dmgMul) == "function" then
    dmgMulHooked = function(state, base, ...)
        local mul = dmgMul(state, base, ...)
        if status["Instant Kill"] and type(state) == "table" and type(mul) == "number" then
            -- บูสต์ตัวคูณดาเมจ massively
            return math.max(mul, 10000)
        end
        return mul
    end
end

-- ===== No Damage Guard =====
local damageHandlers = {}
local function registerGuard(name)
    local original = sim[name]
    if type(original) ~= "function" then return end
    local function guarded(state, ...)
        if status[guardKey] and type(state) == "table" then
            status.blockedHits += 1
            return false
        end
        return original(state, ...)
    end
    damageHandlers[name] = {original = original, guarded = guarded}
end
registerGuard("hurtPlayer")
registerGuard("selfHurt")

local function setGuard(enabled)
    for name, handler in pairs(damageHandlers) do
        if enabled and sim[name] == handler.original then
            sim[name] = handler.guarded
        elseif not enabled and sim[name] == handler.guarded then
            sim[name] = handler.original
        end
    end
end

-- ===== Holy Aura =====
local active
restoreSkills = function()
    if not active then return end
    local a = active
    active = nil
    if a.source[a.key] == a.override then
        a.source[a.key] = a.base
    end
    local index = table.find(a.list, a.weapon)
    if index then
        if a.original then
            a.list[index] = a.original
        else
            table.remove(a.list, index)
        end
    end
    if a.slots and a.player.wslot == a.slots + 1 then a.player.wslot = a.slots end
    if a.mods and a.mods.aura == a.tempMod then a.mods.aura = nil end
    status.auraRadius = nil
end

local function equipAura(p)
    local def = require(game:GetService("ReplicatedStorage").Shared.Data.weapons).aura
    local list = p.weapons
    local index, original
    for i, w in ipairs(list) do
        if w.k == "aura" then index, original = i, w break end
    end
    local w = original and table.clone(original) or {k="aura", t=0, tick=0, cd=0, q={}}
    w.lv = #def.lv
    local source, key = def.lv, w.lv
    if w.evo and def.evo and def.evo.st then source, key = def.evo, "st" end
    local base = source[key]
    local override = table.clone(base)
    w.stBase = table.clone(base)
    w.st = table.clone(base)
    source[key] = override
    active = {player=p, list=list, original=original, weapon=w,
        source=source, key=key, base=base, override=override}
    if not original and type(p.wslot) == "number" then
        active.slots = p.wslot
        p.wslot += 1
    end
    if p.wm and not p.wm.aura then
        active.mods, active.tempMod = p.wm, {}
        p.wm.aura = active.tempMod
    end
    list[index or (#list + 1)] = w
end

local function farthestSquared(list, p, distance)
    for _, e in pairs(list or {}) do
        if type(e) == "table" and not e.dead and type(e.x) == "number" and type(e.y) == "number" then
            local dx, dy = e.x - p.x, e.y - p.y
            distance = math.max(distance, dx*dx + dy*dy)
        end
    end
    return distance
end

local function updateAura(state)
    local p = state.player
    if p.dead or not p.weapons or not p.x or not p.y then return end
    if not active then equipAura(p) end
    local distance = farthestSquared(state.enemies, p, 0)
    distance = farthestSquared(state.bosses, p, distance)
    local radius = math.max(1000, math.ceil(math.sqrt(distance) + 100))
    local area = type(p.area) == "number" and p.area > 0 and p.area or 1
    local baseRadius = math.ceil(radius / area)
    local w = active.weapon
    active.override.radius = baseRadius
    w.stBase.radius, w.st.radius = baseRadius, baseRadius
    w.R = baseRadius * area
    status.auraRadius = w.R
end

syncDamage = function()
    if status[guardKey] and (not damageHandlers.hurtPlayer or
        (sim.hurtPlayer ~= damageHandlers.hurtPlayer.original and sim.hurtPlayer ~= damageHandlers.hurtPlayer.guarded)) then
        status[guardKey] = false
        paint(guardKey)
        warn("[XP Magnet] No Damage unavailable: hurtPlayer is missing or changed")
    end
    setGuard(status[guardKey])
    if status["Instant Kill"] then
        if sim.hitEnemy == hitEnemy then sim.hitEnemy = instantKill end
        if dmgMulHooked and type(dmgMul) == "function" and sim.dmgMul == dmgMul then
            sim.dmgMul = dmgMulHooked
        end
    else
        if sim.hitEnemy == instantKill then sim.hitEnemy = hitEnemy end
        if dmgMulHooked and sim.dmgMul == dmgMulHooked then
            sim.dmgMul = dmgMul
        end
    end
end

local pulledChests = setmetatable({}, {__mode = "k"})

-- ===== Magnet (Solo + Coop) =====
local function magnet(state, ...)
    local gems = state.gems
    local player = state.player
    if active and (not status[skillKey] or player ~= active.player
        or player.dead or player.weapons ~= active.list or not table.find(active.list, active.weapon)) then
        restoreSkills()
    end
    if type(state) == "table" then
        if status[skillKey] then
            local ok, err = pcall(updateAura, state)
            if not ok then
                restoreSkills()
                status[skillKey] = false
                paint(skillKey)
                showMode()
                warn("[XP Magnet] Holy Aura disabled", err)
            end
        end
        trackRound(state)
        status.before = status.before or player.xp
        status.xp = player.xp
        status.remaining = gems and #gems or 0
        status.gold = player.gold
        if not (status.XP or status.Coins or status.Chest) then
            return update(state, ...)
        end
        for _, gem in ipairs(gems or {}) do
            if status.XP and gem.home == false and type(gem.v) == "number" and gem.v > 0 then
                gem.home = true
                status.pulled += 1
            end
        end
        if status.Coins or status.Chest then
            for _, drop in pairs(state.drops or {}) do
                if status.Coins and drop.kind == "coin" and drop.home == false then
                    drop.home = true
                    status.coins += 1
                elseif status.Chest and drop.kind == "chest" then
                    drop.x, drop.y = player.x, player.y
                    drop.ox, drop.oy = player.x, player.y
                    drop.z, drop.vz, drop.vx, drop.vy = 0, 0, 0, 0
                    drop.home = false
                    if not pulledChests[drop] then
                        pulledChests[drop] = true
                        status.chests += 1
                    end
                end
            end
        end
    end
    return update(state, ...)
end

env.StopXPMagnet = function()
    restoreSkills()
    setGuard(false)
    if sim.hitEnemy == instantKill then sim.hitEnemy = hitEnemy end
    if dmgMulHooked and sim.dmgMul == dmgMulHooked then sim.dmgMul = dmgMul end
    if sim.updGems == magnet then sim.updGems = update end
    if updateCoop and sim.updGemsCoop == magnet then sim.updGemsCoop = updateCoop end
    move:Disconnect()
    results:Disconnect()
    release:Disconnect()
    blur:Disconnect()
    gui:Destroy()
    env.PSXPMagnet = nil
    env.StopXPMagnet = nil
end
close.Activated:Connect(env.StopXPMagnet)
gui.Parent = playerGui
sim.updGems = magnet
if updateCoop then sim.updGemsCoop = magnet end
syncDamage()
showMode()
print("[XP Magnet] v4 ON | Solo+Coop | IK multi-hook (hitEnemy + dmgMul)")
