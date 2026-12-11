--[[
	Roll A Username - Signal Lost + Bamboo Breeze autoplayer (v4)
	Reads the play board, finds the player and the moving pieces, then
	presses jump or flap at the right moment. Right Shift shows the menu.
]]
local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local RS = game:GetService("RunService")
local TS = game:GetService("TextService")
local VIM = game:GetService("VirtualInputManager")
local PG = Players.LocalPlayer:WaitForChild("PlayerGui")
local CAM = workspace.CurrentCamera

local GAMES = {
	{ key = "signal", name = "Signal Lost", mode = "runner", words = { "signal", "lost", "radio", "static" } },
	{ key = "bamboo", name = "Bamboo Breeze", mode = "flap", words = { "bamboo", "breeze", "panda", "leaf" } },
}
local BY_KEY = {}
for _, g in ipairs(GAMES) do BY_KEY[g.key] = g end

local COL = {
	bg = Color3.fromRGB(14, 14, 18), panel = Color3.fromRGB(23, 23, 30),
	panel2 = Color3.fromRGB(31, 31, 40), line = Color3.fromRGB(40, 40, 52),
	text = Color3.fromRGB(236, 236, 244), dim = Color3.fromRGB(142, 142, 158),
	accent = Color3.fromRGB(123, 97, 255), ok = Color3.fromRGB(90, 220, 150),
	warn = Color3.fromRGB(255, 196, 90), bad = Color3.fromRGB(255, 100, 110),
}

local S = {
	running = false, key = nil, input = "space", lead = 0.17, bias = 0,
	player = nil, calibrating = false, calibratedAt = 0, speed = 240,
	groundY = nil, areaTop = nil, areaBottom = nil, lastPress = 0,
	presses = 0, restarts = 0, startedAt = 0, lastMove = 0, pick = false, debug = "",
}
local ui = { statusOf = {} }
local LOG = nil
local function log(t, c)
	pcall(print, "[RAU] " .. tostring(t))
	if LOG then LOG(tostring(t), c) end
end
local function clamp(v, a, b) if v < a then return a end if v > b then return b end return v end
local function hasWord(name, words)
	local s = string.lower(tostring(name))
	for _, w in ipairs(words) do if string.find(s, w, 1, true) then return true end end
	return false
end
local function shown(d)
	if d:IsA("ScreenGui") or d:IsA("SurfaceGui") or d:IsA("BillboardGui") then return d.Enabled end
	local ok, v = pcall(function() return d.Visible end)
	return ok and v and true
end
local function roots()
	local out = {}
	for _, d in ipairs(PG:GetDescendants()) do
		if (d:IsA("ScreenGui") or d:IsA("SurfaceGui") or d:IsA("BillboardGui")) and shown(d) then
			table.insert(out, d)
		end
	end
	return out
end
local function guiRoot(g)
	for _, r in ipairs(roots()) do if hasWord(r.Name, g.words) then return r end end
	for _, r in ipairs(roots()) do
		for _, d in ipairs(r:GetDescendants()) do
			if (d:IsA("Frame") or d:IsA("CanvasGroup")) and shown(d) and hasWord(d.Name, g.words) then
				return d
			end
		end
	end
	return nil
end
local function isOpen(g)
	local root = guiRoot(g)
	if not root then return false end
	if root:IsA("ScreenGui") or root:IsA("SurfaceGui") or root:IsA("BillboardGui") then return root.Enabled end
	return true
end
-- the biggest visible box inside the window is the play board
local function boardRect(g)
	local root = guiRoot(g)
	if not root then return nil end
	local best = nil
	local function take(d)
		if d == root or not shown(d) then return end
		local ok, size = pcall(function() return d.AbsoluteSize end)
		if not ok or not size or size.X < 120 or size.Y < 90 then return end
		if not best or size.X * size.Y > best.w * best.h then
			best = { x = d.AbsolutePosition.X, y = d.AbsolutePosition.Y, w = size.X, h = size.Y, obj = d }
		end
	end
	if root:IsA("ScreenGui") or root:IsA("SurfaceGui") or root:IsA("BillboardGui") then
		for _, d in ipairs(root:GetDescendants()) do
			if d:IsA("Frame") or d:IsA("ImageLabel") or d:IsA("CanvasGroup") then take(d) end
		end
	end
	if not best then
		local ok, size = pcall(function() return root.AbsoluteSize end)
		if ok and size and size.X >= 80 and size.Y >= 60 then
			best = { x = root.AbsolutePosition.X, y = root.AbsolutePosition.Y, w = size.X, h = size.Y, obj = root }
		end
	end
	return best
end
local function collect(g)
	local root, board = guiRoot(g), boardRect(g)
	if not root or not board then return {}, nil end
	local out = {}
	local bx, by = board.x, board.y
	local br, bb = board.x + board.w, board.y + board.h
	local area = board.w * board.h
	for _, d in ipairs(root:GetDescendants()) do
		if d:IsA("Frame") or d:IsA("ImageLabel") or d:IsA("ImageButton")
			or d:IsA("TextButton") or d:IsA("TextLabel") then
			if shown(d) then
				local ok, size = pcall(function() return d.AbsoluteSize end)
				if ok and size and size.X >= 4 and size.Y >= 4 then
					local x, y = d.AbsolutePosition.X, d.AbsolutePosition.Y
					if x + size.X > bx + 1 and x < br - 1 and y + size.Y > by + 1 and y < bb - 1
						and size.X * size.Y < area * 0.65 then
						table.insert(out, { obj = d, x = x, y = y, w = size.X, h = size.Y })
					end
				end
			end
		end
	end
	return out, board
end
local function centre(g)
	local b = boardRect(g)
	if b then return b.x + b.w / 2, b.y + b.h / 2 end
	return CAM.ViewportSize.X / 2, CAM.ViewportSize.Y / 2
end
local function press(g, quiet)
	local ok
	if S.input == "click" then
		ok = pcall(function()
			local x, y = centre(g)
			VIM:SendMouseButtonEvent(x, y, 0, true, game, 1)
			task.wait(0.01)
			VIM:SendMouseButtonEvent(x, y, 0, false, game, 1)
		end)
	else
		ok = pcall(function()
			VIM:SendKeyEvent(true, Enum.KeyCode.Space, false, game)
			task.wait(0.01)
			VIM:SendKeyEvent(false, Enum.KeyCode.Space, false, game)
		end)
	end
	if not quiet then
		if ok then S.presses += 1 else log("The press did not go through. Try the other press mode.", COL.bad) end
	end
	S.lastPress = os.clock()
end
local function calibrate(g, quiet)
	if not guiRoot(g) then
		log("I cannot see a window named " .. g.name .. ". Open the minigame first.", COL.warn)
		return
	end
	local _, board = collect(g)
	if not board then
		log("The window is open, but I see no play board inside it.", COL.warn)
		return
	end
	S.calibrating = true
	if not quiet then log("Reading " .. g.name .. " ...", COL.dim) end
	local hist, moved = {}, 0
	for _ = 1, 30 do
		for _, o in ipairs((collect(g))) do
			local r = hist[o.obj]
			if not r then
				r = { xs = {}, ys = {}, w = o.w, h = o.h }
				hist[o.obj] = r
			end
			table.insert(r.xs, o.x)
			table.insert(r.ys, o.y)
		end
		task.wait(0.03)
	end
	local top, bottom = math.huge, -math.huge
	for _, r in pairs(hist) do
		local minY = math.huge
		for _, y in ipairs(r.ys) do if y < minY then minY = y end end
		top = math.min(top, minY)
		bottom = math.max(bottom, minY + r.h)
		if math.abs(r.xs[#r.xs] - r.xs[1]) > 6 then moved += 1 end
	end
	if top == math.huge then top = board.y end
	if bottom == -math.huge then bottom = board.y + board.h end
	local player, best = nil, -math.huge
	for obj, r in pairs(hist) do
		local dx = math.abs(r.xs[#r.xs] - r.xs[1])
		local area = r.w * r.h
		if dx <= 8 and area >= 30 and r.w < board.w * 0.5 and r.h < board.h * 0.9 then
			local minY, maxY = math.huge, -math.huge
			for _, y in ipairs(r.ys) do
				if y < minY then minY = y end
				if y > maxY then maxY = y end
			end
			local cx = r.xs[#r.xs] + r.w / 2
			local score
			if g.mode == "flap" then
				score = (maxY - minY) * 4 - area / 4000 - math.abs(cx - (board.x + board.w * 0.25)) * 0.4
			else
				score = 60 - math.abs((r.ys[#r.ys] + r.h) - bottom) * 2 - area / 2500
					- math.abs(cx - (board.x + board.w * 0.18)) * 0.4
			end
			if score > best then best, player = score, obj end
		end
	end
	S.calibrating = false
	S.calibratedAt = os.clock()
	S.areaTop, S.groundY, S.areaBottom = top, bottom, board.y + board.h
	if not player then
		log("No player sprite found. Press Set player, then click the player.", COL.bad)
		return
	end
	S.player = player
	if not quiet then
		log("Player: " .. player:GetFullName(), COL.ok)
		log("Board " .. math.floor(board.w) .. "x" .. math.floor(board.h) .. ", " .. moved
			.. " pieces move, floor " .. math.floor(bottom) .. ".", COL.dim)
	end
end
local function pickPlayer(g) S.pick = true log("Click the player sprite in the game now.", COL.warn) end
UIS.InputBegan:Connect(function(input, typing)
	if typing or not S.pick then return end
	if input.UserInputType ~= Enum.UserInputType.MouseButton1
		and input.UserInputType ~= Enum.UserInputType.Touch then return end
	S.pick = false
	local g = BY_KEY[S.key or "signal"]
	if not g then return end
	local best, bestArea = nil, math.huge
	for _, o in ipairs((collect(g))) do
		if input.Position.X >= o.x and input.Position.X <= o.x + o.w
			and input.Position.Y >= o.y and input.Position.Y <= o.y + o.h then
			local area = o.w * o.h
			if area < bestArea then bestArea, best = area, o.obj end
		end
	end
	if best then
		S.player = best
		log("Player set to " .. best:GetFullName(), COL.ok)
	else
		log("Nothing was under that click. Try again nearer the middle.", COL.bad)
	end
end)
local prevX = setmetatable({}, { __mode = "k" })
local movedX = setmetatable({}, { __mode = "k" })
local function speedOf(list, dt)
	if dt <= 0 then return end
	local fast = 0
	for _, o in ipairs(list) do
		local p = prevX[o.obj]
		if p then
			local m = p - o.x
			movedX[o.obj] = m
			if m / dt > fast then fast = m / dt end
		end
		prevX[o.obj] = o.x
	end
	if fast > 5 then S.speed = S.speed * 0.75 + fast * 0.25 end
end
local function box()
	local p = S.player
	if not p or not p.Parent then return nil end
	local ok, pos = pcall(function() return p.AbsolutePosition end)
	if not ok or not pos then return nil end
	local s = p.AbsoluteSize
	return { x = pos.X, y = pos.Y, w = s.X, h = s.Y }
end
local function runnerStep(g, list)
	local p = box()
	if not p then return end
	local floor = S.groundY or (p.y + p.h)
	if (p.y + p.h) < floor - 10 then return end
	local right, soonest, gap = p.x + p.w, nil, math.huge
	for _, o in ipairs(list) do
		if o.obj ~= S.player then
			local m = movedX[o.obj]
			if m and m > 0.6 then
				local d = o.x - right
				if (o.y + o.h) > (p.y + p.h * 0.6) and o.y < (p.y + p.h)
					and d > -o.w * 0.6 and d < 300 and d < gap then
					gap, soonest = d, o
				end
			end
		end
	end
	local tth = gap / math.max(S.speed, 1)
	S.debug = string.format("speed %.0f  next %.0f px  %.2fs", S.speed, gap, tth)
	if soonest and tth <= clamp(S.lead, 0.05, 0.45) and os.clock() - S.lastPress > 0.16 then
		press(g)
	end
end
local function nextGap(list)
	local b = box()
	if not b then return nil end
	local ahead = {}
	for _, o in ipairs(list) do
		local m = movedX[o.obj]
		if o.obj ~= S.player and m and math.abs(m) > 0.3 then table.insert(ahead, o) end
	end
	local bx, best, dist = b.x + b.w, nil, math.huge
	for _, top in ipairs(ahead) do
		for _, low in ipairs(ahead) do
			if top ~= low then
				local overlap = math.min(top.x + top.w, low.x + low.w) - math.max(top.x, low.x)
				if overlap > math.min(top.w, low.w) * 0.5 and (top.y + top.h) < low.y then
					local d = top.x - bx
					if d > -top.w * 0.8 and d < dist then
						dist = d
						best = { centre = ((top.y + top.h) + low.y) / 2, dist = d }
					end
				end
			end
		end
	end
	return best
end
local function flapStep(g, list, board)
	local b = box()
	if not b then return end
	local top = S.areaTop or (board and board.y) or 0
	local low = S.areaBottom or (board and (board.y + board.h)) or CAM.ViewportSize.Y
	local gap = nextGap(list)
	local target = gap and gap.centre or (top + (low - top) * 0.45)
	local centre = b.y + b.h / 2
	S.debug = string.format("target %.0f  bird %.0f", target, centre)
	if centre > target + S.bias and os.clock() - S.lastPress > 0.09 then press(g) end
end
local lastSample = 0
local function tick()
	if not S.running or not S.key then return end
	local g = BY_KEY[S.key]
	if not isOpen(g) then return end
	local now = os.clock()
	local dt = now - lastSample
	if dt < 0.035 then return end
	lastSample = now
	local list, board = collect(g)
	if not S.player or not S.player.Parent then
		if not S.calibrating and now - S.calibratedAt > 1.5 then
			S.calibratedAt = now
			task.spawn(calibrate, g, true)
		end
		return
	end
	speedOf(list, dt)
	local moving = false
	for _, o in ipairs(list) do
		local m = movedX[o.obj]
		if m and math.abs(m) > 0.6 then moving = true break end
	end
	if moving then
		S.lastMove = now
	elseif now - math.max(S.lastMove, S.startedAt) > 1.4 then
		S.restarts += 1
		S.lastMove = now
		log("The game looks stopped. Pressing Space to restart.", COL.warn)
		press(g, true)
		return
	end
	if g.mode == "runner" then runnerStep(g, list) else flapStep(g, list, board) end
end
local function start(g)
	S.key, S.running = g.key, true
	S.startedAt, S.lastMove, S.calibratedAt = os.clock(), os.clock(), os.clock()
	S.presses, S.restarts = 0, 0
	if S.player and not S.player.Parent then S.player = nil end
	calibrate(g)
	log(g.name .. ": autoplay on.", COL.ok)
end
local function stop() S.running = false log("Autoplay off.", COL.dim) end
local function dump()
	local out = {}
	local function add(...) table.insert(out, table.concat({ ... }, " ")) end
	add("RAU dump | place", game.PlaceId, "|", os.date("%Y-%m-%d %H:%M:%S"))
	add("viewport", CAM.ViewportSize.X .. "x" .. CAM.ViewportSize.Y)
	add("player", S.player and S.player:GetFullName() or "none")
	add(string.format("speed %.0f | floor %s | top %s | lead %.2fs | bias %.0f",
		S.speed, tostring(S.groundY), tostring(S.areaTop), S.lead, S.bias))
	add("debug", S.debug)
	for _, g in ipairs(GAMES) do
		local r, b = guiRoot(g), boardRect(g)
		add(g.name, "window:", r and r:GetFullName() or "not found")
		add(g.name, "board:", b and string.format("%.0f,%.0f %.0fx%.0f %s",
			b.x, b.y, b.w, b.h, b.obj:GetFullName()) or "not found")
		if r then
			local list = collect(g)
			add(g.name, "sprites:", #list)
			for _, o in ipairs(list) do
				local m = movedX[o.obj]
				add("  ", o.obj:GetFullName(), string.format("pos=%.0f,%.0f size=%.0fx%.0f moved=%s",
					o.x, o.y, o.w, o.h, m and string.format("%.1f", m) or "-"))
			end
		end
	end
	add("", "== PlayerGui tree ==")
	for _, d in ipairs(PG:GetDescendants()) do
		if d:IsA("ScreenGui") or d:IsA("Frame") or d:IsA("TextButton") or d:IsA("ImageButton")
			or d:IsA("ImageLabel") or d:IsA("TextLabel") then
			local t = (d:IsA("TextLabel") or d:IsA("TextButton")) and (' text="' .. tostring(d.Text) .. '"') or ""
			add(d.ClassName, d:GetFullName(), "visible=" .. tostring(d.Visible),
				string.format("pos=%d,%d size=%dx%d", d.AbsolutePosition.X, d.AbsolutePosition.Y,
					d.AbsoluteSize.X, d.AbsoluteSize.Y) .. t)
		end
	end
	add("", "== Remotes ==")
	for _, d in ipairs(game:GetDescendants()) do
		if d:IsA("RemoteEvent") or d:IsA("RemoteFunction") or d:IsA("UnreliableRemoteEvent") then
			add(d.ClassName, d:GetFullName())
		end
	end
	return table.concat(out, "\n")
end
-- ===== menu =====
local function corner(p, r)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r or 8)
	c.Parent = p
end
local function label(p, text, x, y, w, colour, size, bold)
	local l = Instance.new("TextLabel")
	l.Text, l.TextSize = tostring(text), size or 12
	l.Font = bold and Enum.Font.GothamBold or Enum.Font.Gotham
	l.TextColor3, l.TextXAlignment, l.BackgroundTransparency = colour or COL.text, Enum.TextXAlignment.Left, 1
	l.Position, l.Size, l.Parent = UDim2.fromOffset(x, y), UDim2.fromOffset(w, 18), p
	return l
end
local function button(p, text, x, y, w, h, colour, onClick)
	local b = Instance.new("TextButton")
	b.Text, b.Font, b.TextSize, b.TextColor3 = tostring(text), Enum.Font.GothamMedium, 12, COL.text
	b.BackgroundColor3, b.BorderSizePixel = colour or COL.panel2, 0
	b.Position, b.Size, b.Parent = UDim2.fromOffset(x, y), UDim2.fromOffset(w, h or 28), p
	corner(b, 7)
	b.MouseButton1Click:Connect(onClick)
	return b
end
pcall(function()
	local old = game:GetService("CoreGui"):FindFirstChild("RAU_Hub")
	if old then old:Destroy() end
end)
local gui = Instance.new("ScreenGui")
gui.Name, gui.ResetOnSpawn, gui.IgnoreGuiInset = "RAU_Hub", false, true
gui.ZIndexBehavior, gui.DisplayOrder = Enum.ZIndexBehavior.Sibling, 9999
if not pcall(function() gui.Parent = game:GetService("CoreGui") end) then gui.Parent = PG end
local W, H = 470, 372
local main = Instance.new("Frame")
main.Size, main.Position, main.BackgroundColor3 = UDim2.fromOffset(W, H), UDim2.fromOffset(70, 110), COL.bg
main.BorderSizePixel, main.Active, main.Parent = 0, true, gui
corner(main, 12)
local scale = Instance.new("UIScale")
scale.Parent = main
local function fit()
	local vp = CAM.ViewportSize
	scale.Scale = clamp(math.min(vp.X / (W + 80), vp.Y / (H + 130), 1), 0.6, 1)
end
fit()
CAM:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
local bar = Instance.new("Frame")
bar.Size, bar.BackgroundTransparency, bar.Parent = UDim2.new(1, 0, 0, 38), 1, main
label(bar, "Roll A Username  ·  minigames", 30, 10, W - 110, COL.text, 13, true)
local dot = Instance.new("Frame")
dot.Size, dot.Position, dot.BackgroundColor3, dot.Parent = UDim2.fromOffset(8, 8), UDim2.fromOffset(14, 15), COL.accent, bar
corner(dot, 4)
local function mini(text, x, onClick)
	local b = Instance.new("TextButton")
	b.Text, b.Font, b.TextSize, b.TextColor3 = text, Enum.Font.GothamBold, 13, COL.dim
	b.BackgroundTransparency, b.Position, b.Size, b.Parent = 1, UDim2.fromOffset(x, 9), UDim2.fromOffset(22, 22), bar
	b.MouseButton1Click:Connect(onClick)
end
local shrunk = false
mini("-", W - 60, function()
	shrunk = not shrunk
	main.Size = shrunk and UDim2.fromOffset(W, 38) or UDim2.fromOffset(W, H)
end)
mini("x", W - 32, function() gui:Destroy() end)
local drag, startPos
bar.InputBegan:Connect(function(i)
	if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
		drag, startPos = i.Position, main.Position
	end
end)
UIS.InputChanged:Connect(function(i)
	if drag and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
		local d = i.Position - drag
		main.Position = UDim2.fromOffset(startPos.X.Offset + d.X, startPos.Y.Offset + d.Y)
	end
end)
UIS.InputEnded:Connect(function(i)
	if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then drag = nil end
end)
local tabs = { "Signal Lost", "Bamboo Breeze", "Log", "Dump" }
local tabBar = Instance.new("Frame")
tabBar.Position, tabBar.Size, tabBar.BackgroundTransparency, tabBar.Parent = UDim2.fromOffset(14, 44), UDim2.new(1, -28, 0, 28), 1, main
local content = Instance.new("Frame")
content.Position, content.Size, content.BackgroundTransparency, content.Parent = UDim2.fromOffset(14, 80), UDim2.new(1, -28, 1, -94), 1, main
local pages, tabButtons = {}, {}
for _, n in ipairs(tabs) do
	local p = Instance.new("Frame")
	p.Size, p.BackgroundTransparency, p.Visible, p.Parent = UDim2.fromScale(1, 1), 1, false, content
	pages[n] = p
end
local function showTab(name)
	for n, p in pairs(pages) do p.Visible = (n == name) end
	for n, b in pairs(tabButtons) do
		b.TextColor3 = (n == name) and COL.text or COL.dim
		b.BackgroundColor3 = (n == name) and COL.panel2 or COL.panel
	end
end
local x = 0
for _, n in ipairs(tabs) do
	local w = TS:GetTextSize(n, 12, Enum.Font.GothamMedium, Vector2.new(400, 40)).X + 26
	local b = Instance.new("TextButton")
	b.Text, b.Font, b.TextSize, b.TextColor3 = n, Enum.Font.GothamMedium, 12, COL.dim
	b.BackgroundColor3, b.BorderSizePixel, b.AutoButtonColor = COL.panel, 0, false
	b.Position, b.Size, b.Parent = UDim2.fromOffset(x, 0), UDim2.fromOffset(w, 28), tabBar
	corner(b, 8)
	b.MouseButton1Click:Connect(function() showTab(n) end)
	tabButtons[n] = b
	x += w + 6
end
local function gamePage(g, tab)
	local page = pages[tab]
	label(page, g.name, 0, 0, 300, COL.text, 14, true)
	local status = label(page, "Open the minigame, then press Play.", 0, 20, 420, COL.dim, 11)
	ui.statusOf[g.key] = status
	button(page, "Play", 0, 48, 92, 28, COL.accent, function()
		task.spawn(start, g)
		status.Text = "Reading the screen ..."
	end)
	button(page, "Stop", 98, 48, 76, 28, COL.panel2, function() stop() status.Text = "Stopped." end)
	button(page, "Test press", 180, 48, 100, 28, COL.panel, function()
		press(g, true)
		log(g.name .. ": one test press sent.", COL.dim)
		status.Text = "Test press sent."
	end)
	button(page, "Set player", 0, 84, 110, 28, COL.panel, function()
		S.key = g.key
		pickPlayer(g)
		status.Text = "Click the player in the game."
	end)
	button(page, "Read again", 118, 84, 100, 28, COL.panel, function()
		task.spawn(calibrate, g)
		status.Text = "Reading the screen ..."
	end)
	button(page, "Copy dump", 226, 84, 100, 28, COL.panel, function()
		local text = dump()
		pcall(function() setclipboard(text) end)
		log("Dump copied (" .. #text .. " characters).", COL.ok)
		status.Text = "Dump copied. Send it to Buffy."
	end)
	local keyBtn = button(page, "Press: Space", 0, 122, 128, 28, COL.panel, function()
		if S.input == "space" then
			S.input, keyBtn.Text = "click", "Press: Click"
			log("Input is now a screen click.", COL.dim)
		else
			S.input, keyBtn.Text = "space", "Press: Space"
			log("Input is now the Space key.", COL.dim)
		end
	end)
	local tune = label(page, "", 140, 128, 240, COL.dim, 11)
	local function paint()
		tune.Text = g.mode == "runner"
			and ("Jump lead: " .. math.floor(S.lead * 1000 + 0.5) .. " ms")
			or ("Flap height: " .. math.floor(S.bias) .. " px")
	end
	paint()
	local function nudge(a)
		if g.mode == "runner" then
			S.lead = clamp(S.lead + a * 0.01, 0.05, 0.45)
		else
			S.bias = clamp(S.bias + a * 8, -160, 160)
		end
		paint()
	end
	button(page, "-", 140, 160, 30, 26, COL.panel, function() nudge(-1) end)
	button(page, "+", 176, 160, 30, 26, COL.panel, function() nudge(1) end)
	button(page, "Reset", 212, 160, 60, 26, COL.panel, function() S.lead, S.bias = 0.17, 0 paint() end)
	label(page, g.mode == "runner" and "Press + to jump earlier, - to jump later."
		or "Press + to flap higher, - to flap lower.", 0, 196, 420, COL.dim, 11)
	label(page, "If it picks the wrong sprite, press Set player and click it.", 0, 214, 420, COL.dim, 11)
	label(page, "Right Shift hides this menu.", 0, 232, 420, COL.dim, 11)
end
gamePage(BY_KEY.signal, "Signal Lost")
gamePage(BY_KEY.bamboo, "Bamboo Breeze")
local logPage = pages["Log"]
local logBox = Instance.new("ScrollingFrame")
logBox.Size, logBox.BackgroundColor3, logBox.BorderSizePixel = UDim2.new(1, 0, 1, -34), COL.panel, 0
logBox.ScrollBarThickness, logBox.AutomaticCanvasSize, logBox.Parent = 4, Enum.AutomaticSize.Y, logPage
corner(logBox, 8)
local pad = Instance.new("UIPadding")
pad.PaddingLeft, pad.PaddingTop, pad.PaddingRight, pad.Parent = UDim.new(0, 10), UDim.new(0, 8), UDim.new(0, 6), logBox
local layout = Instance.new("UIListLayout")
layout.Padding, layout.Parent = UDim.new(0, 3), logBox
local order, lines = 0, {}
function LOG(text, colour)
	order += 1
	table.insert(lines, text)
	local l = Instance.new("TextLabel")
	l.Text, l.Font, l.TextSize, l.TextColor3 = text, Enum.Font.Code, 11, colour or COL.text
	l.TextWrapped, l.TextXAlignment, l.BackgroundTransparency = true, Enum.TextXAlignment.Left, 1
	l.Size, l.AutomaticSize, l.LayoutOrder, l.Parent = UDim2.new(1, -16, 0, 0), Enum.AutomaticSize.Y, order, logBox
	while #lines > 120 do
		table.remove(lines, 1)
		local first = logBox:FindFirstChildOfClass("TextLabel")
		if first then first:Destroy() end
	end
end
LOG("Ready. Place " .. game.PlaceId .. ".", COL.ok)
button(logPage, "Copy log", 0, 322, 96, 26, COL.panel, function()
	pcall(function() setclipboard(table.concat(lines, "\n")) end)
	log("Log copied.", COL.ok)
end)
button(logPage, "Clear", 104, 322, 72, 26, COL.panel, function()
	for _, c in ipairs(logBox:GetChildren()) do
		if c:IsA("TextLabel") then c:Destroy() end
	end
	lines = {}
end)
local dumpPage = pages["Dump"]
label(dumpPage, "Share this to finish the tuning.", 0, 0, 420, COL.text, 13, true)
label(dumpPage, "It lists every sprite, its place on screen, and every remote.", 0, 20, 420, COL.dim, 11)
local dumpBox = Instance.new("ScrollingFrame")
dumpBox.Position, dumpBox.Size, dumpBox.BackgroundColor3 = UDim2.fromOffset(0, 46), UDim2.new(1, 0, 1, -100), COL.panel
dumpBox.BorderSizePixel, dumpBox.ScrollBarThickness, dumpBox.Parent = 0, 4, dumpPage
corner(dumpBox, 8)
local dumpText = Instance.new("TextLabel")
dumpText.Text, dumpText.Font, dumpText.TextSize = "", Enum.Font.Code, 10
dumpText.TextColor3, dumpText.TextWrapped, dumpText.BackgroundTransparency = COL.text, true, 1
dumpText.Position, dumpText.Size, dumpText.AutomaticSize = UDim2.fromOffset(8, 8), UDim2.new(1, -16, 0, 0), Enum.AutomaticSize.Y
dumpText.Parent = dumpBox
button(dumpPage, "Copy dump", 0, 336, 110, 26, COL.accent, function()
	local text = dump()
	dumpText.Text = string.sub(text, 1, 6000)
	pcall(function() setclipboard(text) end)
	log("Dump copied (" .. #text .. " characters).", COL.ok)
end)
button(dumpPage, "Show dump", 118, 336, 110, 26, COL.panel, function()
	dumpText.Text = string.sub(dump(), 1, 6000)
end)
showTab("Signal Lost")
RS.Heartbeat:Connect(function()
	tick()
	for key, status in pairs(ui.statusOf) do
		if S.running and key == S.key then
			status.Text = "Playing. " .. S.presses .. " presses, " .. S.restarts .. " restarts. " .. S.debug
		elseif not S.running then
			status.Text = "Ready. Press Play."
		end
	end
end)
UIS.InputBegan:Connect(function(i, typing)
	if not typing and i.KeyCode == Enum.KeyCode.RightShift then main.Visible = not main.Visible end
end)
log("Menu ready. Right Shift shows or hides it.", COL.ok)
