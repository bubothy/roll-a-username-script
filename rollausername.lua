--[[
	Roll A Username - Signal Lost + Bamboo Breeze helper
	Delta style menu, one file, nothing to install.

	How it works
	  1. Every remote the game fires is logged, with its arguments.
	  2. Learn mode records the traffic the client sends while you win a minigame.
	  3. Replay sends that same traffic again, so the minigame finishes on its own.
	  4. Auto click clicks the buttons a minigame shows.
	  5. Dump copies the UI tree and the remote list, so the script can be tuned.
]]

local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")
local TextService = game:GetService("TextService")
local VirtualInputManager = game:GetService("VirtualInputManager")

local LP = Players.LocalPlayer
local PG = LP:WaitForChild("PlayerGui")

local SAVE_FILE = "rau_minigames.json"

local GAMES = {
	{ key = "signal", name = "Signal Lost", words = { "signal", "lost", "radio", "static", "tune" } },
	{ key = "bamboo", name = "Bamboo Breeze", words = { "bamboo", "breeze", "panda", "leaf" } },
}
local GAME_BY_KEY = {}
for _, g in ipairs(GAMES) do GAME_BY_KEY[g.key] = g end

local COL = {
	bg = Color3.fromRGB(14, 14, 18),
	panel = Color3.fromRGB(23, 23, 30),
	panel2 = Color3.fromRGB(31, 31, 40),
	line = Color3.fromRGB(40, 40, 52),
	text = Color3.fromRGB(236, 236, 244),
	dim = Color3.fromRGB(142, 142, 158),
	accent = Color3.fromRGB(123, 97, 255),
	ok = Color3.fromRGB(90, 220, 150),
	warn = Color3.fromRGB(255, 196, 90),
	bad = Color3.fromRGB(255, 100, 110),
}

-- ================= state =================
local state = {
	autoClick = false,
	capture = true,
	learnKey = nil,
	profiles = {},
	fires = {},
	lastOpen = {},
	clicks = 0,
	replays = 0,
}

local ui = { replayLabels = {} }
local LOG_ADD = nil

local function log(text, colour)
	pcall(function() print("[RAU] " .. tostring(text)) end)
	if LOG_ADD then LOG_ADD(tostring(text), colour) end
end

local function lower(s) return string.lower(tostring(s)) end

local function hasWord(text, words)
	local s = lower(text)
	for _, w in ipairs(words) do
		if string.find(s, w, 1, true) then return true end
	end
	return false
end

local function plain(v)
	if type(v) == "Instance" then return v:GetFullName() end
	if type(v) == "table" then
		local out = {}
		for i, x in ipairs(v) do out[i] = plain(x) end
		return out
	end
	return v
end

-- ================= save / load =================
local function saveProfiles()
	pcall(function()
		if not writefile then return end
		writefile(SAVE_FILE, HttpService:JSONEncode(state.profiles))
	end)
end

local function loadProfiles()
	pcall(function()
		if not isfile or not readfile then return end
		if not isfile(SAVE_FILE) then return end
		local data = HttpService:JSONDecode(readfile(SAVE_FILE))
		if type(data) == "table" then state.profiles = data end
	end)
end
loadProfiles()

-- ================= remote capture =================
local MAX_FIRES = 150

local function record(name, args)
	if not state.capture then return end
	table.insert(state.fires, { name = name, args = plain(args), t = os.clock() })
	if #state.fires > MAX_FIRES then table.remove(state.fires, 1) end
end

task.spawn(function()
	local ok = pcall(function()
		local oldNamecall
		oldNamecall = hookmetamethod(game, "__namecall", function(self, ...)
			local method = getnamecallmethod()
			if typeof(self) == "Instance" then
				if method == "FireServer" and (self:IsA("RemoteEvent") or self:IsA("UnreliableRemoteEvent")) then
					pcall(record, self.Name, { ... })
				elseif method == "InvokeServer" and self:IsA("RemoteFunction") then
					pcall(record, self.Name, { ... })
				end
			end
			return oldNamecall(self, ...)
		end)
	end)
	if not ok then log("Remote logging is blocked in this executor.", COL.bad) end
end)

-- ================= minigame helpers =================
local function uiOf(g)
	local hits = {}
	for _, d in ipairs(PG:GetDescendants()) do
		if d:IsA("ScreenGui") or d:IsA("Frame") then
			if d.Visible and hasWord(d.Name, g.words) then table.insert(hits, d) end
		end
	end
	return hits
end

local ACTION_WORDS = {
	"hit", "tap", "press", "stop", "signal", "tune", "match",
	"bamboo", "leaf", "breeze", "note", "target", "collect", "catch", "swing",
	"start", "begin", "enter", "play",
}

local function click(button)
	local fired = false
	pcall(function()
		if getconnections then
			for _, c in ipairs(getconnections(button.MouseButton1Click)) do
				pcall(c.Fire)
				fired = true
			end
		end
	end)
	if fired then return true end
	local ok = pcall(function()
		local centre = button.AbsolutePosition + button.AbsoluteSize / 2
		VirtualInputManager:SendMouseButtonEvent(centre.X, centre.Y, 0, true, game, 1)
		task.wait(0.04)
		VirtualInputManager:SendMouseButtonEvent(centre.X, centre.Y, 0, false, game, 1)
	end)
	return ok
end

local function autoClickPass()
	for _, d in ipairs(PG:GetDescendants()) do
		if (d:IsA("TextButton") or d:IsA("ImageButton")) and d.Visible and d.Active then
			local labelText = d.Name
			if d:IsA("TextButton") then labelText = labelText .. " " .. tostring(d.Text) end
			if hasWord(labelText, ACTION_WORDS) then
				if click(d) then
					state.clicks += 1
					if ui.clickLabel then ui.clickLabel.Text = "Clicks " .. tostring(state.clicks) end
					task.wait(0.06)
				end
			end
		end
	end
end

-- ================= fire / replay =================
local remoteIndex = nil
local function buildIndex()
	remoteIndex = {}
	for _, d in ipairs(game:GetDescendants()) do
		if d:IsA("RemoteEvent") or d:IsA("UnreliableRemoteEvent") or d:IsA("RemoteFunction") then
			remoteIndex[d.Name] = remoteIndex[d.Name] or d
		end
	end
end

local function fireRecord(entry)
	if not remoteIndex then buildIndex() end
	local remote = remoteIndex[entry.name]
	if not remote then
		buildIndex()
		remote = remoteIndex[entry.name]
	end
	if not remote then return false end
	local args = entry.args or {}
	pcall(function()
		if remote:IsA("RemoteFunction") then
			remote:InvokeServer(unpack(args))
		else
			remote:FireServer(unpack(args))
		end
	end)
	return true
end

local function replay(profile, title)
	if not profile or not profile.name then
		log(title .. ": nothing saved yet. Turn Learn on, win once, press Save win.", COL.warn)
		return
	end
	state.replays += 1
	for _, l in pairs(ui.replayLabels) do l.Text = "Replays " .. tostring(state.replays) end
	log(title .. ": replaying " .. tostring(profile.name), COL.accent)
	task.spawn(function()
		if profile.step and #profile.step > 0 then
			for _, entry in ipairs(profile.step) do
				fireRecord(entry)
				task.wait(0.1)
			end
		else
			fireRecord(profile)
		end
	end)
end

local function startLearn(key)
	state.learnKey = key
	state.capture = true
	log(GAME_BY_KEY[key].name .. ": learn on. Play and win once, then press Save win.", COL.ok)
end

local function saveLearn(key)
	if state.learnKey ~= key then
		log("Press Learn on first, then win once.", COL.warn)
		return nil
	end
	if #state.fires == 0 then
		log("No traffic recorded. Remote logging may be blocked here.", COL.warn)
		return nil
	end
	local slice = {}
	for i = math.max(1, #state.fires - 8), #state.fires do
		table.insert(slice, { name = state.fires[i].name, args = state.fires[i].args })
	end
	state.profiles[key] = { name = slice[#slice].name, args = slice[#slice].args, step = slice }
	saveProfiles()
	state.learnKey = nil
	log(GAME_BY_KEY[key].name .. ": saved " .. tostring(state.profiles[key].name), COL.ok)
	return state.profiles[key]
end

-- ================= dump =================
local function buildDump()
	local lines = {}
	table.insert(lines, "RAU dump | place " .. tostring(game.PlaceId) .. " | " .. os.date("%Y-%m-%d %H:%M:%S"))
	table.insert(lines, "", "== PlayerGui tree ==")
	for _, d in ipairs(PG:GetDescendants()) do
		if d:IsA("ScreenGui") or d:IsA("Frame") or d:IsA("TextButton")
			or d:IsA("ImageButton") or d:IsA("TextLabel") or d:IsA("TextBox") then
			local extra = ""
			if d:IsA("TextButton") or d:IsA("TextLabel") or d:IsA("TextBox") then
				extra = ' text="' .. tostring(d.Text) .. '"'
			end
			table.insert(lines, d.ClassName .. " " .. d:GetFullName() .. " visible=" .. tostring(d.Visible) .. extra)
		end
	end
	table.insert(lines, "", "== Remotes ==")
	for _, d in ipairs(game:GetDescendants()) do
		if d:IsA("RemoteEvent") or d:IsA("RemoteFunction") or d:IsA("UnreliableRemoteEvent") then
			table.insert(lines, d.ClassName .. " " .. d:GetFullName())
		end
	end
	table.insert(lines, "", "== Client fires (" .. tostring(#state.fires) .. ") ==")
	for _, e in ipairs(state.fires) do
		local okJ, json = pcall(HttpService.JSONEncode, HttpService, e.args)
		table.insert(lines, e.name .. "  " .. (okJ and json or "?"))
	end
	return table.concat(lines, "\n")
end

-- ================= ui kit =================
local function corner(parent, radius)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius or 8)
	c.Parent = parent
	return c
end

local function stroke(parent, colour, thickness)
	local s = Instance.new("UIStroke")
	s.Color = colour or COL.line
	s.Thickness = thickness or 1
	s.Parent = parent
	return s
end

local function label(parent, text, x, y, width, colour, size, bold)
	local l = Instance.new("TextLabel")
	l.Text = tostring(text)
	l.Font = bold and Enum.Font.GothamBold or Enum.Font.Gotham
	l.TextSize = size or 12
	l.TextColor3 = colour or COL.text
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.BackgroundTransparency = 1
	l.Position = UDim2.fromOffset(x, y)
	l.Size = UDim2.fromOffset(width, 18)
	l.Parent = parent
	return l
end

local function button(parent, text, x, y, w, h, colour, onClick)
	local b = Instance.new("TextButton")
	b.Text = tostring(text)
	b.Font = Enum.Font.GothamMedium
	b.TextSize = 12
	b.TextColor3 = COL.text
	b.BackgroundColor3 = colour or COL.panel2
	b.BorderSizePixel = 0
	b.Position = UDim2.fromOffset(x, y)
	b.Size = UDim2.fromOffset(w, h or 28)
	b.Parent = parent
	corner(b, 7)
	b.MouseButton1Click:Connect(onClick)
	return b
end

local function toggle(parent, text, x, y, w, getter, setter)
	local row = Instance.new("TextButton")
	row.Text = ""
	row.BackgroundColor3 = COL.panel
	row.BorderSizePixel = 0
	row.AutoButtonColor = false
	row.Position = UDim2.fromOffset(x, y)
	row.Size = UDim2.fromOffset(w, 32)
	row.Parent = parent
	corner(row, 8)

	label(row, text, 10, 7, w - 60, COL.text, 12)

	local pill = Instance.new("Frame")
	pill.Size = UDim2.fromOffset(34, 18)
	pill.Position = UDim2.fromOffset(w - 44, 7)
	pill.BackgroundColor3 = COL.line
	pill.BorderSizePixel = 0
	pill.Parent = row
	corner(pill, 9)

	local knob = Instance.new("Frame")
	knob.Size = UDim2.fromOffset(14, 14)
	knob.Position = UDim2.fromOffset(2, 2)
	knob.BackgroundColor3 = COL.text
	knob.BorderSizePixel = 0
	knob.Parent = pill
	corner(knob, 7)

	local function paint()
		local on = getter()
		pill.BackgroundColor3 = on and COL.accent or COL.line
		TweenService:Create(knob, TweenInfo.new(0.12), {
			Position = on and UDim2.fromOffset(18, 2) or UDim2.fromOffset(2, 2),
		}):Play()
	end

	row.MouseButton1Click:Connect(function()
		setter(not getter())
		paint()
	end)
	paint()
	return row, paint
end

-- ================= window =================
pcall(function()
	local old = game:GetService("CoreGui"):FindFirstChild("RAU_Hub")
	if old then old:Destroy() end
end)

local gui = Instance.new("ScreenGui")
gui.Name = "RAU_Hub"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.DisplayOrder = 9999
if not pcall(function() gui.Parent = game:GetService("CoreGui") end) then
	gui.Parent = PG
end

local W, H = 470, 350
local main = Instance.new("Frame")
main.Size = UDim2.fromOffset(W, H)
main.Position = UDim2.fromOffset(70, 120)
main.BackgroundColor3 = COL.bg
main.BorderSizePixel = 0
main.Active = true
main.Parent = gui
corner(main, 12)
stroke(main, COL.line)

local scale = Instance.new("UIScale")
scale.Parent = main
local function fit()
	local cam = workspace.CurrentCamera
	local vp = (cam and cam.ViewportSize) or Vector2.new(1280, 720)
	scale.Scale = math.clamp(math.min(1, math.min(vp.X / (W + 80), vp.Y / (H + 130))), 0.6, 1)
end
fit()
workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)

local bar = Instance.new("Frame")
bar.Size = UDim2.new(1, 0, 0, 38)
bar.BackgroundTransparency = 1
bar.Parent = main

local dot = Instance.new("Frame")
dot.Size = UDim2.fromOffset(8, 8)
dot.Position = UDim2.fromOffset(14, 15)
dot.BackgroundColor3 = COL.accent
dot.Parent = bar
corner(dot, 4)

label(bar, "Roll A Username  ·  minigames", 30, 10, W - 110, COL.text, 13, true)

local function mini(text, x, onClick, colour)
	local b = Instance.new("TextButton")
	b.Text = text
	b.Font = Enum.Font.GothamBold
	b.TextSize = 13
	b.TextColor3 = colour or COL.dim
	b.BackgroundTransparency = 1
	b.Position = UDim2.fromOffset(x, 9)
	b.Size = UDim2.fromOffset(22, 22)
	b.Parent = bar
	b.MouseButton1Click:Connect(onClick)
	return b
end

local shrunk = false
mini("–", W - 60, function()
	shrunk = not shrunk
	main.Size = shrunk and UDim2.fromOffset(W, 38) or UDim2.fromOffset(W, H)
end)
mini("x", W - 32, function() gui:Destroy() end)

local dragging, dragStart, startPos
bar.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch then
		dragging = true
		dragStart = input.Position
		startPos = main.Position
	end
end)
UIS.InputChanged:Connect(function(input)
	if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
		or input.UserInputType == Enum.UserInputType.Touch) then
		local d = input.Position - dragStart
		main.Position = UDim2.fromOffset(startPos.X.Offset + d.X, startPos.Y.Offset + d.Y)
	end
end)
UIS.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch then
		dragging = false
	end
end)

local tabNames = { "Signal Lost", "Bamboo Breeze", "Log", "Dump" }
local tabBar = Instance.new("Frame")
tabBar.Position = UDim2.fromOffset(14, 44)
tabBar.Size = UDim2.new(1, -28, 0, 28)
tabBar.BackgroundTransparency = 1
tabBar.Parent = main

local content = Instance.new("Frame")
content.Position = UDim2.fromOffset(14, 80)
content.Size = UDim2.new(1, -28, 1, -94)
content.BackgroundTransparency = 1
content.Parent = main

local pageFrames = {}
for _, name in ipairs(tabNames) do
	local p = Instance.new("Frame")
	p.Size = UDim2.fromScale(1, 1)
	p.BackgroundTransparency = 1
	p.Visible = false
	p.Parent = content
	pageFrames[name] = p
end

local tabButtons = {}
local function showTab(name)
	for n, p in pairs(pageFrames) do p.Visible = (n == name) end
	for n, b in pairs(tabButtons) do
		b.TextColor3 = (n == name) and COL.text or COL.dim
		b.BackgroundColor3 = (n == name) and COL.panel2 or COL.panel
	end
end

local x = 0
for _, name in ipairs(tabNames) do
	local size = TextService:GetTextSize(name, 12, Enum.Font.GothamMedium, Vector2.new(400, 40))
	local w = size.X + 26
	local b = Instance.new("TextButton")
	b.Text = name
	b.Font = Enum.Font.GothamMedium
	b.TextSize = 12
	b.TextColor3 = COL.dim
	b.BackgroundColor3 = COL.panel
	b.BorderSizePixel = 0
	b.AutoButtonColor = false
	b.Position = UDim2.fromOffset(x, 0)
	b.Size = UDim2.fromOffset(w, 28)
	b.Parent = tabBar
	corner(b, 8)
	b.MouseButton1Click:Connect(function() showTab(name) end)
	tabButtons[name] = b
	x += w + 6
end

-- ================= minigame pages =================
local function minigamePage(key, tabName)
	local g = GAME_BY_KEY[key]
	local page = pageFrames[tabName]

	label(page, g.name, 0, 0, 300, COL.text, 14, true)
	local status = label(page, "Waiting for the minigame to show up.", 0, 20, 420, COL.dim, 11)

	toggle(page, "Auto click the buttons", 0, 44, 420, function()
		return state.autoClick
	end, function(v)
		state.autoClick = v
		log("Auto click " .. (v and "on" or "off"), v and COL.ok or COL.dim)
	end)

	toggle(page, "Learn the win once", 0, 82, 420, function()
		return state.learnKey == key
	end, function(v)
		if v then startLearn(key) else state.learnKey = nil end
	end)

	button(page, "Save win", 0, 122, 96, 28, COL.accent, function()
		local saved = saveLearn(key)
		if saved then status.Text = "Saved " .. tostring(saved.name) end
	end)
	local replayLabel = label(page, "Replays " .. tostring(state.replays), 224, 128, 96, COL.dim, 11)
	ui.replayLabels[key] = replayLabel

	button(page, "Replay once", 104, 122, 108, 28, COL.panel2, function()
		replay(state.profiles[key], g.name)
	end)

	button(page, "Clear saved win", 0, 158, 132, 26, COL.panel, function()
		state.profiles[key] = nil
		saveProfiles()
		status.Text = "Saved win cleared."
		log(g.name .. ": saved win cleared.", COL.dim)
	end)

	label(page, "A saved win fires by itself as soon as the minigame opens.", 0, 194, 420, COL.dim, 11)
	return page, status
end

minigamePage("signal", "Signal Lost")
minigamePage("bamboo", "Bamboo Breeze")

-- ================= log page =================
local logPage = pageFrames["Log"]
local logBox = Instance.new("ScrollingFrame")
logBox.Size = UDim2.new(1, 0, 1, -34)
logBox.BackgroundColor3 = COL.panel
logBox.BorderSizePixel = 0
logBox.ScrollBarThickness = 4
logBox.CanvasSize = UDim2.new(0, 0, 0, 0)
logBox.AutomaticCanvasSize = Enum.AutomaticSize.Y
logBox.Parent = logPage
corner(logBox, 8)

local pad = Instance.new("UIPadding")
pad.PaddingLeft = UDim.new(0, 10)
pad.PaddingTop = UDim.new(0, 8)
pad.PaddingRight = UDim.new(0, 6)
pad.Parent = logBox

local listLayout = Instance.new("UIListLayout")
listLayout.Padding = UDim.new(0, 3)
listLayout.SortOrder = Enum.SortOrder.LayoutOrder
listLayout.Parent = logBox

local logOrder = 0
local logLines = {}

function LOG_ADD(text, colour)
	logOrder += 1
	table.insert(logLines, text)
	local l = Instance.new("TextLabel")
	l.Text = text
	l.Font = Enum.Font.Code
	l.TextSize = 11
	l.TextColor3 = colour or COL.text
	l.TextWrapped = true
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.BackgroundTransparency = 1
	l.Size = UDim2.new(1, -16, 0, 0)
	l.AutomaticSize = Enum.AutomaticSize.Y
	l.LayoutOrder = logOrder
	l.Parent = logBox
	while #logLines > 120 do
		table.remove(logLines, 1)
		local first = logBox:FindFirstChildOfClass("TextLabel")
		if first then first:Destroy() end
	end
end

LOG_ADD("Ready. Place " .. tostring(game.PlaceId) .. ".", COL.ok)

button(logPage, "Copy log", 0, 302, 96, 26, COL.panel, function()
	pcall(function() setclipboard(table.concat(logLines, "\n")) end)
	log("Log copied.", COL.ok)
end)
button(logPage, "Clear", 104, 302, 72, 26, COL.panel, function()
	for _, c in ipairs(logBox:GetChildren()) do
		if c:IsA("TextLabel") then c:Destroy() end
	end
	logLines = {}
end)

-- ================= dump page =================
local dumpPage = pageFrames["Dump"]
label(dumpPage, "Share this to finish the solver.", 0, 0, 420, COL.text, 13, true)
label(dumpPage, "It lists the minigame buttons, the remotes, and your last clicks.", 0, 20, 420, COL.dim, 11)

local dumpBox = Instance.new("ScrollingFrame")
dumpBox.Position = UDim2.fromOffset(0, 46)
dumpBox.Size = UDim2.new(1, 0, 1, -100)
dumpBox.BackgroundColor3 = COL.panel
dumpBox.BorderSizePixel = 0
dumpBox.ScrollBarThickness = 4
dumpBox.Parent = dumpPage
corner(dumpBox, 8)

local dumpText = Instance.new("TextLabel")
dumpText.Text = ""
dumpText.Font = Enum.Font.Code
dumpText.TextSize = 10
dumpText.TextColor3 = COL.text
dumpText.TextXAlignment = Enum.TextXAlignment.Left
dumpText.TextYAlignment = Enum.TextYAlignment.Top
dumpText.TextWrapped = true
dumpText.BackgroundTransparency = 1
dumpText.Position = UDim2.fromOffset(8, 8)
dumpText.Size = UDim2.new(1, -16, 0, 0)
dumpText.AutomaticSize = Enum.AutomaticSize.Y
dumpText.Parent = dumpBox

button(dumpPage, "Copy dump", 0, 316, 110, 26, COL.accent, function()
	local text = buildDump()
	dumpText.Text = string.sub(text, 1, 6000)
	pcall(function() setclipboard(text) end)
	log("Dump copied (" .. tostring(#text) .. " characters).", COL.ok)
end)
button(dumpPage, "Show dump", 118, 316, 110, 26, COL.panel, function()
	local text = buildDump()
	dumpText.Text = string.sub(text, 1, 6000)
	log("Dump shown. " .. tostring(#text) .. " characters.", COL.dim)
end)

showTab("Signal Lost")

-- ================= main loop =================
task.spawn(function()
	while gui.Parent do
		local ok, err = pcall(function()
			if state.autoClick then autoClickPass() end
			for _, g in ipairs(GAMES) do
				local openNow = #uiOf(g) > 0
				local was = state.lastOpen[g.key]
				if openNow and not was then
					log(g.name .. ": open.", COL.accent)
					local profile = state.profiles[g.key]
					if profile and profile.name then replay(profile, g.name) end
				elseif not openNow and was then
					log(g.name .. ": closed.", COL.dim)
				end
				state.lastOpen[g.key] = openNow
			end
		end)
		if not ok then log("Loop error: " .. tostring(err), COL.bad) end
		task.wait(0.35)
	end
end)

UIS.InputBegan:Connect(function(input, typing)
	if typing then return end
	if input.KeyCode == Enum.KeyCode.RightShift then
		main.Visible = not main.Visible
	end
end)

log("Menu ready. Right Shift shows or hides it.", COL.ok)
