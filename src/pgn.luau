--!native

local const = require("./const")
local board = require("./board")
local fen = require("./fen")
local movegen = require("./movegen")

local band = bit32.band
local rshift = bit32.rshift
local readu8 = buffer.readu8

local pawn = const.pawn
local knight = const.knight
local bishop = const.bishop
local rook = const.rook
local queen = const.queen
local king = const.king
local white = const.white
local black = const.black

local flagcastlek = const.flagcastlek
local flagcastleq = const.flagcastleq
local movefrom = const.movefrom
local moveto = const.moveto
local moveflag = const.moveflag
local sqtoname = const.sqtoname
local nametosq = const.nametosq

local makemove = board.makemove
local unmakemove = board.unmakemove
local incheck = board.incheck

local fromfen = fen.fromfen
local startfen = fen.startfen

local genlegal = movegen.genlegal
local haslegalmove = movegen.haslegalmove
local gamestate = movegen.gamestate

local ptletter = { "", "N", "B", "R", "Q", "K" }
local promoupper = { "N", "B", "R", "Q" }
local chartopt = {
	[78] = knight,
	[66] = bishop,
	[82] = rook,
	[81] = queen,
	[75] = king,
}
local chartopromo = {
	[78] = 0,
	[110] = 0,
	[66] = 1,
	[98] = 1,
	[82] = 2,
	[114] = 2,
	[81] = 3,
	[113] = 3,
}
local resulttokens = {
	["1-0"] = true,
	["0-1"] = true,
	["1/2-1/2"] = true,
	["*"] = true,
}

local sanbuf = table.create(256, 0)

local function movetosan(pos, mv)
	local brd = pos.board
	local from = movefrom(mv)
	local to = moveto(mv)
	local flag = moveflag(mv)
	local pt = band(readu8(brd, from), 7)
	local iscap = band(flag, 4) ~= 0
	local ispromo = band(flag, 8) ~= 0

	local s
	if flag == flagcastlek then
		s = "O-O"
	elseif flag == flagcastleq then
		s = "O-O-O"
	elseif pt == pawn then
		if iscap then
			s = string.char(97 + band(from, 7)) .. "x" .. sqtoname(to)
		else
			s = sqtoname(to)
		end
		if ispromo then
			s ..= "=" .. promoupper[band(flag, 3) + 1]
		end
	else
		local n = genlegal(pos, sanbuf)
		local fromfile = band(from, 7)
		local fromrank = rshift(from, 4)
		local need = false
		local samefile = false
		local samerank = false

		for i = 1, n do
			local omv = sanbuf[i]
			if omv ~= mv and moveto(omv) == to then
				local ofrom = movefrom(omv)
				if band(readu8(brd, ofrom), 7) == pt then
					need = true
					if band(ofrom, 7) == fromfile then
						samefile = true
					end
					if rshift(ofrom, 4) == fromrank then
						samerank = true
					end
				end
			end
		end

		s = ptletter[pt]
		if need then
			if not samefile then
				s ..= string.char(97 + fromfile)
			elseif not samerank then
				s ..= string.char(49 + fromrank)
			else
				s ..= sqtoname(from)
			end
		end
		if iscap then
			s ..= "x"
		end
		s ..= sqtoname(to)
	end

	makemove(pos, mv)
	if incheck(pos) then
		if haslegalmove(pos) then
			s ..= "+"
		else
			s ..= "#"
		end
	end
	unmakemove(pos, mv)

	return s
end

local function santomove(pos, sanstr)
	if type(sanstr) ~= "string" then
		return 0, "expected string"
	end

	local raw = string.gsub(sanstr, "^%s+", "")
	raw = string.gsub(raw, "%s+$", "")
	raw = string.gsub(raw, "[+#!?]+$", "")
	if #raw == 0 then
		return 0, "empty san move"
	end

	local n = genlegal(pos, sanbuf)

	if raw == "O-O" or raw == "0-0" then
		for i = 1, n do
			if moveflag(sanbuf[i]) == flagcastlek then
				return sanbuf[i], nil
			end
		end
		return 0, "illegal kingside castling"
	end

	if raw == "O-O-O" or raw == "0-0-0" then
		for i = 1, n do
			if moveflag(sanbuf[i]) == flagcastleq then
				return sanbuf[i], nil
			end
		end
		return 0, "illegal queenside castling"
	end

	local work = raw
	local wantpromo = -1
	local eqidx = string.find(work, "=", 1, true)
	if eqidx then
		if eqidx ~= #work - 1 then
			return 0, "invalid promotion in san: " .. sanstr
		end
		local pb = string.byte(work, #work)
		local pr = chartopromo[pb]
		if pr == nil then
			return 0, "invalid promotion piece in san: " .. sanstr
		end
		wantpromo = pr
		work = string.sub(work, 1, eqidx - 1)
	elseif #work >= 3 then
		local lastb = string.byte(work, #work)
		local pr = chartopromo[lastb]
		if pr ~= nil and (string.byte(work, #work - 1) == 49 or string.byte(work, #work - 1) == 56) then
			wantpromo = pr
			work = string.sub(work, 1, #work - 1)
		end
	end

	if #work < 2 then
		return 0, "invalid san move: " .. sanstr
	end

	local firstb = string.byte(work, 1)
	local wantpt = chartopt[firstb]
	local startidx = 1
	if wantpt then
		startidx = 2
	else
		wantpt = pawn
	end

	local body = string.sub(work, startidx)
	local wantcap = false
	local xidx = string.find(body, "x", 1, true)
	if xidx then
		wantcap = true
		body = string.sub(body, 1, xidx - 1) .. string.sub(body, xidx + 1)
	end

	if #body < 2 then
		return 0, "invalid destination in san: " .. sanstr
	end

	local deststr = string.sub(body, #body - 1)
	local destsq = nametosq(deststr)
	if destsq < 0 then
		return 0, "invalid square in san: " .. sanstr
	end

	local dis = string.sub(body, 1, #body - 2)
	local reqfile = -1
	local reqrank = -1
	if #dis == 1 then
		local b = string.byte(dis, 1)
		if b >= 97 and b <= 104 then
			reqfile = b - 97
		elseif b >= 49 and b <= 56 then
			reqrank = b - 49
		else
			return 0, "invalid disambiguation in san: " .. sanstr
		end
	elseif #dis == 2 then
		local f = string.byte(dis, 1) - 97
		local r = string.byte(dis, 2) - 49
		if f < 0 or f > 7 or r < 0 or r > 7 then
			return 0, "invalid disambiguation in san: " .. sanstr
		end
		reqfile = f
		reqrank = r
	elseif #dis > 2 then
		return 0, "invalid san move: " .. sanstr
	end

	local brd = pos.board
	local found = 0
	local matches = 0

	for i = 1, n do
		local mv = sanbuf[i]
		if moveto(mv) == destsq then
			local from = movefrom(mv)
			local flag = moveflag(mv)
			local pt = band(readu8(brd, from), 7)
			if pt == wantpt then
				local fileok = reqfile < 0 or band(from, 7) == reqfile
				local rankok = reqrank < 0 or rshift(from, 4) == reqrank
				local ispromo = band(flag, 8) ~= 0
				local promook = if wantpromo >= 0 then (ispromo and band(flag, 3) == wantpromo) else not ispromo
				local capok = not wantcap or band(flag, 4) ~= 0
				if fileok and rankok and promook and capok then
					found = mv
					matches += 1
				end
			end
		end
	end

	if matches == 1 then
		return found, nil
	elseif matches == 0 then
		return 0, "illegal san move: " .. sanstr
	end
	return 0, "ambiguous san move: " .. sanstr
end

local function tokenizepgn(src)
	local headers = {}
	local tokens = {}
	local len = #src
	local i = 1
	local vardepth = 0

	while i <= len do
		local b = string.byte(src, i)
		if b == 123 then
			i += 1
			while i <= len and string.byte(src, i) ~= 125 do
				i += 1
			end
			i += 1
		elseif b == 59 then
			i += 1
			while i <= len and string.byte(src, i) ~= 10 do
				i += 1
			end
		elseif b == 40 then
			vardepth += 1
			i += 1
		elseif b == 41 then
			if vardepth > 0 then
				vardepth -= 1
			end
			i += 1
		elseif vardepth > 0 or b == 32 or b == 9 or b == 10 or b == 13 then
			i += 1
		elseif b == 91 then
			local close = string.find(src, "]", i + 1, true)
			if not close then
				return nil, nil, "unclosed pgn header"
			end
			local inner = string.sub(src, i + 1, close - 1)
			local tag, val = string.match(inner, '^%s*([%w_]+)%s+"(.*)"%s*$')
			if tag and val then
				val = string.gsub(val, '\\"', '"')
				val = string.gsub(val, "\\\\", "\\")
				headers[tag] = val
			end
			i = close + 1
		else
			local start = i
			while i <= len do
				local cb = string.byte(src, i)
				if cb == 32 or cb == 9 or cb == 10 or cb == 13 or cb == 123 or cb == 59 or cb == 40 or cb == 41 or cb == 91 then
					break
				end
				i += 1
			end
			local tok = string.sub(src, start, i - 1)
			if #tok > 0 then
				tokens[#tokens + 1] = tok
			end
		end
	end

	return headers, tokens, nil
end

local function frompgn(pgnstr)
	if type(pgnstr) ~= "string" then
		return nil, "expected string"
	end

	local headers, tokens, terr = tokenizepgn(pgnstr)
	if terr then
		return nil, terr
	end

	local sfen = headers["FEN"] or startfen
	local pos, ferr = fromfen(sfen)
	if not pos then
		return nil, ferr
	end

	local moves = {}
	local result = nil

	for idx = 1, #tokens do
		local tok = tokens[idx]
		if resulttokens[tok] then
			result = tok
			break
		elseif string.byte(tok, 1) == 36 then
			continue
		else
			local clean = string.gsub(tok, "^%d+%.+", "")
			if #clean == 0 then
				continue
			end
			local mv, merr = santomove(pos, clean)
			if mv == 0 then
				return nil, merr
			end
			makemove(pos, mv)
			moves[#moves + 1] = mv
		end
	end

	if not result then
		result = headers["Result"] or "*"
	end

	return {
		headers = headers,
		startfen = sfen,
		moves = moves,
		pos = pos,
		result = result,
	}, nil
end

local function escapeheader(val)
	local s = string.gsub(tostring(val), "\\", "\\\\")
	return string.gsub(s, '"', '\\"')
end

local function topgn(moves, opts)
	local cfg = opts or {}
	local sfen = cfg.startfen or startfen
	local pos, err = fromfen(sfen)
	if not pos then
		return nil, err
	end

	local parts = {}
	local firstblack = pos.side == black
	for i = 1, #moves do
		local mv = moves[i]
		local san = movetosan(pos, mv)
		if pos.side == white then
			parts[#parts + 1] = tostring(pos.fullmove) .. ". " .. san
		elseif i == 1 and firstblack then
			parts[#parts + 1] = tostring(pos.fullmove) .. "... " .. san
		else
			parts[#parts + 1] = san
		end
		makemove(pos, mv)
	end

	local res = cfg.result
	if not res then
		local st = gamestate(pos)
		if st == "checkmate" then
			res = if pos.side == black then "1-0" else "0-1"
		elseif st == "stalemate" or st == "draw50" or st == "repetition" then
			res = "1/2-1/2"
		else
			res = "*"
		end
	end

	local lines = {
		'[Event "' .. escapeheader(cfg.event or "?") .. '"]',
		'[Site "' .. escapeheader(cfg.site or "?") .. '"]',
		'[Date "' .. escapeheader(cfg.date or "????.??.??") .. '"]',
		'[Round "' .. escapeheader(cfg.round or "?") .. '"]',
		'[White "' .. escapeheader(cfg.white or "?") .. '"]',
		'[Black "' .. escapeheader(cfg.black or "?") .. '"]',
		'[Result "' .. escapeheader(res) .. '"]',
	}
	if sfen ~= startfen then
		lines[#lines + 1] = '[SetUp "1"]'
		lines[#lines + 1] = '[FEN "' .. escapeheader(sfen) .. '"]'
	end
	if cfg.headers then
		for k, v in pairs(cfg.headers) do
			lines[#lines + 1] = "[" .. tostring(k) .. ' "' .. escapeheader(v) .. '"]'
		end
	end

	lines[#lines + 1] = ""
	if #parts > 0 then
		lines[#lines + 1] = table.concat(parts, " ") .. " " .. res
	else
		lines[#lines + 1] = res
	end

	return table.concat(lines, "\n"), nil
end

return {
	movetosan = movetosan,
	santomove = santomove,
	frompgn = frompgn,
	topgn = topgn,
}
