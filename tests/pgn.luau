--!native

local sorenfish = require("../src")
local const = sorenfish.const
local board = sorenfish.board
local fen = sorenfish.fen
local movegen = sorenfish.movegen
local pgn = sorenfish.pgn

local movetouci = const.movetouci
local makemove = board.makemove
local fromfen = fen.fromfen
local tofen = fen.tofen
local gamestate = movegen.gamestate
local movetosan = pgn.movetosan
local santomove = pgn.santomove
local frompgn = pgn.frompgn
local topgn = pgn.topgn

local function mustfen(fenstr)
	local pos, err = fromfen(fenstr)
	assert(pos ~= nil, "invalid fen: " .. fenstr .. " err=" .. tostring(err))
	return pos
end

local function testsan()
	local sp = mustfen(fen.startfen)
	local spfen = tofen(sp)
	local mv1, err1 = santomove(sp, "e4")
	assert(mv1 ~= 0 and not err1 and movetouci(mv1) == "e2e4", "e4 parse failed")
	assert(movetosan(sp, mv1) == "e4", "e4 format failed")
	assert(tofen(sp) == spfen, "movetosan must preserve position")

	local nf3 = santomove(sp, "Nf3")
	assert(movetouci(nf3) == "g1f3" and movetosan(sp, nf3) == "Nf3", "Nf3 roundtrip failed")

	local eppos = mustfen("rnbqkbnr/ppp1pppp/8/3pP3/8/8/PPPP1PPP/RNBQKBNR w KQkq d6 0 2")
	local epmv = santomove(eppos, "exd6")
	assert(movetouci(epmv) == "e5d6" and movetosan(eppos, epmv) == "exd6", "ep san failed")

	local cpos = mustfen("r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1")
	local oo = santomove(cpos, "O-O")
	local ooo = santomove(cpos, "0-0-0")
	assert(movetouci(oo) == "e1g1" and movetosan(cpos, oo) == "O-O", "kingside castle san failed")
	assert(movetouci(ooo) == "e1c1" and movetosan(cpos, ooo) == "O-O-O", "queenside castle san failed")

	local fdis = mustfen("4k3/8/8/8/8/5N2/8/1N2K3 w - - 0 1")
	local nbd2 = santomove(fdis, "Nbd2")
	local nfd2 = santomove(fdis, "Nfd2")
	assert(movetouci(nbd2) == "b1d2" and movetosan(fdis, nbd2) == "Nbd2", "file disambiguation failed: " .. movetosan(fdis, nbd2))
	assert(movetouci(nfd2) == "f3d2" and movetosan(fdis, nfd2) == "Nfd2", "file disambiguation 2 failed")
	local ambig, aerr = santomove(fdis, "Nd2")
	assert(ambig == 0 and aerr ~= nil, "ambiguous san Nd2 must be rejected")

	local rdis = mustfen("4k3/7R/8/8/8/8/8/4K2R w - - 0 1")
	local r1h4 = santomove(rdis, "R1h4")
	local r7h4 = santomove(rdis, "R7h4")
	assert(movetouci(r1h4) == "h1h4" and movetosan(rdis, r1h4) == "R1h4", "rank disambiguation failed: " .. movetosan(rdis, r1h4))
	assert(movetouci(r7h4) == "h7h4" and movetosan(rdis, r7h4) == "R7h4", "rank disambiguation 2 failed")

	local full = mustfen("6k1/8/8/8/Q7/8/8/Q2Q2K1 w - - 0 1")
	local qa1d4 = santomove(full, "Qa1d4")
	assert(movetouci(qa1d4) == "a1d4" and movetosan(full, qa1d4) == "Qa1d4", "full square disambiguation failed: " .. movetosan(full, qa1d4))

	local pinned = mustfen("4k3/8/8/8/8/5N2/8/rN2K3 w - - 0 1")
	local onlyn = santomove(pinned, "Nd2")
	assert(movetouci(onlyn) == "f3d2" and movetosan(pinned, onlyn) == "Nd2", "pinned knight must not trigger disambiguation")

	local promomate = mustfen("6k1/3P1ppp/8/8/8/8/8/6K1 w - - 0 1")
	local pmv = santomove(promomate, "d8=Q#")
	assert(movetouci(pmv) == "d7d8q" and movetosan(promomate, pmv) == "d8=Q#", "promo mate san failed: " .. movetosan(promomate, pmv))

	local badmv, baderr = santomove(sp, "Ke2")
	assert(badmv == 0 and baderr ~= nil, "illegal san Ke2 must fail")
end

local function testpgn()
	local scholars = '1. e4 e5 2. Qh5 Nc6 3. Bc4 Nf6 4. Qxf7# 1-0'
	local g1, err1 = frompgn(scholars)
	assert(g1 ~= nil and not err1, "scholars pgn parse failed: " .. tostring(err1))
	assert(#g1.moves == 7 and g1.result == "1-0", "scholars move count/result mismatch")
	assert(gamestate(g1.pos) == "checkmate", "scholars must end in checkmate")

	local exported, eerr = topgn(g1.moves, { event = "test", white = "alice", black = "bob" })
	assert(exported ~= nil and not eerr, "topgn failed")
	local g1rt, rterr = frompgn(exported)
	assert(g1rt ~= nil and not rterr, "roundtrip pgn parse failed: " .. tostring(rterr))
	assert(tofen(g1rt.pos) == tofen(g1.pos), "roundtrip pgn fen mismatch")
	assert(#g1rt.moves == #g1.moves and g1rt.result == "1-0", "roundtrip pgn metadata mismatch")

	local opera = [[
[Event "Paris"]
[White "Morphy, Paul"]
[Black "Duke Karl / Count Isouard"]
[Result "1-0"]

1. e4 e5 2. Nf3 d6 3. d4 Bg4 {pin} 4. dxe5 Bxf3 5. Qxf3 dxe5 6. Bc4 Nf6
(6... Qd7 7. Qb3 (7. O-O))
7. Qb3 Qe7 8. Nc3 c6 9. Bg5 b5 ; flank push
10. Nxb5! cxb5 11. Bxb5+ Nbd7 12. O-O-O Rd8 13. Rxd7 Rxd7 14. Rd1 Qe6
15. Bxd7+ Nxd7 16. Qb8+ $1 Nxb8 17. Rd8# 1-0
]]
	local g2, err2 = frompgn(opera)
	assert(g2 ~= nil and not err2, "opera pgn failed: " .. tostring(err2))
	assert(g2.headers["White"] == "Morphy, Paul", "header parse failed")
	assert(#g2.moves == 33 and gamestate(g2.pos) == "checkmate" and g2.result == "1-0", "opera mate verification failed")

	local midfen = "6k1/5ppp/8/8/8/8/3r1PPP/6K1 b - - 0 1"
	local pmid = mustfen(midfen)
	local bmv = santomove(pmid, "Rd1#")
	local midpgn = topgn({ bmv }, { startfen = midfen })
	assert(string.find(midpgn, "1... Rd1#", 1, true) ~= nil, "black-to-move pgn numbering failed: " .. midpgn)
	local g3, err3 = frompgn(midpgn)
	assert(g3 ~= nil and not err3 and gamestate(g3.pos) == "checkmate" and g3.result == "0-1", "custom fen pgn roundtrip failed")

	local badgame, berr = frompgn("1. e4 e5 2. Ke8")
	assert(badgame == nil and berr ~= nil, "invalid pgn move must fail cleanly")

	local checkpos = mustfen(fen.startfen)
	for i = 1, #g2.moves do
		makemove(checkpos, g2.moves[i])
	end
	assert(tofen(checkpos) == tofen(g2.pos), "replaying parsed moves must match final position")
end

testsan()
testpgn()

print("all pgn and san tests passed")
