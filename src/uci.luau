--!native

local const = require("./const")
local board = require("./board")
local fen = require("./fen")
local movegen = require("./movegen")
local tt = require("./tt")
local skill = require("./skill")
local search = require("./search")

local movetouci = const.movetouci
local makemove = board.makemove
local unmakemove = board.unmakemove
local fromfen = fen.fromfen
local tofen = fen.tofen
local startfen = fen.startfen
local genlegal = movegen.genlegal

local matescore = search.matescore
local matethresh = search.matethresh

local ucibuf = table.create(256, 0)

local function splitwords(line)
	local out = {}
	for tok in string.gmatch(line, "%S+") do
		out[#out + 1] = tok
	end
	return out
end

local function finducimove(pos, ucistr)
	local want = string.lower(ucistr)
	local n = genlegal(pos, ucibuf)
	for i = 1, n do
		local mv = ucibuf[i]
		if movetouci(mv) == want then
			return mv
		end
	end
	return 0
end

local function perft(pos, depth)
	local moves = table.create(256, 0)
	local n = genlegal(pos, moves)
	if depth == 1 then
		return n
	end
	local total = 0
	for i = 1, n do
		makemove(pos, moves[i])
		total += perft(pos, depth - 1)
		unmakemove(pos, moves[i])
	end
	return total
end

local function formatscore(sc)
	if sc == 0 then
		return "cp 0"
	end
	local abssc = math.abs(sc)
	if abssc >= matethresh then
		local plies = matescore - abssc
		local moves = math.floor((plies + 1) / 2)
		if moves < 1 then
			moves = 1
		end
		if sc < 0 then
			return "mate " .. tostring(-moves)
		end
		return "mate " .. tostring(moves)
	end
	return "cp " .. tostring(sc)
end

local function formatpv(pv)
	local parts = table.create(#pv, "")
	for i = 1, #pv do
		parts[i] = movetouci(pv[i])
	end
	return table.concat(parts, " ")
end

local function newuci(outfn)
	local pos = fromfen(startfen)
	return {
		pos = pos,
		tt = tt.newtt(4),
		hashmb = 4,
		multipv = 1,
		skilllevel = 20,
		limitstrength = false,
		elo = 1320,
		usebook = true,
		emit = outfn or print,
	}
end

local function handlesetoption(state, words)
	local nameidx = nil
	local validx = nil
	for i = 2, #words do
		local low = string.lower(words[i])
		if low == "name" and not nameidx then
			nameidx = i + 1
		elseif low == "value" and nameidx and not validx then
			validx = i + 1
		end
	end
	if not nameidx then
		return
	end

	local nameend = if validx then validx - 2 else #words
	local nameparts = {}
	for i = nameidx, nameend do
		nameparts[#nameparts + 1] = words[i]
	end
	local optname = string.lower(table.concat(nameparts, " "))

	local optval = ""
	if validx and validx <= #words then
		local valparts = {}
		for i = validx, #words do
			valparts[#valparts + 1] = words[i]
		end
		optval = table.concat(valparts, " ")
	end

	if optname == "hash" then
		local mb = tonumber(optval)
		if mb then
			mb = math.floor(mb)
			if mb < 1 then
				mb = 1
			elseif mb > 256 then
				mb = 256
			end
			state.hashmb = mb
			state.tt = tt.newtt(mb)
		end
	elseif optname == "clear hash" then
		tt.clear(state.tt)
	elseif optname == "multipv" then
		local mpv = tonumber(optval)
		if mpv then
			mpv = math.floor(mpv)
			if mpv < 1 then
				mpv = 1
			elseif mpv > 64 then
				mpv = 64
			end
			state.multipv = mpv
		end
	elseif optname == "skill level" then
		local lvl = tonumber(optval)
		if lvl then
			lvl = math.floor(lvl)
			if lvl < 0 then
				lvl = 0
			elseif lvl > 20 then
				lvl = 20
			end
			state.skilllevel = lvl
		end
	elseif optname == "uci_limitstrength" then
		local low = string.lower(optval)
		state.limitstrength = low == "true" or low == "1"
	elseif optname == "uci_elo" then
		local e = tonumber(optval)
		if e then
			state.elo = skill.clampelo(math.floor(e))
		end
	elseif optname == "ownbook" then
		local low = string.lower(optval)
		state.usebook = low == "true" or low == "1"
	end
end

local function handleposition(state, words)
	if #words < 2 then
		return
	end

	local idx = 2
	local pos = nil
	if words[idx] == "startpos" then
		pos = fromfen(startfen)
		idx += 1
	elseif words[idx] == "fen" then
		idx += 1
		local fenparts = {}
		while idx <= #words and words[idx] ~= "moves" do
			fenparts[#fenparts + 1] = words[idx]
			idx += 1
		end
		local parsed = fromfen(table.concat(fenparts, " "))
		if parsed then
			pos = parsed
		end
	end

	if not pos then
		return
	end

	if idx <= #words and words[idx] == "moves" then
		idx += 1
		while idx <= #words do
			local mv = finducimove(pos, words[idx])
			if mv == 0 then
				break
			end
			makemove(pos, mv)
			idx += 1
		end
	end

	state.pos = pos
end

local function handlego(state, words)
	local opts = {
		tt = state.tt,
		multipv = state.multipv,
		skilllevel = state.skilllevel,
		limitstrength = state.limitstrength,
		elo = state.elo,
		usebook = state.usebook,
	}

	local perftdepth = nil
	local isinfinite = false
	local i = 2
	while i <= #words do
		local w = words[i]
		if w == "depth" and words[i + 1] then
			opts.maxdepth = tonumber(words[i + 1])
			i += 2
		elseif w == "movetime" and words[i + 1] then
			local ms = tonumber(words[i + 1])
			if ms then
				opts.maxtime = math.max(0.005, ms / 1000)
			end
			i += 2
		elseif w == "nodes" and words[i + 1] then
			opts.maxnodes = tonumber(words[i + 1])
			i += 2
		elseif w == "wtime" and words[i + 1] then
			local ms = tonumber(words[i + 1])
			if ms then
				opts.wtime = ms / 1000
			end
			i += 2
		elseif w == "btime" and words[i + 1] then
			local ms = tonumber(words[i + 1])
			if ms then
				opts.btime = ms / 1000
			end
			i += 2
		elseif w == "winc" and words[i + 1] then
			local ms = tonumber(words[i + 1])
			if ms then
				opts.winc = ms / 1000
			end
			i += 2
		elseif w == "binc" and words[i + 1] then
			local ms = tonumber(words[i + 1])
			if ms then
				opts.binc = ms / 1000
			end
			i += 2
		elseif w == "movestogo" and words[i + 1] then
			opts.movestogo = tonumber(words[i + 1])
			i += 2
		elseif w == "infinite" then
			isinfinite = true
			i += 1
		elseif w == "perft" and words[i + 1] then
			perftdepth = tonumber(words[i + 1])
			i += 2
		else
			i += 1
		end
	end

	local hasbudget = opts.maxtime ~= nil or opts.maxnodes ~= nil or opts.wtime ~= nil or opts.btime ~= nil
	if isinfinite and not hasbudget then
		opts.maxdepth = opts.maxdepth or 8
		opts.maxtime = 3.0
	elseif opts.maxdepth and opts.maxdepth > 8 and not hasbudget then
		opts.maxtime = 5.0
	end

	local emit = state.emit
	if perftdepth and perftdepth >= 1 then
		local moves = table.create(256, 0)
		local n = genlegal(state.pos, moves)
		local total = 0
		for j = 1, n do
			local mv = moves[j]
			local cnt
			if perftdepth == 1 then
				cnt = 1
			else
				makemove(state.pos, mv)
				cnt = perft(state.pos, perftdepth - 1)
				unmakemove(state.pos, mv)
			end
			total += cnt
			emit(movetouci(mv) .. ": " .. tostring(cnt))
		end
		emit("nodes searched: " .. tostring(total))
		return
	end

	local emitted = false
	opts.oninfo = function(depth, lines, scnodes, elapsed)
		emitted = true
		local ms = math.floor(elapsed * 1000)
		local nps = if elapsed > 0 then math.floor(scnodes / elapsed) else 0
		for idx = 1, #lines do
			local ln = lines[idx]
			emit(string.format(
				"info depth %d multipv %d score %s nodes %d nps %d time %d pv %s",
				depth, idx, formatscore(ln.score), scnodes, nps, ms, formatpv(ln.pv)
			))
		end
	end

	local res = search.search(state.pos, opts)
	if not emitted then
		local ms = math.floor(res.elapsed * 1000)
		local nps = if res.elapsed > 0 then math.floor(res.nodes / res.elapsed) else 0
		for idx = 1, #res.lines do
			local ln = res.lines[idx]
			emit(string.format(
				"info depth %d multipv %d score %s nodes %d nps %d time %d pv %s",
				ln.depth, idx, formatscore(ln.score), res.nodes, nps, ms, formatpv(ln.pv)
			))
		end
	end

	if res.bestmove == 0 then
		emit("bestmove 0000")
	else
		emit("bestmove " .. movetouci(res.bestmove))
	end
end

local function handleline(state, line)
	if type(line) ~= "string" then
		return true
	end
	local words = splitwords(line)
	if #words == 0 then
		return true
	end

	local cmd = words[1]
	local emit = state.emit

	if cmd == "uci" then
		emit("id name sorenfish")
		emit("id author jojois0")
		emit("option name Hash type spin default 4 min 1 max 256")
		emit("option name Clear Hash type button")
		emit("option name MultiPV type spin default 1 min 1 max 64")
		emit("option name Skill Level type spin default 20 min 0 max 20")
		emit("option name UCI_LimitStrength type check default false")
		emit("option name UCI_Elo type spin default 1320 min 1320 max 3190")
		emit("option name OwnBook type check default true")
		emit("uciok")
	elseif cmd == "isready" then
		emit("readyok")
	elseif cmd == "ucinewgame" then
		tt.clear(state.tt)
		state.pos = fromfen(startfen)
	elseif cmd == "setoption" then
		handlesetoption(state, words)
	elseif cmd == "position" then
		handleposition(state, words)
	elseif cmd == "go" then
		handlego(state, words)
	elseif cmd == "d" then
		emit("fen " .. tofen(state.pos))
	elseif cmd == "stop" then
		return true
	elseif cmd == "quit" then
		return false
	end

	return true
end

return {
	newuci = newuci,
	handleline = handleline,
}
