local RS = game:GetService("ReplicatedStorage")
local PSCoop = RS.PSCoop

PSCoop.OnClientEvent:Connect(function(pkt)
    if type(pkt) == "table" then
        print("[RECV PSCoop] op=", pkt.op, "keys=", (function()
            local k = {}; for x in pairs(pkt) do table.insert(k, x) end; return table.concat(k, ",")
        end)())
    end
end)

local oldNamecall
oldNamecall = hookmetamethod(game, "__namecall", function(self, ...)
    if self == PSCoop and getnamecallmethod() == "FireServer" then
        local pkt = (...)
        if type(pkt) == "table" then
            print("[SEND PSCoop] op=", pkt.op)
        end
    end
    return oldNamecall(self, ...)
end)

print("[Test] PSCoop both-way monitor ON - attack enemy in coop")
