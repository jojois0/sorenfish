--!native

local const = require("./const")
local board = require("./board")
local fen = require("./fen")
local movegen = require("./movegen")
local skill = require("./skill")

local movetouci = const.movetouci
local makemove = board.makemove
local fromfen = fen.fromfen
local genlegal = movegen.genlegal
local newrng = skill.newrng
local nextu32 = skill.nextu32

local bookmap = {}
local poscount = 0
local bookrng = newrng(bit32.bxor(os.time(), math.floor(os.clock() * 1000000), 0x51a7b3c9))
local tmpbuf = table.create(256, 0)

local function finduci(pos, ucistr)
	local n = genlegal(pos, tmpbuf)
	for i = 1, n do
		local mv = tmpbuf[i]
		if movetouci(mv) == ucistr then
			return mv
		end
	end
	return 0
end

local function recordmove(hlo, hhi, mv, weight)
	local bucket = bookmap[hhi]
	if not bucket then
		bucket = {}
		bookmap[hhi] = bucket
	end
	local list = bucket[hlo]
	if not list then
		list = {}
		bucket[hlo] = list
		poscount += 1
	end
	for i = 1, #list do
		if list[i].move == mv then
			list[i].weight += weight
			return
		end
	end
	list[#list + 1] = { move = mv, weight = weight }
end

local function addline(uciline, weight)
	local w = weight or 1
	if w <= 0 then
		return false
	end
	local pos = fromfen(fen.startfen)
	if not pos then
		return false
	end
	local parts = string.split(uciline, " ")
	for i = 1, #parts do
		local uci = parts[i]
		if #uci > 0 then
			local mv = finduci(pos, uci)
			if mv == 0 then
				return false
			end
			recordmove(pos.hashlo, pos.hashhi, mv, w)
			makemove(pos, mv)
		end
	end
	return true
end

local function entries(pos)
	local bucket = bookmap[pos.hashhi]
	if not bucket then
		return nil
	end
	return bucket[pos.hashlo]
end

local function probe(pos, seed)
	local list = entries(pos)
	if not list or #list == 0 then
		return 0
	end
	local total = 0
	for i = 1, #list do
		total += list[i].weight
	end
	if total <= 0 then
		return list[1].move
	end
	local rng = if seed ~= nil then newrng(seed) else bookrng
	local pick = nextu32(rng) % total
	local acc = 0
	for i = 1, #list do
		acc += list[i].weight
		if pick < acc then
			return list[i].move
		end
	end
	return list[1].move
end

local function size()
	return poscount
end

local defaultlines = {
	{ line = "e2e4 e7e5 g1f3 b8c6 f1c4 f8c5 c2c3 g8f6 d2d4 e5d4 c3d4 c5b4", w = 10 },
	{ line = "e2e4 e7e5 g1f3 b8c6 f1c4 g8f6 d2d3 f8c5 c2c3 d7d6", w = 8 },
	{ line = "e2e4 e7e5 g1f3 b8c6 f1b5 a7a6 b5a4 g8f6 e1g1 f8e7", w = 10 },
	{ line = "e2e4 e7e5 g1f3 b8c6 d2d4 e5d4 f3d4 g8f6 b1c3 f8b4", w = 6 },
	{ line = "e2e4 e7e5 g1f3 g8f6 f3e5 d7d6 e5f3 f6e4 d2d4 d6d5", w = 5 },
	{ line = "e2e4 c7c5 g1f3 d7d6 d2d4 c5d4 f3d4 g8f6 b1c3 a7a6", w = 10 },
	{ line = "e2e4 c7c5 g1f3 b8c6 d2d4 c5d4 f3d4 g8f6 b1c3 e7e5", w = 7 },
	{ line = "e2e4 c7c5 g1f3 e7e6 d2d4 c5d4 f3d4 b8c6 b1c3 d8c7", w = 6 },
	{ line = "e2e4 e7e6 d2d4 d7d5 b1c3 g8f6 c1g5 f8e7 e4e5 f6d7", w = 7 },
	{ line = "e2e4 e7e6 d2d4 d7d5 e4e5 c7c5 c2c3 b8c6 g1f3 d8b6", w = 5 },
	{ line = "e2e4 c7c6 d2d4 d7d5 b1c3 d5e4 c3e4 c8f5 e4g3 f5g6", w = 7 },
	{ line = "d2d4 d7d5 c2c4 e7e6 b1c3 g8f6 c1g5 f8e7 e2e3 e8g8", w = 10 },
	{ line = "d2d4 d7d5 c2c4 c7c6 g1f3 g8f6 b1c3 d5c4 a2a4 c8f5", w = 8 },
	{ line = "d2d4 g8f6 c2c4 g7g6 b1c3 f8g7 e2e4 d7d6 g1f3 e8g8", w = 9 },
	{ line = "d2d4 g8f6 c2c4 e7e6 b1c3 f8b4 e2e3 e8g8 f1d3 d7d5", w = 8 },
	{ line = "d2d4 d7d5 c1f4 g8f6 e2e3 c7c5 c2c3 b8c6 g1f3 e7e6", w = 6 },
	{ line = "c2c4 c7c5 b1c3 b8c6 g2g3 g7g6 f1g2 f8g7 g1f3 g8f6", w = 6 },
	{ line = "c2c4 e7e5 b1c3 g8f6 g1f3 b8c6 g2g3 d7d5 c4d5 f6d5", w = 6 },
	{ line = "g1f3 d7d5 g2g3 g8f6 f1g2 c7c6 e1g1 c8f5 d2d3 e7e6", w = 5 },
}

for i = 1, #defaultlines do
	local d = defaultlines[i]
	assert(addline(d.line, d.w), "invalid opening book line " .. tostring(i))
end

return {
	probe = probe,
	entries = entries,
	addline = addline,
	size = size,
}
