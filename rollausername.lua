--[[
	Roll A Username - Signal Lost autoplayer (v5.1)
	Signal Lost only. It reads the play board, finds the player and the
	moving hazards, jumps over the low ones, and never jumps into a high one.
	The screen is read 10 times a second, not on every frame, so it stays light.
	Right Shift shows the menu.
]]
local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local RS = game:GetService("RunService")
local TS = game:GetService("TextService")
local VIM = game:GetService("VirtualInputManager")
local PG = Players.LocalPlayer:WaitForChild("PlayerGui")
local CAM = workspace.CurrentCamera

local NAME = "Signal Lost"
local WORDS = { "signal", "lost", "arcade", "nameroll", "rollausername", "roll a username" }

local COL = {
	bg = Color3.fromRGB(14, 14, 18), panel = Color3.fromRGB(23, 23, 30),
	panel2 = Color3.fromRGB(31, 31, 40), line = Color3.fromRGB(40, 40, 52),
	text = Color3.fromRGB(236, 236, 244), dim = Color3.fromRGB(142, 142, 158),
	accent = Color3.fromRGB(123, 97, 255), ok = Color3.fromRGB(90, 220, 150),
	warn = Color3.fromRGB(255, 196, 90), bad = Color3.fromRGB(255, 100, 110),
}

local S = {
	running = false, input = "space", lead = 0.17,
	player = nil, board = nil, groundY = nil, speed = 300,
	presses = 0, restarts = 0, startedAt = 0, lastMove = 0, lastPress = 0,
	calibrating = false, calibratedAt = 0, pick = false, debug = "", debug2 = "",
	restFeet = 0, hz = {}, manual = false, jumpStart = 0, wasAir = false, airtime = nil,
}
local pressOf = setmetatable({}, { __mode = "k" })
local hist = setmetatable({}, { __mode = "k" })
local ui = { statusOf = {} }
local LOG = nil
local function log(t, c)
	pcall(print, "[RAU] " .. tostring(t))
	if LOG then LOG(tostring(t), c) end
end
local function clamp(v, a, b) if v < a then return a end if v > b then return b end return v end
local function hasWord(name)
	local s = string.lower(tostring(name))
	for _, w in ipairs(WORDS) do if string.find(s, w, 1, true) then return true end end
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
local function guiRoot()
	for _, r in ipairs(roots()) do if hasWord(r.Name) then return r end end
	for _, r in ipairs(roots()) do
		for _, d in ipairs(r:GetDescendants()) do
			if (d:IsA("Frame") or d:IsA("CanvasGroup")) and shown(d) and hasWord(d.Name) then return d end
		end
	end
	return nil
end
-- the window and the board are found now and then, not on every frame
local boardRect
local rootCache, rootAt = nil, 0
local boardCache, boardAt = nil, 0
local function rootNow()
	local now = os.clock()
	if rootCache and now - rootAt < 1.0 and rootCache.Parent then return rootCache end
	rootCache, rootAt = guiRoot(), now
	return rootCache
end
local function boardNow()
	local now = os.clock()
	if boardCache and now - boardAt < 0.5 and boardCache.obj.Parent then
		local d = boardCache.obj
		local ok, pos = pcall(function() return d.AbsolutePosition end)
		if ok and pos then
			return { x = pos.X, y = pos.Y, w = d.AbsoluteSize.X, h = d.AbsoluteSize.Y, obj = d }
		end
	end
	boardCache, boardAt = boardRect(), now
	return boardCache
end
local function isOpen() return rootNow() ~= nil end
-- the biggest visible box inside the window is the play board
function boardRect()
	local root = rootNow()
	if not root then return nil end
	local best = nil
	local function take(d)
		if d == root or not shown(d) then return end
		local ok, size = pcall(function() return d.AbsoluteSize end)
		if not ok or not size or size.X < 160 or size.Y < 100 then return end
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
		if ok and size and size.X >= 160 and size.Y >= 100 then
			best = { x = root.AbsolutePosition.X, y = root.AbsolutePosition.Y, w = size.X, h = size.Y, obj = root }
		end
	end
	return best
end
local function collect()
	local root, board = rootNow(), boardNow()
	if not root or not board then return {}, nil end
	local out = {}
	local bx, by = board.x, board.y
	local br, bb = board.x + board.w, board.y + board.h
	local area = board.w * board.h
	for _, d in ipairs(root:GetDescendants()) do
		if d:IsA("Frame") or d:IsA("ImageLabel") or d:IsA("ImageButton")
			or d:IsA("TextButton") or d:IsA("TextLabel") or d:IsA("CanvasGroup") then
			if shown(d) then
				local ok, size = pcall(function() return d.AbsoluteSize end)
				if ok and size and size.X >= 3 and size.Y >= 3 then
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
local function track(list, dt)
	local now = os.clock()
	for _, o in ipairs(list) do
		local r = hist[o.obj]
		if not r then
			hist[o.obj] = { x0 = o.x, x = o.x, y = o.y, w = o.w, h = o.h, vx = 0, age = dt, moved = 0, seen = now }
		else
			r.age += dt
			if dt > 0.001 then r.vx = (o.x - r.x) / dt end
			r.x, r.y, r.w, r.h, r.seen = o.x, o.y, o.w, o.h, now
			r.moved = math.abs(o.x - r.x0)
		end
	end
end
local function findGround(list, board)
	local best
	for _, o in ipairs(list) do
		local r = hist[o.obj]
		if r and r.h <= 8 and r.w >= board.w * 0.45 and r.moved < 8 then
			if not best or o.y > best then best = o.y end
		end
	end
	if best then return best end
	return board.y + board.h * 0.78
end
local function findPlayer(list, board, groundY)
	local best, bestScore
	for _, o in ipairs(list) do
		local r = hist[o.obj]
		if r and r.moved < 8 and r.age > 0.12 then
			local h, w = r.h, r.w
			if h >= 10 and h < board.h * 0.5 and w >= 8 and w < board.w * 0.25
				and o.y + h <= groundY + 8 and o.y > board.y + board.h * 0.15 then
				local cx = o.x + w / 2
				local score = w * h - math.abs(cx - (board.x + board.w * 0.13)) * 0.6
				if score > (bestScore or -math.huge) then bestScore, best = score, o end
			end
		end
	end
	if not best then return nil end
	-- the sprite can be built from more than one piece: join the ones that sit on it
	local x0, y0 = best.x, best.y
	local x1, y1 = best.x + best.w, best.y + best.h
	local grew = true
	while grew do
		grew = false
		for _, o in ipairs(list) do
			local r = hist[o.obj]
			if r and r.moved < 8 and r.h < board.h * 0.5 and r.h > 2
				and o.x + o.w > x0 - 12 and o.x < x1 + 12
				and o.y + o.h > y0 - 12 and o.y < y1 + 12 then
				local nx0, ny0 = math.min(x0, o.x), math.min(y0, o.y)
				local nx1, ny1 = math.max(x1, o.x + o.w), math.max(y1, o.y + o.h)
				if nx1 - nx0 < board.w * 0.3 and ny1 - ny0 < board.h * 0.5 then
					if nx0 ~= x0 or ny0 ~= y0 or nx1 ~= x1 or ny1 ~= y1 then
						x0, y0, x1, y1 = nx0, ny0, nx1, ny1
						grew = true
					end
				end
			end
		end
	end
	return { obj = best.obj, x = x0, y = y0, w = x1 - x0, h = y1 - y0 }
end
local function hazards(list, board, groundY)
	local out = {}
	for _, o in ipairs(list) do
		local r = hist[o.obj]
		if r and r.moved > 6 and r.vx < -4 then
			local bottom = o.y + r.h
			if bottom <= groundY + 8 and bottom > board.y + board.h * 0.1 then
				if (r.w >= 13 or r.h >= 13) and r.w * r.h > 90 then
					table.insert(out, { obj = o.obj, x = o.x, y = o.y, w = r.w, h = r.h, vx = r.vx, bottom = bottom })
				end
			end
		end
	end
	return out
end
local function speedOf(list)
	local vals = {}
	for _, o in ipairs(list) do
		local r = hist[o.obj]
		if r and r.moved > 6 and r.w * r.h >= 8 then
			table.insert(vals, math.abs(r.vx))
		end
	end
	if #vals == 0 then return end
	table.sort(vals)
	local med = vals[math.floor((#vals + 1) / 2)]
	if med and med > 20 then S.speed = S.speed * 0.6 + med * 0.4 end
end
local function centre()
	local b = S.board
	if b then return b.x + b.w / 2, b.y + b.h / 2 end
	return CAM.ViewportSize.X / 2, CAM.ViewportSize.Y / 2
end
local function press(quiet)
	local ok
	if S.input == "click" then
		ok = pcall(function()
			local x, y = centre()
			VIM:SendMouseButtonEvent(x, y, 0, true, game, 1)
			task.delay(0.02, function()
				pcall(VIM.SendMouseButtonEvent, VIM, x, y, 0, false, game, 1)
			end)
		end)
	else
		ok = pcall(function()
			VIM:SendKeyEvent(true, Enum.KeyCode.Space, false, game)
			task.delay(0.02, function()
				pcall(VIM.SendKeyEvent, VIM, false, Enum.KeyCode.Space, false, game)
			end)
		end)
	end
	if not quiet then
		if ok then S.presses += 1 else log("The jump did not go through. Try the click mode.", COL.bad) end
	end
	S.lastPress = os.clock()
end
local function calibrate(quiet)
	if not isOpen() then
		log("I cannot see the Signal Lost window. Open it first.", COL.warn)
		return
	end
	local list, board = collect()
	if not board then
		log("The window is open, but I see no play board inside it.", COL.warn)
		return
	end
	S.calibrating = true
	if not quiet then log("Reading Signal Lost ...", COL.dim) end
	for _ = 1, 15 do
		local l = collect()
		track(l, 0.03)
		task.wait(0.03)
	end
	S.calibrating = false
	S.calibratedAt = os.clock()
	S.board = board
	local list2 = collect()
	track(list2, 0.001)
	S.groundY = findGround(list2, board)
	local p = findPlayer(list2, board, S.groundY)
	S.restFeet = p and (p.y + p.h) or 0
	if not p then
		log("No player sprite found. Press Set player, then click the player.", COL.bad)
		return
	end
	S.player = p.obj
	S.box = p
	local hz = hazards(list2, board, S.groundY)
	S.hz = hz
	if not quiet then
		log("Board " .. math.floor(board.w) .. "x" .. math.floor(board.h) .. ", floor "
			.. math.floor(S.groundY) .. ", " .. #hz .. " hazards seen.", COL.ok)
		log("Player: " .. p.obj:GetFullName(), COL.ok)
	end
end
local function pickPlayer() S.pick = true log("Click the player sprite in the game now.", COL.warn) end
UIS.InputBegan:Connect(function(input, typing)
	if typing or not S.pick then return end
	if input.UserInputType ~= Enum.UserInputType.MouseButton1
		and input.UserInputType ~= Enum.UserInputType.Touch then return end
	S.pick = false
	local best, bestArea = nil, math.huge
	for _, o in ipairs((collect())) do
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
local function playerBox(list)
	if not S.player or not S.player.Parent then return nil end
	local ok, pos = pcall(function() return S.player.AbsolutePosition end)
	if not ok or not pos then return nil end
	local s = S.player.AbsoluteSize
	local x, y, w, h = pos.X, pos.Y, s.X, s.Y
	for _, o in ipairs(list) do
		if o.obj ~= S.player then
			local r = hist[o.obj]
			if r and r.moved < 8 and r.h > 2 and r.h < 200
				and o.x + o.w > x - 12 and o.x < x + w + 12
				and o.y + o.h > y - 12 and o.y < y + h + 12 then
				local nx0, ny0 = math.min(x, o.x), math.min(y, o.y)
				local nx1, ny1 = math.max(x + w, o.x + o.w), math.max(y + h, o.y + o.h)
				if nx1 - nx0 < (S.board and S.board.w or 400) * 0.3 then
					x, y, w, h = nx0, ny0, nx1 - nx0, ny1 - ny0
				end
			end
		end
	end
	return { x = x, y = y, w = w, h = h }
end
local function think()
	local p = S.box
	if not p then return end
	local feet = p.y + p.h
	if feet > S.restFeet then S.restFeet = feet end
	if S.restFeet - feet > 14 then
		S.debug2 = "in the air"
		return
	end
	local px1 = p.x + p.w
	local speed = math.max(S.speed, 40)
	local lead = clamp(S.lead, 0.05, 0.6)
	local danger, dangerD = nil, math.huge
	local overhead = false
	for _, o in ipairs(S.hz) do
		local ox1 = o.x + o.w
		local d = o.x - px1
		if ox1 > p.x - 4 and d < speed * 0.55 + 90 then
			if o.bottom > p.y + 8 then
				if d > -o.w * 0.6 and d < dangerD then danger, dangerD = o, d end
			else
				if ox1 > p.x - 8 and o.x < px1 + speed * 0.18 then overhead = true end
			end
		end
	end
	S.debug = string.format("spd %.0f | %s", speed,
		danger and string.format("%.0fpx %.2fs", dangerD, dangerD / speed) or "clear")
	S.debug2 = overhead and "high hazard over you" or ""
	if not danger then return end
	if dangerD > speed * lead then return end
	local t = pressOf[danger.obj]
	if t and os.clock() - t < 2 then return end
	if overhead then
		S.debug2 = "holding the jump"
		return
	end
	if os.clock() - S.lastPress < 0.15 then return end
	pressOf[danger.obj] = os.clock()
	S.jumpStart = os.clock()
	press()
end
-- one jump is measured: how long the sprite stays off the floor
local function measureJump()
	local p = S.box
	if not p then return end
	if (S.restFeet - (p.y + p.h)) > 10 then S.wasAir = true return end
	if S.wasAir and S.jumpStart > 0 then
		local t = os.clock() - S.jumpStart
		if t > 0.08 and t < 2.5 then
			S.airtime = S.airtime and (S.airtime * 0.6 + t * 0.4) or t
			if not S.manual then S.lead = clamp(S.airtime * 0.5, 0.06, 0.5) end
		end
		S.jumpStart, S.wasAir = 0, false
	end
end
-- the whole screen is read 10 times a second, only moving pieces in between
local sampleAt, walked = 0, {}
local function sample(now)
	if now - sampleAt >= 0.1 or #walked == 0 then
		walked = (collect())
		sampleAt = now
		return walked, boardNow()
	end
	for i = #walked, 1, -1 do
		local o = walked[i]
		if not o.obj.Parent then
			table.remove(walked, i)
		else
			local h = hist[o.obj]
			if o.obj == S.player or (h and (h.moved > 2 or math.abs(h.vx) > 6)) then
				local ok, pos = pcall(function() return o.obj.AbsolutePosition end)
				if ok and pos then
					local sz = o.obj.AbsoluteSize
					o.x, o.y, o.w, o.h = pos.X, pos.Y, sz.X, sz.Y
				end
			end
		end
	end
	return walked, boardNow()
end
local lastSample = 0
local function tick()
	if not S.running then return end
	if not isOpen() then return end
	local now = os.clock()
	local dt = now - lastSample
	if dt < 0.03 then return end
	lastSample = now
	local list, board = sample(now)
	if not board then return end
	S.board = board
	track(list, dt)
	speedOf(list)
	S.groundY = findGround(list, board)
	S.box = playerBox(list)
	if not S.box or not S.player or not S.player.Parent then
		if not S.calibrating and now - S.calibratedAt > 1.5 then
			S.calibratedAt = now
			task.spawn(calibrate, true)
		end
		return
	end
	S.hz = hazards(list, board, S.groundY)
	measureJump()
	local moving = false
	for _, o in ipairs(list) do
		local r = hist[o.obj]
		if r and math.abs(r.vx) > 6 then moving = true break end
	end
	if moving then
		S.lastMove = now
	elseif now - math.max(S.lastMove, S.startedAt) > 1.3 then
		S.restarts += 1
		S.lastMove = now
		log("The run looks stopped. Pressing Space to start again.", COL.warn)
		press(true)
		return
	end
	think()
end
local function start()
	S.running = true
	S.startedAt, S.lastMove, S.calibratedAt = os.clock(), os.clock(), os.clock()
	S.presses, S.restarts, S.restFeet = 0, 0, 0
	calibrate(false)
	if S.running then log(NAME .. ": autoplay on.", COL.ok) end
end
local function stop() S.running = false log("Autoplay off.", COL.dim) end
local function dump()
	local out = {}
	local function add(...) table.insert(out, table.concat({ ... }, " ")) end
	add("RAU dump v5 | place", game.PlaceId, "|", os.date("%Y-%m-%d %H:%M:%S"))
	add("viewport", CAM.ViewportSize.X .. "x" .. CAM.ViewportSize.Y)
	add(string.format("speed %.0f | floor %s | lead %.2fs | airtime %s | presses %d",
		S.speed, tostring(S.groundY), S.lead, tostring(S.airtime), S.presses))
	add("debug", S.debug, "|", S.debug2)
	local r, b = rootNow(), boardNow()
	add("window:", r and r:GetFullName() or "not found")
	add("board:", b and string.format("%.0f,%.0f %.0fx%.0f %s", b.x, b.y, b.w, b.h, b.obj:GetFullName()) or "not found")
	add("player:", S.player and S.player:GetFullName() or "none")
	local list = (collect())
	add("pieces:", #list, "| hazards:", #S.hz)
	for _, o in ipairs(list) do
		local h = hist[o.obj]
		add("  ", o.obj:GetFullName(), string.format("pos=%.0f,%.0f size=%.0fx%.0f moved=%s vx=%s",
			o.x, o.y, o.w, o.h, h and string.format("%.0f", h.moved) or "-",
			h and string.format("%.1f", h.vx) or "-"))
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
label(bar, "Roll A Username  ·  Signal Lost", 30, 10, W - 110, COL.text, 13, true)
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
local tabs = { "Signal Lost", "Log", "Dump" }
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
local page = pages["Signal Lost"]
label(page, NAME, 0, 0, 300, COL.text, 14, true)
local status = label(page, "Open Signal Lost, then press Play.", 0, 20, 420, COL.dim, 11)
ui.statusOf.signal = status
button(page, "Play", 0, 48, 92, 28, COL.accent, function()
	task.spawn(start)
	status.Text = "Reading the screen ..."
end)
button(page, "Stop", 98, 48, 76, 28, COL.panel2, function() stop() status.Text = "Stopped." end)
button(page, "Test jump", 180, 48, 100, 28, COL.panel, function()
	press(true)
	log("One test jump sent.", COL.dim)
	status.Text = "Test jump sent."
end)
button(page, "Set player", 0, 84, 110, 28, COL.panel, function()
	pickPlayer()
	status.Text = "Click the player in the game."
end)
button(page, "Read again", 118, 84, 100, 28, COL.panel, function()
	task.spawn(calibrate, false)
	status.Text = "Reading the screen ..."
end)
button(page, "Copy dump", 226, 84, 100, 28, COL.panel, function()
	local text = dump()
	pcall(function() setclipboard(text) end)
	log("Dump copied (" .. #text .. " characters).", COL.ok)
	status.Text = "Dump copied. Send it to Buffy."
end)
local keyBtn = button(page, "Jump: Space", 0, 122, 128, 28, COL.panel, function()
	if S.input == "space" then
		S.input, keyBtn.Text = "click", "Jump: Click"
		log("The jump is now a screen click.", COL.dim)
	else
		S.input, keyBtn.Text = "space", "Jump: Space"
		log("The jump is now the Space key.", COL.dim)
	end
end)
local tune = label(page, "", 140, 128, 240, COL.dim, 11)
local function paint()
	tune.Text = "Jump lead: " .. math.floor(S.lead * 1000 + 0.5) .. " ms"
		.. (S.manual and " (set by you)" or (S.airtime and " (auto)" or ""))
end
paint()
local function nudge(a)
	S.lead = clamp(S.lead + a * 0.01, 0.05, 0.6)
	S.manual = true
	paint()
end
button(page, "-", 140, 160, 30, 26, COL.panel, function() nudge(-1) end)
button(page, "+", 176, 160, 30, 26, COL.panel, function() nudge(1) end)
button(page, "Reset", 212, 160, 60, 26, COL.panel, function() S.lead, S.manual, S.airtime = 0.17, false, nil paint() end)
label(page, "Press + to jump earlier, - to jump later.", 0, 196, 420, COL.dim, 11)
label(page, "Only low blocks are jumped. It waits when a high one is over you.", 0, 214, 440, COL.dim, 11)
label(page, "If it picks the wrong sprite, press Set player and click it.", 0, 232, 440, COL.dim, 11)
label(page, "Right Shift hides this menu.", 0, 250, 420, COL.dim, 11)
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
LOG("Ready. Place " .. game.PlaceId .. ", Signal Lost only.", COL.ok)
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
local statusAt = 0
RS.Heartbeat:Connect(function()
	tick()
	if os.clock() - statusAt < 0.3 then return end
	statusAt = os.clock()
	if S.running then
		status.Text = "Playing. " .. S.presses .. " jumps, " .. S.restarts .. " restarts. "
			.. S.debug .. (S.debug2 ~= "" and (" | " .. S.debug2) or "")
	else
		status.Text = "Ready. Press Play."
	end
end)
UIS.InputBegan:Connect(function(i, typing)
	if not typing and i.KeyCode == Enum.KeyCode.RightShift then main.Visible = not main.Visible end
end)
log("Menu ready. Right Shift shows or hides it.", COL.ok)
