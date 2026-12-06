--!native

local const = require("./const")
local board = require("./board")

local band = bit32.band
local bor = bit32.bor
local bxor = bit32.bxor
local lshift = bit32.lshift
local rshift = bit32.rshift
local readu8 = buffer.readu8

local pawn = const.pawn
local white = const.white
local black = const.black
local wpawn = const.wpawn
local wknight = const.wknight
local wbishop = const.wbishop
local wrook = const.wrook
local wqueen = const.wqueen
local wking = const.wking
local bpawn = const.bpawn
local bknight = const.bknight
local bbishop = const.bbishop
local brook = const.brook
local bqueen = const.bqueen
local bking = const.bking

local wkcastle = const.wkcastle
local wqcastle = const.wqcastle
local bkcastle = const.bkcastle
local bqcastle = const.bqcastle

local sqtoname = const.sqtoname
local nametosq = const.nametosq

local newpos = board.newpos
local addpiece = board.addpiece
local isattacked = board.isattacked
local computehash = board.computehash

local startfen = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"

local chartopiece = {
	[80] = wpawn,
	[78] = wknight,
	[66] = wbishop,
	[82] = wrook,
	[81] = wqueen,
	[75] = wking,
	[112] = bpawn,
	[110] = bknight,
	[98] = bbishop,
	[114] = brook,
	[113] = bqueen,
	[107] = bking,
}

local piecetochar = {
	[wpawn] = "P",
	[wknight] = "N",
	[wbishop] = "B",
	[wrook] = "R",
	[wqueen] = "Q",
	[wking] = "K",
	[bpawn] = "p",
	[bknight] = "n",
	[bbishop] = "b",
	[brook] = "r",
	[bqueen] = "q",
	[bking] = "k",
}

local castleorder = {
	[75] = 1,
	[81] = 2,
	[107] = 3,
	[113] = 4,
}

local castlebit = {
	[75] = wkcastle,
	[81] = wqcastle,
	[107] = bkcastle,
	[113] = bqcastle,
}

local function fromfen(fenstr)
	if type(fenstr) ~= "string" or #fenstr == 0 then
		return nil, "empty fen"
	end

	local fields = string.split(fenstr, " ")
	if #fields ~= 6 then
		return nil, "expected 6 fen fields"
	end

	local pos = newpos()
	local brd = pos.board

	local ranks = string.split(fields[1], "/")
	if #ranks ~= 8 then
		return nil, "expected 8 ranks"
	end

	local wkcount = 0
	local bkcount = 0

	for ridx = 1, 8 do
		local rstr = ranks[ridx]
		if #rstr == 0 then
			return nil, "empty rank"
		end
		local rank = 8 - ridx
		local file = 0
		local prevdigit = false

		for ci = 1, #rstr do
			local b = string.byte(rstr, ci)
			if b >= 49 and b <= 56 then
				if prevdigit then
					return nil, "adjacent digits in rank"
				end
				file += b - 48
				prevdigit = true
			else
				prevdigit = false
				local pc = chartopiece[b]
				if not pc then
					return nil, "invalid piece character"
				end
				if file > 7 then
					return nil, "rank exceeds 8 files"
				end
				if band(pc, 7) == pawn and (rank == 0 or rank == 7) then
					return nil, "pawn on rank 1 or 8"
				end
				if pc == wking then
					wkcount += 1
				elseif pc == bking then
					bkcount += 1
				end
				addpiece(pos, lshift(rank, 4) + file, pc)
				file += 1
			end
		end

		if file ~= 8 then
			return nil, "rank does not sum to 8 files"
		end
	end

	if wkcount ~= 1 or bkcount ~= 1 then
		return nil, "each side must have exactly one king"
	end

	local sidestr = fields[2]
	if sidestr == "w" then
		pos.side = white
	elseif sidestr == "b" then
		pos.side = black
	else
		return nil, "invalid active color"
	end

	local castlestr = fields[3]
	if castlestr == "-" then
		pos.castling = 0
	else
		if #castlestr == 0 or #castlestr > 4 then
			return nil, "invalid castling field"
		end
		local rights = 0
		local lastord = 0
		for ci = 1, #castlestr do
			local b = string.byte(castlestr, ci)
			local ord = castleorder[b]
			if not ord or ord <= lastord then
				return nil, "invalid castling character or order"
			end
			lastord = ord
			rights = bor(rights, castlebit[b])
		end
		if band(rights, wkcastle) ~= 0 and (readu8(brd, 0x04) ~= wking or readu8(brd, 0x07) ~= wrook) then
			return nil, "invalid white kingside castling right"
		end
		if band(rights, wqcastle) ~= 0 and (readu8(brd, 0x04) ~= wking or readu8(brd, 0x00) ~= wrook) then
			return nil, "invalid white queenside castling right"
		end
		if band(rights, bkcastle) ~= 0 and (readu8(brd, 0x74) ~= bking or readu8(brd, 0x77) ~= brook) then
			return nil, "invalid black kingside castling right"
		end
		if band(rights, bqcastle) ~= 0 and (readu8(brd, 0x74) ~= bking or readu8(brd, 0x70) ~= brook) then
			return nil, "invalid black queenside castling right"
		end
		pos.castling = rights
	end

	local epstr = fields[4]
	if epstr == "-" then
		pos.ep = -1
	else
		local epsq = nametosq(epstr)
		if epsq < 0 then
			return nil, "invalid en passant square"
		end
		local eprank = rshift(epsq, 4)
		if pos.side == white then
			if eprank ~= 5 or readu8(brd, epsq) ~= 0 or readu8(brd, epsq + 16) ~= 0 or readu8(brd, epsq - 16) ~= bpawn then
				return nil, "illegal en passant state for white"
			end
		else
			if eprank ~= 2 or readu8(brd, epsq) ~= 0 or readu8(brd, epsq - 16) ~= 0 or readu8(brd, epsq + 16) ~= wpawn then
				return nil, "illegal en passant state for black"
			end
		end
		pos.ep = epsq
	end

	local halfstr = fields[5]
	if not string.match(halfstr, "^%d+$") or (#halfstr > 1 and string.byte(halfstr, 1) == 48) then
		return nil, "invalid halfmove clock"
	end
	pos.halfmove = tonumber(halfstr)

	local fullstr = fields[6]
	if not string.match(fullstr, "^[1-9]%d*$") then
		return nil, "invalid fullmove number"
	end
	pos.fullmove = tonumber(fullstr)

	local enemy = bxor(pos.side, 24)
	if isattacked(pos, pos.kingsq[rshift(enemy, 3)], pos.side) then
		return nil, "non-active side king is in check"
	end

	local hlo, hhi = computehash(pos)
	pos.hashlo = hlo
	pos.hashhi = hhi
	pos.ply = 1
	pos.histhashlo[1] = hlo
	pos.histhashhi[1] = hhi

	return pos, nil
end

local function tofen(pos)
	local brd = pos.board
	local rankparts = table.create(8, "")

	for rank = 7, 0, -1 do
		local row = {}
		local emptyrun = 0
		local base = lshift(rank, 4)
		for file = 0, 7 do
			local pc = readu8(brd, base + file)
			if pc == 0 then
				emptyrun += 1
			else
				if emptyrun > 0 then
					row[#row + 1] = tostring(emptyrun)
					emptyrun = 0
				end
				row[#row + 1] = piecetochar[pc]
			end
		end
		if emptyrun > 0 then
			row[#row + 1] = tostring(emptyrun)
		end
		rankparts[8 - rank] = table.concat(row)
	end

	local sidestr = if pos.side == white then "w" else "b"

	local castlestr = "-"
	local rights = pos.castling
	if rights ~= 0 then
		local cbuf = {}
		if band(rights, wkcastle) ~= 0 then
			cbuf[#cbuf + 1] = "K"
		end
		if band(rights, wqcastle) ~= 0 then
			cbuf[#cbuf + 1] = "Q"
		end
		if band(rights, bkcastle) ~= 0 then
			cbuf[#cbuf + 1] = "k"
		end
		if band(rights, bqcastle) ~= 0 then
			cbuf[#cbuf + 1] = "q"
		end
		castlestr = table.concat(cbuf)
	end

	local epstr = if pos.ep >= 0 then sqtoname(pos.ep) else "-"

	return table.concat({
		table.concat(rankparts, "/"),
		sidestr,
		castlestr,
		epstr,
		tostring(pos.halfmove),
		tostring(pos.fullmove),
	}, " ")
end

return {
	startfen = startfen,
	fromfen = fromfen,
	tofen = tofen,
}
