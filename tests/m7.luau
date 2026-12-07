--!native

local sorenfish = require("../src")
local board = sorenfish.board
local fen = sorenfish.fen
local movegen = sorenfish.movegen
local eval = sorenfish.eval
local tt = sorenfish.tt
local search = sorenfish.search

local fromfen = fen.fromfen
local gamestate = movegen.gamestate
local isinsufficient = board.isinsufficient
local evaluate = eval.evaluate

local function mustfen(fenstr)
	local pos, err = fromfen(fenstr)
	assert(pos ~= nil, "invalid fen: " .. fenstr .. " err=" .. tostring(err))
	return pos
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

local function testpawnhash()
	eval.clearpawntt()
	local kp = mustfen("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1")
	local sc1 = evaluate(kp)
	local sc2 = evaluate(kp)
	assert(sc1 == sc2, "cached pawn hash eval must match uncached eval")

	search.cleartt()
	eval.clearpawntt()
	search.search(kp, { maxdepth = 4 })
	local hits, probes = eval.pawnhashstats()
	local rate = if probes > 0 then hits / probes else 0
	print(string.format("pawnhash kiwipete d4: hits=%d probes=%d rate=%.1f%%", hits, probes, rate * 100))
	assert(probes > 100 and rate > 0.75, "pawn hash hit rate too low: " .. tostring(rate))

	local after = evaluate(kp)
	eval.clearpawntt()
	local fresh = evaluate(kp)
	assert(after == fresh, "pawn hash produced stale eval: " .. tostring(after) .. " ~= " .. tostring(fresh))
end

local function testttcluster()
	local tbl = tt.newtt(1)
	local step = tbl.clusters
	local base = 42

	for k = 0, 3 do
		local hlo = base + k * step
		local hhi = 0x10000 + k
		tt.store(tbl, hlo, hhi, 100 + k, 10 + k, 2 + k, tt.boundexact, 0)
	end

	for k = 0, 3 do
		local hlo = base + k * step
		local hhi = 0x10000 + k
		local hit, mv, sc, d = tt.probe(tbl, hlo, hhi, 0)
		assert(hit and mv == 100 + k and sc == 10 + k and d == 2 + k, "4-slot cluster lost colliding entry " .. tostring(k))
	end

	local hlo5 = base + 4 * step
	local hhi5 = 0x10004
	tt.store(tbl, hlo5, hhi5, 555, 55, 6, tt.boundexact, 0)

	local hit5, mv5 = tt.probe(tbl, hlo5, hhi5, 0)
	assert(hit5 and mv5 == 555, "5th colliding entry should be stored")

	local hit0 = tt.probe(tbl, base, 0x10000, 0)
	assert(not hit0, "shallowest entry (depth 2) should be evicted first")

	local hit3, mv3 = tt.probe(tbl, base + 3 * step, 0x10003, 0)
	assert(hit3 and mv3 == 103, "deepest entry (depth 5) must survive eviction")
end

local function testinsufficient()
	local draws = {
		"4k3/8/8/8/8/8/8/4K3 w - - 0 1",
		"4k3/8/8/8/8/8/8/4KN2 w - - 0 1",
		"4k3/8/8/8/8/8/8/4KB2 w - - 0 1",
		"4k3/8/8/8/8/8/2b5/4KB2 w - - 0 1",
	}
	for i = 1, #draws do
		local p = mustfen(draws[i])
		assert(isinsufficient(p), "expected insufficient material draw idx " .. tostring(i))
		assert(gamestate(p) == "insufficient", "gamestate must be insufficient idx " .. tostring(i))
	end

	local nondraws = {
		"4k3/8/8/8/8/8/1b6/4KB2 w - - 0 1",
		"4k3/8/8/8/8/8/8/4KR2 w - - 0 1",
		"4k3/8/8/8/8/8/4P3/4K3 w - - 0 1",
		"4k3/8/8/8/8/8/3NN3/4K3 w - - 0 1",
	}
	for i = 1, #nondraws do
		local p = mustfen(nondraws[i])
		assert(not isinsufficient(p), "unexpected insufficient draw idx " .. tostring(i))
		assert(gamestate(p) == "ongoing", "expected ongoing idx " .. tostring(i))
	end

	local drawcap = mustfen("4k3/1q6/8/8/4N3/8/8/4K3 w - - 0 1")
	search.cleartt()
	local r = search.search(drawcap, { maxdepth = 4 })
	assert(r.score == 0, "fork into KNvK must evaluate as 0 draw, got " .. tostring(r.score))
end

local function testpositionaleval()
	local openb = mustfen("4k3/p6p/8/4B3/8/1P6/P1P4P/4K3 w - - 0 1")
	local trappedb = mustfen("4k3/p6p/8/8/8/1P6/P1P4P/1B2K3 w - - 0 1")
	assert(evaluate(openb) > evaluate(trappedb) + 40, "active bishop should strongly outscore trapped bishop")

	local atk = mustfen("r4rk1/ppp2ppp/8/6N1/4Q3/8/PPP2PPP/4RRK1 w - - 0 1")
	local passive = mustfen("r4rk1/ppp2ppp/8/8/8/8/PPP2PPP/QN2RRK1 w - - 0 1")
	assert(evaluate(atk) > evaluate(passive) + 60, "pieces aiming at enemy king zone should score higher")

	local outpost = mustfen("4k3/pp3ppp/8/3N4/2P5/8/PP3PPP/4K3 w - - 0 1")
	local kickable = mustfen("4k3/pp2pppp/8/3N4/2P5/8/PP2PPPP/4K3 w - - 0 1")
	assert(evaluate(outpost) > evaluate(kickable), "protected unkickable knight outpost should score higher")

	local symfens = {
		"r1bq1rk1/ppp2ppp/2np1n2/2b1p3/2B1P3/2NP1N2/PPP2PPP/R1BQ1RK1 w - - 4 7",
		"4k3/pp3ppp/8/3N4/2P5/8/PP3PPP/4K3 w - - 0 1",
		"r4rk1/ppp2ppp/8/6N1/4Q3/8/PPP2PPP/4RRK1 w - - 0 1",
	}
	for i = 1, #symfens do
		eval.clearpawntt()
		local p1 = mustfen(symfens[i])
		local p2 = mustfen(mirrorfen(symfens[i]))
		assert(evaluate(p1) == evaluate(p2), "m7 positional eval mirror mismatch idx " .. tostring(i))
	end
end

testpawnhash()
testttcluster()
testinsufficient()
testpositionaleval()

print("all milestone 7 tests passed")
