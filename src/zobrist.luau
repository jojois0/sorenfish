--!native

local band = bit32.band
local bxor = bit32.bxor
local lshift = bit32.lshift
local lrotate = bit32.lrotate

local s0 = 0x9e3779b9
local s1 = 0x243f6a88
local s2 = 0xb7e15162
local s3 = 0x85ebca6b

local function nextu32()
	local res = band(lrotate(band(s0 + s3, 0xffffffff), 7) + s0, 0xffffffff)
	local t = lshift(s1, 9)
	s2 = bxor(s2, s0)
	s3 = bxor(s3, s1)
	s1 = bxor(s1, s2)
	s0 = bxor(s0, s3)
	s2 = bxor(s2, t)
	s3 = lrotate(s3, 11)
	return res
end

local warm = 16
while warm > 0 do
	nextu32()
	warm -= 1
end

local piecelo = table.create(768, 0)
local piecehi = table.create(768, 0)
for i = 1, 768 do
	piecelo[i] = nextu32()
	piecehi[i] = nextu32()
end

local castlelo = table.create(16, 0)
local castlehi = table.create(16, 0)
for i = 1, 16 do
	castlelo[i] = nextu32()
	castlehi[i] = nextu32()
end

local eplo = table.create(8, 0)
local ephi = table.create(8, 0)
for i = 1, 8 do
	eplo[i] = nextu32()
	ephi[i] = nextu32()
end

local sidelo = nextu32()
local sidehi = nextu32()

return {
	piecelo = piecelo,
	piecehi = piecehi,
	castlelo = castlelo,
	castlehi = castlehi,
	eplo = eplo,
	ephi = ephi,
	sidelo = sidelo,
	sidehi = sidehi,
}
