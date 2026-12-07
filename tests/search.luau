--!native

local sorenfish = require("../src")
local const = sorenfish.const
local board = sorenfish.board
local fen = sorenfish.fen
local movegen = sorenfish.movegen
local eval = sorenfish.eval
local tt = sorenfish.tt
local search = sorenfish.search

local band = bit32.band
local moveflag = const.moveflag
local movetouci = const.movetouci
local makemove = board.makemove
local unmakemove = board.unmakemove
local fromfen = fen.fromfen
local tofen = fen.tofen
local genlegal = movegen.genlegal
local gencaptures = movegen.gencaptures
local ischeckmate = movegen.ischeckmate
local evaluate = eval.evaluate

local function mustfen(fenstr)
	local pos, err = fromfen(fenstr)
	assert(pos ~= nil, "invalid fen: " .. fenstr .. " err=" .. tostring(err))
	return pos
end

local function islegalmove(pos, mv)
	local moves = table.create(256, 0)
	local n = genlegal(pos, moves)
	for i = 1, n do
		if moves[i] == mv then
			return true
		end
	end
	return false
end

local function mirrorfen(fenstr)
	local fields = string.split(fenstr, " ")
	local ranks = string.split(fields[1], "/")
	local mranks = table.create(8, "")
	for i = 1, 8 do
		local r = ranks[9 - i]
		local chars = table.create(#r, "")
		for j = 1, #r do
			local ch = string.sub(r, j, j)
			local b = string.byte(ch)
			if b >= 65 and b <= 90 then
				chars[j] = string.char(b + 32)
			elseif b >= 97 and b <= 122 then
				chars[j] = string.char(b - 32)
			else
				chars[j] = ch
			end
		end
		mranks[i] = table.concat(chars)
	end
	local mside = if fields[2] == "w" then "b" else "w"
	return table.concat({ table.concat(mranks, "/"), mside, "-", "-", fields[5], fields[6] }, " ")
end

local function testeval()
	local startpos = mustfen(fen.startfen)
	assert(evaluate(startpos) == 0, "startpos must evaluate to 0")

	local asymfens = {
		"r1bqkbnr/pppp1ppp/2n5/4p3/2B1P3/5N2/PPPP1PPP/RNBQK2R w - - 0 1",
		"4k3/2p2p2/8/3N4/4P3/8/5P2/4K3 w - - 0 1",
		"2r3k1/5ppp/p7/1p1Q4/8/1P3N2/P4PPP/4R1K1 b - - 0 1",
	}

	for i = 1, #asymfens do
		local p1 = mustfen(asymfens[i])
		local p2 = mustfen(mirrorfen(asymfens[i]))
		assert(evaluate(p1) == evaluate(p2), "mirror eval mismatch on idx " .. tostring(i))
	end

	local upqueen = mustfen("4k3/8/8/8/8/8/3Q4/4K3 w - - 0 1")
	local downqueen = mustfen("4k3/8/8/8/8/8/3Q4/4K3 b - - 0 1")
	assert(evaluate(upqueen) > 800, "extra queen should be strongly positive")
	assert(evaluate(downqueen) == -evaluate(upqueen), "side flip must negate eval")
end

local function testtt()
	local tbl = tt.newtt(1)
	local hlo = 0x12345678
	local hhi = 0x9abcdef0

	local hit0 = tt.probe(tbl, hlo, hhi, 0)
	assert(not hit0, "empty tt must miss")

	tt.store(tbl, hlo, hhi, 1234, 42, 5, tt.boundexact, 2)
	local hit1, mv1, sc1, d1, b1 = tt.probe(tbl, hlo, hhi, 2)
	assert(hit1 and mv1 == 1234 and sc1 == 42 and d1 == 5 and b1 == tt.boundexact, "tt exact probe failed")

	local misskey = tt.probe(tbl, hlo, hhi + 1, 2)
	assert(not misskey, "mismatched upper key must miss")

	local mlo = 0x0f0f0f0f
	local mhi = 0xf0f0f0f0
	tt.store(tbl, mlo, mhi, 555, search.matescore - 5, 4, tt.boundexact, 4)
	local mhit, mmv, msc = tt.probe(tbl, mlo, mhi, 1)
	assert(mhit and mmv == 555 and msc == search.matescore - 2, "mate ply normalization failed: " .. tostring(msc))

	tt.newage(tbl)
	tt.store(tbl, hlo, hhi, 777, -15, 2, tt.boundlower, 0)
	local hit2, mv2, sc2, d2, b2 = tt.probe(tbl, hlo, hhi, 0)
	assert(hit2 and mv2 == 777 and sc2 == -15 and d2 == 2 and b2 == tt.boundlower, "aged entry replacement failed")

	tt.clear(tbl)
	local hit3 = tt.probe(tbl, hlo, hhi, 0)
	assert(not hit3, "cleared tt must miss")
end

local function testgencaptures()
	local fens = {
		fen.startfen,
		"r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1",
		"8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1",
		"r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1",
		"rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8",
		"rnbqkbnr/ppp1pppp/8/3pP3/8/8/PPPP1PPP/RNBQKBNR w KQkq d6 0 2",
	}

	local allbuf = table.create(256, 0)
	local capbuf = table.create(256, 0)

	for i = 1, #fens do
		local pos = mustfen(fens[i])
		local nall = genlegal(pos, allbuf)
		local ncap = gencaptures(pos, capbuf)

		local expected = {}
		local expcnt = 0
		for j = 1, nall do
			local mv = allbuf[j]
			if band(moveflag(mv), 12) ~= 0 then
				expected[mv] = true
				expcnt += 1
			end
		end

		assert(ncap == expcnt, "gencaptures count mismatch on " .. fens[i])
		for j = 1, ncap do
			assert(expected[capbuf[j]], "unexpected move in gencaptures: " .. movetouci(capbuf[j]))
		end
	end
end

local function testmate1()
	local cases = {
		{ name = "backrankw", fenstr = "6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1", move = "d1d8" },
		{ name = "smotheredw", fenstr = "6rk/6pp/8/4N3/8/8/8/6K1 w - - 0 1", move = "e5f7" },
		{ name = "promow", fenstr = "6k1/3P1ppp/8/8/8/8/8/6K1 w - - 0 1", move = nil },
		{ name = "backrankb", fenstr = "6k1/5ppp/8/8/8/8/3r1PPP/6K1 b - - 0 1", move = "d2d1" },
	}

	for i = 1, #cases do
		local c = cases[i]
		search.cleartt()
		local pos = mustfen(c.fenstr)
		local res = search.search(pos, { maxdepth = 4, maxtime = 2.0 })
		local uci = movetouci(res.bestmove)
		print(string.format("mate1 %-10s: %s score=%d d=%d nodes=%d %.3fs", c.name, uci, res.score, res.depth, res.nodes, res.elapsed))
		assert(res.score == search.matescore - 1, c.name .. " expected mate-in-1 score")
		if c.move then
			assert(uci == c.move, c.name .. " expected " .. c.move .. " got " .. uci)
		end
		makemove(pos, res.bestmove)
		assert(ischeckmate(pos), c.name .. " bestmove must deliver checkmate")
	end
end

local function verifyforcedmate2(pos, firstmove)
	makemove(pos, firstmove)
	local replies = table.create(256, 0)
	local rn = genlegal(pos, replies)
	assert(rn > 0, "mate-in-2 first move should not be mate-in-1")
	local follow = table.create(256, 0)
	for i = 1, rn do
		makemove(pos, replies[i])
		local fn = genlegal(pos, follow)
		local foundmate = false
		for j = 1, fn do
			makemove(pos, follow[j])
			if ischeckmate(pos) then
				foundmate = true
			end
			unmakemove(pos, follow[j])
			if foundmate then
				break
			end
		end
		unmakemove(pos, replies[i])
		assert(foundmate, "reply " .. movetouci(replies[i]) .. " escaped mate-in-2")
	end
	unmakemove(pos, firstmove)
end

local function testmate2()
	local cases = {
		{ name = "philidorw", fenstr = "5r1k/6pp/7N/8/8/1Q6/8/6K1 w - - 0 1", move = "b3g8" },
		{ name = "operaw", fenstr = "4kb1r/p2n1ppp/4q3/4p1B1/4P3/1Q6/PPP2PPP/2KR4 w k - 1 16", move = "b3b8" },
		{ name = "philidorb", fenstr = "6k1/8/1q6/8/8/7n/6PP/5R1K b - - 0 1", move = "b6g1" },
	}

	for i = 1, #cases do
		local c = cases[i]
		search.cleartt()
		local pos = mustfen(c.fenstr)
		local res = search.search(pos, { maxdepth = 5, maxtime = 3.0 })
		local uci = movetouci(res.bestmove)
		print(string.format("mate2 %-10s: %s score=%d d=%d nodes=%d %.3fs", c.name, uci, res.score, res.depth, res.nodes, res.elapsed))
		assert(res.score == search.matescore - 3, c.name .. " expected mate-in-2 score, got " .. tostring(res.score))
		assert(uci == c.move, c.name .. " expected " .. c.move .. " got " .. uci)
		verifyforcedmate2(pos, res.bestmove)
	end
end

local function testtactics()
	local cases = {
		{ name = "freequeen", fenstr = "4k3/8/8/3q4/8/8/3R4/4K3 w - - 0 1", move = "d2d5", depth = 4, minscore = 400 },
		{ name = "knightfork", fenstr = "4k3/1q6/8/8/4N3/8/P7/4K3 w - - 0 1", move = "e4d6", depth = 4, minscore = 200 },
		{ name = "rookskewer", fenstr = "3k2q1/8/8/8/8/8/8/R3K3 w - - 0 1", move = "a1a8", depth = 4, minscore = 400 },
	}

	for i = 1, #cases do
		local c = cases[i]
		search.cleartt()
		local pos = mustfen(c.fenstr)
		local res = search.search(pos, { maxdepth = c.depth, maxtime = 2.0 })
		local uci = movetouci(res.bestmove)
		print(string.format("tactic %-10s: %s score=%d d=%d nodes=%d %.3fs", c.name, uci, res.score, res.depth, res.nodes, res.elapsed))
		assert(uci == c.move, c.name .. " expected " .. c.move .. " got " .. uci)
		assert(res.score > c.minscore, c.name .. " expected winning score")
	end

	search.cleartt()
	local qtrap = mustfen("4k3/8/4p3/3p4/8/3Q4/8/4K3 w - - 0 1")
	local qres = search.search(qtrap, { maxdepth = 1 })
	local quci = movetouci(qres.bestmove)
	print(string.format("tactic %-10s: %s score=%d d=%d nodes=%d", "qtrap", quci, qres.score, qres.depth, qres.nodes))
	assert(quci ~= "d3d5", "qsearch must reject losing queen capture d3d5")
end

local function verifymultipv(pos, res, expectedcount)
	assert(#res.lines == expectedcount, "expected " .. tostring(expectedcount) .. " multipv lines, got " .. tostring(#res.lines))
	assert(res.bestmove == res.lines[1].move, "bestmove must match lines[1].move")
	assert(res.score == res.lines[1].score, "score must match lines[1].score")

	local seen = {}
	for i = 1, #res.lines do
		local line = res.lines[i]
		assert(line.move ~= 0 and islegalmove(pos, line.move), "multipv line move must be legal")
		assert(not seen[line.move], "multipv returned duplicate root move: " .. movetouci(line.move))
		seen[line.move] = true
		assert(#line.pv >= 1 and line.pv[1] == line.move, "multipv pv must begin with line.move")
		if i > 1 then
			assert(res.lines[i - 1].score >= line.score, "multipv lines must be ranked descending")
		end
	end
end

local function testmultipv()
	search.cleartt()
	local sp = mustfen(fen.startfen)
	local spfen = tofen(sp)
	local rsp = search.search(sp, { maxdepth = 4, multipv = 3 })
	verifymultipv(sp, rsp, 3)
	assert(tofen(sp) == spfen, "multipv must leave position unmodified")
	print(string.format(
		"multipv startpos: 1=%s(%d) 2=%s(%d) 3=%s(%d) d=%d nodes=%d",
		movetouci(rsp.lines[1].move), rsp.lines[1].score,
		movetouci(rsp.lines[2].move), rsp.lines[2].score,
		movetouci(rsp.lines[3].move), rsp.lines[3].score,
		rsp.depth, rsp.nodes
	))

	search.cleartt()
	local kp = mustfen("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1")
	local rkp = search.search(kp, { maxdepth = 4, multipv = 3 })
	verifymultipv(kp, rkp, 3)
	print(string.format(
		"multipv kiwipete: 1=%s(%d) 2=%s(%d) 3=%s(%d) d=%d nodes=%d",
		movetouci(rkp.lines[1].move), rkp.lines[1].score,
		movetouci(rkp.lines[2].move), rkp.lines[2].score,
		movetouci(rkp.lines[3].move), rkp.lines[3].score,
		rkp.depth, rkp.nodes
	))

	search.cleartt()
	local tac = mustfen("4k3/8/8/3q4/8/8/3R4/4K3 w - - 0 1")
	local rtac = search.search(tac, { maxdepth = 4, multipv = 4 })
	verifymultipv(tac, rtac, 4)
	assert(movetouci(rtac.lines[1].move) == "d2d5", "multipv #1 must find winning capture d2d5")
	assert(rtac.lines[1].score > rtac.lines[2].score + 300, "multipv #1 must strictly beat non-winning alternatives")

	search.cleartt()
	local few = mustfen("7k/8/6K1/8/8/8/8/7R b - - 0 1")
	local rfew = search.search(few, { maxdepth = 3, multipv = 8 })
	verifymultipv(few, rfew, 1)
end

local function testbudgets()
	local kiwipete = "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1"
	search.cleartt()
	local p1 = mustfen(kiwipete)
	local f1 = tofen(p1)
	local r1 = search.search(p1, { maxnodes = 2000, maxdepth = 64, multipv = 3 })
	print(string.format("budget node     : %s d=%d nodes=%d lines=%d stopped=%s", movetouci(r1.bestmove), r1.depth, r1.nodes, #r1.lines, tostring(r1.stopped)))
	assert(r1.bestmove ~= 0 and islegalmove(p1, r1.bestmove), "node budget must return legal move")
	assert(#r1.lines == 3, "node budget multipv must still return 3 legal fallback lines")
	assert(r1.nodes <= 2100, "node budget exceeded: " .. tostring(r1.nodes))
	assert(tofen(p1) == f1, "search must leave position unmodified")

	search.cleartt()
	local p2 = mustfen(kiwipete)
	local r2 = search.search(p2, { maxtime = 0.05, maxdepth = 64 })
	print(string.format("budget time     : %s d=%d nodes=%d %.3fs stopped=%s", movetouci(r2.bestmove), r2.depth, r2.nodes, r2.elapsed, tostring(r2.stopped)))
	assert(r2.bestmove ~= 0 and islegalmove(p2, r2.bestmove), "time budget must return legal move")
	assert(r2.elapsed < 0.25, "time budget hung: " .. tostring(r2.elapsed))
	assert(tofen(p2) == f1, "time search must leave position unmodified")

	local mated = mustfen("7k/6Q1/6K1/8/8/8/8/8 b - - 0 1")
	local rm = search.search(mated, { maxdepth = 3 })
	assert(rm.bestmove == 0 and rm.score == -search.matescore and #rm.lines == 0, "mated root must return 0 move and -matescore")

	local staled = mustfen("7k/5Q2/6K1/8/8/8/8/8 b - - 0 1")
	local rs = search.search(staled, { maxdepth = 3 })
	assert(rs.bestmove == 0 and rs.score == 0 and #rs.lines == 0, "stalemated root must return 0 move and 0 score")

	local calls = 0
	local function customeval(pos)
		calls += 1
		return evaluate(pos)
	end
	search.cleartt()
	local p3 = mustfen(fen.startfen)
	local r3 = search.search(p3, { maxdepth = 2, evalfn = customeval })
	assert(calls > 0 and islegalmove(p3, r3.bestmove), "custom evalfn must be called")
end

local function runbenchmark()
	local positions = {
		{ name = "startpos", fenstr = fen.startfen, depth = 5 },
		{ name = "kiwipete", fenstr = "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1", depth = 4 },
		{ name = "middlegame", fenstr = "r4rk1/1pp1qppp/p1np1n2/2b1p1B1/2B1P1b1/P1NP1N2/1PP1QPPP/R4RK1 w - - 0 10", depth = 4 },
	}

	print("--- fixed-depth benchmark (before=baseline vs after=m3) ---")
	for i = 1, #positions do
		local c = positions[i]
		local pbase = mustfen(c.fenstr)
		local rbase = search.search(pbase, { maxdepth = c.depth, usett = false, useopt = false })
		local bnps = if rbase.elapsed > 0 then math.floor(rbase.nodes / rbase.elapsed) else 0

		search.cleartt()
		local popt = mustfen(c.fenstr)
		local ropt = search.search(popt, { maxdepth = c.depth, usett = true, useopt = true })
		local onps = if ropt.elapsed > 0 then math.floor(ropt.nodes / ropt.elapsed) else 0
		local ratio = if ropt.nodes > 0 then rbase.nodes / ropt.nodes else 0

		print(string.format(
			"bench %-10s d%d | before: %7d nodes %.3fs %7d nps | after: %7d nodes %.3fs %7d nps | %.2fx fewer nodes",
			c.name, c.depth, rbase.nodes, rbase.elapsed, bnps, ropt.nodes, ropt.elapsed, onps, ratio
		))
		assert(ropt.nodes < rbase.nodes, "m3 should search fewer nodes than baseline on " .. c.name)
	end

	print("--- fixed-time benchmark (0.15s) ---")
	local kp = "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1"
	local tb = search.search(mustfen(kp), { maxtime = 0.15, maxdepth = 64, usett = false, useopt = false })
	search.cleartt()
	local to = search.search(mustfen(kp), { maxtime = 0.15, maxdepth = 64, usett = true, useopt = true })
	print(string.format(
		"time  kiwipete  | before: d%d %7d nodes %.3fs | after: d%d %7d nodes %.3fs",
		tb.depth, tb.nodes, tb.elapsed, to.depth, to.nodes, to.elapsed
	))
	assert(to.depth >= tb.depth, "m3 should reach at least baseline depth in fixed time")
end

testeval()
testtt()
testgencaptures()
testmate1()
testmate2()
testtactics()
testmultipv()
testbudgets()
runbenchmark()

print("all milestone 3 tests passed")
