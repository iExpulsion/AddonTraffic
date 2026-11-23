local ADDON, NS = ...

-- Every addon message this client sends or receives, by prefix. AzerothCore mutes a character's chat once too many
-- of its addon messages (every addon's together) reach the server within one second of its clock, or within a
-- minute on servers set that way. That clock isn't visible here, so the busiest rolling second and minute stand in
-- for the server's count: no server second or minute can hold more.
local Capture = { rows = {}, log = {}, sent = 0, received = 0, peak = 0, peakMinute = 0, dirty = false }
NS.Capture = Capture

local LOG_SIZE = 500
local RING = 2048
local CHAT_RING = 128
Capture.HISTORY = 15
local MUTE_REPEAT = 15
local WARN_EVERY = 30
local UNKNOWN = "Unknown"
local MUTE_TEXT = "before speaking again"

local function setting(key)
	return (NS.db or NS.DEFAULTS)[key]
end

-- rows by prefix: { prefix, addon (every sender's name, joined), owner (the last one not seen through a library),
-- addons = { [name] = sends credited }, sent, received, bytesOut, bytesIn, lastSent, lastReceived (time()),
-- inSecond, inMinute (sends now within each window), peak, peakMinute }
local byPrefix = {}

local function rowFor(prefix)
	local row = byPrefix[prefix]
	if not row then
		row = { prefix = prefix, addon = "", addons = {}, sent = 0, received = 0, bytesOut = 0, bytesIn = 0,
			inSecond = 0, inMinute = 0, peak = 0, peakMinute = 0 }
		byPrefix[prefix] = row
		Capture.rows[#Capture.rows + 1] = row
	end
	return row
end

local names = {}
local function credit(row, name, delta)
	local before = row.addons[name]
	local after = (before or 0) + delta
	row.addons[name] = after > 0 and after or nil
	if before == nil or after <= 0 then
		wipe(names)
		for n in pairs(row.addons) do names[#names + 1] = n end
		table.sort(names)
		row.addon = table.concat(names, ", ")
	end
end

-- Recent sends, newest at head: when each went out and its row. Big enough for HISTORY seconds of heavy traffic.
local times, owners = {}, {}
for i = 1, RING do times[i], owners[i] = 0, false end
local head, filled = 0, 0

local chatTimes = {}
for i = 1, CHAT_RING do chatTimes[i] = 0 end
local chatHead, chatFilled = 0, 0

-- Sends after t0 (of one row, when given).
local function countSince(t0, row)
	local n, i = 0, head
	for _ = 1, filled do
		if times[i] <= t0 then break end
		if not row or owners[i] == row then n = n + 1 end
		i = i == 1 and RING or i - 1
	end
	return n
end
Capture.CountSince = countSince

local function chatSince(t0)
	local n, i = 0, chatHead
	for _ = 1, chatFilled do
		if chatTimes[i] <= t0 then break end
		n = n + 1
		i = i == 1 and CHAT_RING or i - 1
	end
	return n
end

-- The sends within the last second and minute, kept as the ring moves: n of them ending at head, oldest at tail. live
-- and peak name the row fields (and the Capture field for the peak) they keep.
local SECOND = { span = 1, live = "inSecond", peak = "peak", n = 0, tail = 1 }
local MINUTE = { span = 60, live = "inMinute", peak = "peakMinute", n = 0, tail = 1 }
local WINDOWS = { SECOND, MINUTE }
Capture.windows = { [1] = SECOND, [60] = MINUTE }

local function drop(w)
	local row = owners[w.tail]
	row[w.live] = row[w.live] - 1
	w.n, w.tail = w.n - 1, w.tail % RING + 1
end

local function expire(w, now)
	while w.n > 0 and times[w.tail] <= now - w.span do drop(w) end
end

-- Sends within the last span seconds (1 or 60).
function Capture.Live(span)
	local w = Capture.windows[span]
	expire(w, GetTime())
	return w.n
end

local function push(now, row)
	head = head % RING + 1
	filled = math.min(filled + 1, RING)
	for _, w in ipairs(WINDOWS) do
		if w.n == RING then drop(w) end
	end
	times[head], owners[head] = now, row
	for _, w in ipairs(WINDOWS) do
		expire(w, now)
		if w.n == 0 then w.tail = head end
		w.n = w.n + 1
		row[w.live] = row[w.live] + 1
		if row[w.live] > row[w.peak] then row[w.peak] = row[w.live] end
		if w.n > Capture[w.peak] then Capture[w.peak] = w.n end
	end
end

-- The most sends within any span seconds (one by default) after t0.
local function busiest(t0, span)
	span = span or 1
	local k = countSince(t0)
	local best, lo = 0, 0
	for p = 0, k - 1 do
		local t = times[(head - k + p) % RING + 1]
		while times[(head - k + lo) % RING + 1] <= t - span do lo = lo + 1 end
		if p - lo + 1 > best then best = p - lo + 1 end
	end
	return best
end
Capture.Busiest = busiest

-- The rows that sent after t0, most sends first: { { row, count } }, at most limit of them.
local function topSources(t0, limit)
	local counts, i = {}, head
	for _ = 1, filled do
		if times[i] <= t0 then break end
		local row = owners[i]
		counts[row] = (counts[row] or 0) + 1
		i = i == 1 and RING or i - 1
	end
	local out = {}
	for row, n in pairs(counts) do out[#out + 1] = { row = row, count = n } end
	table.sort(out, function(a, b)
		if a.count ~= b.count then return a.count > b.count end
		return a.row.prefix < b.row.prefix
	end)
	for j = #out, limit + 1, -1 do out[j] = nil end
	return out
end
Capture.TopSources = topSources

local function describe(sources)
	local parts = {}
	for _, s in ipairs(sources) do
		parts[#parts + 1] = ("%s (%s) %d"):format(s.row.addon ~= "" and s.row.addon or UNKNOWN, s.row.prefix, s.count)
	end
	return table.concat(parts, ", ")
end
Capture.Describe = describe

-- Recent messages, oldest overwritten first: { t, clock, dir ("out" or "in"), prefix, text, channel, who, addon, size }
for i = 1, LOG_SIZE do Capture.log[i] = { t = 0 } end
local logHead, logFilled = 0, 0

local function logEntry(dir, prefix, text, channel, who, addon, size)
	logHead = logHead % LOG_SIZE + 1
	logFilled = math.min(logFilled + 1, LOG_SIZE)
	local e = Capture.log[logHead]
	e.t, e.clock, e.dir, e.prefix, e.text = GetTime(), time(), dir, prefix, text
	e.channel, e.who, e.addon, e.size = channel, who or "", addon or "", size
	return e
end

-- Fills out with the logged messages, newest first, and clears what's past them.
function Capture.Recent(out)
	local i = logHead
	for n = 1, logFilled do
		out[n] = Capture.log[i]
		i = i == 1 and LOG_SIZE or i - 1
	end
	for n = #out, logFilled + 1, -1 do out[n] = nil end
	return out
end

local function isLibrary(path)
	local p = path:lower()
	return (p:find("^libs?\\") or p:find("^libraries\\") or p:find("\\libs?\\") or p:find("\\libraries\\")
		or p:find("chatthrottlelib", 1, true)) ~= nil
end

-- Stack lines ("Folder\File.lua:123") inside functions other addons put in place of SendAddonMessage that call the
-- one before them, such as a message counter. They're passed over when finding who sent.
local passThrough = {}
Capture.passThrough = passThrough

local FRAME = "AddOns\\([^\\\n]+)\\([^:\n]+):(%d+)"

-- The addon folder whose code made a call, read from a debugstack: the first addon file that isn't inside a library
-- or a pass-through. Without one, the folder of the library that made it (an embedded library belongs to whichever
-- addon shipped the copy that loaded) and true.
function Capture.Caller(stack)
	local fallback
	local skipping = next(passThrough) ~= nil
	for folder, path, line in stack:gmatch(FRAME) do
		if folder ~= ADDON and not (skipping and passThrough[folder .. "\\" .. path .. ":" .. line]) then
			if not isLibrary(path) then return folder, false end
			fallback = fallback or folder
		end
	end
	if not fallback and stack:find("FrameXML", 1, true) then return "Game UI", false end
	return fallback, fallback ~= nil
end

local function resolve(row, caller, viaLibrary)
	return (not viaLibrary and caller) or row.owner or caller or UNKNOWN
end

-- The last send, until the outer hook (if any) has seen it: { row, entry, addon, stack, prefix, text, t }.
local pending = {}

-- Credits a send to another addon: the outer hook found its caller past a function that replaced SendAddonMessage.
-- The frames between the two stacks belong to that function, so later sends pass over them.
local function recredit(stack, caller, viaLibrary)
	local row = pending.row
	local addon = resolve(row, caller, viaLibrary)
	if addon ~= pending.addon then
		local outer = {}
		for folder, path, line in stack:gmatch(FRAME) do outer[folder .. "\\" .. path .. ":" .. line] = true end
		for folder, path, line in pending.stack:gmatch(FRAME) do
			if folder ~= ADDON then
				local key = folder .. "\\" .. path .. ":" .. line
				if outer[key] then break end
				passThrough[key] = true
			end
		end
		credit(row, pending.addon, -1)
		credit(row, addon, 1)
		if pending.entry.addon == pending.addon then pending.entry.addon = addon end
		pending.addon = addon
		Capture.dirty = true
	end
	pending.stack = stack
	if caller and not viaLibrary then row.owner = caller end
end

local lastWarn = -math.huge
local hooked

function Capture.Unit(span)
	return span == 60 and "minute" or "second"
end

-- How far back a mute report looks: the 15 seconds before the notice, or the minute when warning per minute.
function Capture.History()
	return math.max(Capture.HISTORY, setting("per") == 60 and 60 or 0)
end

-- Runs after the call has gone through every replacement inside it; with several outer hooks the outermost runs last
-- and has the caller's own stack.
function Capture.OnOuter(prefix, text)
	if pending.row and pending.prefix == prefix and pending.text == text and pending.t == GetTime() then
		local stack = debugstack(2)
		recredit(stack, Capture.Caller(stack))
	end
end

-- Hooks SendAddonMessage again when an addon has put its own function in place of it, so the outer hook sees calls
-- before they reach that function. Checked after every addon has loaded and on each send, for load-on-demand ones.
function Capture.Rehook()
	if SendAddonMessage ~= hooked then
		hooksecurefunc("SendAddonMessage", Capture.OnOuter)
		hooked = SendAddonMessage
	end
end

function Capture.OnSend(prefix, text, channel, target)
	prefix, text = tostring(prefix), tostring(text or "")
	local now = GetTime()
	local row = rowFor(prefix)
	local stack = debugstack(2)
	local caller, viaLibrary = Capture.Caller(stack)
	local addon = resolve(row, caller, viaLibrary)
	if caller and not viaLibrary then row.owner = caller end
	credit(row, addon, 1)
	local size = #prefix + 1 + #text
	row.sent, row.bytesOut, row.lastSent = row.sent + 1, row.bytesOut + size, time()
	Capture.sent = Capture.sent + 1

	push(now, row)

	pending.row, pending.entry, pending.addon, pending.stack = row, logEntry("out", prefix, text, channel, target,
		addon, size), addon, stack
	pending.prefix, pending.text, pending.t = prefix, text, now
	Capture.Rehook()
	Capture.dirty = true
	local per = Capture.windows[setting("per")] or SECOND
	if per.n >= setting("warnAt") and setting("chatWarn") and now - lastWarn >= WARN_EVERY then
		lastWarn = now
		NS.Print(("%d addon messages within one %s. Most from: %s."):format(per.n, Capture.Unit(per.span),
			describe(topSources(now - per.span, 3))))
	end
end

function Capture.OnReceive(prefix, text, channel, sender)
	if sender ~= UnitName("player") then
		prefix, text = tostring(prefix), tostring(text or "")
		local row = rowFor(prefix)
		local size = #prefix + 1 + #text
		row.received, row.bytesIn, row.lastReceived = row.received + 1, row.bytesIn + size, time()
		Capture.received = Capture.received + 1
		logEntry("in", prefix, text, channel, sender, row.addon, size)
		Capture.dirty = true
	end
end

function Capture.OnChat()
	chatHead = chatHead % CHAT_RING + 1
	chatFilled = math.min(chatFilled + 1, CHAT_RING)
	chatTimes[chatHead] = GetTime()
end

-- The server's "You must wait ... before speaking again" shows only when the player next types in chat, which can be
-- seconds after the burst that set the mute, so the report covers the seconds before (Capture.History). A mute lasts
-- 10 seconds by default and every line typed meanwhile repeats the notice, so one report covers them.
local lastMute = -math.huge
function Capture.OnNotice(text)
	local now = GetTime()
	if type(text) == "string" and text:find(MUTE_TEXT, 1, true) and now - lastMute >= MUTE_REPEAT then
		lastMute = now
		local span = Capture.History()
		local t0 = now - span
		local sources = {}
		for _, s in ipairs(topSources(t0, 10)) do
			sources[#sources + 1] = { addon = s.row.addon ~= "" and s.row.addon or UNKNOWN, prefix = s.row.prefix,
				count = s.count }
		end
		local report = { at = time(), text = text, span = span, total = countSince(t0), busiest = busiest(t0),
			chat = chatSince(t0), sources = sources, character = UnitName("player"), class = (UnitClass("player")) }
		local mutes = NS.db and NS.db.mutes or {}
		table.insert(mutes, 1, report)
		for i = #mutes, NS.MAX_MUTES + 1, -1 do mutes[i] = nil end
		NS.Print(("Your chat was muted. In the %d seconds before: %d addon messages, at most %d within one second%s.")
			:format(span, report.total, report.busiest,
				#sources > 0 and (". Most from: " .. describe(topSources(t0, 3))) or ""))
		Capture.dirty = true
	end
end

function Capture.Reset()
	wipe(Capture.rows)
	wipe(byPrefix)
	filled, logFilled, chatFilled = 0, 0, 0
	for _, w in ipairs(WINDOWS) do w.n = 0 end
	Capture.sent, Capture.received, Capture.peak, Capture.peakMinute = 0, 0, 0, 0
	Capture.dirty = true
end

-- Hooked at load, before other addons keep their own copy of SendAddonMessage: the ! in the folder name loads this
-- addon first.
hooksecurefunc("SendAddonMessage", Capture.OnSend)
hooked = SendAddonMessage
hooksecurefunc("SendChatMessage", Capture.OnChat)
hooksecurefunc(UIErrorsFrame, "AddMessage", function(_, text) Capture.OnNotice(text) end)

local events = CreateFrame("Frame")
events:RegisterEvent("CHAT_MSG_ADDON")
events:RegisterEvent("CHAT_MSG_SYSTEM")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(_, event, a1, a2, a3, a4)
	if event == "CHAT_MSG_ADDON" then
		Capture.OnReceive(a1, a2, a3, a4)
	elseif event == "PLAYER_LOGIN" then
		Capture.Rehook()
	else
		Capture.OnNotice(a1)
	end
end)
