--!native

local band = bit32.band
local bxor = bit32.bxor
local lshift = bit32.lshift
local rshift = bit32.rshift
local lrotate = bit32.lrotate

local minelo = 1320
local maxelo = 3190
local minlevel = 0
local maxlevel = 20
local minmultipv = 4
local pawnval = 100

local function mixseed(x)
	x = band(x + 0x9e3779b9, 0xffffffff)
	x = bxor(x, rshift(x, 16))
	x = band(lrotate(x, 7) + bxor(x, 0x85ebca6b), 0xffffffff)
	x = bxor(x, rshift(x, 13))
	x = band(lrotate(x, 11) + bxor(x, 0xc2b2ae35), 0xffffffff)
	return bxor(x, rshift(x, 16))
end

local function nextu32(rng)
	local s0 = rng[1]
	local s1 = rng[2]
	local s2 = rng[3]
	local s3 = rng[4]
	local res = band(lrotate(band(s0 + s3, 0xffffffff), 7) + s0, 0xffffffff)
	local t = lshift(s1, 9)
	s2 = bxor(s2, s0)
	s3 = bxor(s3, s1)
	s1 = bxor(s1, s2)
	s0 = bxor(s0, s3)
	s2 = bxor(s2, t)
	s3 = lrotate(s3, 11)
	rng[1] = s0
	rng[2] = s1
	rng[3] = s2
	rng[4] = s3
	return res
end

local function newrng(seed)
	local base = band(math.floor(seed), 0xffffffff)
	local s0 = mixseed(base)
	local s1 = mixseed(bxor(s0, 0x243f6a88))
	local s2 = mixseed(bxor(s1, 0xb7e15162))
	local s3 = mixseed(bxor(s2, 0x85ebca6b))
	if s0 == 0 and s1 == 0 and s2 == 0 and s3 == 0 then
		s0 = 0x9e3779b9
	end
	local rng = { s0, s1, s2, s3 }
	local warm = 16
	while warm > 0 do
		nextu32(rng)
		warm -= 1
	end
	return rng
end

local defaultrng = newrng(bxor(os.time(), math.floor(os.clock() * 1000000)))

local function clampelo(elo)
	if elo ~= elo or elo < minelo then
		return minelo
	end
	if elo > maxelo then
		return maxelo
	end
	return elo
end

local function elotolevel(elo)
	local c = clampelo(elo)
	local e = (c - minelo) / (maxelo - minelo)
	local lvl = ((37.2473 * e - 40.8525) * e + 22.2943) * e - 0.311438
	if lvl < 0 then
		lvl = 0
	elseif lvl > 19 then
		lvl = 19
	end
	return lvl
end

local function configure(opts)
	local cfg = opts or {}
	local enabled = false
	local level = maxlevel
	local clampedelo = nil
	local pickdepth = 0

	if cfg.limitstrength then
		clampedelo = clampelo(if cfg.elo ~= nil then cfg.elo else minelo)
		level = elotolevel(clampedelo)
		enabled = true
		pickdepth = 1 + math.floor(level)
	elseif cfg.skilllevel ~= nil then
		level = cfg.skilllevel
		if level ~= level or level < minlevel then
			level = minlevel
		elseif level > maxlevel then
			level = maxlevel
		end
		if level < maxlevel then
			enabled = true
			pickdepth = 1 + math.floor(level)
		end
	end

	local rng = if cfg.seed ~= nil then newrng(cfg.seed) else defaultrng
	return {
		enabled = enabled,
		level = level,
		elo = clampedelo,
		pickdepth = pickdepth,
		rng = rng,
	}
end

local function pickbest(sk, lines)
	local count = #lines
	if count == 0 then
		return nil
	end
	if count == 1 then
		return lines[1]
	end

	local topscore = lines[1].score
	local delta = topscore - lines[count].score
	if delta < 0 then
		delta = 0
	elseif delta > pawnval then
		delta = pawnval
	end

	local weakness = 120 - 2 * sk.level
	local intweak = math.floor(weakness)
	if intweak < 1 then
		intweak = 1
	end

	local rng = sk.rng
	local bestadj = -math.huge
	local chosen = lines[1]

	for i = 1, count do
		local line = lines[i]
		local rnd = nextu32(rng) % intweak
		local push = math.floor((weakness * (topscore - line.score) + delta * rnd) / 128)
		local adj = line.score + push
		if adj > bestadj then
			bestadj = adj
			chosen = line
		end
	end

	return chosen
end

return {
	minelo = minelo,
	maxelo = maxelo,
	minlevel = minlevel,
	maxlevel = maxlevel,
	minmultipv = minmultipv,
	pawnval = pawnval,
	clampelo = clampelo,
	elotolevel = elotolevel,
	newrng = newrng,
	nextu32 = nextu32,
	configure = configure,
	pickbest = pickbest,
}
