--!native

local const = require("./const")
local board = require("./board")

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

local wkcastle = const.wkcastle
local wqcastle = const.wqcastle
local bkcastle = const.bkcastle
local bqcastle = const.bqcastle

local flagquiet = const.flagquiet
local flagdouble = const.flagdouble
local flagcastlek = const.flagcastlek
local flagcastleq = const.flagcastleq
local flagcap = const.flagcap
local flagep = const.flagep
local flagpromon = const.flagpromon
local flagpromob = const.flagpromob
local flagpromor = const.flagpromor
local flagpromoq = const.flagpromoq
local flagpromocapn = const.flagpromocapn
local flagpromocapb = const.flagpromocapb
local flagpromocapr = const.flagpromocapr
local flagpromocapq = const.flagpromocapq

local knightdirs = const.knightdirs
local kingdirs = const.kingdirs
local bishopdirs = const.bishopdirs
local rookdirs = const.rookdirs
local packmove = const.packmove

local isattacked = board.isattacked
local incheck = board.incheck
local isdraw50 = board.isdraw50
local isrepetition = board.isrepetition
local isinsufficient = board.isinsufficient

local pinray = buffer.create(128)
local blockmask = buffer.create(128)
local scratchmoves = table.create(256, 0)

local function scancheckpins(brd, side, enemy, ksq)
	buffer.fill(pinray, 0, 0, 128)

	local checkcount = 0
	local checkersq = -1
	local checkdir = 0

	local epawn = enemy + pawn
	if side == white then
		local s1 = ksq + 15
		if band(s1, 0x88) == 0 and readu8(brd, s1) == epawn then
			checkcount += 1
			checkersq = s1
		end
		local s2 = ksq + 17
		if band(s2, 0x88) == 0 and readu8(brd, s2) == epawn then
			checkcount += 1
			checkersq = s2
		end
	else
		local s1 = ksq - 15
		if band(s1, 0x88) == 0 and readu8(brd, s1) == epawn then
			checkcount += 1
			checkersq = s1
		end
		local s2 = ksq - 17
		if band(s2, 0x88) == 0 and readu8(brd, s2) == epawn then
			checkcount += 1
			checkersq = s2
		end
	end

	local eknight = enemy + knight
	for i = 1, 8 do
		local s = ksq + knightdirs[i]
		if band(s, 0x88) == 0 and readu8(brd, s) == eknight then
			checkcount += 1
			checkersq = s
		end
	end

	local ebishop = enemy + bishop
	local erook = enemy + rook
	local equeen = enemy + queen

	for i = 1, 4 do
		local dir = bishopdirs[i]
		local pinned = -1
		local s = ksq + dir
		while band(s, 0x88) == 0 do
			local pc = readu8(brd, s)
			if pc ~= 0 then
				if band(pc, side) ~= 0 then
					if pinned == -1 then
						pinned = s
					else
						break
					end
				else
					if pc == ebishop or pc == equeen then
						if pinned == -1 then
							checkcount += 1
							checkersq = s
							checkdir = dir
						else
							writeu8(pinray, pinned, math.abs(dir))
						end
					end
					break
				end
			end
			s += dir
		end
	end

	for i = 1, 4 do
		local dir = rookdirs[i]
		local pinned = -1
		local s = ksq + dir
		while band(s, 0x88) == 0 do
			local pc = readu8(brd, s)
			if pc ~= 0 then
				if band(pc, side) ~= 0 then
					if pinned == -1 then
						pinned = s
					else
						break
					end
				else
					if pc == erook or pc == equeen then
						if pinned == -1 then
							checkcount += 1
							checkersq = s
							checkdir = dir
						else
							writeu8(pinray, pinned, math.abs(dir))
						end
					end
					break
				end
			end
			s += dir
		end
	end

	return checkcount, checkersq, checkdir
end

local function fillblockmask(ksq, checkersq, checkdir)
	buffer.fill(blockmask, 0, 0, 128)
	writeu8(blockmask, checkersq, 1)
	if checkdir ~= 0 then
		local s = ksq + checkdir
		while s ~= checkersq do
			writeu8(blockmask, s, 1)
			s += checkdir
		end
	end
end

local function genep(pos, brd, side, enemy, ksq, out, count)
	local ep = pos.ep
	if ep < 0 then
		return count
	end

	local fpawn = side + pawn
	local epawn = enemy + pawn
	local capsq = if side == white then ep - 16 else ep + 16
	local f1 = if side == white then ep - 17 else ep + 17
	local f2 = if side == white then ep - 15 else ep + 15

	if band(f1, 0x88) == 0 and readu8(brd, f1) == fpawn then
		writeu8(brd, f1, 0)
		writeu8(brd, capsq, 0)
		writeu8(brd, ep, fpawn)
		local ok = not isattacked(pos, ksq, enemy)
		writeu8(brd, f1, fpawn)
		writeu8(brd, capsq, epawn)
		writeu8(brd, ep, 0)
		if ok then
			count += 1
			out[count] = packmove(f1, ep, flagep)
		end
	end

	if band(f2, 0x88) == 0 and readu8(brd, f2) == fpawn then
		writeu8(brd, f2, 0)
		writeu8(brd, capsq, 0)
		writeu8(brd, ep, fpawn)
		local ok = not isattacked(pos, ksq, enemy)
		writeu8(brd, f2, fpawn)
		writeu8(brd, capsq, epawn)
		writeu8(brd, ep, 0)
		if ok then
			count += 1
			out[count] = packmove(f2, ep, flagep)
		end
	end

	return count
end

local function genlegal(pos, out)
	table.clear(out)

	local brd = pos.board
	local side = pos.side
	local enemy = bxor(side, 24)
	local sidx = rshift(side, 3)
	local ksq = pos.kingsq[sidx]
	local count = 0

	local checkcount, checkersq, checkdir = scancheckpins(brd, side, enemy, ksq)

	local fking = side + king
	writeu8(brd, ksq, 0)
	for i = 1, 8 do
		local to = ksq + kingdirs[i]
		if band(to, 0x88) == 0 then
			local tpc = readu8(brd, to)
			if band(tpc, side) == 0 and not isattacked(pos, to, enemy) then
				count += 1
				out[count] = packmove(ksq, to, if tpc ~= 0 then flagcap else flagquiet)
			end
		end
	end
	writeu8(brd, ksq, fking)

	if checkcount >= 2 then
		return count
	end

	local incheckflag = checkcount == 1
	if incheckflag then
		fillblockmask(ksq, checkersq, checkdir)
	else
		local rights = pos.castling
		if rights ~= 0 then
			if side == white then
				if
					band(rights, wkcastle) ~= 0
					and readu8(brd, 0x05) == 0
					and readu8(brd, 0x06) == 0
					and not isattacked(pos, 0x05, black)
					and not isattacked(pos, 0x06, black)
				then
					count += 1
					out[count] = packmove(0x04, 0x06, flagcastlek)
				end
				if
					band(rights, wqcastle) ~= 0
					and readu8(brd, 0x03) == 0
					and readu8(brd, 0x02) == 0
					and readu8(brd, 0x01) == 0
					and not isattacked(pos, 0x03, black)
					and not isattacked(pos, 0x02, black)
				then
					count += 1
					out[count] = packmove(0x04, 0x02, flagcastleq)
				end
			else
				if
					band(rights, bkcastle) ~= 0
					and readu8(brd, 0x75) == 0
					and readu8(brd, 0x76) == 0
					and not isattacked(pos, 0x75, white)
					and not isattacked(pos, 0x76, white)
				then
					count += 1
					out[count] = packmove(0x74, 0x76, flagcastlek)
				end
				if
					band(rights, bqcastle) ~= 0
					and readu8(brd, 0x73) == 0
					and readu8(brd, 0x72) == 0
					and readu8(brd, 0x71) == 0
					and not isattacked(pos, 0x73, white)
					and not isattacked(pos, 0x72, white)
				then
					count += 1
					out[count] = packmove(0x74, 0x72, flagcastleq)
				end
			end
		end
	end

	local push = if side == white then 16 else -16
	local startrank = if side == white then 1 else 6
	local promorank = if side == white then 6 else 1
	local capleft = push - 1
	local capright = push + 1
	local capleftabs = math.abs(capleft)
	local caprightabs = math.abs(capright)

	local list = pos.plist[sidx]
	local cnt = pos.pcount[sidx]

	for i = 1, cnt do
		local from = list[i]
		local pc = readu8(brd, from)
		local pt = band(pc, 7)

		if pt == king then
			continue
		end

		local pdir = readu8(pinray, from)
		if incheckflag and pdir ~= 0 then
			continue
		end

		if pt == pawn then
			local rank = rshift(from, 4)

			if pdir == 0 or pdir == 16 then
				local to1 = from + push
				if readu8(brd, to1) == 0 then
					if rank == promorank then
						if not incheckflag or readu8(blockmask, to1) == 1 then
							out[count + 1] = packmove(from, to1, flagpromoq)
							out[count + 2] = packmove(from, to1, flagpromor)
							out[count + 3] = packmove(from, to1, flagpromob)
							out[count + 4] = packmove(from, to1, flagpromon)
							count += 4
						end
					else
						if not incheckflag or readu8(blockmask, to1) == 1 then
							count += 1
							out[count] = packmove(from, to1, flagquiet)
						end
						if rank == startrank then
							local to2 = to1 + push
							if readu8(brd, to2) == 0 and (not incheckflag or readu8(blockmask, to2) == 1) then
								count += 1
								out[count] = packmove(from, to2, flagdouble)
							end
						end
					end
				end
			end

			if pdir == 0 or pdir == capleftabs then
				local to = from + capleft
				if band(to, 0x88) == 0 and band(readu8(brd, to), enemy) ~= 0 then
					if not incheckflag or readu8(blockmask, to) == 1 then
						if rank == promorank then
							out[count + 1] = packmove(from, to, flagpromocapq)
							out[count + 2] = packmove(from, to, flagpromocapr)
							out[count + 3] = packmove(from, to, flagpromocapb)
							out[count + 4] = packmove(from, to, flagpromocapn)
							count += 4
						else
							count += 1
							out[count] = packmove(from, to, flagcap)
						end
					end
				end
			end

			if pdir == 0 or pdir == caprightabs then
				local to = from + capright
				if band(to, 0x88) == 0 and band(readu8(brd, to), enemy) ~= 0 then
					if not incheckflag or readu8(blockmask, to) == 1 then
						if rank == promorank then
							out[count + 1] = packmove(from, to, flagpromocapq)
							out[count + 2] = packmove(from, to, flagpromocapr)
							out[count + 3] = packmove(from, to, flagpromocapb)
							out[count + 4] = packmove(from, to, flagpromocapn)
							count += 4
						else
							count += 1
							out[count] = packmove(from, to, flagcap)
						end
					end
				end
			end
		elseif pt == knight then
			if pdir == 0 then
				for j = 1, 8 do
					local to = from + knightdirs[j]
					if band(to, 0x88) == 0 then
						local tpc = readu8(brd, to)
						if band(tpc, side) == 0 and (not incheckflag or readu8(blockmask, to) == 1) then
							count += 1
							out[count] = packmove(from, to, if tpc ~= 0 then flagcap else flagquiet)
						end
					end
				end
			end
		else
			if pt == bishop or pt == queen then
				for j = 1, 4 do
					local dir = bishopdirs[j]
					if pdir == 0 or pdir == math.abs(dir) then
						local to = from + dir
						while band(to, 0x88) == 0 do
							local tpc = readu8(brd, to)
							if tpc == 0 then
								if not incheckflag or readu8(blockmask, to) == 1 then
									count += 1
									out[count] = packmove(from, to, flagquiet)
								end
							else
								if band(tpc, enemy) ~= 0 and (not incheckflag or readu8(blockmask, to) == 1) then
									count += 1
									out[count] = packmove(from, to, flagcap)
								end
								break
							end
							to += dir
						end
					end
				end
			end

			if pt == rook or pt == queen then
				for j = 1, 4 do
					local dir = rookdirs[j]
					if pdir == 0 or pdir == math.abs(dir) then
						local to = from + dir
						while band(to, 0x88) == 0 do
							local tpc = readu8(brd, to)
							if tpc == 0 then
								if not incheckflag or readu8(blockmask, to) == 1 then
									count += 1
									out[count] = packmove(from, to, flagquiet)
								end
							else
								if band(tpc, enemy) ~= 0 and (not incheckflag or readu8(blockmask, to) == 1) then
									count += 1
									out[count] = packmove(from, to, flagcap)
								end
								break
							end
							to += dir
						end
					end
				end
			end
		end
	end

	return genep(pos, brd, side, enemy, ksq, out, count)
end

local function gencaptures(pos, out)
	table.clear(out)

	local brd = pos.board
	local side = pos.side
	local enemy = bxor(side, 24)
	local sidx = rshift(side, 3)
	local ksq = pos.kingsq[sidx]
	local count = 0

	local checkcount, checkersq, checkdir = scancheckpins(brd, side, enemy, ksq)

	local fking = side + king
	writeu8(brd, ksq, 0)
	for i = 1, 8 do
		local to = ksq + kingdirs[i]
		if band(to, 0x88) == 0 then
			local tpc = readu8(brd, to)
			if band(tpc, enemy) ~= 0 and not isattacked(pos, to, enemy) then
				count += 1
				out[count] = packmove(ksq, to, flagcap)
			end
		end
	end
	writeu8(brd, ksq, fking)

	if checkcount >= 2 then
		return count
	end

	local incheckflag = checkcount == 1
	if incheckflag then
		fillblockmask(ksq, checkersq, checkdir)
	end

	local push = if side == white then 16 else -16
	local promorank = if side == white then 6 else 1
	local capleft = push - 1
	local capright = push + 1
	local capleftabs = math.abs(capleft)
	local caprightabs = math.abs(capright)

	local list = pos.plist[sidx]
	local cnt = pos.pcount[sidx]

	for i = 1, cnt do
		local from = list[i]
		local pc = readu8(brd, from)
		local pt = band(pc, 7)

		if pt == king then
			continue
		end

		local pdir = readu8(pinray, from)
		if incheckflag and pdir ~= 0 then
			continue
		end

		if pt == pawn then
			local rank = rshift(from, 4)

			if rank == promorank and (pdir == 0 or pdir == 16) then
				local to1 = from + push
				if readu8(brd, to1) == 0 and (not incheckflag or readu8(blockmask, to1) == 1) then
					out[count + 1] = packmove(from, to1, flagpromoq)
					out[count + 2] = packmove(from, to1, flagpromor)
					out[count + 3] = packmove(from, to1, flagpromob)
					out[count + 4] = packmove(from, to1, flagpromon)
					count += 4
				end
			end

			if pdir == 0 or pdir == capleftabs then
				local to = from + capleft
				if band(to, 0x88) == 0 and band(readu8(brd, to), enemy) ~= 0 then
					if not incheckflag or readu8(blockmask, to) == 1 then
						if rank == promorank then
							out[count + 1] = packmove(from, to, flagpromocapq)
							out[count + 2] = packmove(from, to, flagpromocapr)
							out[count + 3] = packmove(from, to, flagpromocapb)
							out[count + 4] = packmove(from, to, flagpromocapn)
							count += 4
						else
							count += 1
							out[count] = packmove(from, to, flagcap)
						end
					end
				end
			end

			if pdir == 0 or pdir == caprightabs then
				local to = from + capright
				if band(to, 0x88) == 0 and band(readu8(brd, to), enemy) ~= 0 then
					if not incheckflag or readu8(blockmask, to) == 1 then
						if rank == promorank then
							out[count + 1] = packmove(from, to, flagpromocapq)
							out[count + 2] = packmove(from, to, flagpromocapr)
							out[count + 3] = packmove(from, to, flagpromocapb)
							out[count + 4] = packmove(from, to, flagpromocapn)
							count += 4
						else
							count += 1
							out[count] = packmove(from, to, flagcap)
						end
					end
				end
			end
		elseif pt == knight then
			if pdir == 0 then
				for j = 1, 8 do
					local to = from + knightdirs[j]
					if band(to, 0x88) == 0 then
						local tpc = readu8(brd, to)
						if band(tpc, enemy) ~= 0 and (not incheckflag or readu8(blockmask, to) == 1) then
							count += 1
							out[count] = packmove(from, to, flagcap)
						end
					end
				end
			end
		else
			if pt == bishop or pt == queen then
				for j = 1, 4 do
					local dir = bishopdirs[j]
					if pdir == 0 or pdir == math.abs(dir) then
						local to = from + dir
						while band(to, 0x88) == 0 do
							local tpc = readu8(brd, to)
							if tpc ~= 0 then
								if band(tpc, enemy) ~= 0 and (not incheckflag or readu8(blockmask, to) == 1) then
									count += 1
									out[count] = packmove(from, to, flagcap)
								end
								break
							end
							to += dir
						end
					end
				end
			end

			if pt == rook or pt == queen then
				for j = 1, 4 do
					local dir = rookdirs[j]
					if pdir == 0 or pdir == math.abs(dir) then
						local to = from + dir
						while band(to, 0x88) == 0 do
							local tpc = readu8(brd, to)
							if tpc ~= 0 then
								if band(tpc, enemy) ~= 0 and (not incheckflag or readu8(blockmask, to) == 1) then
									count += 1
									out[count] = packmove(from, to, flagcap)
								end
								break
							end
							to += dir
						end
					end
				end
			end
		end
	end

	return genep(pos, brd, side, enemy, ksq, out, count)
end

local function haslegalmove(pos)
	return genlegal(pos, scratchmoves) > 0
end

local function ischeckmate(pos)
	return incheck(pos) and not haslegalmove(pos)
end

local function isstalemate(pos)
	return not incheck(pos) and not haslegalmove(pos)
end

local function gamestate(pos)
	local anymove = haslegalmove(pos)
	if not anymove then
		if incheck(pos) then
			return "checkmate"
		end
		return "stalemate"
	end
	if isdraw50(pos) then
		return "draw50"
	end
	if isrepetition(pos) then
		return "repetition"
	end
	if isinsufficient(pos) then
		return "insufficient"
	end
	return "ongoing"
end

return {
	genlegal = genlegal,
	gencaptures = gencaptures,
	haslegalmove = haslegalmove,
	ischeckmate = ischeckmate,
	isstalemate = isstalemate,
	gamestate = gamestate,
}
