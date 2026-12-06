--!native

local band = bit32.band
local bor = bit32.bor
local lshift = bit32.lshift
local rshift = bit32.rshift

local empty = 0
local pawn = 1
local knight = 2
local bishop = 3
local rook = 4
local queen = 5
local king = 6

local white = 8
local black = 16

local wpawn = white + pawn
local wknight = white + knight
local wbishop = white + bishop
local wrook = white + rook
local wqueen = white + queen
local wking = white + king

local bpawn = black + pawn
local bknight = black + knight
local bbishop = black + bishop
local brook = black + rook
local bqueen = black + queen
local bking = black + king

local wkcastle = 1
local wqcastle = 2
local bkcastle = 4
local bqcastle = 8

local flagquiet = 0
local flagdouble = 1
local flagcastlek = 2
local flagcastleq = 3
local flagcap = 4
local flagep = 5
local flagpromon = 8
local flagpromob = 9
local flagpromor = 10
local flagpromoq = 11
local flagpromocapn = 12
local flagpromocapb = 13
local flagpromocapr = 14
local flagpromocapq = 15

local castlemask = buffer.create(128)
buffer.fill(castlemask, 0, 15, 128)
buffer.writeu8(castlemask, 0x00, 13)
buffer.writeu8(castlemask, 0x04, 12)
buffer.writeu8(castlemask, 0x07, 14)
buffer.writeu8(castlemask, 0x70, 7)
buffer.writeu8(castlemask, 0x74, 3)
buffer.writeu8(castlemask, 0x77, 11)

local zpieceidx = buffer.create(24)
for pt = 1, 6 do
	buffer.writeu8(zpieceidx, white + pt, pt - 1)
	buffer.writeu8(zpieceidx, black + pt, pt + 5)
end

local knightdirs = { -33, -31, -18, -14, 14, 18, 31, 33 }
local kingdirs = { -17, -16, -15, -1, 1, 15, 16, 17 }
local bishopdirs = { -17, -15, 15, 17 }
local rookdirs = { -16, -1, 1, 16 }

local absray = buffer.create(239)
for i = 1, 8 do
	local dir = kingdirs[i]
	local cdir = math.abs(dir)
	for k = 1, 7 do
		buffer.writeu8(absray, dir * k + 119, cdir)
	end
end

local promotochar = { "n", "b", "r", "q" }

local function packmove(from, to, flag)
	return bor(from, lshift(to, 7), lshift(flag, 14))
end

local function movefrom(mv)
	return band(mv, 127)
end

local function moveto(mv)
	return band(rshift(mv, 7), 127)
end

local function moveflag(mv)
	return rshift(mv, 14)
end

local function sqto64(sq)
	return rshift(sq + band(sq, 7), 1)
end

local function sq64to88(sq64)
	return lshift(rshift(sq64, 3), 4) + band(sq64, 7)
end

local function sqtoname(sq)
	local file = band(sq, 7)
	local rank = rshift(sq, 4)
	return string.char(97 + file, 49 + rank)
end

local function nametosq(name)
	if #name ~= 2 then
		return -1
	end
	local f = string.byte(name, 1) - 97
	local r = string.byte(name, 2) - 49
	if f < 0 or f > 7 or r < 0 or r > 7 then
		return -1
	end
	return lshift(r, 4) + f
end

local function movetouci(mv)
	local from = movefrom(mv)
	local to = moveto(mv)
	local flag = moveflag(mv)
	local s = sqtoname(from) .. sqtoname(to)
	if band(flag, 8) ~= 0 then
		return s .. promotochar[band(flag, 3) + 1]
	end
	return s
end

return {
	empty = empty,
	pawn = pawn,
	knight = knight,
	bishop = bishop,
	rook = rook,
	queen = queen,
	king = king,
	white = white,
	black = black,
	wpawn = wpawn,
	wknight = wknight,
	wbishop = wbishop,
	wrook = wrook,
	wqueen = wqueen,
	wking = wking,
	bpawn = bpawn,
	bknight = bknight,
	bbishop = bbishop,
	brook = brook,
	bqueen = bqueen,
	bking = bking,
	wkcastle = wkcastle,
	wqcastle = wqcastle,
	bkcastle = bkcastle,
	bqcastle = bqcastle,
	flagquiet = flagquiet,
	flagdouble = flagdouble,
	flagcastlek = flagcastlek,
	flagcastleq = flagcastleq,
	flagcap = flagcap,
	flagep = flagep,
	flagpromon = flagpromon,
	flagpromob = flagpromob,
	flagpromor = flagpromor,
	flagpromoq = flagpromoq,
	flagpromocapn = flagpromocapn,
	flagpromocapb = flagpromocapb,
	flagpromocapr = flagpromocapr,
	flagpromocapq = flagpromocapq,
	castlemask = castlemask,
	zpieceidx = zpieceidx,
	knightdirs = knightdirs,
	kingdirs = kingdirs,
	bishopdirs = bishopdirs,
	rookdirs = rookdirs,
	absray = absray,
	packmove = packmove,
	movefrom = movefrom,
	moveto = moveto,
	moveflag = moveflag,
	sqto64 = sqto64,
	sq64to88 = sq64to88,
	sqtoname = sqtoname,
	nametosq = nametosq,
	movetouci = movetouci,
}
