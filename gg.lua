-- Pixel Survivors Nocturne | Instant Kill (Coop)
assert(game.PlaceId == 78985652277148, "Open game first")
local sim = require(game:GetService("ReplicatedStorage").Shared.Sim.Game)
local orig = sim.hitEnemy
local busy = false

local function alive(e) return type(e)=="table" and not e.dead and type(e.hp)=="number" and e.hp>0 end

sim.hitEnemy = function(state, e, dmg, ...)
    if busy then return orig(state, e, dmg, ...) end
    if type(state)=="table" and alive(e) and type(dmg)=="number" and dmg>0 then
        busy = true
        local r = table.pack(orig(state, e, math.max(dmg, math.ceil(e.hp)*10000), ...))
        local i=0
        while alive(e) and i<6 do i=i+1; task.wait(0.02); if not alive(e) then break end; r=table.pack(orig(state, e, math.ceil(e.hp)*10000, ...)) end
        if alive(e) then e.hp=0; e.dead=true end
        busy = false
        return table.unpack(r,1,r.n)
    end
    return orig(state, e, dmg, ...)
end
print("[IK] Coop Instant Kill ON (friend must run this too)")
