-- The window: the slash command opens and closes it, the live counts and their colors, each tab's table, sorting,
-- and settings changed from chat showing in it.
local check, Capture, Window = MOCK.check, NS.Capture, NS.Window
local C = NS.Style.colors

local function tick(seconds)
	local f = Window.Frame()
	MOCK.time = MOCK.time + seconds
	f.scripts.OnUpdate(f, seconds)
end

local function cellText(view, row, col)
	local r = view.rows[row]
	return r.shown and r.cells[col].text or nil
end

-- /traffic toggles the window
SlashCmdList.ADDONTRAFFIC("")
check("/traffic opens the window", Window.IsShown())
check("Escape closes it", UISpecialFrames[#UISpecialFrames] == "AddonTrafficFrame")
check("it opens on the Addons tab", Window.views.addons.frame.shown and not Window.views.messages.frame.shown)
check("empty before any traffic", Window.views.addons.empty.text == "No addon messages yet.")
SlashCmdList.ADDONTRAFFIC("")
check("/traffic again closes it", not Window.IsShown())

-- traffic shows on the next refresh, busiest prefix first
NS.db.warnAt = 3
SlashCmdList.ADDONTRAFFIC("")
MOCK.time = 1000
MOCK.Send("Busy", "a|b", "GUILD", nil, "BusyAddon/Main.lua")
MOCK.Send("Busy", "x", "GUILD", nil, "BusyAddon/Main.lua")
MOCK.Send("Calm", "x", "WHISPER", "Friend", "CalmAddon/Main.lua")
tick(0.25)
local addons = Window.views.addons
check("the busiest prefix is first", cellText(addons, 1, 1) == "BusyAddon" and cellText(addons, 1, 3) == "2")
check("then the next", cellText(addons, 2, 2) == "Calm")
check("Last Second shows three", Window.Frame().second.text == 3)
check("at the Warn At count it's red", Window.Frame().second.color[1] == C.bad[1])
check("Last Minute shows three too", Window.Frame().minute.text == 3)
check("the minute isn't watched, so it's not red", Window.Frame().minute.color[1] == C.text[1])
check("Sent shows three", Window.Frame().sent.text == 3)

-- the count falls as the second passes; the minute's stays
tick(1.25)
check("a second later Last Second is zero", Window.Frame().second.text == 0)
check("Last Minute still holds them", Window.Frame().minute.text == 3)
check("Busiest Second stays", Window.Frame().peak.text == 3)
check("Busiest Minute too", Window.Frame().peakMinute.text == 3)

-- warning per minute colors the minute's counts instead
NS.db.per = 60
Window.Open()
check("watched per minute, Last Minute is red", Window.Frame().minute.color[1] == C.bad[1])
check("and Busiest Minute", Window.Frame().peakMinute.color[1] == C.bad[1])
check("the dropdown says so", Window.Frame().warnAt.label.text == "3 a Minute")
NS.db.per = 1

-- sorting by a column header
addons.headers[2].scripts.OnClick()
check("sorted by prefix, A to Z", cellText(addons, 1, 2) == "Busy" and cellText(addons, 2, 2) == "Calm")
addons.headers[2].scripts.OnClick()
check("again, Z to A", cellText(addons, 1, 2) == "Calm")

-- the Messages tab lists the newest first, with | shown as text
Window.tabs.messages.scripts.OnClick()
local messages = Window.views.messages
check("the Messages tab shows", messages.frame.shown and not addons.frame.shown)
check("newest first", cellText(messages, 1, 4) == "Calm" and cellText(messages, 1, 6) == "Friend")
check("| shows as text", cellText(messages, 3, 8) == "a||b")
check("sent messages say so", cellText(messages, 1, 2) == "Sent")
Capture.OnReceive("In", "y", "PARTY", "Friend")
tick(0.25)
check("received messages show on the next refresh", cellText(messages, 1, 2) == "Received")

-- the Mutes tab lists saved reports
Window.tabs.mutes.scripts.OnClick()
local mutes = Window.views.mutes
check("no reports yet", mutes.empty.text:find("No mutes seen") ~= nil)
UIErrorsFrame:AddMessage("You must wait 2 second(s) before speaking again.")
tick(0.25)
check("a report shows", cellText(mutes, 1, 2) == "3" and cellText(mutes, 1, 5):find("BusyAddon (Busy) 2", 1, true))

-- the minute's count empties a minute later
tick(60)
check("a minute later Last Minute is zero", Window.Frame().minute.text == 0)

-- settings changed from chat show in the window
SlashCmdList.ADDONTRAFFIC("warn 50")
tick(0.25)
check("/traffic warn sets the count", NS.db.warnAt == 50 and Window.Frame().warnAt.label.text == "50 a Second")
SlashCmdList.ADDONTRAFFIC("warn 80 minute")
tick(0.25)
check("/traffic warn n minute warns per minute", NS.db.warnAt == 80 and NS.db.per == 60
	and Window.Frame().warnAt.label.text == "80 a Minute")
SlashCmdList.ADDONTRAFFIC("warn 20")
check("without a unit the window stays", NS.db.warnAt == 20 and NS.db.per == 60)
SlashCmdList.ADDONTRAFFIC("warn 10 s")
check("s is a second", NS.db.warnAt == 10 and NS.db.per == 1)
SlashCmdList.ADDONTRAFFIC("warn 5 fortnight")
check("an unknown unit changes nothing", NS.db.warnAt == 10)
SlashCmdList.ADDONTRAFFIC("chat")
tick(0.25)
check("/traffic chat turns warnings off", NS.db.chatWarn == false and Window.Frame().chatWarn.on == false)

-- Reset clears the session but keeps the reports
Window.tabs.addons.scripts.OnClick()
SlashCmdList.ADDONTRAFFIC("reset")
tick(0.25)
check("reset empties the table", not addons.rows[1].shown and Window.Frame().sent.text == 0)
check("mute reports stay", #NS.db.mutes == 1)
SlashCmdList.ADDONTRAFFIC("clearmutes")
check("clearmutes deletes them", #NS.db.mutes == 0)

-- /traffic mutes opens on that tab
Window.Frame():Hide()
SlashCmdList.ADDONTRAFFIC("mutes")
check("/traffic mutes opens the Mutes tab", Window.IsShown() and mutes.frame.shown)
