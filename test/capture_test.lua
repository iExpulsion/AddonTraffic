-- Capture: who sent each addon message, the rolling one-second counts, received messages, chat warnings and the
-- reports saved when the server mutes chat.
local check, Capture = MOCK.check, NS.Capture

local function row(prefix)
	for _, r in ipairs(Capture.rows) do
		if r.prefix == prefix then return r end
	end
end

local function at(t) MOCK.time = t end

-- a send goes through to the game and is credited to the addon file that made it
at(100)
MOCK.Send("SComp", "S;1;9129", "GUILD", nil, "SynastriaCompanion/Friends.lua")
check("the game's SendAddonMessage still runs", MOCK.addonSent == 1)
check("one row for the prefix", row("SComp") ~= nil and row("SComp").sent == 1)
check("credited to the calling addon", row("SComp").addon == "SynastriaCompanion")
check("bytes count the prefix, the tab and the text", row("SComp").bytesOut == #"SComp" + 1 + #"S;1;9129")

-- a send through an embedded library is credited to the addon that called the library
MOCK.Send("WA2", "hello", "PARTY", nil, "Details/Libs/ChatThrottleLib/ChatThrottleLib.lua",
	"Details/Libs/AceComm-3.0/AceComm-3.0.lua", "WeakAuras/Transmission.lua")
check("library calls go to the addon that made them", row("WA2").addon == "WeakAuras")

-- a library's queue sending later, with no addon on the stack, keeps the prefix's known addon
MOCK.Send("WA2", "queued", "PARTY", nil, "Details/Libs/ChatThrottleLib/ChatThrottleLib.lua")
check("queued library sends keep the prefix's addon", row("WA2").addon == "WeakAuras" and row("WA2").sent == 2)

-- an unknown prefix sent only from a library is credited to the library's addon
MOCK.Send("LibX", "x", "WHISPER", "Friend", "Details/Libs/ChatThrottleLib/ChatThrottleLib.lua")
check("library-only sends fall back to the library's folder", row("LibX").addon == "Details")

-- the game's own UI and stacks with no addon in them
MOCK.stack = [[Interface\FrameXML\ChatFrame.lua:10: in function `x']]
SendAddonMessage("BLZ", "x", "GUILD")
check("FrameXML calls are the game's UI", row("BLZ").addon == "Game UI")
MOCK.stack = "[C]: ?\n"
SendAddonMessage("NOSTACK", "x", "GUILD")
check("no addon on the stack is Unknown", row("NOSTACK").addon == "Unknown")

-- two addons sharing a prefix are both named
MOCK.Send("SComp", "x", "GUILD", nil, "OtherAddon/Main.lua")
check("a shared prefix names both addons", row("SComp").addon == "OtherAddon, SynastriaCompanion")

-- the rolling second: sends after now - 1
Capture.Reset()
check("reset clears the rows", #Capture.rows == 0 and Capture.sent == 0 and Capture.peak == 0)
for i = 0, 4 do
	at(200 + i / 10)
	MOCK.Send("A", "x", "GUILD", nil, "A/A.lua")
end
check("five sends within a second", Capture.CountSince(200.4 - 1) == 5)
check("the session peak is five", Capture.peak == 5)
check("the prefix's peak is five", row("A").peak == 5)
check("only the newest two are within a second of 201.25", Capture.CountSince(201.25 - 1) == 2)

-- the minute's window keeps sends for 60 seconds, per prefix too
Capture.Reset()
for i = 0, 9 do
	at(220 + i * 5)
	MOCK.Send("M", "x", "GUILD", nil, "M/M.lua")
end
check("ten sends 5 s apart are ten within a minute", Capture.Live(60) == 10 and Capture.Live(1) == 1)
check("the session's busiest minute", Capture.peakMinute == 10 and Capture.peak == 1)
check("the prefix's busiest minute", row("M").peakMinute == 10 and row("M").inMinute == 10)
at(295.5)
check("sends older than a minute leave it", Capture.Live(60) == 6 and row("M").inMinute == 6)
at(400)
check("all gone after a quiet minute", Capture.Live(60) == 0 and row("M").inMinute == 0)
check("the busiest minute of a span", Capture.Busiest(0, 60) == 10)

-- a burst across a server second's tick still counts as one rolling second
Capture.Reset()
at(300.9) MOCK.Send("B", "x", "GUILD", nil, "B/B.lua")
at(301.1) MOCK.Send("B", "x", "GUILD", nil, "B/B.lua")
at(303) MOCK.Send("B", "x", "GUILD", nil, "B/B.lua")
check("sends 0.2 s apart across a tick share a rolling second", Capture.Busiest(299) == 2)
check("the busiest second after 301 has one", Capture.Busiest(301) == 1)

-- received messages count, the player's own echoes don't
Capture.Reset()
Capture.OnReceive("SComp", "S;1;1", "GUILD", "Friend")
Capture.OnReceive("SComp", "S;1;1", "GUILD", MOCK.player)
check("received from others counts", row("SComp").received == 1 and Capture.received == 1)
check("a prefix only received has no addon", row("SComp").addon == "")

-- the log keeps newest first
local recent = Capture.Recent({})
check("the log holds the received message", #recent == 1 and recent[1].dir == "in" and recent[1].who == "Friend")
MOCK.Send("C", "out", "WHISPER", "Friend", "C/C.lua")
recent = Capture.Recent(recent)
check("newest first", recent[1].prefix == "C" and recent[2].prefix == "SComp")

-- the log keeps the last 500 and reuses its entries
Capture.Reset()
for i = 1, 520 do MOCK.Send("D", tostring(i), "GUILD", nil, "D/D.lua") end
recent = Capture.Recent(recent)
check("the log holds 500", #recent == 500 and recent[1].text == "520" and recent[500].text == "21")

-- more sends in a minute than the ring holds count up to its size
Capture.Reset()
NS.db.chatWarn = false
at(1500)
for _ = 1, 2100 do MOCK.Send("R", "x", "GUILD", nil, "R/R.lua") end
check("a full ring counts what it holds", Capture.Live(60) == 2048 and row("R").inMinute == 2048)
NS.db.chatWarn = true

-- a chat warning once the count is reached, then not again for 30 seconds
Capture.Reset()
NS.db.warnAt, NS.db.chatWarn = 3, true
MOCK.lastMessage = nil
at(400)
for _ = 1, 3 do MOCK.Send("E", "x", "GUILD", nil, "Spammy/Spam.lua") end
check("warns at the threshold", MOCK.lastMessage and MOCK.lastMessage:find("3 addon messages within one second") ~= nil)
check("the warning names the addon", MOCK.lastMessage:find("Spammy (E) 3", 1, true) ~= nil)
MOCK.lastMessage = nil
at(410)
for _ = 1, 3 do MOCK.Send("E", "x", "GUILD", nil, "Spammy/Spam.lua") end
check("no second warning within 30 seconds", MOCK.lastMessage == nil)
at(450)
for _ = 1, 3 do MOCK.Send("E", "x", "GUILD", nil, "Spammy/Spam.lua") end
check("warns again after 30 seconds", MOCK.lastMessage ~= nil)
NS.db.chatWarn = false
MOCK.lastMessage = nil
at(500)
for _ = 1, 3 do MOCK.Send("E", "x", "GUILD", nil, "Spammy/Spam.lua") end
check("no warning with chat warnings off", MOCK.lastMessage == nil)

-- warning per minute, a mute report covers the minute before
Capture.Reset()
NS.db.per = 60
at(505) MOCK.Send("P", "x", "GUILD", nil, "Slow/Slow.lua")
at(540) UIErrorsFrame:AddMessage("You must wait 1 second(s) before speaking again.")
check("the report looks back a minute", NS.db.mutes[1].span == 60 and NS.db.mutes[1].total == 1)

-- warning per minute
Capture.Reset()
NS.db.warnAt, NS.db.chatWarn = 5, true
for i = 1, 5 do
	at(540 + i * 5)
	MOCK.Send("N", "x", "GUILD", nil, "Slow/Slow.lua")
end
check("warns at the count within a minute", MOCK.lastMessage
	and MOCK.lastMessage:find("5 addon messages within one minute. Most from: Slow (N) 5", 1, true) ~= nil)
NS.db.warnAt, NS.db.per = 10, 1

-- the mute notice saves what was sent in the 15 seconds before
Capture.Reset()
wipe(NS.db.mutes)
at(580) MOCK.Send("OLD", "x", "GUILD", nil, "Old/Old.lua")
at(600)
for _ = 1, 4 do MOCK.Send("F", "x", "GUILD", nil, "Spammy/Spam.lua") end
MOCK.Send("G", "x", "GUILD", nil, "Quiet/Quiet.lua")
at(605)
SendChatMessage("hello", "SAY")
UIErrorsFrame:AddMessage("You must wait 3 second(s) before speaking again.")
local m = NS.db.mutes[1]
check("a mute report is saved", m ~= nil and #NS.db.mutes == 1)
check("it counts the last 15 seconds", m.total == 5)
check("its busiest second", m.busiest == 5)
check("it counts chat lines", m.chat == 1)
-- The report says which character it happened on: name and class, since characters can share a name.
check("its character", m.character == "Lich" and m.class == "Death Knight")
check("its sources, most first", m.sources[1].addon == "Spammy" and m.sources[1].count == 4
	and m.sources[2].prefix == "G")
check("it says so in chat", MOCK.lastMessage:find("Your chat was muted") ~= nil)
check("other messages are ignored", (function()
	UIErrorsFrame:AddMessage("Not enough rage")
	return #NS.db.mutes == 1
end)())

-- notices repeated while muted make one report; a later mute makes another, from CHAT_MSG_SYSTEM too
at(610)
MOCK.Fire("CHAT_MSG_SYSTEM", "You must wait 1 second(s) before speaking again.")
check("a repeat within 15 seconds adds nothing", #NS.db.mutes == 1)
at(640)
MOCK.Fire("CHAT_MSG_SYSTEM", "You must wait 2 second(s) before speaking again.")
check("a later mute adds a report, newest first", #NS.db.mutes == 2 and NS.db.mutes[1].total == 0)

-- at most 20 reports are kept
for i = 1, 25 do
	at(700 + i * 20)
	UIErrorsFrame:AddMessage("You must wait 1 second(s) before speaking again.")
end
check("20 reports kept", #NS.db.mutes == NS.MAX_MUTES)

-- CHAT_MSG_ADDON reaches the receive count
Capture.Reset()
MOCK.Fire("CHAT_MSG_ADDON", "H", "x", "PARTY", "Friend")
check("CHAT_MSG_ADDON is counted", row("H") ~= nil and row("H").received == 1)

-- an addon that replaces SendAddonMessage with a counter of its own (TheJournal does) sits between every later caller
-- and the hook; the outer hook added after login credits the real caller
Capture.Reset()
MOCK.Wrap("TheJournal/Core.lua:2396")
local journal = SendAddonMessage
MOCK.Fire("PLAYER_LOGIN")
MOCK.Send("SComp", "S;1;1", "GUILD", nil, "SynastriaCompanion/Friends.lua")
check("a send through another addon's replacement goes to its caller", row("SComp").addon == "SynastriaCompanion")
check("and is counted once", row("SComp").sent == 1 and Capture.sent == 1)
check("the log has the caller too", Capture.Recent({})[1].addon == "SynastriaCompanion")
check("the replacement's line is learned", Capture.passThrough[ [[TheJournal\Core.lua:2396]] ] == true)

-- the replacing addon's own sends are still its own
MOCK.Send("DJ_ATTUNE", "x", "GUILD", nil, "TheJournal/Core.lua:156")
check("the replacing addon's own sends are its", row("DJ_ATTUNE").addon == "TheJournal")

-- an addon that kept its own copy of the replacement never reaches the outer hook; the learned line still lets it
-- be credited
MOCK.From(function() journal("LATE", "x", "GUILD") end, "LateAddon/Main.lua")
check("a kept copy of the replacement still credits its caller", row("LATE").addon == "LateAddon")

-- a replacement made after login is hooked again on the next send
MOCK.Wrap("Lod/Hook.lua:5")
MOCK.Send("FIRST", "x", "GUILD", nil, "Caller/Main.lua")
MOCK.Send("SECOND", "x", "GUILD", nil, "Caller/Main.lua")
check("a later replacement is seen past from the next send", row("SECOND").addon == "Caller")
check("sends through two replacements count once", row("SECOND").sent == 1)
