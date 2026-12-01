local lua_mp = require('colyseus.messagepack.MessagePack')
require('colyseus.utils.utils') -- installs build_ext (undefined + timestamp)

---
--- MessagePack for message payloads. Decodes with the native `messagepack`
--- extension (https://github.com/defold/extension-messagepack) when the game
--- has it as a dependency, and with the bundled pure-Lua codec otherwise. Both
--- produce the same values: whatever the native one rejects is handed to the
--- Lua one.
---
--- Encoding stays in Lua: the extension writes integers past 32 bits as
--- int64/uint64, which the server's msgpackr reads as BigInt.
---
local m = {}

local function ext(data, ext_type) return lua_mp.build_ext(ext_type, data) end
local DECODE = { ext = { [0] = ext, [-1] = ext } }

local function underflow() error("missing bytes") end

local function lua_unpack(s, offset)
  local cursor = { s = s, i = offset, j = #s, underflow = underflow }
  local value = lua_mp.unpack_cursor(cursor)
  return value, cursor.i
end

local native_decode

--- Finds the extension, or returns nil when it is missing or too old to decode
--- the extension types the server sends.
local function detect()
  local native = rawget(_G, 'messagepack')
  if type(native) ~= 'table' or type(native.decode) ~= 'function' then return nil end
  -- fixext1 type 0: releases without the `ext` option raise here
  local ok, value = pcall(native.decode, '\212\0\0', DECODE)
  if not ok or value ~= lua_mp.UNDEFINED then return nil end
  return native
end

local detected = detect()

--- Whether payloads are decoded by the native extension.
m.native = false

--- Turns the native extension on or off; it is on by default when available.
---@param enabled boolean
---@return boolean native whether the native extension is now in use
function m.set_native(enabled)
  local native = enabled and detected or nil
  native_decode = native and native.decode
  m.native = native ~= nil
  return m.native
end

---@param value any
---@return string
function m.pack(value)
  return lua_mp.pack(value)
end

--- Decodes the value starting at `offset`.
---@param s string
---@param offset? number 1-based, defaults to 1
---@return any value
---@return number next_offset
function m.unpack(s, offset)
  offset = offset or 1
  if native_decode then
    -- one frame carries one message, so the payload runs to the end of `s`
    local ok, value = pcall(native_decode, offset == 1 and s or s:sub(offset), DECODE)
    if ok then return value, #s + 1 end
  end
  return lua_unpack(s, offset)
end

m.set_native(true)

return m
