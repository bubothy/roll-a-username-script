--[[
	Roll A Username - Signal Lost + Bamboo Breeze autoplayer
	Signal Lost is a Chrome Dino style runner. Bamboo Breeze is a Flappy Bird style flyer.
	The script watches the minigame on screen, finds the player sprite and the
	moving obstacles, and presses jump or flap at the right moment.

	Tabs: Signal Lost, Bamboo Breeze, Log, Dump
	Right Shift shows or hides the menu.
]]

local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local TextService = game:GetService("TextService")
local VirtualInputManager = game:GetService("VirtualInputManager")

local LP = Players.LocalPlayer
local PG = LP:WaitForChild("PlayerGui")
local CAM = workspace.CurrentCamera

local GAMES = {
	{ key = "signal", name = "Signal Lost", mode = "runner", words = { "signal", "lost", "radio", "static" } },
	{ key = "bamboo", name = "Bamboo Breeze", mode = "flap", words = { "bamboo", "breeze", "panda", "leaf" } },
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
local S = {
	running = false,
	key = nil,
	mode = nil,
	input = "space",       -- "space" or "click"
	autoStart = true,
	player = nil,
	calibrating = false,
	calibratedAt = 0,
	obstacles = {},
	prevX = setmetatable({}, { __mode = "k" }),
	moveAmt = setmetatable({}, { __mode = "k" }),
	speed = 240,
	groundY = nil,
	areaTop = nil,
	lastJump = 0,
	lastSample = 0,
	beats = 0,
	plays = 0,
}

local ui = { statusOf = {}, autoOf = {}, inputOf = {} }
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

-- ================= minigame lookup =================
local function shown(d)
	if d:IsA("ScreenGui") then return d.Enabled end
	local ok, v = pcall(function() return d.Visible end)
	return ok and v
end

local function uiOf(g)
	local hits = {}
	for _, d in ipairs(PG:GetDescendants()) do
		if d:IsA("ScreenGui") or d:IsA("Frame") or d:IsA("CanvasGroup") then
			if shown(d) and hasWord(d.Name, g.words) then table.insert(hits, d) end
		end
	end
	return hits
end

local function guiRoot(g)
	local hits = uiOf(g)
	if #hits == 0 then return nil end
	local node = hits[1]
	while node.Parent and node.Parent ~= PG do node = node.Parent end
	return node
end

local function isOpen(g)
	local root = guiRoot(g)
	if not root then return false end
	if root:IsA("ScreenGui") then return root.Enabled end
	return true
end

-- every visible sprite inside the minigame, with its screen box
local function collect(g)
	local root = guiRoot(g)
	if not root then return {} end
	local out = {}
	for _, d in ipairs(root:GetDescendants()) do
		local okSize = pcall(function() return d.AbsoluteSize end)
		if okSize and shown(d)
			and (d:IsA("Frame") or d:IsA("ImageLabel") or d:IsA("ImageButton") or d:IsA("TextButton")) then
			local size = d.AbsoluteSize
			if size.X >= 4 and size.Y >= 4 and size.X <= 640 and size.Y <= 640 then
				table.insert(out, { obj = d, x = d.AbsolutePosition.X, y = d.AbsolutePosition.Y, w = size.X, h = size.Y })
			end
		end
	end
	return out
end

-- ================= input =================
local function playAreaCentre(g)
	local root = guiRoot(g)
	local x, y = CAM.ViewportSize.X / 2, CAM.ViewportSize.Y / 2
	if root and not root:IsA("ScreenGui") then
		local box = root
		if box then
			x = box.AbsolutePosition.X + box.AbsoluteSize.X / 2
			y = box.AbsolutePosition.Y + box.AbsoluteSize.Y / 2
		end
	end
	return x, y
end

local function press(g)
	local ok = false
	if S.input == "click" then
		ok = pcall(function()
			local x, y = playAreaCentre(g)
			VirtualInputManager:SendMouseButtonEvent(x, y, 0, true, game, 1)
			VirtualInputManager:SendMouseButtonEvent(x, y, 0, false, game, 1)
		end)
	else
		ok = pcall(function()
			VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.Space, false, game)
			VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.Space, false, game)
		end)
	end
	if not ok then
		pcall(function()
			VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.Space, false, game)
		end)
	end
	S.lastJump = os.clock()
end

-- ================= calibrate =================
-- watch the screen for a moment, then decide which sprite is the player
local function calibrate(g)
	local root = guiRoot(g)
	if not root then
		log("I cannot see a window named " .. g.name .. " yet. Open the minigame first.", COL.warn)
		return false
	end
	S.calibrating = true
	log("Reading the screen for " .. g.name .. " ...", COL.dim)

	local first, last = {}, {}
	for _ = 1, 20 do
		for _, o in ipairs(collect(g)) do
			if not first[o.obj] then first[o.obj] = { x = o.x, y = o.y, w = o.w, h = o.h } end
			last[o.obj] = { x = o.x, y = o.y, w = o.w, h = o.h }
		end
		task.wait(0.06)
	end

	local moving = {}
	local topY, groundY = math.huge, -math.huge

	-- the floor and the top of the play area
	for obj, a in pairs(first) do
		local b = last[obj]
		if b then
			if (b.x - a.x) < -4 then
				table.insert(moving, { obj = obj, w = a.w, h = a.h })
			end
			topY = math.min(topY, b.y)
			groundY = math.max(groundY, b.y + a.h)
		end
	end
	if topY == math.huge then topY = 0 end
	if groundY == -math.huge then groundY = CAM.ViewportSize.Y end

	-- then the sprite that stands still and looks like a player
	local bestScore, bestObj = -math.huge, nil
	local screenW = CAM.ViewportSize.X
	for obj, a in pairs(first) do
		local b = last[obj]
		if b then
			local dx = b.x - a.x
			local dy = b.y - a.y
			local area = a.w * a.h
			if math.abs(dx) <= 4 and area >= 40 and area <= 40000 and a.w < 320 and a.h < 320 then
				local score
				if g.mode == "flap" then
					score = math.abs(dy) * 3 - area / 4000 - math.abs(a.x - screenW * 0.22) * 0.3
				else
					local floorGap = math.abs((b.y + a.h) - groundY)
					score = -floorGap * 3 - area / 3000 - math.abs(a.x - screenW * 0.15) * 0.5
				end
				if score > bestScore then bestScore, bestObj = score, { obj = obj, w = a.w, h = a.h } end
			end
		end
	end

	if not bestObj then
		log("I found no player sprite. Press Dump and send me the text.", COL.bad)
		S.calibrating = false
		return false
	end

	S.player = bestObj.obj
	S.obstacles = moving
	S.groundY = groundY
	S.areaTop = topY
	S.calibrating = false
	S.calibratedAt = os.clock()

	log("Player found: " .. bestObj.obj:GetFullName(), COL.ok)
	log("Moving pieces: " .. tostring(#moving) .. ". Play area top " .. tostring(math.floor(topY))
		.. ", floor " .. tostring(math.floor(groundY)) .. ".", COL.dim)
	return true
end

-- ================= frame logic =================
local function sampleSpeed(list, dt)
	if dt <= 0 then return end
	local fastest = 0
	for _, o in ipairs(list) do
		local prev = S.prevX[o.obj]
		if prev then
			local moved = prev - o.x
			S.moveAmt[o.obj] = moved
			local v = moved / dt
			if v > fastest then fastest = v end
		end
		S.prevX[o.obj] = o.x
	end
	if fastest > 5 then
		S.speed = S.speed * 0.7 + fastest * 0.3
	end
end

local function runnerStep(g, list)
	local p = S.player
	if not p or not p.Parent then return end
	local px = p.AbsolutePosition.X
	local py = p.AbsolutePosition.Y
	local pw = p.AbsoluteSize.X
	local ph = p.AbsoluteSize.Y
	local right = px + pw

	for _, o in ipairs(list) do
		if o.obj ~= p then
			local moved = S.moveAmt[o.obj]
			local movingLeft = moved and moved > 0.6
			if movingLeft then
				local gap = o.x - right
				local lead = S.speed * 0.19 + 8
				local lowEnough = (o.y + o.h) > (py + ph * 0.55)
				if gap > -o.w and gap < lead and lowEnough then
					if os.clock() - S.lastJump > 0.14 then
						press(g)
						S.beats += 1
					end
					break
				end
			end
		end
	end
end

local function flapStep(g, list)
	local p = S.player
	if not p or not p.Parent then
		-- no player known: keep the bird up on a steady rhythm
		if os.clock() - S.lastJump > 0.38 then
			press(g)
			S.beats += 1
		end
		return
	end
	local bottom = p.AbsolutePosition.Y + p.AbsoluteSize.Y
	local floor = S.groundY or CAM.ViewportSize.Y
	local top = S.areaTop or 0
	local height = math.max(60, floor - top)
	local line = floor - height * 0.34
	if bottom > line and os.clock() - S.lastJump > 0.1 then
		press(g)
		S.beats += 1
	end
end

local function tick()
	if not S.running or not S.key then return end
	local g = GAME_BY_KEY[S.key]
	if not isOpen(g) then return end
	local now = os.clock()
	local dt = now - S.lastSample
	if dt < 0.05 then return end
	S.lastSample = now

	local list = collect(g)
	if not S.player or not S.player.Parent then
		if not S.calibrating and now - S.calibratedAt > 1.5 then
			S.calibratedAt = now
			task.spawn(function() calibrate(g) end)
		end
		return
	end
	sampleSpeed(list, dt)
	if g.mode == "runner" then
		runnerStep(g, list)
	else
		flapStep(g, list)
	end
end

local function start(g)
	S.key = g.key
	S.mode = g.mode
	S.running = true
	S.plays += 1
	if S.player and not S.player.Parent then S.player = nil end
	S.calibratedAt = os.clock()
	calibrate(g)
	log(g.name .. ": autoplay on.", COL.ok)
end

local function stop()
	S.running = false
	log("Autoplay off.", COL.dim)
end

-- ================= dump =================
local function buildDump()
	local lines = {}
	table.insert(lines, "RAU dump | place " .. tostring(game.PlaceId) .. " | " .. os.date("%Y-%m-%d %H:%M:%S"))
	table.insert(lines, "viewport " .. tostring(CAM.ViewportSize.X) .. "x" .. tostring(CAM.ViewportSize.Y))
	table.insert(lines, "player " .. (S.player and S.player:GetFullName() or "none"))
	table.insert(lines, "speed " .. tostring(math.floor(S.speed)) .. " px/s | floor " .. tostring(S.groundY))
	for _, g in ipairs(GAMES) do
		local root = guiRoot(g)
		table.insert(lines, g.name .. " window: " .. (root and root:GetFullName() or "not found"))
	end
	table.insert(lines, "", "== PlayerGui tree ==")
	for _, d in ipairs(PG:GetDescendants()) do
		if d:IsA("ScreenGui") or d:IsA("Frame") or d:IsA("TextButton")
			or d:IsA("ImageButton") or d:IsA("ImageLabel") or d:IsA("TextLabel") then
			local extra = ""
			if d:IsA("TextButton") or d:IsA("TextLabel") then
				extra = ' text="' .. tostring(d.Text) .. '"'
			end
			table.insert(lines, d.ClassName .. " " .. d:GetFullName() .. " visible=" .. tostring(d.Visible)
				.. " pos=" .. tostring(math.floor(d.AbsolutePosition.X)) .. "," .. tostring(math.floor(d.AbsolutePosition.Y))
				.. " size=" .. tostring(math.floor(d.AbsoluteSize.X)) .. "x" .. tostring(math.floor(d.AbsoluteSize.Y)) .. extra)
		end
	end
	table.insert(lines, "", "== Remotes ==")
	for _, d in ipairs(game:GetDescendants()) do
		if d:IsA("RemoteEvent") or d:IsA("RemoteFunction") or d:IsA("UnreliableRemoteEvent") then
			table.insert(lines, d.ClassName .. " " .. d:GetFullName())
		end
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

local W, H = 470, 372
local main = Instance.new("Frame")
main.Size = UDim2.fromOffset(W, H)
main.Position = UDim2.fromOffset(70, 110)
main.BackgroundColor3 = COL.bg
main.BorderSizePixel = 0
main.Active = true
main.Parent = gui
corner(main, 12)
stroke(main, COL.line)

local scale = Instance.new("UIScale")
scale.Parent = main
local function fit()
	local vp = (CAM and CAM.ViewportSize) or Vector2.new(1280, 720)
	scale.Scale = math.clamp(math.min(1, math.min(vp.X / (W + 80), vp.Y / (H + 130))), 0.6, 1)
end
fit()
CAM:GetPropertyChangedSignal("ViewportSize"):Connect(fit)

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

local xCursor = 0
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
	b.Position = UDim2.fromOffset(xCursor, 0)
	b.Size = UDim2.fromOffset(w, 28)
	b.Parent = tabBar
	corner(b, 8)
	b.MouseButton1Click:Connect(function() showTab(name) end)
	tabButtons[name] = b
	xCursor += w + 6
end

-- ================= game pages =================
local function gamePage(g, tabName)
	local page = pageFrames[tabName]

	label(page, g.name, 0, 0, 300, COL.text, 14, true)
	local status = label(page, "Open the minigame, then press Play.", 0, 20, 420, COL.dim, 11)
	ui.statusOf[g.key] = status

	toggle(page, "Play automatically", 0, 44, 420, function()
		return S.running and S.key == g.key
	end, function(v)
		if v then
			task.spawn(function() start(g) end)
		else
			stop()
		end
		ui.autoOf[g.key] = v
	end)

	toggle(page, "Read the screen again", 0, 82, 420, function()
		return S.calibrating
	end, function(v)
		if v then task.spawn(function() calibrate(g) end) end
	end)

	button(page, "Play", 0, 122, 92, 28, COL.accent, function()
		task.spawn(function() start(g) end)
		status.Text = "Reading the screen ..."
	end)
	button(page, "Stop", 98, 122, 76, 28, COL.panel2, function()
		stop()
		status.Text = "Stopped."
	end)
	button(page, "Test jump", 180, 122, 100, 28, COL.panel, function()
		press(g)
		log(g.name .. ": one test press sent.", COL.dim)
		status.Text = "Test press sent."
	end)

	local keyBtn = button(page, "Press: Space", 0, 160, 128, 28, COL.panel, function()
		if S.input == "space" then
			S.input = "click"
			keyBtn.Text = "Press: Click"
			log("Input is now a screen click.", COL.dim)
		else
			S.input = "space"
			keyBtn.Text = "Press: Space"
			log("Input is now the Space key.", COL.dim)
		end
	end)
	ui.inputOf[g.key] = keyBtn

	button(page, "Copy dump", 136, 160, 108, 28, COL.panel, function()
		local text = buildDump()
		pcall(function() setclipboard(text) end)
		log("Dump copied (" .. tostring(#text) .. " characters).", COL.ok)
		status.Text = "Dump copied. Send it to Buffy."
	end)

	label(page, g.mode == "runner" and "Jumps when the next thing gets close." or "Flaps when the bird drops low.",
		0, 200, 420, COL.dim, 11)
	label(page, "If it misses, press Read the screen again while the game runs.", 0, 218, 420, COL.dim, 11)

	return page, status
end

gamePage(GAME_BY_KEY["signal"], "Signal Lost")
gamePage(GAME_BY_KEY["bamboo"], "Bamboo Breeze")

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

button(logPage, "Copy log", 0, 322, 96, 26, COL.panel, function()
	pcall(function() setclipboard(table.concat(logLines, "\n")) end)
	log("Log copied.", COL.ok)
end)
button(logPage, "Clear", 104, 322, 72, 26, COL.panel, function()
	for _, c in ipairs(logBox:GetChildren()) do
		if c:IsA("TextLabel") then c:Destroy() end
	end
	logLines = {}
end)

-- ================= dump page =================
local dumpPage = pageFrames["Dump"]
label(dumpPage, "Share this to finish the tuning.", 0, 0, 420, COL.text, 13, true)
label(dumpPage, "It lists every sprite, its place on screen, and every remote.", 0, 20, 420, COL.dim, 11)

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

button(dumpPage, "Copy dump", 0, 336, 110, 26, COL.accent, function()
	local text = buildDump()
	dumpText.Text = string.sub(text, 1, 6000)
	pcall(function() setclipboard(text) end)
	log("Dump copied (" .. tostring(#text) .. " characters).", COL.ok)
end)
button(dumpPage, "Show dump", 118, 336, 110, 26, COL.panel, function()
	local text = buildDump()
	dumpText.Text = string.sub(text, 1, 6000)
	log("Dump shown. " .. tostring(#text) .. " characters.", COL.dim)
end)

showTab("Signal Lost")

-- ================= loops =================
RunService.Heartbeat:Connect(function()
	tick()
	if S.running then
		for key, status in pairs(ui.statusOf) do
			if key == S.key then
				status.Text = "Playing. " .. tostring(S.beats) .. " presses."
			end
		end
	end
end)

UIS.InputBegan:Connect(function(input, typing)
	if typing then return end
	if input.KeyCode == Enum.KeyCode.RightShift then
		main.Visible = not main.Visible
	end
end)

log("Menu ready. Right Shift shows or hides it.", COL.ok)
