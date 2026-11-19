local _, NS = ...

local HELP = {
	"/traffic: show or hide the window",
	"/traffic addons | messages | mutes: open a tab",
	"/traffic warn <n>: warn when n addon messages go out within one second",
	"/traffic chat: turn the chat warning on or off",
	"/traffic reset: clear this session's counts and messages",
	"/traffic clearmutes: delete the saved mute reports",
}

local TABS = { addons = true, messages = true, mutes = true }

function NS.Command(msg)
	local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
	local n = tonumber(arg)
	if cmd == "" then
		NS.Window.Toggle()
	elseif TABS[cmd] then
		NS.Window.Open(cmd)
	elseif cmd == "warn" and n and n >= 1 then
		NS.db.warnAt = math.floor(n)
		NS.Capture.dirty = true
		NS.Print(("Warning at %d addon messages within one second."):format(NS.db.warnAt))
	elseif cmd == "chat" then
		NS.db.chatWarn = not NS.db.chatWarn
		NS.Capture.dirty = true
		NS.Print(NS.db.chatWarn and "Chat warnings on." or "Chat warnings off.")
	elseif cmd == "reset" then
		NS.Capture.Reset()
		NS.Print("Session counts and messages cleared.")
	elseif cmd == "clearmutes" then
		wipe(NS.db.mutes)
		NS.Capture.dirty = true
		NS.Print("Mute reports deleted.")
	else
		for _, line in ipairs(HELP) do NS.Print(line) end
	end
end

SLASH_ADDONTRAFFIC1 = "/traffic"
SLASH_ADDONTRAFFIC2 = "/addontraffic"
SlashCmdList.ADDONTRAFFIC = NS.Command
