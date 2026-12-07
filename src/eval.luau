--!native

local const = require("./const")

local band = bit32.band
local bor = bit32.bor
local bxor = bit32.bxor
local lshift = bit32.lshift
local rshift = bit32.rshift
local readu8 = buffer.readu8
local writeu8 = buffer.writeu8
local readi16 = buffer.readi16
local writei16 = buffer.writei16
local readu32 = buffer.readu32
local writeu32 = buffer.writeu32

local pawn = const.pawn
local knight = const.knight
local bishop = const.bishop
local rook = const.rook
local queen = const.queen
local king = const.king
local white = const.white
local black = const.black
local wpawn = const.wpawn
local bpawn = const.bpawn
local knightdirs = const.knightdirs
local bishopdirs = const.bishopdirs
local rookdirs = const.rookdirs
local sqto64 = const.sqto64

local pieceval = { 100, 320, 330, 500, 900, 0 }
local mgval = { 82, 337, 365, 477, 1025, 0 }
local egval = { 94, 281, 297, 512, 936, 0 }
local phaseinc = { 0, 1, 1, 2, 4, 0 }

local mgpsqt = {
	{
		0, 0, 0, 0, 0, 0, 0, 0,
		98, 134, 61, 95, 68, 126, 34, -11,
		-6, 7, 26, 31, 65, 56, 25, -20,
		-14, 13, 6, 21, 23, 12, 17, -23,
		-27, -2, -5, 12, 17, 6, 10, -25,
		-26, -4, -4, -10, 3, 3, 33, -12,
		-35, -1, -20, -23, -15, 24, 38, -22,
		0, 0, 0, 0, 0, 0, 0, 0,
	},
	{
		-167, -89, -34, -49, 61, -97, -15, -107,
		-73, -41, 72, 36, 23, 62, 7, -17,
		-47, 60, 37, 65, 84, 129, 73, 44,
		-9, 17, 19, 53, 37, 69, 18, 22,
		-13, 4, 16, 13, 28, 19, 21, -8,
		-23, -9, 12, 10, 19, 17, 25, -16,
		-29, -53, -12, -3, -1, 18, -14, -19,
		-105, -21, -58, -33, -17, -28, -19, -23,
	},
	{
		-29, 4, -82, -37, -25, -42, 7, -8,
		-26, 16, -18, -13, 30, 59, 18, -47,
		-16, 37, 43, 40, 35, 50, 37, -2,
		-4, 5, 19, 50, 37, 37, 7, -2,
		-6, 13, 13, 26, 34, 12, 10, 4,
		0, 15, 15, 15, 14, 27, 18, 10,
		4, 15, 16, 0, 7, 21, 33, 1,
		-33, -3, -14, -21, -13, -12, -39, -21,
	},
	{
		32, 42, 32, 51, 63, 9, 31, 43,
		27, 32, 58, 62, 80, 67, 26, 44,
		-5, 19, 26, 36, 17, 45, 61, 16,
		-24, -11, 7, 26, 24, 35, -8, -20,
		-36, -26, -12, -1, 9, -7, 6, -23,
		-45, -25, -16, -17, 3, 0, -5, -33,
		-44, -16, -20, -9, -1, 11, -6, -71,
		-19, -13, 1, 17, 16, 7, -37, -26,
	},
	{
		-28, 0, 29, 12, 59, 44, 43, 45,
		-24, -39, -5, 1, -16, 57, 28, 54,
		-13, -17, 7, 8, 29, 56, 47, 57,
		-27, -27, -16, -16, -1, 17, -2, 1,
		-9, -26, -9, -10, -2, -4, 3, -3,
		-14, 2, -11, -2, -5, 2, 14, 5,
		-35, -8, 11, 2, 8, 15, -3, 1,
		-1, -18, -9, 10, -15, -25, -31, -50,
	},
	{
		-65, 23, 16, -15, -56, -34, 2, 13,
		29, -1, -20, -7, -8, -4, -38, -29,
		-9, 24, 2, -16, -20, 6, 22, -22,
		-17, -20, -12, -27, -30, -25, -14, -36,
		-49, -1, -27, -39, -46, -44, -33, -51,
		-14, -14, -22, -46, -44, -30, -15, -27,
		1, 7, -8, -64, -43, -16, 9, 8,
		-15, 36, 12, -54, 8, -28, 24, 14,
	},
}

local egpsqt = {
	{
		0, 0, 0, 0, 0, 0, 0, 0,
		178, 173, 158, 134, 147, 132, 165, 187,
		94, 100, 85, 67, 56, 53, 82, 84,
		32, 24, 13, 5, -2, 4, 17, 17,
		13, 9, -3, -7, -7, -8, 3, -1,
		4, 7, -6, 1, 0, -5, -1, -8,
		13, 8, 8, 10, 13, 0, 2, -7,
		0, 0, 0, 0, 0, 0, 0, 0,
	},
	{
		-58, -38, -13, -28, -31, -27, -63, -99,
		-25, -8, -25, -2, -9, -25, -24, -52,
		-24, -20, 10, 9, -1, -9, -19, -41,
		-17, 3, 22, 22, 22, 11, 8, -18,
		-18, -6, 16, 25, 16, 17, 4, -18,
		-23, -3, -1, 15, 10, -3, -20, -22,
		-42, -20, -10, -5, -2, -20, -23, -44,
		-29, -51, -23, -15, -22, -18, -50, -64,
	},
	{
		-14, -21, -11, -8, -7, -9, -17, -24,
		-8, -4, 7, -12, -3, -13, -4, -14,
		2, -8, 0, -1, -2, 6, 0, 4,
		-3, 9, 12, 9, 14, 10, 3, 2,
		-6, 3, 13, 19, 7, 10, -3, -9,
		-12, -3, 8, 10, 13, 3, -7, -15,
		-14, -18, -7, -1, 4, -9, -15, -27,
		-23, -9, -23, -5, -9, -16, -5, -17,
	},
	{
		13, 10, 18, 15, 12, 12, 8, 5,
		11, 13, 13, 11, -3, 3, 8, 3,
		7, 7, 7, 5, 4, -3, -5, -3,
		4, 3, 13, 1, 2, 1, -1, 2,
		3, 5, 8, 4, -5, -6, -8, -11,
		-4, 0, -5, -1, -7, -12, -8, -16,
		-6, -6, 0, 2, -9, -9, -11, -3,
		-9, 2, 3, -1, -5, -13, 4, -20,
	},
	{
		-9, 22, 22, 27, 27, 19, 10, 20,
		-17, 20, 32, 41, 58, 25, 30, 0,
		-20, 6, 9, 49, 47, 35, 19, 9,
		3, 22, 24, 45, 57, 40, 57, 36,
		-18, 28, 19, 47, 31, 34, 39, 23,
		-16, -27, 15, 6, 9, 17, 10, 5,
		-22, -23, -30, -16, -16, -23, -36, -32,
		-33, -28, -22, -43, -5, -32, -20, -41,
	},
	{
		-74, -35, -18, -18, -11, 15, 4, -17,
		-12, 17, 14, 17, 17, 38, 23, 11,
		10, 17, 23, 15, 20, 45, 44, 13,
		-8, 22, 24, 27, 26, 33, 26, 3,
		-18, -4, 21, 24, 27, 23, 9, -11,
		-19, -3, 11, 21, 23, 16, 7, -9,
		-27, -11, 4, 13, 14, 4, -5, -17,
		-53, -34, -21, -11, -28, -14, -24, -43,
	},
}

local mgtable = table.create(768, 0)
local egtable = table.create(768, 0)
local passedmg = { 5, 10, 18, 32, 55, 90 }
local passedeg = { 10, 18, 32, 56, 95, 155 }
local centerdist = table.create(64, 0)

local wpfile = buffer.create(8)
local bpfile = buffer.create(8)
local wminrank = buffer.create(8)
local bmaxrank = buffer.create(8)
local wpawnatk = buffer.create(128)
local bpawnatk = buffer.create(128)
local kingzone = buffer.create(256)
local evalgen = 0
local wpawnsq = table.create(16, 0)
local bpawnsq = table.create(16, 0)

local kzdeltas = { -17, -16, -15, -1, 0, 1, 15, 16, 17 }
for i = 1, 9 do
	writeu8(kingzone, kzdeltas[i] + 128, 1)
end

local pawnttslots = 16384
local pawnttmask = pawnttslots - 1
local pawnttbytes = pawnttslots * 16
local pawntt = buffer.create(pawnttbytes)
local pawnhits = 0
local pawnprobes = 0

for sq64 = 0, 63 do
	local f = band(sq64, 7)
	local r = rshift(sq64, 3)
	local fd = if f < 4 then 3 - f else f - 4
	local rd = if r < 4 then 3 - r else r - 4
	centerdist[sq64 + 1] = fd + rd
end

for pt = 1, 6 do
	local mbase = mgval[pt]
	local ebase = egval[pt]
	local mpsq = mgpsqt[pt]
	local epsq = egpsqt[pt]
	for sq64 = 0, 63 do
		local widx = (pt - 1) * 64 + sq64 + 1
		local bidx = (pt + 5) * 64 + sq64 + 1
		local wsq = bxor(sq64, 56) + 1
		local bsq = sq64 + 1
		mgtable[widx] = mbase + mpsq[wsq]
		egtable[widx] = ebase + epsq[wsq]
		mgtable[bidx] = mbase + mpsq[bsq]
		egtable[bidx] = ebase + epsq[bsq]
	end
end

local function clearpawntt()
	buffer.fill(pawntt, 0, 0, pawnttbytes)
	pawnhits = 0
	pawnprobes = 0
end

local function pawnhashstats()
	return pawnhits, pawnprobes
end

local function evalpawns(brd, wpcnt, bpcnt)
	local pmg = 0
	local peg = 0
	local wmask = 0
	local bmask = 0

	for f = 0, 7 do
		local wc = readu8(wpfile, f)
		if wc > 0 then
			wmask = bor(wmask, lshift(1, f))
			if wc > 1 then
				local extra = wc - 1
				pmg -= extra * 10
				peg -= extra * 20
			end
		end
		local bc = readu8(bpfile, f)
		if bc > 0 then
			bmask = bor(bmask, lshift(1, f))
			if bc > 1 then
				local extra = bc - 1
				pmg += extra * 10
				peg += extra * 20
			end
		end
	end

	for i = 1, wpcnt do
		local sq = wpawnsq[i]
		local f = band(sq, 7)
		local r = rshift(sq, 4)
		local left = if f > 0 then f - 1 else 0
		local right = if f < 7 then f + 1 else 7

		if (f == 0 or readu8(wpfile, f - 1) == 0) and (f == 7 or readu8(wpfile, f + 1) == 0) then
			pmg -= 12
			peg -= 16
		end

		local connected = (band(sq - 17, 0x88) == 0 and readu8(brd, sq - 17) == wpawn)
			or (band(sq - 15, 0x88) == 0 and readu8(brd, sq - 15) == wpawn)
			or (band(sq - 1, 0x88) == 0 and readu8(brd, sq - 1) == wpawn)
			or (band(sq + 1, 0x88) == 0 and readu8(brd, sq + 1) == wpawn)
		if connected then
			pmg += 6
			peg += 8
		end

		local passed = true
		for af = left, right do
			if readu8(bmaxrank, af) > r then
				passed = false
				break
			end
		end
		if passed then
			pmg += passedmg[r]
			peg += passedeg[r]
			if connected then
				pmg += r * 4
				peg += r * 6
			end
		end
	end

	for i = 1, bpcnt do
		local sq = bpawnsq[i]
		local f = band(sq, 7)
		local r = rshift(sq, 4)
		local rel = 7 - r
		local left = if f > 0 then f - 1 else 0
		local right = if f < 7 then f + 1 else 7

		if (f == 0 or readu8(bpfile, f - 1) == 0) and (f == 7 or readu8(bpfile, f + 1) == 0) then
			pmg += 12
			peg += 16
		end

		local connected = (band(sq + 17, 0x88) == 0 and readu8(brd, sq + 17) == bpawn)
			or (band(sq + 15, 0x88) == 0 and readu8(brd, sq + 15) == bpawn)
			or (band(sq - 1, 0x88) == 0 and readu8(brd, sq - 1) == bpawn)
			or (band(sq + 1, 0x88) == 0 and readu8(brd, sq + 1) == bpawn)
		if connected then
			pmg -= 6
			peg -= 8
		end

		local passed = true
		for af = left, right do
			if readu8(wminrank, af) < r then
				passed = false
				break
			end
		end
		if passed then
			pmg -= passedmg[rel]
			peg -= passedeg[rel]
			if connected then
				pmg -= rel * 4
				peg -= rel * 6
			end
		end
	end

	return pmg, peg, wmask, bmask
end

local function evaluate(pos, alpha, beta)
	local brd = pos.board
	local mg = pos.mg
	local eg = pos.eg
	local phase = pos.phase

	local phlo = pos.pawnhashlo
	local phhi = pos.pawnhashhi
	local poff = lshift(band(phlo, pawnttmask), 4)
	pawnprobes += 1
	local phit = readu8(pawntt, poff + 14) == 1
		and readu32(pawntt, poff) == phhi
		and readu32(pawntt, poff + 4) == phlo

	local mgphase = if phase > 24 then 24 else phase
	local egphase = 24 - mgphase

	local wmask
	local bmask
	if phit then
		pawnhits += 1
		mg += readi16(pawntt, poff + 8)
		eg += readi16(pawntt, poff + 10)
		wmask = readu8(pawntt, poff + 12)
		bmask = readu8(pawntt, poff + 13)

		if egphase < 14 and alpha ~= nil and beta ~= nil then
			local lnum = mg * mgphase + eg * egphase
			local lsc = if lnum >= 0 then math.floor(lnum / 24) else -math.floor(-lnum / 24)
			if pos.side == black then
				lsc = -lsc
			end
			if lsc >= beta + 250 or lsc <= alpha - 250 then
				return if lsc == 0 then 0 else lsc
			end
		end
	end

	evalgen += 1
	if evalgen > 255 then
		buffer.fill(wpawnatk, 0, 0, 128)
		buffer.fill(bpawnatk, 0, 0, 128)
		evalgen = 1
	end
	local gen = evalgen
	buffer.fill(wminrank, 0, 8, 8)
	buffer.fill(bmaxrank, 0, 0, 8)

	local wlist = pos.plist[1]
	local wcnt = pos.pcount[1]
	local blist = pos.plist[2]
	local bcnt = pos.pcount[2]

	local wpcnt = 0
	local bpcnt = 0
	local wbishops = 0
	local bbishops = 0
	local wnonpawn = 0
	local bnonpawn = 0

	if not phit then
		buffer.fill(wpfile, 0, 0, 8)
		buffer.fill(bpfile, 0, 0, 8)
	end

	for i = 1, wcnt do
		local sq = wlist[i]
		local pt = band(readu8(brd, sq), 7)
		if pt == pawn then
			local f = band(sq, 7)
			local r = rshift(sq, 4)
			local a1 = sq + 15
			if band(a1, 0x88) == 0 then
				writeu8(wpawnatk, a1, gen)
			end
			local a2 = sq + 17
			if band(a2, 0x88) == 0 then
				writeu8(wpawnatk, a2, gen)
			end
			if r < readu8(wminrank, f) then
				writeu8(wminrank, f, r)
			end
			if not phit then
				writeu8(wpfile, f, readu8(wpfile, f) + 1)
				wpcnt += 1
				wpawnsq[wpcnt] = sq
			end
		elseif pt ~= king then
			wnonpawn += 1
			if pt == bishop then
				wbishops += 1
			end
		end
	end

	for i = 1, bcnt do
		local sq = blist[i]
		local pt = band(readu8(brd, sq), 7)
		if pt == pawn then
			local f = band(sq, 7)
			local r = rshift(sq, 4)
			local a1 = sq - 15
			if band(a1, 0x88) == 0 then
				writeu8(bpawnatk, a1, gen)
			end
			local a2 = sq - 17
			if band(a2, 0x88) == 0 then
				writeu8(bpawnatk, a2, gen)
			end
			if r > readu8(bmaxrank, f) then
				writeu8(bmaxrank, f, r)
			end
			if not phit then
				writeu8(bpfile, f, readu8(bpfile, f) + 1)
				bpcnt += 1
				bpawnsq[bpcnt] = sq
			end
		elseif pt ~= king then
			bnonpawn += 1
			if pt == bishop then
				bbishops += 1
			end
		end
	end

	if not phit then
		local pmg, peg, wm, bm = evalpawns(brd, wpcnt, bpcnt)
		mg += pmg
		eg += peg
		wmask = wm
		bmask = bm
		writeu32(pawntt, poff, phhi)
		writeu32(pawntt, poff + 4, phlo)
		writei16(pawntt, poff + 8, pmg)
		writei16(pawntt, poff + 10, peg)
		writeu8(pawntt, poff + 12, wm)
		writeu8(pawntt, poff + 13, bm)
		writeu8(pawntt, poff + 14, 1)
	end

	if wbishops >= 2 then
		mg += 30
		eg += 50
	end
	if bbishops >= 2 then
		mg -= 30
		eg -= 50
	end

	local wk = pos.kingsq[1]
	local wkf = band(wk, 7)
	local wkr = rshift(wk, 4)
	local bk = pos.kingsq[2]
	local bkf = band(bk, 7)
	local bkr = rshift(bk, 4)

	local watkcnt = 0
	local watkweight = 0
	local batkcnt = 0
	local batkweight = 0

	local bkoff = 128 - bk
	local wkoff = 128 - wk

	for i = 1, wcnt do
		local sq = wlist[i]
		local pt = band(readu8(brd, sq), 7)
		if pt == knight then
			local f = band(sq, 7)
			local r = rshift(sq, 4)
			if r >= 3 and r <= 5 then
				local sup = (band(sq - 17, 0x88) == 0 and readu8(brd, sq - 17) == wpawn)
					or (band(sq - 15, 0x88) == 0 and readu8(brd, sq - 15) == wpawn)
				if sup and (f == 0 or readu8(bmaxrank, f - 1) <= r) and (f == 7 or readu8(bmaxrank, f + 1) <= r) then
					mg += 18
					eg += 10
				end
			end
			local mob = 0
			local kz = 0
			for j = 1, 8 do
				local to = sq + knightdirs[j]
				if band(to, 0x88) == 0 then
					if band(readu8(brd, to), white) == 0 and readu8(bpawnatk, to) ~= gen then
						mob += 1
					end
					if readu8(kingzone, to + bkoff) == 1 then
						kz += 1
					end
				end
			end
			local dm = mob - 4
			mg += dm * 2
			eg += dm * 2
			if kz > 0 then
				watkcnt += 1
				watkweight += kz * 2
			end
		elseif pt == bishop then
			local mob = 0
			local kz = 0
			for j = 1, 4 do
				local dir = bishopdirs[j]
				local to = sq + dir
				while band(to, 0x88) == 0 do
					local tpc = readu8(brd, to)
					if band(tpc, white) == 0 and readu8(bpawnatk, to) ~= gen then
						mob += 1
					end
					if readu8(kingzone, to + bkoff) == 1 then
						kz += 1
					end
					if tpc ~= 0 then
						break
					end
					to += dir
				end
			end
			local dm = mob - 6
			mg += dm * 3
			eg += dm * 3
			if kz > 0 then
				watkcnt += 1
				watkweight += kz * 2
			end
		elseif pt == rook then
			local f = band(sq, 7)
			local r = rshift(sq, 4)
			local fbit = lshift(1, f)
			if band(wmask, fbit) == 0 then
				if band(bmask, fbit) == 0 then
					mg += 22
					eg += 12
				else
					mg += 12
					eg += 6
				end
			end
			if r == 6 then
				mg += 18
				eg += 28
			end
			local mob = 0
			local kz = 0
			for j = 1, 4 do
				local dir = rookdirs[j]
				local to = sq + dir
				while band(to, 0x88) == 0 do
					local tpc = readu8(brd, to)
					if band(tpc, white) == 0 and readu8(bpawnatk, to) ~= gen then
						mob += 1
					end
					if readu8(kingzone, to + bkoff) == 1 then
						kz += 1
					end
					if tpc ~= 0 then
						break
					end
					to += dir
				end
			end
			local dm = mob - 7
			mg += dm
			eg += dm * 2
			if kz > 0 then
				watkcnt += 1
				watkweight += kz * 3
			end
		elseif pt == queen then
			local qf = band(sq, 7)
			local qr = rshift(sq, 4)
			if math.abs(qf - bkf) <= 3 and math.abs(qr - bkr) <= 3 then
				watkcnt += 1
				watkweight += 4
			end
		end
	end

	for i = 1, bcnt do
		local sq = blist[i]
		local pt = band(readu8(brd, sq), 7)
		if pt == knight then
			local f = band(sq, 7)
			local r = rshift(sq, 4)
			if r >= 2 and r <= 4 then
				local sup = (band(sq + 17, 0x88) == 0 and readu8(brd, sq + 17) == bpawn)
					or (band(sq + 15, 0x88) == 0 and readu8(brd, sq + 15) == bpawn)
				if sup and (f == 0 or readu8(wminrank, f - 1) >= r) and (f == 7 or readu8(wminrank, f + 1) >= r) then
					mg -= 18
					eg -= 10
				end
			end
			local mob = 0
			local kz = 0
			for j = 1, 8 do
				local to = sq + knightdirs[j]
				if band(to, 0x88) == 0 then
					if band(readu8(brd, to), black) == 0 and readu8(wpawnatk, to) ~= gen then
						mob += 1
					end
					if readu8(kingzone, to + wkoff) == 1 then
						kz += 1
					end
				end
			end
			local dm = mob - 4
			mg -= dm * 2
			eg -= dm * 2
			if kz > 0 then
				batkcnt += 1
				batkweight += kz * 2
			end
		elseif pt == bishop then
			local mob = 0
			local kz = 0
			for j = 1, 4 do
				local dir = bishopdirs[j]
				local to = sq + dir
				while band(to, 0x88) == 0 do
					local tpc = readu8(brd, to)
					if band(tpc, black) == 0 and readu8(wpawnatk, to) ~= gen then
						mob += 1
					end
					if readu8(kingzone, to + wkoff) == 1 then
						kz += 1
					end
					if tpc ~= 0 then
						break
					end
					to += dir
				end
			end
			local dm = mob - 6
			mg -= dm * 3
			eg -= dm * 3
			if kz > 0 then
				batkcnt += 1
				batkweight += kz * 2
			end
		elseif pt == rook then
			local f = band(sq, 7)
			local r = rshift(sq, 4)
			local fbit = lshift(1, f)
			if band(bmask, fbit) == 0 then
				if band(wmask, fbit) == 0 then
					mg -= 22
					eg -= 12
				else
					mg -= 12
					eg -= 6
				end
			end
			if r == 1 then
				mg -= 18
				eg -= 28
			end
			local mob = 0
			local kz = 0
			for j = 1, 4 do
				local dir = rookdirs[j]
				local to = sq + dir
				while band(to, 0x88) == 0 do
					local tpc = readu8(brd, to)
					if band(tpc, black) == 0 and readu8(wpawnatk, to) ~= gen then
						mob += 1
					end
					if readu8(kingzone, to + wkoff) == 1 then
						kz += 1
					end
					if tpc ~= 0 then
						break
					end
					to += dir
				end
			end
			local dm = mob - 7
			mg -= dm
			eg -= dm * 2
			if kz > 0 then
				batkcnt += 1
				batkweight += kz * 3
			end
		elseif pt == queen then
			local qf = band(sq, 7)
			local qr = rshift(sq, 4)
			if math.abs(qf - wkf) <= 3 and math.abs(qr - wkr) <= 3 then
				batkcnt += 1
				batkweight += 4
			end
		end
	end

	if watkcnt >= 2 then
		local danger = watkweight * watkcnt * 2
		mg += if danger > 120 then 120 else danger
	end
	if batkcnt >= 2 then
		local danger = batkweight * batkcnt * 2
		mg -= if danger > 120 then 120 else danger
	end

	if wkr <= 1 and (wkf <= 2 or wkf >= 5) then
		local sleft = if wkf > 0 then wkf - 1 else 0
		local sright = if wkf < 7 then wkf + 1 else 7
		for sf = sleft, sright do
			if readu8(brd, lshift(wkr + 1, 4) + sf) == wpawn then
				mg += 14
			elseif readu8(brd, lshift(wkr + 2, 4) + sf) == wpawn then
				mg += 7
			end
			if band(wmask, lshift(1, sf)) == 0 then
				mg -= 12
			end
		end
	end

	if bkr >= 6 and (bkf <= 2 or bkf >= 5) then
		local sleft = if bkf > 0 then bkf - 1 else 0
		local sright = if bkf < 7 then bkf + 1 else 7
		for sf = sleft, sright do
			if readu8(brd, lshift(bkr - 1, 4) + sf) == bpawn then
				mg -= 14
			elseif readu8(brd, lshift(bkr - 2, 4) + sf) == bpawn then
				mg -= 7
			end
			if band(bmask, lshift(1, sf)) == 0 then
				mg += 12
			end
		end
	end

	if egphase >= 14 then
		if eg >= 200 and wnonpawn > 0 then
			local kdist = math.abs(wkf - bkf) + math.abs(wkr - bkr)
			eg += centerdist[sqto64(bk) + 1] * 10 + (14 - kdist) * 4
		elseif eg <= -200 and bnonpawn > 0 then
			local kdist = math.abs(wkf - bkf) + math.abs(wkr - bkr)
			eg -= centerdist[sqto64(wk) + 1] * 10 + (14 - kdist) * 4
		end
	end

	local num = mg * mgphase + eg * egphase
	local score = if num >= 0 then math.floor(num / 24) else -math.floor(-num / 24)
	if score == 0 then
		return 0
	end
	if pos.side == black then
		return -score
	end
	return score
end

return {
	evaluate = evaluate,
	clearpawntt = clearpawntt,
	pawnhashstats = pawnhashstats,
	pieceval = pieceval,
	mgval = mgval,
	egval = egval,
	phaseinc = phaseinc,
	mgtable = mgtable,
	egtable = egtable,
}
