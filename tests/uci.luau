--!native

local sorenfish = require("../src")
local fen = sorenfish.fen
local uci = sorenfish.uci

local function runcmds(cmds)
	local out = {}
	local state = uci.newuci(function(line)
		out[#out + 1] = line
	end)
	local alive = true
	for i = 1, #cmds do
		alive = uci.handleline(state, cmds[i])
		if not alive then
			break
		end
	end
	return out, alive, state
end

local function hasprefix(lines, prefix)
	for i = 1, #lines do
		if string.sub(lines[i], 1, #prefix) == prefix then
			return lines[i]
		end
	end
	return nil
end

local function lastprefix(lines, prefix)
	local found = nil
	for i = 1, #lines do
		if string.sub(lines[i], 1, #prefix) == prefix then
			found = lines[i]
		end
	end
	return found
end

local function hasexact(lines, target)
	for i = 1, #lines do
		if lines[i] == target then
			return true
		end
	end
	return false
end

local function testucihandshake()
	local out, alive = runcmds({ "uci", "isready", "quit" })
	assert(not alive, "quit must return false")
	assert(hasexact(out, "id name sorenfish"), "missing id name")
	assert(hasexact(out, "uciok"), "missing uciok")
	assert(hasexact(out, "readyok"), "missing readyok")
	assert(hasprefix(out, "option name Hash ") ~= nil, "missing Hash option")
	assert(hasprefix(out, "option name MultiPV ") ~= nil, "missing MultiPV option")
	assert(hasprefix(out, "option name Skill Level ") ~= nil, "missing Skill Level option")
	assert(hasprefix(out, "option name UCI_LimitStrength ") ~= nil, "missing UCI_LimitStrength option")
	assert(hasprefix(out, "option name UCI_Elo ") ~= nil, "missing UCI_Elo option")
	assert(hasprefix(out, "option name OwnBook ") ~= nil, "missing OwnBook option")
end

local function testucipositionandmates()
	local out1 = runcmds({ "position startpos moves e2e4 e7e5 g1f3", "d" })
	local fenline = hasprefix(out1, "fen ")
	assert(fenline == "fen rnbqkbnr/pppp1ppp/8/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq - 1 2", "unexpected fen: " .. tostring(fenline))

	local out2 = runcmds({
		"position fen 6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1",
		"go depth 3",
	})
	assert(hasexact(out2, "bestmove d1d8"), "uci mate-in-1 failed")
	local infoline1 = hasprefix(out2, "info ")
	assert(infoline1 ~= nil and string.find(infoline1, "score mate 1", 1, true) ~= nil, "expected score mate 1 in: " .. tostring(infoline1))

	local out3 = runcmds({
		"position fen 5r1k/6pp/7N/8/8/1Q6/8/6K1 w - - 0 1",
		"go depth 5",
	})
	assert(hasexact(out3, "bestmove b3g8"), "uci mate-in-2 failed")
	local infoline2 = lastprefix(out3, "info ")
	assert(infoline2 ~= nil and string.find(infoline2, "score mate 2", 1, true) ~= nil, "expected score mate 2 in: " .. tostring(infoline2))

	local out4 = runcmds({
		"position fen 7k/6Q1/6K1/8/8/8/8/8 b - - 0 1",
		"go depth 2",
	})
	assert(hasexact(out4, "bestmove 0000"), "mated uci position must emit bestmove 0000")
end

local function testucioptions()
	local out1, alive1, st1 = runcmds({
		"setoption name Hash value 2",
		"setoption name MultiPV value 3",
		"position startpos",
		"go depth 3",
	})
	assert(alive1 and st1.hashmb == 2 and st1.multipv == 3, "uci option parsing failed")
	assert(hasprefix(out1, "info depth 3 multipv 1 ") ~= nil, "missing multipv 1 info")
	assert(hasprefix(out1, "info depth 3 multipv 2 ") ~= nil, "missing multipv 2 info")
	assert(hasprefix(out1, "info depth 3 multipv 3 ") ~= nil, "missing multipv 3 info")
	assert(hasprefix(out1, "bestmove ") ~= nil, "missing bestmove")

	local out2, alive2, st2 = runcmds({
		"setoption name UCI_LimitStrength value true",
		"setoption name UCI_Elo value 800",
		"position startpos",
		"go movetime 100",
	})
	assert(alive2 and st2.limitstrength and st2.elo == 1320, "uci elo clamp failed")
	assert(hasprefix(out2, "bestmove ") ~= nil, "limited uci go failed")

	local out3 = runcmds({
		"setoption name OwnBook value true",
		"position startpos",
		"go depth 3",
	})
	local binfo = hasprefix(out3, "info ")
	assert(binfo ~= nil and string.find(binfo, "nodes 0", 1, true) ~= nil, "ownbook should return 0-node book move")
	assert(hasprefix(out3, "bestmove ") ~= nil, "ownbook missing bestmove")

	local out4 = runcmds({
		"position startpos",
		"go perft 2",
		"go wtime 2000 btime 2000 winc 50 binc 50 movestogo 20",
		"setoption name Clear Hash",
		"ucinewgame",
		"d",
	})
	assert(hasexact(out4, "nodes searched: 400"), "uci perft 2 failed")
	assert(hasprefix(out4, "bestmove ") ~= nil, "uci clocked go failed")
	assert(hasexact(out4, "fen " .. fen.startfen), "ucinewgame must reset position")
end

testucihandshake()
testucipositionandmates()
testucioptions()

print("all uci tests passed")
