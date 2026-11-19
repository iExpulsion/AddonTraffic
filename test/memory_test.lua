-- Garbage while idle: with no addon messages going out, every frame's OnUpdate (the open window's included) must
-- make none.
local check = MOCK.check
local FRAME = 1 / 60

local function frames(n)
	for _ = 1, n do
		MOCK.time = MOCK.time + FRAME
		for _, f in ipairs(MOCK.created) do
			if f.shown and f.scripts.OnUpdate then f.scripts.OnUpdate(f, FRAME) end
		end
	end
end

-- KB of garbage over n frames, after as many to warm up. A full collection makes the collector's own tables grow back
-- once, so two windows are measured and the smaller counts: garbage made every frame shows in both.
local function Garbage(n)
	frames(n)
	collectgarbage("collect")
	collectgarbage("stop")
	local made
	for _ = 1, 2 do
		local before = collectgarbage("count")
		frames(n)
		made = math.min(made or math.huge, collectgarbage("count") - before)
	end
	collectgarbage("restart")
	return made
end

-- traffic, then the window open on each tab for a minute of frames with nothing new arriving
MOCK.time = 5000
for i = 1, 30 do MOCK.Send("P" .. i % 5, "x", "GUILD", nil, "Some/Addon.lua") end
NS.Capture.OnReceive("In", "y", "PARTY", "Friend")
UIErrorsFrame:AddMessage("You must wait 2 second(s) before speaking again.")
for _, tab in ipairs({ "addons", "messages", "mutes" }) do
	NS.Window.Open(tab)
	local kb = Garbage(3600)
	check(("the open window on %s makes none"):format(tab), kb < 1)
	print(("      %.2f KB a minute"):format(kb))
end

-- with the window closed
NS.Window.Frame():Hide()
local closed = Garbage(3600)
check("closed, nothing makes any", closed < 1)
print(("      %.2f KB a minute"):format(closed))
