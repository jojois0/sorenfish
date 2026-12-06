--!native

local sorenfish = require("../src")
local const = sorenfish.const
local board = sorenfish.board
local fen = sorenfish.fen
local movegen = sorenfish.movegen
local eval = sorenfish.eval
local tt = sorenfish.tt
local skill = sorenfish.skill
local book = sorenfish.book
local search = sorenfish.search

local movetouci = const.movetouci
local makemove = board.makemove
local makenull = board.makenull
local unmakenull = board.unmakenull
local fromfen = fen.fromfen
local tofen = fen.tofen
local genlegal = movegen.genlegal
local evaluate = eval.evaluate

local function mustfen(fenstr)
	local pos, err = fromfen(fenstr)
	assert(pos ~= nil, "invalid fen: " .. fenstr .. " err=" .. tostring(err))
	return pos
end

local function findmove(pos, ucistr)
	local buf = table.create(256, 0)
	local n = genlegal(pos, buf)
	for i = 1, n do
		if movetouci(buf[i]) == ucistr then
			return buf[i]
		end
	end
	assert(false, "move not found: " .. ucistr)
	return 0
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

local function testevalfeatures()
	local passed = mustfen("4k3/8/3P4/8/8/8/8/4K3 w - - 0 1")
	local notpassed = mustfen("4k3/2p5/3P4/8/8/8/8/4K3 w - - 0 1")
	assert(evaluate(passed) > evaluate(notpassed) + 120, "passed pawn should beat blocked pawn")

	local healthy = mustfen("4k3/8/8/8/8/8/3PP3/4K3 w - - 0 1")
	local doubled = mustfen("4k3/8/8/8/8/3P4/3P4/4K3 w - - 0 1")
	local isolated = mustfen("4k3/8/8/8/8/8/P6P/4K3 w - - 0 1")
	assert(evaluate(healthy) > evaluate(doubled), "healthy pawns should beat doubled pawns")
	assert(evaluate(healthy) > evaluate(isolated), "connected pawns should beat isolated pawns")

	local bpair = mustfen("4k3/pppppppp/8/8/8/8/PPPPPPPP/2B1KB2 w - - 0 1")
	local oneb = mustfen("4k3/pppppppp/8/8/8/8/PPPPPPPP/2B1KN2 w - - 0 1")
	assert(evaluate(bpair) > evaluate(oneb), "bishop pair should score higher than bishop plus knight")

	local ropen = mustfen("4k3/pp1ppppp/8/8/8/8/PP1PPPPP/2R1K3 w - - 0 1")
	local rsemi = mustfen("4k3/pppppppp/8/8/8/8/PP1PPPPP/2R1K3 w - - 0 1")
	local rclosed = mustfen("4k3/pppppppp/8/8/8/8/PPPPPPPP/2R1K3 w - - 0 1")
	assert(evaluate(ropen) > evaluate(rsemi), "open file rook should beat semi-open")
	assert(evaluate(rsemi) > evaluate(rclosed) - 120, "semi-open file rook check")

	local shield = mustfen("r4rk1/ppp2ppp/8/8/8/8/PPP2PPP/R4RK1 w - - 0 1")
	local noshield = mustfen("r4rk1/ppp2ppp/8/8/8/8/PPP5/R4RK1 w - - 0 1")
	assert(evaluate(shield) > evaluate(noshield) + 200, "intact king pawn shield should beat exposed king")

	local corner = mustfen("k7/8/1K6/8/8/8/2Q5/8 w - - 0 1")
	local center = mustfen("8/8/8/3k4/8/8/2Q5/7K w - - 0 1")
	assert(evaluate(corner) > evaluate(center), "endgame mopup should reward cornered enemy king and close king")

	local symfens = {
		"r4rk1/ppp2ppp/2n5/3p4/3P4/5N2/PPP2PPP/R4RK1 w - - 0 1",
		"4k3/2p5/3P4/8/8/3R4/P4PP1/6K1 w - - 0 1",
		"k7/8/1K6/8/8/8/3Q4/8 w - - 0 1",
	}
	for i = 1, #symfens do
		local p1 = mustfen(symfens[i])
		local p2 = mustfen(mirrorfen(symfens[i]))
		assert(evaluate(p1) == evaluate(p2), "m5 eval mirror mismatch on idx " .. tostring(i))
	end
end

local function testsee()
	local p1 = mustfen("4k3/8/4p3/3p4/8/3Q4/8/4K3 w - - 0 1")
	local f1 = tofen(p1)
	local s1 = search.see(p1, findmove(p1, "d3d5"))
	assert(s1 == -800, "QxP defended by pawn must have see -800, got " .. tostring(s1))
	assert(tofen(p1) == f1, "see must not mutate board")

	local p2 = mustfen("3rk3/8/8/3n4/4P3/8/8/4K3 w - - 0 1")
	local s2 = search.see(p2, findmove(p2, "e4d5"))
	assert(s2 == 220, "PxN defended by rook must have see 220, got " .. tostring(s2))

	local p3 = mustfen("3rk3/8/8/3n4/4P3/5B2/8/4K3 w - - 0 1")
	local s3 = search.see(p3, findmove(p3, "e4d5"))
	assert(s3 == 320, "PxN with bishop recapturer must have see 320, got " .. tostring(s3))

	local p4 = mustfen("4k3/8/4p3/3n4/8/4N3/8/4K3 w - - 0 1")
	local s4 = search.see(p4, findmove(p4, "e3d5"))
	assert(s4 == 0, "NxN defended by pawn must have see 0, got " .. tostring(s4))

	local p5 = mustfen("3rk3/8/8/3r4/8/3R4/3R4/4K3 w - - 0 1")
	local s5 = search.see(p5, findmove(p5, "d3d5"))
	assert(s5 == 500, "x-ray rook battery RxR must see +500, got " .. tostring(s5))
end

local function testclock()
	local sp = mustfen(fen.startfen)
	local soft, hard = search.allocatetime(sp, { wtime = 60, btime = 60, winc = 1, binc = 1 })
	assert(soft ~= nil and hard ~= nil, "clock allocation must return soft and hard bounds")
	assert(soft > 1.5 and soft < 5.0 and hard >= soft and hard < 15.0, "clock bounds out of expected range")

	local lsoft, lhard = search.allocatetime(sp, { wtime = 0.05, btime = 60, movestogo = 1 })
	assert(lhard <= 0.05 and lsoft <= lhard, "low clock must never exceed remaining time")

	search.cleartt()
	local r = search.search(sp, { wtime = 1.2, btime = 1.2, winc = 0.02, movestogo = 20 })
	assert(r.bestmove ~= 0, "clocked search must return a legal move")
	assert(r.elapsed < 0.4, "clocked search exceeded expected budget: " .. tostring(r.elapsed))
	print(string.format("clock search: %s d=%d nodes=%d %.3fs", movetouci(r.bestmove), r.depth, r.nodes, r.elapsed))
end

local function testbook()
	assert(book.size() >= 50, "opening book should index at least 50 positions, got " .. tostring(book.size()))

	local sp = mustfen(fen.startfen)
	local b1 = book.probe(sp, 123)
	local b2 = book.probe(sp, 123)
	assert(b1 ~= 0 and b1 == b2, "book probe must be deterministic with seed")

	local seen = {}
	local distinct = 0
	for s = 1, 40 do
		local mv = book.probe(sp, 1000 + s)
		if mv ~= 0 and not seen[mv] then
			seen[mv] = true
			distinct += 1
		end
	end
	assert(distinct >= 3, "startpos book should offer at least 3 opening moves, got " .. tostring(distinct))

	local rbook = search.search(sp, { usebook = true, seed = 42 })
	assert(rbook.frombook and rbook.nodes == 0 and rbook.bestmove ~= 0, "search with usebook must return instant book move")

	local kp = mustfen("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1")
	local rnobook = search.search(kp, { usebook = true, maxdepth = 2 })
	assert(not rnobook.frombook and rnobook.nodes > 0 and rnobook.bestmove ~= 0, "out-of-book position must fall back to search")

	local trans = mustfen(fen.startfen)
	makemove(trans, findmove(trans, "g1f3"))
	makemove(trans, findmove(trans, "b8c6"))
	makemove(trans, findmove(trans, "e2e4"))
	makemove(trans, findmove(trans, "e7e5"))
	assert(book.probe(trans, 7) ~= 0, "transposed position should still hit zobrist opening book")

	print(string.format("book size=%d startpos_moves=%d sample=%s", book.size(), distinct, movetouci(rbook.bestmove)))
end

local function testbugfixes()
	local hm99 = mustfen("4k3/8/8/8/8/8/3R4/4K3 w - - 99 50")
	makenull(hm99)
	assert(hm99.halfmove == 0 and not board.isdraw50(hm99), "makenull must reset halfmove to prevent false draw50")
	unmakenull(hm99)
	assert(hm99.halfmove == 99, "unmakenull must restore original halfmove")

	local tbl = tt.newtt(1)
	tt.store(tbl, 0x11111111, 0x22222222, 999, 50000, 3, tt.boundexact, 0)
	local hit, mv, sc = tt.probe(tbl, 0x11111111, 0x22222222, 0)
	assert(hit and mv == 999 and sc == 32000, "tt store must clamp extreme positive scores")

	assert(skill.clampelo(0 / 0) == 1320, "clampelo must guard against nan")
	local nanopt = skill.configure({ skilllevel = 0 / 0 })
	assert(nanopt.enabled and nanopt.level == 0 and nanopt.pickdepth == 1, "configure must guard skilllevel nan")
end

testevalfeatures()
testsee()
testclock()
testbook()
testbugfixes()

print("all milestone 5 tests passed")
