--!native

local stdio = require("@lune/stdio")
local sorenfish = require("./src")

local readline = stdio["readLine"]
local write = stdio.write

local state = sorenfish.uci.newuci(function(msg)
	write(msg .. "\n")
end)

while true do
	local ok, line = pcall(readline)
	if not ok or line == nil or #line == 0 then
		break
	end
	if not sorenfish.uci.handleline(state, line) then
		break
	end
end
