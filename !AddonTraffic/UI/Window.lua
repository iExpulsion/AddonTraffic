local _, NS = ...

-- The AddonTraffic window: live counts across the top, then a tab each for traffic by prefix, the latest messages
-- and the saved mute reports. It redraws only while shown, and only what changed.
local Window = {}
NS.Window = Window

local tabs, views = {}, {}
Window.tabs, Window.views = tabs, views

local S = NS.Style
local C = S.colors
local Capture = NS.Capture

local W, H = 820, 480
local TITLE_H, SUMMARY_H, TAB_H, TAB_W = 36, 44, 30, 100
local REFRESH = 0.25
local WARN_STEPS = {
	{ 3, 1 }, { 5, 1 }, { 10, 1 }, { 20, 1 }, { 50, 1 }, { 100, 1 },
	{ 30, 60 }, { 50, 60 }, { 80, 60 }, { 100, 60 }, { 200, 60 },
}

local frame
local current = "addons"
local logView = {}
local shownSecond, shownMinute

local function clock(t, fmt)
	return t and date(fmt or "%H:%M:%S", t) or ""
end

local function plain(text)
	return (text:gsub("|", "||"))
end

-------------------------------------------------------------------------------- addons

local sortKey, sortDesc = "sent", true
local function byColumn(a, b)
	local x, y = a[sortKey] or 0, b[sortKey] or 0
	if x == y then return a.prefix < b.prefix end
	if sortDesc then return x > y end
	return x < y
end

local ADDON_COLUMNS = {
	{ key = "addon", label = "Addon", width = 130, stretch = true },
	{ key = "prefix", label = "Prefix", width = 120 },
	{ key = "sent", label = "Sent", width = 56, justify = "RIGHT", defaultDesc = true },
	{ key = "peak", label = "Busiest Second", width = 104, justify = "RIGHT", defaultDesc = true,
		tooltip = "The most messages with this prefix sent within one second." },
	{ key = "peakMinute", label = "Busiest Minute", width = 104, justify = "RIGHT", defaultDesc = true,
		tooltip = "The most messages with this prefix sent within one minute." },
	{ key = "received", label = "Received", width = 72, justify = "RIGHT", defaultDesc = true },
	{ key = "bytesOut", label = "Bytes Sent", width = 80, justify = "RIGHT", defaultDesc = true },
	{ key = "lastSent", label = "Last Sent", width = 76, defaultDesc = true },
}

local function addonCell(row, key)
	if key == "addon" then
		if row.addon == "" then return "Not Sent Here", C.muted end
		return row.addon
	elseif key == "prefix" then
		return plain(row.prefix)
	elseif key == "lastSent" then
		return clock(row.lastSent)
	end
	return tostring(row[key] or 0), (row[key] or 0) == 0 and C.muted or nil
end

local function addonTooltip(tt, row)
	tt:AddLine(plain(row.prefix), 1, 1, 1)
	if row.addon ~= "" then tt:AddLine("Sent by " .. row.addon, nil, nil, nil, true) end
	tt:AddDoubleLine("Sent", ("%d (%d bytes)"):format(row.sent, row.bytesOut))
	tt:AddDoubleLine("Received", ("%d (%d bytes)"):format(row.received, row.bytesIn))
	tt:AddDoubleLine("Busiest Second", tostring(row.peak))
	tt:AddDoubleLine("Busiest Minute", tostring(row.peakMinute))
	if row.lastSent then tt:AddDoubleLine("Last Sent", clock(row.lastSent)) end
	if row.lastReceived then tt:AddDoubleLine("Last Received", clock(row.lastReceived)) end
end

-------------------------------------------------------------------------------- messages

local MESSAGE_COLUMNS = {
	{ key = "time", label = "Time", width = 64, sortable = false },
	{ key = "dir", label = "", width = 64, sortable = false },
	{ key = "addon", label = "Addon", width = 120, sortable = false },
	{ key = "prefix", label = "Prefix", width = 110, sortable = false },
	{ key = "channel", label = "Channel", width = 76, sortable = false },
	{ key = "who", label = "Player", width = 90, sortable = false },
	{ key = "size", label = "Bytes", width = 50, justify = "RIGHT", sortable = false },
	{ key = "text", label = "Message", width = 120, stretch = true, sortable = false },
}

local function messageCell(e, key)
	if key == "time" then
		return clock(e.clock), C.muted
	elseif key == "dir" then
		if e.dir == "out" then return "Sent", C.heading end
		return "Received", C.good
	elseif key == "prefix" or key == "text" then
		return plain(e[key])
	elseif key == "size" then
		return tostring(e.size)
	end
	return e[key]
end

local function messageTooltip(tt, e)
	tt:AddLine(plain(e.prefix), 1, 1, 1)
	tt:AddLine(plain(e.text), nil, nil, nil, true)
	tt:AddDoubleLine(e.dir == "out" and "To" or "From", e.channel .. (e.who ~= "" and (" " .. e.who) or ""))
	if e.addon ~= "" then tt:AddDoubleLine("Addon", e.addon) end
	tt:AddDoubleLine("Bytes", tostring(e.size))
end

-------------------------------------------------------------------------------- mutes

local MUTE_COLUMNS = {
	{ key = "at", label = "When", width = 130, sortable = false },
	{ key = "total", label = "Messages", width = 76, justify = "RIGHT", sortable = false,
		tooltip = "Addon messages sent in the seconds before the mute notice." },
	{ key = "busiest", label = "Busiest Second", width = 104, justify = "RIGHT", sortable = false },
	{ key = "chat", label = "Chat Lines", width = 80, justify = "RIGHT", sortable = false,
		tooltip = "Chat lines sent in the same seconds. Typed chat has a flood limit of its own." },
	{ key = "sources", label = "Most From", width = 200, stretch = true, sortable = false },
}

local function topText(sources, limit)
	local parts = {}
	for i = 1, math.min(limit, #sources) do
		local s = sources[i]
		parts[#parts + 1] = ("%s (%s) %d"):format(s.addon, plain(s.prefix), s.count)
	end
	return table.concat(parts, ", ")
end

local function muteCell(m, key)
	if key == "at" then
		return clock(m.at, "%Y-%m-%d %H:%M:%S")
	elseif key == "sources" then
		if #m.sources == 0 then return "No Addon Messages", C.muted end
		return topText(m.sources, 3)
	end
	return tostring(m[key] or 0)
end

local function muteTooltip(tt, m)
	tt:AddLine(clock(m.at, "%Y-%m-%d %H:%M:%S"), 1, 1, 1)
	if m.character then
		tt:AddLine(m.class and ("%s, %s"):format(m.character, m.class) or m.character, 1, 1, 1)
	end
	tt:AddLine(m.text, nil, nil, nil, true)
	tt:AddLine(("In the %d seconds before: %d addon messages, at most %d within one second, %d chat lines.")
		:format(m.span or Capture.HISTORY, m.total, m.busiest, m.chat or 0), nil, nil, nil, true)
	for _, s in ipairs(m.sources) do
		tt:AddDoubleLine(("%s (%s)"):format(s.addon, plain(s.prefix)), tostring(s.count))
	end
end

-------------------------------------------------------------------------------- window

local function warnText(n, per)
	return ("%d a %s"):format(n, per == 60 and "Minute" or "Second")
end

-- A count's color against the warning, when it's of the window the warning watches.
local function level(n, span)
	local warnAt, watched = NS.db.warnAt, span == NS.db.per
	return watched and (n >= warnAt and C.bad or n * 2 >= warnAt and C.warn) or C.text
end

local function paintLive()
	local second, minute = Capture.Live(1), Capture.Live(60)
	if second ~= shownSecond then
		shownSecond = second
		frame.second:SetText(second)
		frame.second:SetTextColor(unpack(level(second, 1)))
	end
	if minute ~= shownMinute then
		shownMinute = minute
		frame.minute:SetText(minute)
		frame.minute:SetTextColor(unpack(level(minute, 60)))
	end
end

local function peakColor(n, span)
	return span == NS.db.per and n >= NS.db.warnAt and C.bad or C.text
end

local function refresh()
	frame.peak:SetText(Capture.peak)
	frame.peak:SetTextColor(unpack(peakColor(Capture.peak, 1)))
	frame.peakMinute:SetText(Capture.peakMinute)
	frame.peakMinute:SetTextColor(unpack(peakColor(Capture.peakMinute, 60)))
	frame.sent:SetText(Capture.sent)
	frame.received:SetText(Capture.received)
	frame.warnAt:SetText(warnText(NS.db.warnAt, NS.db.per))
	frame.chatWarn:SetChecked(NS.db.chatWarn)
	if current == "addons" then
		table.sort(Capture.rows, byColumn)
		views.addons:SetItems(Capture.rows, "No addon messages yet.", true)
	elseif current == "messages" then
		views.messages:SetItems(Capture.Recent(logView), "No addon messages yet.", true)
	else
		views.mutes:SetItems(NS.db.mutes, "No mutes seen. A report is saved whenever the server says to wait "
			.. "before speaking again.", true)
	end
end

local function showTab(key)
	S.Dismiss()
	current = key
	for k, tab in pairs(tabs) do tab:SetSelected(k == key) end
	for k, view in pairs(views) do
		if k == key then view:Show() else view:Hide() end
	end
	refresh()
end

local function savePosition(f)
	S.SnapPosition(f)
	local point, _, relPoint, x, y = f:GetPoint()
	NS.db.window = { point = point, relPoint = relPoint, x = x, y = y }
end

local function stat(parent, label, x)
	local name = S.Text(parent, "small", C.muted)
	name:SetPoint("TOPLEFT", x, -4)
	name:SetText(label)
	local value = S.Text(parent, "large")
	value:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -2)
	value:SetText(0)
	return value
end

local function createTitleBar(f, edge)
	local bar = CreateFrame("Frame", nil, f)
	bar:SetPoint("TOPLEFT", edge, -edge)
	bar:SetPoint("TOPRIGHT", -edge, -edge)
	bar:SetHeight(TITLE_H)
	bar:EnableMouse(true)
	bar:RegisterForDrag("LeftButton")
	bar:SetScript("OnDragStart", function()
		S.Dismiss()
		f:StartMoving()
	end)
	bar:SetScript("OnDragStop", function()
		f:StopMovingOrSizing()
		f:SetUserPlaced(false)
		savePosition(f)
	end)
	S.Rule(bar, "BOTTOM")

	local title = S.Text(bar, "normal")
	title:SetPoint("LEFT", S.PAD, 0)
	title:SetText("Addon" .. S.Hex(C.accent, "Traffic"))
	local version = S.Text(bar, "small", C.muted)
	version:SetPoint("LEFT", title, "RIGHT", S.GAP, 0)
	version:SetText("v" .. NS.version)

	local inset = (TITLE_H - S.CONTROL_H) / 2
	local close = S.Button(bar, "Close", "ghost", 56, function() f:Hide() end)
	close:SetPoint("RIGHT", -inset, 0)
	local reset = S.Button(bar, "Reset", "ghost", 56, function() Capture.Reset() end,
		"Clear this session's counts and messages. Mute reports stay.")
	reset:SetPoint("RIGHT", close, "LEFT", -S.GAP, 0)
end

local function createSummary(f, edge)
	local strip = CreateFrame("Frame", nil, f)
	strip:SetPoint("TOPLEFT", edge + S.PAD, -edge - TITLE_H - S.GAP)
	strip:SetPoint("TOPRIGHT", -edge - S.PAD, -edge - TITLE_H - S.GAP)
	strip:SetHeight(SUMMARY_H)
	f.second = stat(strip, "Last Second", 0)
	f.minute = stat(strip, "Last Minute", 84)
	f.peak = stat(strip, "Busiest Second", 168)
	f.peakMinute = stat(strip, "Busiest Minute", 272)
	f.sent = stat(strip, "Sent", 376)
	f.received = stat(strip, "Received", 436)

	local warn = S.Check(strip, nil, function(box)
		NS.db.chatWarn = not NS.db.chatWarn
		box:SetChecked(NS.db.chatWarn)
	end)
	warn:SetPoint("RIGHT", 0, 0)
	warn:SetChecked(NS.db.chatWarn)
	warn.tooltipText = "Say in chat when the Warn At count is reached (at most every 30 seconds)."
	f.chatWarn = warn
	local warnLabel = S.Text(strip, "small", C.muted)
	warnLabel:SetPoint("RIGHT", warn, "LEFT", -6, 0)
	warnLabel:SetText("Warn in Chat")

	local steps = {}
	for _, step in ipairs(WARN_STEPS) do
		local n, per = step[1], step[2]
		steps[#steps + 1] = { value = step, text = warnText(n, per),
			tooltip = n == 100 and per == 1 and "AzerothCore's default limit." or nil }
	end
	f.warnAt = S.Dropdown(strip, 112, function(step)
		NS.db.warnAt, NS.db.per = step[1], step[2]
		shownSecond, shownMinute = nil, nil
		refresh()
	end)
	f.warnAt:SetOptions(steps)
	f.warnAt:SetText(warnText(NS.db.warnAt, NS.db.per))
	f.warnAt:SetPoint("RIGHT", warnLabel, "LEFT", -2 * S.GAP, 0)
	local atLabel = S.Text(strip, "small", C.muted)
	atLabel:SetPoint("RIGHT", f.warnAt, "LEFT", -S.GAP, 0)
	atLabel:SetText("Warn At")
end

local TABS = { { "addons", "Addons" }, { "messages", "Messages" }, { "mutes", "Mutes" } }

local function createTabs(f, edge)
	local bar = CreateFrame("Frame", nil, f)
	bar:SetPoint("TOPLEFT", edge, -edge - TITLE_H - SUMMARY_H - 2 * S.GAP)
	bar:SetPoint("TOPRIGHT", -edge, -edge - TITLE_H - SUMMARY_H - 2 * S.GAP)
	bar:SetHeight(TAB_H)
	S.Rule(bar, "BOTTOM", "tabs")
	local x = S.PAD
	for _, def in ipairs(TABS) do
		local key = def[1]
		local tab = CreateFrame("Button", nil, bar)
		tab:SetHeight(TAB_H)
		S.Tab(tab, def[2])
		tab:SetWidth(TAB_W)
		tab:SetPoint("BOTTOMLEFT", x, 0)
		tab:SetScript("OnClick", function() showTab(key) end)
		x = x + TAB_W
		tabs[key] = tab
	end

	local top = TITLE_H + SUMMARY_H + 2 * S.GAP + TAB_H + S.PAD
	local width, height = W - 2 * S.PAD, H - top - S.PAD
	local function place(view)
		view.frame:SetPoint("TOPLEFT", edge + S.PAD, -edge - top)
		view:Hide()
	end
	views.addons = S.Table.New(f, nil, width, height, { columns = ADDON_COLUMNS, cell = addonCell,
		tooltip = addonTooltip, onSort = function(key, desc)
			sortKey, sortDesc = key, desc
			refresh()
		end })
	views.addons:SetSort(sortKey, sortDesc)
	views.messages = S.Table.New(f, nil, width, height, { columns = MESSAGE_COLUMNS, cell = messageCell,
		tooltip = messageTooltip })
	views.mutes = S.Table.New(f, nil, width, height, { columns = MUTE_COLUMNS, cell = muteCell, tooltip = muteTooltip })
	for _, view in pairs(views) do place(view) end
end

local function create()
	S.RefreshFonts()
	local f = CreateFrame("Frame", "AddonTrafficFrame", UIParent)
	local edge = S.metrics.edge
	f:SetSize(W + 2 * edge, H + 2 * edge)
	f:SetFrameStrata("MEDIUM")
	f:SetToplevel(true)
	f:EnableMouse(true)
	f:SetMovable(true)
	f:SetClampedToScreen(true)
	S.PixelScale(f)
	local pos = NS.db.window
	if pos and pos.point then f:SetPoint(pos.point, UIParent, pos.relPoint, pos.x, pos.y) else S.PlaceWindow(f) end
	S.SnapPosition(f)
	S.Frame(f, "window")
	tinsert(UISpecialFrames, "AddonTrafficFrame")
	f:Hide()
	frame = f

	createTitleBar(f, edge)
	createSummary(f, edge)
	createTabs(f, edge)

	local elapsed = 0
	f:SetScript("OnUpdate", function(_, dt)
		elapsed = elapsed + dt
		if elapsed >= REFRESH then
			elapsed = 0
			paintLive()
			if Capture.dirty then
				Capture.dirty = false
				refresh()
			end
		end
	end)
	f:SetScript("OnHide", S.Dismiss)
	return f
end

function Window.Open(key)
	frame = frame or create()
	frame:Show()
	frame:Raise()
	shownSecond, shownMinute = nil, nil
	paintLive()
	Capture.dirty = false
	showTab(key or current)
end

function Window.Toggle(key)
	if frame and frame:IsShown() then frame:Hide() else Window.Open(key) end
end

function Window.IsShown()
	return frame ~= nil and frame:IsShown() ~= nil
end

function Window.Frame()
	return frame
end
