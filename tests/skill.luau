--!native

local sorenfish = require("../src")
local const = sorenfish.const
local board = sorenfish.board
local fen = sorenfish.fen
local movegen = sorenfish.movegen
local skill = sorenfish.skill
local search = sorenfish.search

local movetouci = const.movetouci
local makemove = board.makemove
local unmakemove = board.unmakemove
local fromfen = fen.fromfen
local tofen = fen.tofen
local genlegal = movegen.genlegal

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

local function testcurve()
	local anchors = {
		{ elo = 1320, expected = 0 },
		{ elo = 2197, expected = 5 },
		{ elo = 2786, expected = 10 },
		{ elo = 3057, expected = 15 },
		{ elo = 3176, expected = 18 },
	}

	for i = 1, #anchors do
		local a = anchors[i]
		local got = skill.elotolevel(a.elo)
		print(string.format("curve elo=%d -> level=%.3f (target=%d)", a.elo, got, a.expected))
		assert(math.abs(got - a.expected) < 0.05, "curve mismatch at elo " .. tostring(a.elo) .. ": got " .. tostring(got))
	end

	local lowvals = { -500, 0, 800, 1200, 1319, 1320 }
	for i = 1, #lowvals do
		local v = lowvals[i]
		assert(skill.clampelo(v) == 1320, "elo below 1320 must clamp to 1320")
		assert(skill.elotolevel(v) == 0, "clamped low elo must map to level 0")
	end

	assert(skill.clampelo(3500) == 3190, "elo above 3190 must clamp to 3190")
	local top = skill.elotolevel(3190)
	assert(skill.elotolevel(3500) == top, "clamped high elo must match 3190")
	assert(top > 18 and top < 19, "elo 3190 should map between 18 and 19")

	local prev = -1
	for elo = 1320, 3190, 50 do
		local cur = skill.elotolevel(elo)
		assert(cur >= prev, "elo curve must be monotonically non-decreasing at " .. tostring(elo))
		prev = cur
	end
end

local function testprecedence()
	local c1 = skill.configure({ limitstrength = true, elo = 1320, skilllevel = 20 })
	assert(c1.enabled and c1.level == 0 and c1.pickdepth == 1 and c1.elo == 1320, "limitstrength must override skilllevel 20")

	local c2 = skill.configure({ limitstrength = true, elo = 800, skilllevel = 19 })
	assert(c2.enabled and c2.level == 0 and c2.pickdepth == 1 and c2.elo == 1320, "limitstrength must clamp elo below 1320")

	local c3 = skill.configure({ limitstrength = true })
	assert(c3.enabled and c3.level == 0 and c3.elo == 1320, "limitstrength without elo should default to 1320")

	local c4 = skill.configure({ limitstrength = false, skilllevel = 5, elo = 1320 })
	assert(c4.enabled and c4.level == 5 and c4.pickdepth == 6, "disabled limitstrength must fall back to skilllevel")

	local c5 = skill.configure({ skilllevel = 20 })
	assert(not c5.enabled and c5.level == 20, "skilllevel 20 must be unlimited")

	local c6 = skill.configure({})
	assert(not c6.enabled and c6.level == 20, "default config must be unlimited")
end

local function testdepthcaps()
	local sp = mustfen(fen.startfen)
	local spfen = tofen(sp)

	search.cleartt()
	local r0 = search.search(sp, { skilllevel = 0, seed = 101 })
	assert(r0.depth == 1, "skilllevel 0 must pick at depth 1, got " .. tostring(r0.depth))
	assert(#r0.lines == 4, "skilllevel 0 must generate 4 multipv lines")
	assert(islegalmove(sp, r0.bestmove), "skilllevel 0 move must be legal")
	assert(tofen(sp) == spfen, "search must preserve position")

	search.cleartt()
	local r2 = search.search(sp, { skilllevel = 2, seed = 101 })
	assert(r2.depth == 3, "skilllevel 2 must pick at depth 3, got " .. tostring(r2.depth))
	assert(#r2.lines == 4, "skilllevel 2 must generate 4 multipv lines")
	assert(islegalmove(sp, r2.bestmove), "skilllevel 2 move must be legal")

	search.cleartt()
	local relo1 = search.search(sp, { limitstrength = true, elo = 1320, seed = 42 })
	search.cleartt()
	local relo2 = search.search(sp, { limitstrength = true, elo = 800, seed = 42 })
	assert(relo1.depth == 1 and relo2.depth == 1, "elo <= 1320 must pick at depth 1")
	assert(relo1.bestmove == relo2.bestmove, "elo 800 clamped to 1320 must match elo 1320 with same seed")

	search.cleartt()
	local runlim = search.search(sp, { skilllevel = 20, maxdepth = 4 })
	assert(runlim.depth == 4, "skilllevel 20 must reach requested maxdepth")
	assert(#runlim.lines == 1, "skilllevel 20 must keep default multipv = 1")
	assert(runlim.bestmove == runlim.lines[1].move, "skilllevel 20 must pick top move")
end

local function testpickdist()
	local lines = {
		{ move = 1, score = 100, pv = { 1 }, depth = 4 },
		{ move = 2, score = 60, pv = { 2 }, depth = 4 },
		{ move = 3, score = 20, pv = { 3 }, depth = 4 },
		{ move = 4, score = -40, pv = { 4 }, depth = 4 },
	}

	local elos = { 1320, 2197, 2786, 3057, 3176 }
	local losses = table.create(#elos, 0)
	local toprates = table.create(#elos, 0)
	local trials = 500

	for idx = 1, #elos do
		local elo = elos[idx]
		local sk = skill.configure({ limitstrength = true, elo = elo, seed = 777 + idx })
		local sumloss = 0
		local topcnt = 0
		local seen = {}
		local distinct = 0
		for t = 1, trials do
			local pick = skill.pickbest(sk, lines)
			sumloss += lines[1].score - pick.score
			if pick.move == 1 then
				topcnt += 1
			end
			if not seen[pick.move] then
				seen[pick.move] = true
				distinct += 1
			end
			if t == 1 then
				assert(pick ~= nil, "pickbest must return a candidate")
			end
		end
		losses[idx] = sumloss / trials
		toprates[idx] = topcnt / trials
		print(string.format("dist  elo=%d | avgloss=%.1f cp | top1=%.1f%% | distinct=%d", elo, losses[idx], toprates[idx] * 100, distinct))
		if elo == 1320 then
			assert(distinct >= 3, "low elo must explore multiple multipv candidates")
		end
	end

	for idx = 2, #elos do
		assert(losses[idx] < losses[idx - 1], "average cp loss must decrease as elo increases")
	end
	assert(toprates[#elos] > toprates[1], "higher elo must pick top move more often than 1320")
end

local function testelopresets()
	local mate2 = mustfen("5r1k/6pp/7N/8/8/1Q6/8/6K1 w - - 0 1")
	search.cleartt()
	local rlow = search.search(mate2, { limitstrength = true, elo = 1320, maxtime = 0.2, seed = 11 })
	assert(islegalmove(mate2, rlow.bestmove), "elo 1320 must play legal move on mate2")
	assert(movetouci(rlow.bestmove) ~= "b3g8", "elo 1320 at depth 1 should miss queen-sac mate-in-2")

	search.cleartt()
	local rmid = search.search(mate2, { limitstrength = true, elo = 2197, maxtime = 0.5, seed = 11 })
	assert(movetouci(rmid.bestmove) == "b3g8", "elo 2197 should find forced mate-in-2 b3g8, got " .. movetouci(rmid.bestmove))

	local suite = {
		"4k3/1q6/8/8/4N3/8/8/4K3 w - - 0 1",
		"3k2q1/8/8/8/8/8/8/R3K3 w - - 0 1",
		"r1bq1rk1/ppp2ppp/2np1n2/2b1p3/2B1P3/2NP1N2/PPP2PPP/R1BQ1RK1 w - - 4 7",
		"r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1",
	}

	local refscores = table.create(#suite, 0)
	local refmoves = table.create(#suite, 0)
	local evalcache = table.create(#suite)

	for p = 1, #suite do
		local pos = mustfen(suite[p])
		search.cleartt()
		local ref = search.search(pos, { maxdepth = 4, skilllevel = 20 })
		refscores[p] = ref.score
		refmoves[p] = ref.bestmove
		evalcache[p] = { [ref.bestmove] = ref.score }
	end

	local function scoremove(pidx, pos, mv)
		local cache = evalcache[pidx]
		local cached = cache[mv]
		if cached ~= nil then
			return cached
		end
		makemove(pos, mv)
		search.cleartt()
		local opp = search.search(pos, { maxdepth = 3, skilllevel = 20 })
		unmakemove(pos, mv)
		local sc = -opp.score
		cache[mv] = sc
		return sc
	end

	local presets = {
		{ name = "elo800", opts = { limitstrength = true, elo = 800, maxdepth = 4, maxtime = 0.4 } },
		{ name = "elo1320", opts = { limitstrength = true, elo = 1320, maxdepth = 4, maxtime = 0.4 } },
		{ name = "elo1500", opts = { limitstrength = true, elo = 1500, maxdepth = 4, maxtime = 0.4 } },
		{ name = "elo2197", opts = { limitstrength = true, elo = 2197, maxdepth = 4, maxtime = 0.4 } },
		{ name = "elo2786", opts = { limitstrength = true, elo = 2786, maxdepth = 4, maxtime = 0.4 } },
		{ name = "elo3057", opts = { limitstrength = true, elo = 3057, maxdepth = 4, maxtime = 0.4 } },
		{ name = "elo3176", opts = { limitstrength = true, elo = 3176, maxdepth = 4, maxtime = 0.4 } },
		{ name = "unlim20", opts = { skilllevel = 20, maxdepth = 4, maxtime = 0.4 } },
	}

	local seeds = { 10, 20, 30, 40, 50 }
	local presetloss = {}
	local presettop = {}

	for idx = 1, #presets do
		local pr = presets[idx]
		local totalcp = 0
		local totalhits = 0
		local totaldepth = 0
		local maxelapsed = 0
		local runs = 0

		for p = 1, #suite do
			local pos = mustfen(suite[p])
			local origfen = tofen(pos)
			for s = 1, #seeds do
				local runopts = table.clone(pr.opts)
				runopts.seed = seeds[s] + p * 100

				search.cleartt()
				local res = search.search(pos, runopts)
				assert(res.bestmove ~= 0 and islegalmove(pos, res.bestmove), pr.name .. " returned illegal move")
				assert(tofen(pos) == origfen, pr.name .. " mutated position")
				assert(res.elapsed < 0.75, pr.name .. " hung: " .. tostring(res.elapsed))

				local mvsc = scoremove(p, pos, res.bestmove)
				local loss = refscores[p] - mvsc
				if loss < 0 then
					loss = 0
				end
				totalcp += loss
				if res.bestmove == refmoves[p] then
					totalhits += 1
				end
				totaldepth += res.depth
				if res.elapsed > maxelapsed then
					maxelapsed = res.elapsed
				end
				runs += 1
			end
		end

		local avgloss = totalcp / runs
		local toprate = totalhits / runs
		local avgdepth = totaldepth / runs
		presetloss[pr.name] = avgloss
		presettop[pr.name] = toprate
		print(string.format(
			"preset %-8s | avgd=%.1f | avgloss=%5.1f cp | top1=%5.1f%% | maxt=%.3fs",
			pr.name, avgdepth, avgloss, toprate * 100, maxelapsed
		))
	end

	assert(math.abs(presetloss.elo800 - presetloss.elo1320) < 0.001, "elo 800 must match clamped elo 1320")
	assert(presetloss.elo1320 > presetloss.elo2197, "elo 1320 must play weaker than elo 2197")
	assert(presetloss.elo1320 > presetloss.elo3057, "elo 1320 must play weaker than elo 3057")
	assert(presetloss.elo1320 > presetloss.unlim20, "elo 1320 must play weaker than unlimited")
	assert(presettop.elo1320 < presettop.elo3057, "elo 1320 must match top move less often than elo 3057")
	assert(presettop.elo1320 < presettop.unlim20, "elo 1320 must match top move less often than unlimited")

	local kp = mustfen("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1")
	local kpfen = tofen(kp)
	local highelo = { 1320, 2197, 2786, 3057, 3190 }
	for i = 1, #highelo do
		search.cleartt()
		local r = search.search(kp, { limitstrength = true, elo = highelo[i], maxtime = 0.05, seed = 500 + i })
		assert(r.bestmove ~= 0 and islegalmove(kp, r.bestmove), "no-hang check illegal move at elo " .. tostring(highelo[i]))
		assert(tofen(kp) == kpfen, "no-hang check mutated position")
		assert(r.elapsed < 0.25, "high elo search hung at elo " .. tostring(highelo[i]) .. ": " .. tostring(r.elapsed))
	end
end

local function testminigame()
	local pos = mustfen(fen.startfen)
	local plies = 10
	local movesplayed = table.create(plies, "")
	for ply = 1, plies do
		local elo = if ply % 2 == 1 then 1320 else 2786
		local res = search.search(pos, { limitstrength = true, elo = elo, maxtime = 0.05, seed = 900 + ply })
		assert(res.bestmove ~= 0 and islegalmove(pos, res.bestmove), "minigame move must be legal at ply " .. tostring(ply))
		assert(res.elapsed < 0.25, "minigame hung at ply " .. tostring(ply))
		movesplayed[ply] = movetouci(res.bestmove)
		makemove(pos, res.bestmove)
	end
	print("minigame 1320 vs 2786: " .. table.concat(movesplayed, " "))
end

testcurve()
testprecedence()
testdepthcaps()
testpickdist()
testelopresets()
testminigame()

print("all milestone 4 skill tests passed")
