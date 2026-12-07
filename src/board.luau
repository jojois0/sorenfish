--!native

local const = require("./const")
local zobrist = require("./zobrist")
local eval = require("./eval")

local band = bit32.band
local bxor = bit32.bxor
local rshift = bit32.rshift
local readu8 = buffer.readu8
local writeu8 = buffer.writeu8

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

local flagdouble = const.flagdouble
local flagcastlek = const.flagcastlek
local flagcastleq = const.flagcastleq
local flagep = const.flagep

local castlemask = const.castlemask
local zpieceidx = const.zpieceidx
local knightdirs = const.knightdirs
local bishopdirs = const.bishopdirs
local rookdirs = const.rookdirs
local movefrom = const.movefrom
local moveto = const.moveto
local moveflag = const.moveflag
local sqto64 = const.sqto64

local piecelo = zobrist.piecelo
local piecehi = zobrist.piecehi
local castlelo = zobrist.castlelo
local castlehi = zobrist.castlehi
local eplo = zobrist.eplo
local ephi = zobrist.ephi
local sidelo = zobrist.sidelo
local sidehi = zobrist.sidehi

local mgtable = eval.mgtable
local egtable = eval.egtable
local phaseinc = eval.phaseinc

local maxply = 1024

local function newpos()
	return {
		board = buffer.create(128),
		side = white,
		castling = 0,
		ep = -1,
		ephash = -1,
		halfmove = 0,
		fullmove = 1,
		ply = 1,
		hashlo = 0,
		hashhi = 0,
		pawnhashlo = 0,
		pawnhashhi = 0,
		mg = 0,
		eg = 0,
		phase = 0,
		kingsq = { -1, -1 },
		plist = { table.create(16, 0), table.create(16, 0) },
		pcount = { 0, 0 },
		pidx = buffer.create(128),
		histcastling = table.create(maxply, 0),
		histep = table.create(maxply, -1),
		histephash = table.create(maxply, -1),
		histhalfmove = table.create(maxply, 0),
		histcap = table.create(maxply, 0),
		histcapidx = table.create(maxply, 0),
		histhashlo = table.create(maxply, 0),
		histhashhi = table.create(maxply, 0),
		histphlo = table.create(maxply, 0),
		histphhi = table.create(maxply, 0),
		histmg = table.create(maxply, 0),
		histeg = table.create(maxply, 0),
		histphase = table.create(maxply, 0),
		histmove = table.create(maxply, 0),
	}
end

local function addpiece(pos, sq, pc)
	local sidx = rshift(band(pc, 24), 3)
	local list = pos.plist[sidx]
	local cnt = pos.pcount[sidx] + 1
	pos.pcount[sidx] = cnt
	list[cnt] = sq
	writeu8(pos.pidx, sq, cnt)
	writeu8(pos.board, sq, pc)
	local pt = band(pc, 7)
	if pt == king then
		pos.kingsq[sidx] = sq
	end
	local keyidx = readu8(zpieceidx, pc) * 64 + sqto64(sq) + 1
	local sign = if sidx == 1 then 1 else -1
	pos.mg += sign * mgtable[keyidx]
	pos.eg += sign * egtable[keyidx]
	pos.phase += phaseinc[pt]
	if pt == pawn then
		pos.pawnhashlo = bxor(pos.pawnhashlo, piecelo[keyidx])
		pos.pawnhashhi = bxor(pos.pawnhashhi, piecehi[keyidx])
	end
end

local function isattacked(pos, sq, byside)
	local brd = pos.board

	if byside == white then
		local s1 = sq - 17
		if band(s1, 0x88) == 0 and readu8(brd, s1) == wpawn then
			return true
		end
		local s2 = sq - 15
		if band(s2, 0x88) == 0 and readu8(brd, s2) == wpawn then
			return true
		end
	else
		local s1 = sq + 17
		if band(s1, 0x88) == 0 and readu8(brd, s1) == bpawn then
			return true
		end
		local s2 = sq + 15
		if band(s2, 0x88) == 0 and readu8(brd, s2) == bpawn then
			return true
		end
	end

	local atkknight = byside + knight
	for i = 1, 8 do
		local s = sq + knightdirs[i]
		if band(s, 0x88) == 0 and readu8(brd, s) == atkknight then
			return true
		end
	end

	local ksq = pos.kingsq[rshift(byside, 3)]
	if ksq >= 0 and ksq ~= sq then
		local dr = rshift(sq, 4) - rshift(ksq, 4)
		local df = band(sq, 7) - band(ksq, 7)
		if dr >= -1 and dr <= 1 and df >= -1 and df <= 1 then
			return true
		end
	end

	local atkbishop = byside + bishop
	local atkqueen = byside + queen
	for i = 1, 4 do
		local dir = bishopdirs[i]
		local s = sq + dir
		while band(s, 0x88) == 0 do
			local pc = readu8(brd, s)
			if pc ~= 0 then
				if pc == atkbishop or pc == atkqueen then
					return true
				end
				break
			end
			s += dir
		end
	end

	local atkrook = byside + rook
	for i = 1, 4 do
		local dir = rookdirs[i]
		local s = sq + dir
		while band(s, 0x88) == 0 do
			local pc = readu8(brd, s)
			if pc ~= 0 then
				if pc == atkrook or pc == atkqueen then
					return true
				end
				break
			end
			s += dir
		end
	end

	return false
end

local function incheck(pos)
	local sidx = rshift(pos.side, 3)
	return isattacked(pos, pos.kingsq[sidx], bxor(pos.side, 24))
end

local function ephashfile(pos)
	local ep = pos.ep
	if ep < 0 then
		return -1
	end
	local side = pos.side
	local enemy = bxor(side, 24)
	local brd = pos.board
	local friendlypawn = side + pawn
	local enemypawn = enemy + pawn
	local ksq = pos.kingsq[rshift(side, 3)]
	local capsq = if side == white then ep - 16 else ep + 16
	local f1 = if side == white then ep - 17 else ep + 17
	local f2 = if side == white then ep - 15 else ep + 15

	if band(f1, 0x88) == 0 and readu8(brd, f1) == friendlypawn then
		writeu8(brd, f1, 0)
		writeu8(brd, capsq, 0)
		writeu8(brd, ep, friendlypawn)
		local ok = not isattacked(pos, ksq, enemy)
		writeu8(brd, f1, friendlypawn)
		writeu8(brd, capsq, enemypawn)
		writeu8(brd, ep, 0)
		if ok then
			return band(ep, 7)
		end
	end

	if band(f2, 0x88) == 0 and readu8(brd, f2) == friendlypawn then
		writeu8(brd, f2, 0)
		writeu8(brd, capsq, 0)
		writeu8(brd, ep, friendlypawn)
		local ok = not isattacked(pos, ksq, enemy)
		writeu8(brd, f2, friendlypawn)
		writeu8(brd, capsq, enemypawn)
		writeu8(brd, ep, 0)
		if ok then
			return band(ep, 7)
		end
	end

	return -1
end

local function computehash(pos)
	local hlo = 0
	local hhi = 0
	local brd = pos.board

	for sidx = 1, 2 do
		local list = pos.plist[sidx]
		local cnt = pos.pcount[sidx]
		for i = 1, cnt do
			local sq = list[i]
			local pc = readu8(brd, sq)
			local keyidx = readu8(zpieceidx, pc) * 64 + sqto64(sq) + 1
			hlo = bxor(hlo, piecelo[keyidx])
			hhi = bxor(hhi, piecehi[keyidx])
		end
	end

	if pos.side == black then
		hlo = bxor(hlo, sidelo)
		hhi = bxor(hhi, sidehi)
	end

	hlo = bxor(hlo, castlelo[pos.castling + 1])
	hhi = bxor(hhi, castlehi[pos.castling + 1])

	local epf = ephashfile(pos)
	pos.ephash = epf
	if epf >= 0 then
		hlo = bxor(hlo, eplo[epf + 1])
		hhi = bxor(hhi, ephi[epf + 1])
	end

	return hlo, hhi
end

local function makemove(pos, mv)
	local brd = pos.board
	local pidx = pos.pidx
	local side = pos.side
	local enemy = bxor(side, 24)
	local sidx = rshift(side, 3)
	local eidx = rshift(enemy, 3)
	local slist = pos.plist[sidx]
	local elist = pos.plist[eidx]

	local from = movefrom(mv)
	local to = moveto(mv)
	local flag = moveflag(mv)
	local pc = readu8(brd, from)
	local pt = band(pc, 7)

	local ply = pos.ply
	pos.histcastling[ply] = pos.castling
	pos.histep[ply] = pos.ep
	pos.histephash[ply] = pos.ephash
	pos.histhalfmove[ply] = pos.halfmove
	pos.histphlo[ply] = pos.pawnhashlo
	pos.histphhi[ply] = pos.pawnhashhi
	pos.histmg[ply] = pos.mg
	pos.histeg[ply] = pos.eg
	pos.histphase[ply] = pos.phase
	pos.histmove[ply] = mv

	local hlo = pos.hashlo
	local hhi = pos.hashhi
	local phlo = pos.pawnhashlo
	local phhi = pos.pawnhashhi
	local mg = pos.mg
	local eg = pos.eg
	local phase = pos.phase
	local sign = if side == white then 1 else -1

	if pos.ephash >= 0 then
		hlo = bxor(hlo, eplo[pos.ephash + 1])
		hhi = bxor(hhi, ephi[pos.ephash + 1])
	end

	local iscap = band(flag, 4) ~= 0
	if iscap then
		local capsq = if flag == flagep then (if side == white then to - 16 else to + 16) else to
		local cap = readu8(brd, capsq)
		local capidx = readu8(pidx, capsq)
		local ecnt = pos.pcount[eidx]
		local lastsq = elist[ecnt]
		elist[capidx] = lastsq
		writeu8(pidx, lastsq, capidx)
		pos.pcount[eidx] = ecnt - 1

		if flag == flagep then
			writeu8(brd, capsq, 0)
		end

		local ckey = readu8(zpieceidx, cap) * 64 + sqto64(capsq) + 1
		local cappt = band(cap, 7)
		hlo = bxor(hlo, piecelo[ckey])
		hhi = bxor(hhi, piecehi[ckey])
		mg += sign * mgtable[ckey]
		eg += sign * egtable[ckey]
		phase -= phaseinc[cappt]
		if cappt == pawn then
			phlo = bxor(phlo, piecelo[ckey])
			phhi = bxor(phhi, piecehi[ckey])
		end

		pos.histcap[ply] = cap
		pos.histcapidx[ply] = capidx
	else
		pos.histcap[ply] = 0
		pos.histcapidx[ply] = 0
	end

	local ispromo = band(flag, 8) ~= 0
	local placed = if ispromo then side + band(flag, 3) + 2 else pc
	writeu8(brd, from, 0)
	writeu8(brd, to, placed)

	local midx = readu8(pidx, from)
	slist[midx] = to
	writeu8(pidx, to, midx)

	if pt == king then
		pos.kingsq[sidx] = to
	end

	local fkey = readu8(zpieceidx, pc) * 64 + sqto64(from) + 1
	local tkey = readu8(zpieceidx, placed) * 64 + sqto64(to) + 1
	hlo = bxor(hlo, piecelo[fkey], piecelo[tkey])
	hhi = bxor(hhi, piecehi[fkey], piecehi[tkey])
	mg += sign * (mgtable[tkey] - mgtable[fkey])
	eg += sign * (egtable[tkey] - egtable[fkey])
	if ispromo then
		phase += phaseinc[band(placed, 7)]
		phlo = bxor(phlo, piecelo[fkey])
		phhi = bxor(phhi, piecehi[fkey])
	elseif pt == pawn then
		phlo = bxor(phlo, piecelo[fkey], piecelo[tkey])
		phhi = bxor(phhi, piecehi[fkey], piecehi[tkey])
	end

	if flag == flagcastlek or flag == flagcastleq then
		local rfrom = if flag == flagcastlek then to + 1 else to - 2
		local rto = if flag == flagcastlek then to - 1 else to + 1
		local rk = side + rook
		writeu8(brd, rfrom, 0)
		writeu8(brd, rto, rk)
		local ridx = readu8(pidx, rfrom)
		slist[ridx] = rto
		writeu8(pidx, rto, ridx)

		local rfkey = readu8(zpieceidx, rk) * 64 + sqto64(rfrom) + 1
		local rtkey = readu8(zpieceidx, rk) * 64 + sqto64(rto) + 1
		hlo = bxor(hlo, piecelo[rfkey], piecelo[rtkey])
		hhi = bxor(hhi, piecehi[rfkey], piecehi[rtkey])
		mg += sign * (mgtable[rtkey] - mgtable[rfkey])
		eg += sign * (egtable[rtkey] - egtable[rfkey])
	end

	local oldcastle = pos.castling
	local newcastle = band(oldcastle, readu8(castlemask, from), readu8(castlemask, to))
	if newcastle ~= oldcastle then
		hlo = bxor(hlo, castlelo[oldcastle + 1], castlelo[newcastle + 1])
		hhi = bxor(hhi, castlehi[oldcastle + 1], castlehi[newcastle + 1])
		pos.castling = newcastle
	end

	if pt == pawn or iscap then
		pos.halfmove = 0
	else
		pos.halfmove += 1
	end

	if side == black then
		pos.fullmove += 1
	end

	pos.side = enemy
	hlo = bxor(hlo, sidelo)
	hhi = bxor(hhi, sidehi)

	if flag == flagdouble then
		pos.ep = if side == white then from + 16 else from - 16
		local newephash = ephashfile(pos)
		pos.ephash = newephash
		if newephash >= 0 then
			hlo = bxor(hlo, eplo[newephash + 1])
			hhi = bxor(hhi, ephi[newephash + 1])
		end
	else
		pos.ep = -1
		pos.ephash = -1
	end

	local nextply = ply + 1
	pos.ply = nextply
	pos.hashlo = hlo
	pos.hashhi = hhi
	pos.pawnhashlo = phlo
	pos.pawnhashhi = phhi
	pos.mg = mg
	pos.eg = eg
	pos.phase = phase
	pos.histhashlo[nextply] = hlo
	pos.histhashhi[nextply] = hhi
end

local function unmakemove(pos, mv)
	local brd = pos.board
	local pidx = pos.pidx

	local prevply = pos.ply - 1
	pos.ply = prevply

	local side = bxor(pos.side, 24)
	local enemy = pos.side
	pos.side = side

	if side == black then
		pos.fullmove -= 1
	end

	pos.castling = pos.histcastling[prevply]
	pos.ep = pos.histep[prevply]
	pos.ephash = pos.histephash[prevply]
	pos.halfmove = pos.histhalfmove[prevply]
	pos.hashlo = pos.histhashlo[prevply]
	pos.hashhi = pos.histhashhi[prevply]
	pos.pawnhashlo = pos.histphlo[prevply]
	pos.pawnhashhi = pos.histphhi[prevply]
	pos.mg = pos.histmg[prevply]
	pos.eg = pos.histeg[prevply]
	pos.phase = pos.histphase[prevply]

	local sidx = rshift(side, 3)
	local eidx = rshift(enemy, 3)
	local slist = pos.plist[sidx]
	local elist = pos.plist[eidx]

	local from = movefrom(mv)
	local to = moveto(mv)
	local flag = moveflag(mv)

	if flag == flagcastlek or flag == flagcastleq then
		local rfrom = if flag == flagcastlek then to + 1 else to - 2
		local rto = if flag == flagcastlek then to - 1 else to + 1
		local rk = side + rook
		writeu8(brd, rto, 0)
		writeu8(brd, rfrom, rk)
		local ridx = readu8(pidx, rto)
		slist[ridx] = rfrom
		writeu8(pidx, rfrom, ridx)
	end

	local movedpc = if band(flag, 8) ~= 0 then side + pawn else readu8(brd, to)
	writeu8(brd, to, 0)
	writeu8(brd, from, movedpc)

	local midx = readu8(pidx, to)
	slist[midx] = from
	writeu8(pidx, from, midx)

	if band(movedpc, 7) == king then
		pos.kingsq[sidx] = from
	end

	local cap = pos.histcap[prevply]
	if cap ~= 0 then
		local capsq = if flag == flagep then (if side == white then to - 16 else to + 16) else to
		writeu8(brd, capsq, cap)
		local capidx = pos.histcapidx[prevply]
		local ecnt = pos.pcount[eidx] + 1
		pos.pcount[eidx] = ecnt
		if capidx < ecnt then
			local movedlast = elist[capidx]
			elist[ecnt] = movedlast
			writeu8(pidx, movedlast, ecnt)
		end
		elist[capidx] = capsq
		writeu8(pidx, capsq, capidx)
	end
end

local function makenull(pos)
	local ply = pos.ply
	pos.histcastling[ply] = pos.castling
	pos.histep[ply] = pos.ep
	pos.histephash[ply] = pos.ephash
	pos.histhalfmove[ply] = pos.halfmove
	pos.histcap[ply] = 0
	pos.histcapidx[ply] = 0
	pos.histmove[ply] = 0

	local hlo = pos.hashlo
	local hhi = pos.hashhi
	if pos.ephash >= 0 then
		hlo = bxor(hlo, eplo[pos.ephash + 1])
		hhi = bxor(hhi, ephi[pos.ephash + 1])
	end
	hlo = bxor(hlo, sidelo)
	hhi = bxor(hhi, sidehi)

	if pos.side == black then
		pos.fullmove += 1
	end
	pos.side = bxor(pos.side, 24)
	pos.ep = -1
	pos.ephash = -1
	pos.halfmove = 0

	local nextply = ply + 1
	pos.ply = nextply
	pos.hashlo = hlo
	pos.hashhi = hhi
	pos.histhashlo[nextply] = hlo
	pos.histhashhi[nextply] = hhi
end

local function unmakenull(pos)
	local prevply = pos.ply - 1
	pos.ply = prevply

	local side = bxor(pos.side, 24)
	pos.side = side
	if side == black then
		pos.fullmove -= 1
	end

	pos.castling = pos.histcastling[prevply]
	pos.ep = pos.histep[prevply]
	pos.ephash = pos.histephash[prevply]
	pos.halfmove = pos.histhalfmove[prevply]
	pos.hashlo = pos.histhashlo[prevply]
	pos.hashhi = pos.histhashhi[prevply]
end

local function hasnonpawn(pos, side)
	local sidx = rshift(side, 3)
	local list = pos.plist[sidx]
	local cnt = pos.pcount[sidx]
	local brd = pos.board
	for i = 1, cnt do
		local pt = band(readu8(brd, list[i]), 7)
		if pt ~= pawn and pt ~= king then
			return true
		end
	end
	return false
end

local function repcount(pos)
	local hlo = pos.hashlo
	local hhi = pos.hashhi
	local histhashlo = pos.histhashlo
	local histhashhi = pos.histhashhi
	local histmove = pos.histmove
	local minply = pos.ply - pos.halfmove
	if minply < 1 then
		minply = 1
	end
	local count = 1
	local p = pos.ply - 2
	while p >= minply do
		if histmove[p] == 0 or histmove[p + 1] == 0 then
			break
		end
		if histhashlo[p] == hlo and histhashhi[p] == hhi then
			count += 1
		end
		p -= 2
	end
	return count
end

local function isrepetition(pos)
	return repcount(pos) >= 3
end

local function isdraw50(pos)
	return pos.halfmove >= 100
end

local function isinsufficient(pos)
	local wcnt = pos.pcount[1]
	local bcnt = pos.pcount[2]
	local total = wcnt + bcnt
	if total > 4 then
		return false
	end
	if total == 2 then
		return true
	end
	local brd = pos.board
	if total == 3 then
		local list = if wcnt == 2 then pos.plist[1] else pos.plist[2]
		for i = 1, 2 do
			local pt = band(readu8(brd, list[i]), 7)
			if pt ~= king then
				return pt == knight or pt == bishop
			end
		end
		return false
	end
	if wcnt == 2 and bcnt == 2 then
		local wb = -1
		local bb = -1
		local wl = pos.plist[1]
		for i = 1, 2 do
			local sq = wl[i]
			local pt = band(readu8(brd, sq), 7)
			if pt == bishop then
				wb = sq
			elseif pt ~= king then
				return false
			end
		end
		local bl = pos.plist[2]
		for i = 1, 2 do
			local sq = bl[i]
			local pt = band(readu8(brd, sq), 7)
			if pt == bishop then
				bb = sq
			elseif pt ~= king then
				return false
			end
		end
		if wb >= 0 and bb >= 0 then
			local wcol = band(band(wb, 7) + rshift(wb, 4), 1)
			local bcol = band(band(bb, 7) + rshift(bb, 4), 1)
			return wcol == bcol
		end
	end
	return false
end

return {
	newpos = newpos,
	addpiece = addpiece,
	isattacked = isattacked,
	incheck = incheck,
	ephashfile = ephashfile,
	computehash = computehash,
	makemove = makemove,
	unmakemove = unmakemove,
	makenull = makenull,
	unmakenull = unmakenull,
	hasnonpawn = hasnonpawn,
	repcount = repcount,
	isrepetition = isrepetition,
	isdraw50 = isdraw50,
	isinsufficient = isinsufficient,
}
