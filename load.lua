local raw = "https://raw.githubusercontent.com/bubothy/roll-a-username-script/main/rollausername.lua"
local ok, err = pcall(function()
	local code = game:HttpGet(raw .. "?t=" .. tostring(os.time()))
	local fn = (loadstring or load)(code)
	fn()
end)
if not ok then warn("[RAU] " .. tostring(err)) end
