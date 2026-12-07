--!native

local const = require("./const")
local board = require("./board")
local movegen = require("./movegen")
local eval = require("./eval")
local tt = require("./tt")
local skill = require("./skill")
local book = require("./book")

local band = bit32.band
local bxor = bit32.bxor
local lshift = bit32.lshift
local rshift = bit32.rshift
local readu8 = buffer.readu8
local writeu8 = buffer.writeu8
local readi32 = buffer.readi32
local writei32 = buffer.writei32

local pawn = const.pawn
local knight = const.knight
local bishop = const.bishop
local rook = const.rook
local queen = const.queen
local king = const.king
local white = const.white
local wpawn = const.wpawn
local bpawn = const.bpawn
local flagep = const.flagep
local knightdirs = const.knightdirs
local kingdirs = const.kingdirs
local bishopdirs = const.bishopdirs
local rookdirs = const.rookdirs
local movefrom = const.movefrom
local moveto = const.moveto
local moveflag = const.moveflag
local sqto64 = const.sqto64

local makemove = board.makemove
local unmakemove = board.unmakemove
local makenull = board.makenull
local unmakenull = board.unmakenull
local hasnonpawn = board.hasnonpawn
local incheck = board.incheck
local repcount = board.repcount
local isdraw50 = board.isdraw50
local isinsufficient = board.isinsufficient

local genlegal = movegen.genlegal
local gencaptures = movegen.gencaptures
local haslegalmove = movegen.haslegalmove

local boundexact = tt.boundexact
local boundlower = tt.boundlower
local boundupper = tt.boundupper
local ttprobe = tt.probe
local ttstore = tt.store

local infscore = 32000
local matescore = 30000
local matethresh = 29000
local maxply = 64

local mvvval = { 100, 320, 330, 500, 900, 10000 }
local seeval = { 100, 320, 330, 500, 900, 20000 }
local promobonus = { 200, 300, 500, 900 }

local movelists = table.create(maxply + 2)
local scorelists = table.create(maxply + 2)
local quietlists = table.create(maxply + 2)
local pvtable = table.create(maxply + 2)
local pvlen = table.create(maxply + 2, 0)
local killer1 = table.create(maxply + 2, 0)
local killer2 = table.create(maxply + 2, 0)
local prevpv = table.create(maxply + 2, 0)
local rootmoves = table.create(256, 0)
local histbuf = buffer.create(2 * 4096 * 4)
local counterbuf = buffer.create(2 * 6 * 64 * 4)
local seegain = table.create(32, 0)
local seeremsq = table.create(32, 0)
local seerempc = table.create(32, 0)

local lmrtable = table.create(64)
for d = 1, 64 do
	local row = table.create(64, 0)
	for m = 1, 64 do
		local r = math.floor(0.5 + math.log(d) * math.log(m) / 2.75)
		if r < 1 then
			r = 1
		end
		row[m] = r
	end
	lmrtable[d] = row
end

for i = 1, maxply + 2 do
	movelists[i] = table.create(256, 0)
	scorelists[i] = table.create(256, 0)
	quietlists[i] = table.create(256, 0)
	pvtable[i] = table.create(maxply + 2, 0)
end

local defaulttt = tt.newtt(4)

local nodes = 0
local stopped = false
local maxnodes = nil
local deadline = nil
local evalfn = eval.evaluate
local activett = nil
local useopt = true
local followpv = false
local prevpvlen = 0

local function cleartt()
	tt.clear(defaulttt)
end

local function checklimits()
	if maxnodes and nodes >= maxnodes then
		stopped = true
		return true
	end
	if deadline and band(nodes, 511) == 0 and os.clock() >= deadline then
		stopped = true
		return true
	end
	return false
end

local function updatehist(sidebase, mv, bonus)
	local hoff = lshift(sidebase + sqto64(movefrom(mv)) * 64 + sqto64(moveto(mv)), 2)
	local cur = readi32(histbuf, hoff)
	local absb = if bonus >= 0 then bonus else -bonus
	local damp = cur * absb
	local term = if damp >= 0 then math.floor(damp / 16384) else -math.floor(-damp / 16384)
	writei32(histbuf, hoff, cur + bonus - term)
end

local function counteroffset(pos)
	local p = pos.ply
	if p <= 1 then
		return -1
	end
	local prevmv = pos.histmove[p - 1]
	if prevmv == 0 then
		return -1
	end
	local prevto = moveto(prevmv)
	local prevpt = band(readu8(pos.board, prevto), 7)
	if prevpt < 1 or prevpt > 6 then
		return -1
	end
	local sidx = rshift(pos.side, 3) - 1
	return lshift(sidx * 384 + (prevpt - 1) * 64 + sqto64(prevto), 2)
end

local function smallestattacker(brd, sq, side)
	if side == white then
		local s1 = sq - 17
		if band(s1, 0x88) == 0 and readu8(brd, s1) == wpawn then
			return s1, pawn
		end
		local s2 = sq - 15
		if band(s2, 0x88) == 0 and readu8(brd, s2) == wpawn then
			return s2, pawn
		end
	else
		local s1 = sq + 17
		if band(s1, 0x88) == 0 and readu8(brd, s1) == bpawn then
			return s1, pawn
		end
		local s2 = sq + 15
		if band(s2, 0x88) == 0 and readu8(brd, s2) == bpawn then
			return s2, pawn
		end
	end

	local aknight = side + knight
	for i = 1, 8 do
		local s = sq + knightdirs[i]
		if band(s, 0x88) == 0 and readu8(brd, s) == aknight then
			return s, knight
		end
	end

	local abishop = side + bishop
	local arook = side + rook
	local aqueen = side + queen
	local qsq = -1

	for i = 1, 4 do
		local dir = bishopdirs[i]
		local s = sq + dir
		while band(s, 0x88) == 0 do
			local pc = readu8(brd, s)
			if pc ~= 0 then
				if pc == abishop then
					return s, bishop
				end
				if pc == aqueen and qsq < 0 then
					qsq = s
				end
				break
			end
			s += dir
		end
	end

	for i = 1, 4 do
		local dir = rookdirs[i]
		local s = sq + dir
		while band(s, 0x88) == 0 do
			local pc = readu8(brd, s)
			if pc ~= 0 then
				if pc == arook then
					return s, rook
				end
				if pc == aqueen and qsq < 0 then
					qsq = s
				end
				break
			end
			s += dir
		end
	end

	if qsq >= 0 then
		return qsq, queen
	end

	local aking = side + king
	for i = 1, 8 do
		local s = sq + kingdirs[i]
		if band(s, 0x88) == 0 and readu8(brd, s) == aking then
			return s, king
		end
	end

	return -1, 0
end

local function see(pos, mv)
	local brd = pos.board
	local from = movefrom(mv)
	local to = moveto(mv)
	local flag = moveflag(mv)
	local attpc = readu8(brd, from)
	local attpt = band(attpc, 7)
	local iscap = band(flag, 4) ~= 0
	local ispromo = band(flag, 8) ~= 0

	local capval = 0
	local epsq = -1
	local eppc = 0
	if flag == flagep then
		capval = seeval[pawn]
		epsq = if pos.side == white then to - 16 else to + 16
		eppc = readu8(brd, epsq)
	elseif iscap then
		local vpt = band(readu8(brd, to), 7)
		if vpt > 0 then
			capval = seeval[vpt]
		end
	end

	if ispromo then
		local promopt = band(flag, 3) + 2
		capval += seeval[promopt] - seeval[pawn]
		attpt = promopt
	end

	seegain[1] = capval

	local rcnt = 1
	seeremsq[1] = from
	seerempc[1] = attpc
	writeu8(brd, from, 0)
	if epsq >= 0 then
		rcnt = 2
		seeremsq[2] = epsq
		seerempc[2] = eppc
		writeu8(brd, epsq, 0)
	end

	local d = 1
	local curside = bxor(pos.side, 24)
	local ontarget = attpt

	while d < 32 do
		local asq, apt = smallestattacker(brd, to, curside)
		if asq < 0 then
			break
		end
		d += 1
		seegain[d] = seeval[ontarget] - seegain[d - 1]
		rcnt += 1
		seeremsq[rcnt] = asq
		seerempc[rcnt] = readu8(brd, asq)
		writeu8(brd, asq, 0)
		ontarget = apt
		curside = bxor(curside, 24)
	end

	for i = rcnt, 1, -1 do
		writeu8(brd, seeremsq[i], seerempc[i])
	end

	while d > 1 do
		d -= 1
		seegain[d] = -math.max(-seegain[d], seegain[d + 1])
	end

	return seegain[1]
end

local function allocatetime(pos, cfg)
	local mytime = if pos.side == white then cfg.wtime else cfg.btime
	if mytime == nil then
		return nil, nil
	end
	if mytime <= 0 then
		return 0.005, 0.005
	end
	local myinc = if pos.side == white then (cfg.winc or 0) else (cfg.binc or 0)
	if myinc < 0 then
		myinc = 0
	end
	local mtg = cfg.movestogo or 30
	if mtg < 1 then
		mtg = 1
	end
	local reserve = math.min(0.02, mytime * 0.1)
	local maxsafe = math.max(0.005, mytime - reserve)
	local soft = mytime / mtg + myinc * 0.75
	local maxsoft = math.min(maxsafe * 0.6, 3.0)
	if soft > maxsoft then
		soft = maxsoft
	end
	local hard = math.min(maxsafe, soft * 1.8)
	if hard < soft then
		hard = soft
	end
	return soft, hard
end

local function scoremoves(pos, moves, scores, n, pvmove, ttmove, idx, cmove)
	local brd = pos.board
	local k1 = killer1[idx]
	local k2 = killer2[idx]
	local sidebase = (rshift(pos.side, 3) - 1) * 4096

	for i = 1, n do
		local mv = moves[i]
		if mv == pvmove and pvmove ~= 0 then
			scores[i] = 2000000
		elseif mv == ttmove and ttmove ~= 0 then
			scores[i] = 1500000
		else
			local flag = moveflag(mv)
			local iscap = band(flag, 4) ~= 0
			local ispromo = band(flag, 8) ~= 0
			if iscap or ispromo then
				local s = 0
				if iscap then
					local victim = if flag == flagep then pawn else band(readu8(brd, moveto(mv)), 7)
					local attacker = band(readu8(brd, movefrom(mv)), 7)
					local mvv = mvvval[victim] * 16 - attacker
					if useopt and not ispromo and attacker > victim then
						local seesc = see(pos, mv)
						if seesc < 0 then
							s = -100000 + seesc
						else
							s = 1000000 + mvv
						end
					else
						s = 1000000 + mvv
					end
				end
				if ispromo then
					s += 950000 + promobonus[band(flag, 3) + 1]
				end
				scores[i] = s
			elseif mv == k1 then
				scores[i] = 900000
			elseif mv == k2 then
				scores[i] = 890000
			elseif useopt and mv == cmove and cmove ~= 0 then
				scores[i] = 880000
			elseif useopt then
				local hoff = lshift(sidebase + sqto64(movefrom(mv)) * 64 + sqto64(moveto(mv)), 2)
				scores[i] = readi32(histbuf, hoff)
			else
				scores[i] = 0
			end
		end
	end
end

local function pickmove(moves, scores, startidx, n)
	local bestidx = startidx
	local bestsc = scores[startidx]
	for i = startidx + 1, n do
		local sc = scores[i]
		if sc > bestsc then
			bestsc = sc
			bestidx = i
		end
	end
	if bestidx ~= startidx then
		local tmpm = moves[startidx]
		moves[startidx] = moves[bestidx]
		moves[bestidx] = tmpm
		local tmps = scores[startidx]
		scores[startidx] = scores[bestidx]
		scores[bestidx] = tmps
	end
	return moves[startidx], scores[startidx]
end

local function qsearch(pos, alpha, beta, ply)
	if stopped or checklimits() then
		return 0
	end

	nodes += 1

	if ply > 0 then
		if repcount(pos) >= 2 or isinsufficient(pos) then
			return 0
		end
		if isdraw50(pos) then
			if incheck(pos) and not haslegalmove(pos) then
				return -matescore + ply
			end
			return 0
		end
	end

	if ply >= maxply then
		return evalfn(pos, alpha, beta)
	end

	local ispv = (beta - alpha) > 1
	local origalpha = alpha
	local ttmove = 0

	if activett and ply > 0 then
		local hit, hmv, hsc, hdepth, hbound = ttprobe(activett, pos.hashlo, pos.hashhi, ply)
		if hit then
			ttmove = hmv
			if not ispv and hdepth >= 0 then
				if hbound == boundexact then
					return hsc
				elseif hbound == boundlower and hsc >= beta then
					return hsc
				elseif hbound == boundupper and hsc <= alpha then
					return hsc
				end
			end
		end
	end

	local idx = ply + 1
	local moves = movelists[idx]
	local scores = scorelists[idx]
	local check = incheck(pos)
	local bestscore = -infscore
	local bestmove = 0
	local standpat = 0
	local n

	if check then
		n = genlegal(pos, moves)
		if n == 0 then
			return -matescore + ply
		end
	else
		standpat = evalfn(pos, alpha, beta)
		bestscore = standpat
		if standpat >= beta then
			if activett and ply > 0 then
				ttstore(activett, pos.hashlo, pos.hashhi, 0, standpat, 0, boundlower, ply)
			end
			return standpat
		end
		if standpat > alpha then
			alpha = standpat
		end
		n = gencaptures(pos, moves)
		if n == 0 then
			return standpat
		end
	end

	scoremoves(pos, moves, scores, n, 0, ttmove, idx, 0)
	local brd = pos.board
	local candelta = useopt and not check and pos.phase > 4

	for i = 1, n do
		local mv, msc = pickmove(moves, scores, i, n)
		if useopt and not check then
			local flag = moveflag(mv)
			if band(flag, 8) == 0 then
				if msc < -50000 then
					break
				end
				if candelta then
					local vpt = if flag == flagep then pawn else band(readu8(brd, moveto(mv)), 7)
					if standpat + seeval[vpt] + 250 < alpha then
						continue
					end
				end
			end
		end
		makemove(pos, mv)
		local sc = -qsearch(pos, -beta, -alpha, ply + 1)
		unmakemove(pos, mv)
		if stopped then
			return 0
		end
		if sc > bestscore then
			bestscore = sc
			bestmove = mv
			if sc > alpha then
				alpha = sc
				if alpha >= beta then
					if activett and ply > 0 then
						ttstore(activett, pos.hashlo, pos.hashhi, bestmove, bestscore, 0, boundlower, ply)
					end
					return bestscore
				end
			end
		end
	end

	if activett and ply > 0 then
		local bound = if bestscore > origalpha then boundexact else boundupper
		ttstore(activett, pos.hashlo, pos.hashhi, bestmove, bestscore, 0, bound, ply)
	end

	return bestscore
end

local function negamax(pos, depth, alpha, beta, ply, allownull)
	local pvhere = followpv
	followpv = false

	local idx = ply + 1
	pvlen[idx] = 0

	if stopped or checklimits() then
		return 0
	end

	if ply > 0 then
		if repcount(pos) >= 2 or isinsufficient(pos) then
			return 0
		end
		if isdraw50(pos) then
			if incheck(pos) and not haslegalmove(pos) then
				return -matescore + ply
			end
			return 0
		end
	end

	if depth <= 0 or ply >= maxply then
		return qsearch(pos, alpha, beta, ply)
	end

	local ispv = (beta - alpha) > 1
	local origalpha = alpha
	local ttmove = 0

	if activett and ply > 0 then
		local hit, hmv, hsc, hdepth, hbound = ttprobe(activett, pos.hashlo, pos.hashhi, ply)
		if hit then
			ttmove = hmv
			if not ispv and hdepth >= depth then
				if hbound == boundexact then
					return hsc
				elseif hbound == boundlower and hsc >= beta then
					return hsc
				elseif hbound == boundupper and hsc <= alpha then
					return hsc
				end
			end
		end
	end

	nodes += 1

	local check = incheck(pos)
	if useopt and not ispv and not check and depth >= 4 and ttmove == 0 then
		depth -= 1
	end
	local canfut = false

	if useopt and not ispv and not check and math.abs(beta) < matethresh then
		local staticeval = evalfn(pos, alpha - 150 * depth, beta + 120 * depth)
		if depth <= 3 and staticeval - 120 * depth >= beta then
			return staticeval
		end
		if allownull and depth >= 3 and staticeval >= beta and hasnonpawn(pos, pos.side) then
			local red = if depth >= 6 then 3 else 2
			makenull(pos)
			local nsc = -negamax(pos, depth - 1 - red, -beta, -beta + 1, ply + 1, false)
			unmakenull(pos)
			if stopped then
				return 0
			end
			if nsc >= beta then
				if nsc >= matethresh then
					return beta
				end
				return nsc
			end
		end
		if depth <= 2 and math.abs(alpha) < matethresh and staticeval + 150 * depth <= alpha then
			canfut = true
		end
	end

	local moves = movelists[idx]
	local scores = scorelists[idx]
	local n = genlegal(pos, moves)

	if n == 0 then
		if check then
			return -matescore + ply
		end
		return 0
	end

	local cmoff = if useopt then counteroffset(pos) else -1
	local cmove = if cmoff >= 0 then readi32(counterbuf, cmoff) else 0
	local pvmove = if pvhere and ply < prevpvlen then prevpv[idx] else 0
	scoremoves(pos, moves, scores, n, pvmove, ttmove, idx, cmove)

	local ext = if useopt and check and ply < 24 then 1 else 0
	local newdepth = depth - 1 + ext
	local k1 = killer1[idx]
	local k2 = killer2[idx]
	local lmpcount = if useopt and not ispv and not check and depth <= 3 and math.abs(alpha) < matethresh then (5 + 2 * depth * depth) else 256
	local seethresh = -100000 - 100 * depth
	local qlist = quietlists[idx]
	local quietcnt = 0
	local bestscore = -infscore
	local bestmove = 0
	local lmrrow = lmrtable[if depth > 64 then 64 else depth]

	for i = 1, n do
		local mv, msc = pickmove(moves, scores, i, n)
		local flag = moveflag(mv)
		local isquiet = band(flag, 12) == 0
		if mv == pvmove and pvmove ~= 0 then
			followpv = true
		end

		makemove(pos, mv)
		local givescheck = if useopt then incheck(pos) else false

		if isquiet then
			if (canfut or quietcnt >= lmpcount) and i > 1 and mv ~= k1 and mv ~= k2 and mv ~= cmove and not givescheck then
				unmakemove(pos, mv)
				followpv = false
				continue
			end
		elseif useopt and not ispv and not check and depth <= 3 and i > 1 and not givescheck and band(flag, 8) == 0 and msc < seethresh then
			unmakemove(pos, mv)
			followpv = false
			continue
		end

		local sc
		if i == 1 or not useopt then
			sc = -negamax(pos, newdepth, -beta, -alpha, ply + 1, true)
		else
			local didlmr = false
			if depth >= 3 and i >= 4 and not check and isquiet and not givescheck then
				local lmr = lmrrow[if i > 64 then 64 else i]
				if ispv then
					lmr -= 1
				end
				if mv == k1 or mv == k2 or mv == cmove then
					lmr -= 1
				end
				if msc < -2000 then
					lmr += 1
				end
				if lmr > 0 then
					local rdepth = newdepth - lmr
					if rdepth < 1 then
						rdepth = 1
					end
					didlmr = true
					sc = -negamax(pos, rdepth, -alpha - 1, -alpha, ply + 1, true)
				else
					sc = -negamax(pos, newdepth, -alpha - 1, -alpha, ply + 1, true)
				end
			else
				sc = -negamax(pos, newdepth, -alpha - 1, -alpha, ply + 1, true)
			end
			if didlmr and sc > alpha and not stopped then
				sc = -negamax(pos, newdepth, -alpha - 1, -alpha, ply + 1, true)
			end
			if sc > alpha and sc < beta and not stopped then
				sc = -negamax(pos, newdepth, -beta, -alpha, ply + 1, true)
			end
		end
		unmakemove(pos, mv)

		if stopped then
			return 0
		end

		if sc > bestscore then
			bestscore = sc
			bestmove = mv
			if sc > alpha then
				alpha = sc
				if alpha >= beta then
					if isquiet then
						if killer1[idx] ~= mv then
							killer2[idx] = killer1[idx]
							killer1[idx] = mv
						end
						if useopt then
							local sidebase = (rshift(pos.side, 3) - 1) * 4096
							local bonus = depth * depth * 16
							if bonus > 2000 then
								bonus = 2000
							end
							updatehist(sidebase, mv, bonus)
							for q = 1, quietcnt do
								updatehist(sidebase, qlist[q], -bonus)
							end
							if cmoff >= 0 then
								writei32(counterbuf, cmoff, mv)
							end
						end
					end
					if activett then
						ttstore(activett, pos.hashlo, pos.hashhi, bestmove, bestscore, depth, boundlower, ply)
					end
					return bestscore
				end

				local row = pvtable[idx]
				local childrow = pvtable[idx + 1]
				local clen = pvlen[idx + 1]
				row[1] = mv
				for k = 1, clen do
					row[k + 1] = childrow[k]
				end
				pvlen[idx] = clen + 1
			end
		end

		if isquiet then
			quietcnt += 1
			qlist[quietcnt] = mv
		end
	end

	if activett then
		local bound = if bestscore > origalpha then boundexact else boundupper
		ttstore(activett, pos.hashlo, pos.hashhi, bestmove, bestscore, depth, bound, ply)
	end

	return bestscore
end

local function searchroot(pos, depth, rootcount, excluded, ttmove, alpha, beta)
	local pvhere = followpv
	followpv = false
	pvlen[1] = 0

	if stopped or checklimits() then
		return 0, 0
	end

	nodes += 1

	local moves = movelists[1]
	local scores = scorelists[1]
	local n = 0
	for i = 1, rootcount do
		local rmv = rootmoves[i]
		if not excluded[rmv] then
			n += 1
			moves[n] = rmv
		end
	end

	if n == 0 then
		return 0, 0
	end

	local pvmove = if pvhere and prevpvlen > 0 then prevpv[1] else 0
	scoremoves(pos, moves, scores, n, pvmove, ttmove, 1, 0)

	local check = incheck(pos)
	local ext = if useopt and check then 1 else 0
	local newdepth = depth - 1 + ext
	local bestscore = -infscore
	local bestmove = moves[1]

	for i = 1, n do
		local mv = pickmove(moves, scores, i, n)
		if mv == pvmove and pvmove ~= 0 then
			followpv = true
		end

		makemove(pos, mv)
		local sc
		if i == 1 or not useopt then
			sc = -negamax(pos, newdepth, -beta, -alpha, 1, true)
		else
			sc = -negamax(pos, newdepth, -alpha - 1, -alpha, 1, true)
			if sc > alpha and sc < beta and not stopped then
				sc = -negamax(pos, newdepth, -beta, -alpha, 1, true)
			end
		end
		unmakemove(pos, mv)

		if stopped then
			return 0, 0
		end

		if sc > bestscore then
			bestscore = sc
			bestmove = mv
		end
		if sc > alpha then
			alpha = sc
			local row = pvtable[1]
			local childrow = pvtable[2]
			local clen = pvlen[2]
			row[1] = mv
			for k = 1, clen do
				row[k + 1] = childrow[k]
			end
			pvlen[1] = clen + 1
			if alpha >= beta then
				break
			end
		end
	end

	return bestmove, bestscore
end

local function sortlines(lines)
	for i = 2, #lines do
		local cur = lines[i]
		local j = i - 1
		while j >= 1 and lines[j].score < cur.score do
			lines[j + 1] = lines[j]
			j -= 1
		end
		lines[j + 1] = cur
	end
end

local function search(pos, opts)
	local cfg = opts or {}
	local sk = skill.configure(cfg)
	local softalloc, hardalloc = allocatetime(pos, cfg)
	local hasclock = hardalloc ~= nil
	local haslimit = cfg.maxdepth ~= nil or cfg.maxtime ~= nil or cfg.maxnodes ~= nil or hasclock

	local maxdepth
	local maxtime = cfg.maxtime
	if hasclock then
		if maxtime == nil or hardalloc < maxtime then
			maxtime = hardalloc
		end
		if cfg.maxtime ~= nil and softalloc > cfg.maxtime then
			softalloc = cfg.maxtime
		end
	end

	if sk.enabled then
		maxdepth = if cfg.maxdepth ~= nil then math.min(cfg.maxdepth, sk.pickdepth) else sk.pickdepth
		if maxtime == nil and cfg.maxnodes == nil then
			maxtime = 5.0
		end
	else
		maxdepth = cfg.maxdepth or (if haslimit then maxply else 6)
		if not haslimit then
			maxtime = 5.0
		end
	end
	if maxdepth > maxply then
		maxdepth = maxply
	end

	local usett = if cfg.usett == nil then true else cfg.usett
	useopt = if cfg.useopt == nil then true else cfg.useopt
	activett = if usett then (cfg.tt or defaulttt) else nil
	if activett then
		tt.newage(activett)
	end

	local t0 = os.clock()
	nodes = 0
	stopped = false
	maxnodes = cfg.maxnodes
	deadline = if maxtime then t0 + maxtime else nil
	local softdeadline = if softalloc then t0 + softalloc * 0.55 else nil
	evalfn = cfg.evalfn or eval.evaluate
	followpv = false
	prevpvlen = 0

	buffer.fill(histbuf, 0, 0, 2 * 4096 * 4)
	buffer.fill(counterbuf, 0, 0, 2 * 6 * 64 * 4)
	for i = 1, maxply + 2 do
		killer1[i] = 0
		killer2[i] = 0
		pvlen[i] = 0
	end

	local rootcount = genlegal(pos, rootmoves)
	if rootcount == 0 then
		local termscore = if incheck(pos) then -matescore else 0
		return {
			bestmove = 0,
			score = termscore,
			depth = 0,
			nodes = 0,
			elapsed = os.clock() - t0,
			pv = {},
			lines = {},
			stopped = false,
			skilllevel = sk.level,
			frombook = false,
		}
	end

	if cfg.usebook and (cfg.multipv == nil or cfg.multipv <= 1) then
		local bmv = book.probe(pos, cfg.seed)
		if bmv ~= 0 then
			local bentry = { move = bmv, score = 0, pv = { bmv }, depth = 0 }
			return {
				bestmove = bmv,
				score = 0,
				depth = 0,
				nodes = 0,
				elapsed = os.clock() - t0,
				pv = { bmv },
				lines = { bentry },
				stopped = false,
				skilllevel = sk.level,
				frombook = true,
			}
		end
	end

	local reqpv = cfg.multipv or 1
	if sk.enabled and reqpv < skill.minmultipv then
		reqpv = skill.minmultipv
	end
	if reqpv < 1 then
		reqpv = 1
	end
	local numpv = if reqpv > rootcount then rootcount else reqpv

	local lines = table.create(numpv)
	local prevlines = table.create(numpv)
	for i = 1, numpv do
		local rmv = rootmoves[i]
		lines[i] = {
			move = rmv,
			score = 0,
			pv = { rmv },
			depth = 0,
		}
		prevlines[i] = {}
	end

	local oninfo = cfg.oninfo
	local completeddepth = 0
	local prevscore = 0
	local excluded = {}

	for depth = 1, maxdepth do
		table.clear(excluded)
		local depthlines = table.create(numpv)
		local aborted = false

		for pvidx = 1, numpv do
			local pl = prevlines[pvidx]
			prevpvlen = #pl
			for k = 1, prevpvlen do
				prevpv[k] = pl[k]
			end

			local rttmove = 0
			if activett and pvidx == 1 then
				local hit, hmv = ttprobe(activett, pos.hashlo, pos.hashhi, 0)
				if hit then
					rttmove = hmv
				end
			end

			local mv, sc
			if numpv == 1 and useopt and depth >= 4 and math.abs(prevscore) < matethresh then
				local delta = 35
				local aspalpha = prevscore - delta
				local aspbeta = prevscore + delta
				while true do
					followpv = prevpvlen > 0
					mv, sc = searchroot(pos, depth, rootcount, excluded, rttmove, aspalpha, aspbeta)
					if stopped or mv == 0 then
						break
					end
					if sc <= aspalpha then
						aspbeta = math.floor((aspalpha + aspbeta) / 2)
						delta *= 3
						aspalpha = if delta >= 600 then -infscore else sc - delta
					elseif sc >= aspbeta then
						delta *= 3
						aspbeta = if delta >= 600 then infscore else sc + delta
					else
						break
					end
				end
			else
				followpv = prevpvlen > 0
				mv, sc = searchroot(pos, depth, rootcount, excluded, rttmove, -infscore, infscore)
			end

			if stopped or mv == 0 then
				aborted = true
				break
			end

			excluded[mv] = true

			local len = pvlen[1]
			local pvcopy
			if len > 0 then
				pvcopy = table.create(len, 0)
				for k = 1, len do
					pvcopy[k] = pvtable[1][k]
				end
			else
				pvcopy = { mv }
			end

			depthlines[pvidx] = {
				move = mv,
				score = sc,
				pv = pvcopy,
				depth = depth,
			}

			if activett and pvidx == 1 then
				ttstore(activett, pos.hashlo, pos.hashhi, mv, sc, depth, boundexact, 0)
			end
		end

		if aborted then
			break
		end

		sortlines(depthlines)
		lines = depthlines
		completeddepth = depth
		prevscore = lines[1].score
		for i = 1, numpv do
			prevlines[i] = lines[i].pv
		end
		if oninfo then
			oninfo(depth, lines, nodes, os.clock() - t0)
		end

		local allproven = true
		for i = 1, numpv do
			local abssc = math.abs(lines[i].score)
			if abssc < matethresh or (matescore - abssc) > depth then
				allproven = false
				break
			end
		end
		if allproven then
			break
		end

		if maxnodes and nodes >= maxnodes then
			stopped = true
			break
		end
		local now = os.clock()
		if deadline and now >= deadline then
			stopped = true
			break
		end
		if softdeadline and now >= softdeadline then
			break
		end
	end

	local chosen = if sk.enabled then skill.pickbest(sk, lines) else lines[1]
	return {
		bestmove = chosen.move,
		score = chosen.score,
		depth = completeddepth,
		nodes = nodes,
		elapsed = os.clock() - t0,
		pv = chosen.pv,
		lines = lines,
		stopped = stopped,
		skilllevel = sk.level,
		frombook = false,
	}
end

return {
	infscore = infscore,
	matescore = matescore,
	matethresh = matethresh,
	cleartt = cleartt,
	see = see,
	allocatetime = allocatetime,
	search = search,
}
