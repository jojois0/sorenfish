--!native

local sorenfish = require("../src")
local const = sorenfish.const
local board = sorenfish.board
local fen = sorenfish.fen
local movegen = sorenfish.movegen

local movetouci = const.movetouci
local makemove = board.makemove
local unmakemove = board.unmakemove
local computehash = board.computehash
local incheck = board.incheck
local repcount = board.repcount
local isrepetition = board.isrepetition
local isdraw50 = board.isdraw50
local fromfen = fen.fromfen
local tofen = fen.tofen
local genlegal = movegen.genlegal
local ischeckmate = movegen.ischeckmate
local isstalemate = movegen.isstalemate
local gamestate = movegen.gamestate

local function mustfen(fenstr)
	local pos, err = fromfen(fenstr)
	assert(pos ~= nil, "expected valid fen: " .. fenstr .. " err=" .. tostring(err))
	return pos
end

local function finduci(pos, uci)
	local moves = table.create(256, 0)
	local n = genlegal(pos, moves)
	for i = 1, n do
		if movetouci(moves[i]) == uci then
			return moves[i]
		end
	end
	return nil
end

local function playuci(pos, uci)
	local mv = finduci(pos, uci)
	assert(mv ~= nil, "illegal or missing move: " .. uci .. " in " .. tofen(pos))
	makemove(pos, mv)
	return mv
end

local movebufs = {}
for d = 1, 16 do
	movebufs[d] = table.create(256, 0)
end

local function perft(pos, depth)
	if depth == 0 then
		return 1
	end
	local moves = movebufs[depth]
	local n = genlegal(pos, moves)
	if depth == 1 then
		return n
	end
	local nodes = 0
	for i = 1, n do
		local mv = moves[i]
		makemove(pos, mv)
		nodes += perft(pos, depth - 1)
		unmakemove(pos, mv)
	end
	return nodes
end

local function perftcheck(pos, depth)
	if depth == 0 then
		return 1
	end
	local beforefen = tofen(pos)
	local beforelo = pos.hashlo
	local beforehi = pos.hashhi
	local beforemg = pos.mg
	local beforeeg = pos.eg
	local beforephase = pos.phase
	local beforeplo = pos.pawnhashlo
	local beforephi = pos.pawnhashhi
	local moves = movebufs[depth]
	local n = genlegal(pos, moves)
	local nodes = 0
	for i = 1, n do
		local mv = moves[i]
		makemove(pos, mv)
		local elo, ehi = computehash(pos)
		assert(pos.hashlo == elo and pos.hashhi == ehi, "zobrist mismatch after " .. movetouci(mv))
		local ref = mustfen(tofen(pos))
		assert(pos.mg == ref.mg and pos.eg == ref.eg and pos.phase == ref.phase, "incremental eval mismatch after " .. movetouci(mv))
		assert(pos.pawnhashlo == ref.pawnhashlo and pos.pawnhashhi == ref.pawnhashhi, "pawn hash mismatch after " .. movetouci(mv))
		nodes += perftcheck(pos, depth - 1)
		unmakemove(pos, mv)
		assert(pos.hashlo == beforelo and pos.hashhi == beforehi, "hash restore mismatch after " .. movetouci(mv))
		assert(pos.mg == beforemg and pos.eg == beforeeg and pos.phase == beforephase, "eval restore mismatch after " .. movetouci(mv))
		assert(pos.pawnhashlo == beforeplo and pos.pawnhashhi == beforephi, "pawn hash restore mismatch after " .. movetouci(mv))
		assert(tofen(pos) == beforefen, "fen restore mismatch after " .. movetouci(mv))
	end
	return nodes
end

local function testfen()
	local validfens = {
		fen.startfen,
		"r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1",
		"8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1",
		"r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1",
		"rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8",
		"r4rk1/1pp1qppp/p1np1n2/2b1p1B1/2B1P1b1/P1NP1N2/1PP1QPPP/R4RK1 w - - 0 10",
		"rnbqkbnr/ppp1pppp/8/3pP3/8/8/PPPP1PPP/RNBQKBNR w KQkq d6 0 2",
		"rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq e3 0 1",
	}

	for i = 1, #validfens do
		local f = validfens[i]
		local pos = mustfen(f)
		assert(tofen(pos) == f, "fen roundtrip mismatch: " .. tofen(pos) .. " ~= " .. f)
	end

	local invalidfens = {
		"",
		"rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0",
		"rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1 ",
		"rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP w KQkq - 0 1",
		"rnbqkbnr/pppppppp/44/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1",
		"rnbqkbnr/ppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1",
		"rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/PNBQKBNR w KQkq - 0 1",
		"rnbq1bnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1",
		"rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBKKBNR w KQkq - 0 1",
		"rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR x KQkq - 0 1",
		"rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w QK - 0 1",
		"rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBN1 w KQkq - 0 1",
		"rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq e3 0 1",
		"rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq e6 0 1",
		"rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - -1 1",
		"rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 01 1",
		"rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 0",
		"4k3/8/8/8/8/8/4R3/4K3 w - - 0 1",
	}

	for i = 1, #invalidfens do
		local pos = fromfen(invalidfens[i])
		assert(pos == nil, "expected invalid fen rejected: " .. invalidfens[i])
	end
end

local function testrules()
	local cpos = mustfen("r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1")
	assert(finduci(cpos, "e1g1") ~= nil, "white kingside castle missing")
	assert(finduci(cpos, "e1c1") ~= nil, "white queenside castle missing")

	local cchk = mustfen("r3k2r/8/8/8/8/8/4r3/R3K2R w KQkq - 0 1")
	assert(finduci(cchk, "e1g1") == nil, "cannot castle out of check")
	assert(finduci(cchk, "e1c1") == nil, "cannot castle out of check qs")

	local cthru = mustfen("4k3/8/8/8/8/8/5r2/R3K2R w KQ - 0 1")
	assert(finduci(cthru, "e1g1") == nil, "cannot castle through check")
	assert(finduci(cthru, "e1c1") ~= nil, "queenside castle should be legal")

	local ccap = mustfen("r3k2r/1B6/8/8/8/8/8/4K3 w kq - 0 1")
	playuci(ccap, "b7a8")
	assert(ccap.castling == const.bkcastle, "capturing a8 rook must revoke bq castle")
	assert(finduci(ccap, "e8c8") == nil, "capturing a8 rook must prevent bq castle")
	assert(finduci(ccap, "e8g8") ~= nil, "bk castle should remain")

	local eppin = mustfen("8/8/8/K2pP2r/8/8/8/7k w - d6 0 1")
	assert(finduci(eppin, "e5d6") == nil, "horizontal ep pin must be illegal")

	local epchk = mustfen("8/8/8/3pP3/4K3/8/8/7k w - d6 0 1")
	assert(incheck(epchk), "expected check from d5 pawn")
	assert(finduci(epchk, "e5d6") ~= nil, "ep capture of checking pawn must be legal")

	local promo = mustfen("3r4/4P3/8/8/8/8/8/4K2k w - - 0 1")
	assert(finduci(promo, "e7e8q") ~= nil, "quiet promo q")
	assert(finduci(promo, "e7e8r") ~= nil, "quiet promo r")
	assert(finduci(promo, "e7e8b") ~= nil, "quiet promo b")
	assert(finduci(promo, "e7e8n") ~= nil, "quiet promo n")
	assert(finduci(promo, "e7d8q") ~= nil, "cap promo q")
	assert(finduci(promo, "e7d8n") ~= nil, "cap promo n")

	local matepos = mustfen(fen.startfen)
	playuci(matepos, "f2f3")
	playuci(matepos, "e7e5")
	playuci(matepos, "g2g4")
	playuci(matepos, "d8h4")
	assert(incheck(matepos), "fools mate must be in check")
	assert(ischeckmate(matepos), "fools mate must be checkmate")
	assert(not isstalemate(matepos), "fools mate is not stalemate")
	assert(gamestate(matepos) == "checkmate", "gamestate must be checkmate")

	local stalepos = mustfen("7k/5Q2/6K1/8/8/8/8/8 b - - 0 1")
	assert(not incheck(stalepos), "stalemate must not be in check")
	assert(isstalemate(stalepos), "must detect stalemate")
	assert(gamestate(stalepos) == "stalemate", "gamestate must be stalemate")

	local d50 = mustfen("4k3/8/8/8/8/8/8/4K2R w K - 99 50")
	assert(not isdraw50(d50), "99 halfmoves not draw50")
	assert(gamestate(d50) == "ongoing", "99 halfmoves ongoing")
	playuci(d50, "h1h2")
	assert(isdraw50(d50), "100 halfmoves is draw50")
	assert(gamestate(d50) == "draw50", "gamestate must be draw50")

	local mate50 = mustfen("7k/6Q1/6K1/8/8/8/8/8 b - - 100 80")
	assert(isdraw50(mate50), "halfmove 100")
	assert(gamestate(mate50) == "checkmate", "checkmate takes precedence over draw50")

	local rep = mustfen(fen.startfen)
	playuci(rep, "g1f3")
	playuci(rep, "g8f6")
	playuci(rep, "f3g1")
	playuci(rep, "f6g8")
	assert(repcount(rep) == 2, "expected 2-fold repetition")
	assert(not isrepetition(rep), "not yet 3-fold")
	playuci(rep, "g1f3")
	playuci(rep, "g8f6")
	playuci(rep, "f3g1")
	playuci(rep, "f6g8")
	assert(repcount(rep) == 3, "expected 3-fold repetition")
	assert(isrepetition(rep), "expected isrepetition true")
	assert(gamestate(rep) == "repetition", "gamestate must be repetition")
	playuci(rep, "e2e4")
	assert(repcount(rep) == 1, "pawn move resets repetition count")

	local eprep = mustfen(fen.startfen)
	playuci(eprep, "e2e4")
	playuci(eprep, "g8f6")
	playuci(eprep, "g1f3")
	playuci(eprep, "f6g8")
	playuci(eprep, "f3g1")
	assert(repcount(eprep) == 2, "phantom ep must match non-ep position")
end

local function runsuite(name, fenstr, depth, expected)
	local pos = mustfen(fenstr)
	local t0 = os.clock()
	local nodes = perft(pos, depth)
	local dt = os.clock() - t0
	local nps = if dt > 0 then math.floor(nodes / dt) else 0
	print(string.format("%s d%d: %d (expected %d) %.3fs %d nps", name, depth, nodes, expected, dt, nps))
	assert(nodes == expected, string.format("%s d%d failed: got %d expected %d", name, depth, nodes, expected))
end

testfen()
testrules()

assert(perftcheck(mustfen(fen.startfen), 3) == 8902, "startpos integrity d3 failed")
assert(perftcheck(mustfen("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1"), 2) == 2039, "kiwipete integrity d2 failed")
assert(perftcheck(mustfen("r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1"), 2) == 264, "promo integrity d2 failed")

runsuite("startpos", fen.startfen, 1, 20)
runsuite("startpos", fen.startfen, 2, 400)
runsuite("startpos", fen.startfen, 3, 8902)
runsuite("startpos", fen.startfen, 4, 197281)

local kiwipete = "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1"
runsuite("kiwipete", kiwipete, 1, 48)
runsuite("kiwipete", kiwipete, 2, 2039)
runsuite("kiwipete", kiwipete, 3, 97862)

runsuite("cpw3", "8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1", 4, 43238)
runsuite("cpw4", "r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1", 3, 9467)
runsuite("cpw5", "rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8", 3, 62379)
runsuite("cpw6", "r4rk1/1pp1qppp/p1np1n2/2b1p1B1/2B1P1b1/P1NP1N2/1PP1QPPP/R4RK1 w - - 0 10", 3, 89890)

print("all milestone 1 tests passed")
