--!native

local band = bit32.band
local bor = bit32.bor
local lshift = bit32.lshift
local rshift = bit32.rshift
local readu8 = buffer.readu8
local writeu8 = buffer.writeu8
local readi16 = buffer.readi16
local writei16 = buffer.writei16
local readu32 = buffer.readu32
local writeu32 = buffer.writeu32

local boundnone = 0
local boundexact = 1
local boundlower = 2
local boundupper = 3
local matethresh = 29000

local function newtt(mb)
	local bytes = math.max(16384, math.floor((mb or 4) * 1024 * 1024))
	local clusters = 256
	while clusters * 128 <= bytes do
		clusters *= 2
	end
	local totalbytes = clusters * 64
	return {
		data = buffer.create(totalbytes),
		slots = clusters * 4,
		clusters = clusters,
		bytes = totalbytes,
		mask = clusters - 1,
		gen = 1,
	}
end

local function clear(tbl)
	buffer.fill(tbl.data, 0, 0, tbl.bytes)
	tbl.gen = 1
end

local function newage(tbl)
	local g = band(tbl.gen + 1, 63)
	if g == 0 then
		g = 1
	end
	tbl.gen = g
end

local function probe(tbl, hlo, hhi, ply)
	local base = lshift(band(hlo, tbl.mask), 6)
	local data = tbl.data
	for s = 0, 48, 16 do
		local off = base + s
		local meta = readu8(data, off + 15)
		local bound = band(meta, 3)
		if bound ~= 0 and readu32(data, off) == hhi and readu32(data, off + 4) == hlo then
			local mv = readu32(data, off + 8)
			local sc = readi16(data, off + 12)
			if sc >= matethresh then
				sc -= ply
			elseif sc <= -matethresh then
				sc += ply
			end
			local depth = readu8(data, off + 14)
			return true, mv, sc, depth, bound
		end
	end
	return false, 0, 0, 0, 0
end

local function store(tbl, hlo, hhi, mv, sc, depth, bound, ply)
	local base = lshift(band(hlo, tbl.mask), 6)
	local data = tbl.data
	local gen = tbl.gen

	local d = depth
	if d < 0 then
		d = 0
	elseif d > 255 then
		d = 255
	end

	local sameoff = -1
	local emptyoff = -1
	local victimoff = base
	local victimval = 1000000

	for s = 0, 48, 16 do
		local off = base + s
		local oldmeta = readu8(data, off + 15)
		local oldbound = band(oldmeta, 3)
		if oldbound == 0 then
			if emptyoff < 0 then
				emptyoff = off
			end
		elseif readu32(data, off) == hhi and readu32(data, off + 4) == hlo then
			sameoff = off
			break
		else
			local oldgen = rshift(oldmeta, 2)
			local olddepth = readu8(data, off + 14)
			local agediff = band(gen - oldgen, 63)
			local val = olddepth - agediff * 8
			if val < victimval then
				victimval = val
				victimoff = off
			end
		end
	end

	local targetoff
	local bestmv = mv

	if sameoff >= 0 then
		targetoff = sameoff
		local oldmeta = readu8(data, targetoff + 15)
		local oldgen = rshift(oldmeta, 2)
		local olddepth = readu8(data, targetoff + 14)
		if oldgen == gen and bound ~= boundexact and d < olddepth then
			if mv ~= 0 and readu32(data, targetoff + 8) == 0 then
				writeu32(data, targetoff + 8, mv)
			end
			return
		end
		if bestmv == 0 then
			bestmv = readu32(data, targetoff + 8)
		end
	elseif emptyoff >= 0 then
		targetoff = emptyoff
	else
		targetoff = victimoff
	end

	local stored = sc
	if stored >= matethresh then
		stored += ply
	elseif stored <= -matethresh then
		stored -= ply
	end
	if stored > 32000 then
		stored = 32000
	elseif stored < -32000 then
		stored = -32000
	end

	writeu32(data, targetoff, hhi)
	writeu32(data, targetoff + 4, hlo)
	writeu32(data, targetoff + 8, bestmv)
	writei16(data, targetoff + 12, stored)
	writeu8(data, targetoff + 14, d)
	writeu8(data, targetoff + 15, bor(bound, lshift(gen, 2)))
end

return {
	boundnone = boundnone,
	boundexact = boundexact,
	boundlower = boundlower,
	boundupper = boundupper,
	newtt = newtt,
	clear = clear,
	newage = newage,
	probe = probe,
	store = store,
}
