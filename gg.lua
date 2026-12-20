-- Pixel Survivors Nocturne | Instant Kill (Coop)
-- Stop: getgenv().StopIK()
assert(game.PlaceId == 78985652277148, "Open Pixel Survivors Nocturne first")
local env = getgenv()
local sim = require(game:GetService("ReplicatedStorage").Shared.Sim.Game)
assert(type(sim.hitEnemy) == "function" and not table.isfrozen(sim), "Unsupported game version")
if env.StopIK then env.StopIK() end

local orig = sim.hitEnemy
local origMul = sim.dmgMul
local on, busy, count = true, false, 0

local function alive(e)
    return type(e) == "table" and not e.dead and type(e.hp) == "number" and e.hp > 0
end

local function kill(state, e, dmg, ...)
    local r = table.pack(orig(state, e, math.max(dmg, math.ceil(e.hp) * 10000), ...))
    local i = 0
    while alive(e) and i < 6 do
        i = i + 1
        task.wait(0.02)
        if not alive(e) then break end
        r = table.pack(orig(state, e, math.ceil(e.hp) * 10000, ...))
    end
    if alive(e) then
        e.hp = 0
        e.dead = true
    end
    return table.unpack(r, 1, r.n)
end

sim.hitEnemy = function(state, e, dmg, ...)
    if busy then
        return orig(state, e, dmg, ...)
    end
    count = count + 1
    if count <= 10 then
        print("[IK] #" .. count .. " | hp=" .. tostring(e and e.hp) .. " | dmg=" .. tostring(dmg))
    end
    if on and type(state) == "table" and alive(e) and type(dmg) == "number" and dmg > 0 then
        busy = true
        local ok, res = pcall(kill, state, e, dmg, ...)
        busy = false
        if ok then
            return res
        end
        warn("[IK] err:", res)
    end
    return orig(state, e, dmg, ...)
end

local mulHook
if type(origMul) == "function" then
    mulHook = function(state, base, ...)
        local m = origMul(state, base, ...)
        if on and type(state) == "table" and type(m) == "number" then
            return math.max(m, 10000)
        end
        return m
    end
    sim.dmgMul = mulHook
end

env.StopIK = function()
    on = false
    if sim.hitEnemy ~= orig then
        sim.hitEnemy = orig
    end
    if mulHook and sim.dmgMul == mulHook then
        sim.dmgMul = origMul
    end
    env.StopIK = nil
    print("[IK] stopped (calls=" .. count .. ")")
end

print("[IK] Coop Instant Kill ON")
