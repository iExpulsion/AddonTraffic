local ADDON, NS = ...

NS.name = ADDON
NS.title = "AddonTraffic"
NS.version = GetAddOnMetadata(ADDON, "Version") or "dev"

NS.DEFAULTS = { warnAt = 10, per = 1, chatWarn = true }
NS.MAX_MUTES = 20

function NS.Print(text)
	DEFAULT_CHAT_FRAME:AddMessage("|cffff9a2eAddonTraffic|r: " .. text)
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(self, _, name)
	if name == ADDON then
		self:UnregisterEvent("ADDON_LOADED")
		AddonTrafficDB = AddonTrafficDB or {}
		local db = AddonTrafficDB
		for k, v in pairs(NS.DEFAULTS) do
			if db[k] == nil then db[k] = v end
		end
		db.mutes = db.mutes or {}
		NS.db = db
	end
end)
