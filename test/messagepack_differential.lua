--
-- Differential check of the payload codec: random MessagePack (well-formed,
-- damaged and plain noise) must come out of the native path exactly as it
-- comes out of the Lua one — same value, same next offset, or both raise.
--
local codec = require 'colyseus.messagepack.codec'
local msgpack = require 'colyseus.messagepack.MessagePack'

local char, floor = string.char, math.floor

local function new_random(seed)
  local state = seed
  -- Park-Miller: exact in doubles, so every runtime draws the same cases
  return function(n)
    state = state * 16807 % 2147483647
    return state % n
  end
end

local function be(n, bytes)
  local out = {}
  for i = bytes, 1, -1 do out[i] = char(n % 256); n = floor(n / 256) end
  return table.concat(out)
end

local function noise(random, n)
  local out = {}
  for i = 1, n do out[i] = char(random(256)) end
  return table.concat(out)
end

local LENGTHS = { 0, 1, 2, 4, 8, 12, 16, 31, 32, 255, 256 }
local EXT_TYPES = { 0, 0, 255, 255, 1, 5, 127, 128 } -- 255 is -1, the timestamp
local FIXEXT = { [1] = 0xD4, [2] = 0xD5, [4] = 0xD6, [8] = 0xD7, [16] = 0xD8 }

local function gen(random, depth, out)
  local kind = random(depth > 0 and 22 or 18)
  if kind == 0 then out[#out + 1] = char(0xC0)
  elseif kind == 1 then out[#out + 1] = char(0xC2 + random(2))
  elseif kind == 2 then out[#out + 1] = char(random(0x80))                      -- positive fixint
  elseif kind == 3 then out[#out + 1] = char(0xE0 + random(0x20))               -- negative fixint
  elseif kind == 4 then out[#out + 1] = char(0xCC) .. noise(random, 1)
  elseif kind == 5 then out[#out + 1] = char(0xCD) .. noise(random, 2)
  elseif kind == 6 then out[#out + 1] = char(0xCE) .. noise(random, 4)
  elseif kind == 7 then out[#out + 1] = char(0xCF) .. noise(random, 8)
  elseif kind == 8 then out[#out + 1] = char(0xD0) .. noise(random, 1)
  elseif kind == 9 then out[#out + 1] = char(0xD1) .. noise(random, 2)
  elseif kind == 10 then out[#out + 1] = char(0xD2) .. noise(random, 4)
  elseif kind == 11 then out[#out + 1] = char(0xD3) .. noise(random, 8)
  elseif kind == 12 then out[#out + 1] = char(0xCA) .. noise(random, 4)
  elseif kind == 13 then out[#out + 1] = char(0xCB) .. noise(random, 8)
  elseif kind == 14 or kind == 15 then                                          -- str
    local n = LENGTHS[random(#LENGTHS) + 1]
    local form = random(4)
    if form == 0 and n < 32 then out[#out + 1] = char(0xA0 + n)
    elseif form == 1 and n < 256 then out[#out + 1] = char(0xD9, n)
    elseif form == 2 then out[#out + 1] = char(0xDA) .. be(n, 2)
    else out[#out + 1] = char(0xDB) .. be(n, 4) end
    out[#out + 1] = noise(random, n)
  elseif kind == 16 then                                                        -- bin
    local n = LENGTHS[random(#LENGTHS) + 1]
    local form = random(3)
    if form == 0 and n < 256 then out[#out + 1] = char(0xC4, n)
    elseif form == 1 then out[#out + 1] = char(0xC5) .. be(n, 2)
    else out[#out + 1] = char(0xC6) .. be(n, 4) end
    out[#out + 1] = noise(random, n)
  elseif kind == 17 then                                                        -- ext
    local n = LENGTHS[random(#LENGTHS) + 1]
    local ext_type = EXT_TYPES[random(#EXT_TYPES) + 1]
    local form = random(4)
    if form == 0 and FIXEXT[n] then out[#out + 1] = char(FIXEXT[n], ext_type)
    elseif form == 1 and n < 256 then out[#out + 1] = char(0xC7, n, ext_type)
    elseif form == 2 then out[#out + 1] = char(0xC8) .. be(n, 2) .. char(ext_type)
    else out[#out + 1] = char(0xC9) .. be(n, 4) .. char(ext_type) end
    out[#out + 1] = noise(random, n)
  elseif kind == 18 or kind == 19 then                                          -- array
    local n = random(6)
    local form = random(8)
    if form == 0 then out[#out + 1] = char(0xDC) .. be(n, 2)
    elseif form == 1 then out[#out + 1] = char(0xDD) .. be(n, 4)
    else out[#out + 1] = char(0x90 + n) end
    for _ = 1, n do gen(random, depth - 1, out) end
  else                                                                          -- map
    local n = random(5)
    local form = random(8)
    if form == 0 then out[#out + 1] = char(0xDE) .. be(n, 2)
    elseif form == 1 then out[#out + 1] = char(0xDF) .. be(n, 4)
    else out[#out + 1] = char(0x80 + n) end
    for _ = 1, n do
      -- mostly string keys, a few of anything (nil, NaN, tables, ext)
      if random(4) == 0 then gen(random, depth - 1, out)
      else out[#out + 1] = char(0xA1, 97 + random(6)) end
      gen(random, depth - 1, out)
    end
  end
end

local function case(random)
  local kind = random(10)
  if kind == 0 then return noise(random, random(24)) end
  local out = {}
  if kind == 1 then
    -- deeper than the native decoder goes (64 containers)
    for _ = 1, 60 + random(12) do out[#out + 1] = char(0x91) end
    out[#out + 1] = char(1)
    return table.concat(out)
  end
  gen(random, random(5), out)
  local bytes = table.concat(out)
  if kind == 2 and #bytes > 0 then return bytes:sub(1, random(#bytes)) end      -- truncated
  if kind == 3 then return bytes .. noise(random, 1 + random(4)) end            -- trailing bytes
  if kind == 4 and #bytes > 0 then                                              -- one byte changed
    local at = random(#bytes) + 1
    return bytes:sub(1, at - 1) .. char(random(256)) .. bytes:sub(at + 1)
  end
  return bytes
end

-- Canonical text of a decoded value: equal values give equal text, whatever
-- the order of their keys (tables used as keys included).
local function canonical(v)
  local kind = type(v)
  if kind == 'number' then return string.format('%.17g', v) end
  if kind == 'string' then return string.format('%d:%s', #v, v) end
  if kind ~= 'table' then return tostring(v) end
  if v == msgpack.UNDEFINED then return 'undefined' end
  local entries = {}
  for k, value in pairs(v) do
    entries[#entries + 1] = type(k) .. ' ' .. canonical(k) .. '=' .. canonical(value)
  end
  table.sort(entries)
  return '{' .. table.concat(entries, ',') .. '}'
end

local function same(a, b)
  return canonical(a) == canonical(b)
end

local function hex(s)
  return (s:gsub('.', function(c) return string.format('%02x', c:byte()) end))
end

-- the extension types the codec handles natively
local ACCEPTED = { ext = { [0] = function() return true end, [-1] = function() return true end } }

local m = {}
m.same = same

--- Decodes `count` generated inputs on both paths.
---@return number checked how many inputs agreed before stopping
---@return string|nil mismatch the first input (hex) the two paths disagree on
---@return table stats how the inputs split: decoded natively, by fallback, or raised
function m.run(seed, count)
  local random = new_random(seed)
  local stats = { native = 0, fallback = 0, raised = 0 }
  local prefix = "\13\161m"
  for i = 1, count do
    local payload = case(random)
    -- half of them behind a frame header, like a ROOM_DATA message
    local bytes, offset = payload, 1
    if random(2) == 0 then bytes, offset = prefix .. payload, #prefix + 1 end

    codec.set_native(false)
    local lua_ok, lua_value, lua_next = pcall(codec.unpack, bytes, offset)
    codec.set_native(true)
    local ok, value, next_offset = pcall(codec.unpack, bytes, offset)

    local agree = lua_ok == ok
    if agree and ok then agree = lua_next == next_offset and same(lua_value, value) end
    if not agree then return i - 1, hex(payload), stats end

    if not ok then stats.raised = stats.raised + 1
    elseif pcall(rawget(_G, 'messagepack').decode, bytes:sub(offset), ACCEPTED) then stats.native = stats.native + 1
    else stats.fallback = stats.fallback + 1 end
  end
  return count, nil, stats
end

return m
