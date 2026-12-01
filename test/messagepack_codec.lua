--
-- Message payload codec: the native `messagepack` extension (when the project
-- has it) must decode exactly what the bundled Lua codec does.
--
local codec = require 'colyseus.messagepack.codec'
local msgpack = require 'colyseus.messagepack.MessagePack'
local differential = require 'test.messagepack_differential'
local server_payloads = require 'test.data.msgpackr_payloads'

require 'colyseus.room'

local function unhex(h)
  return (h:gsub('..', function(c) return string.char(tonumber(c, 16)) end))
end

-- payloads as the server's msgpackr writes them (useRecords: false)
local UNDEFINED_FIELD = unhex("de0002a16101a162d40000") -- { a: 1, b: undefined }
local DATE = unhex("d7ff1d5353006738e700")               -- new Date(1731782400123)

local HAS_NATIVE = codec.set_native(true)
local PATHS = { "lua" }
if HAS_NATIVE then PATHS[#PATHS + 1] = "native" end

-- decodes on both paths; returns whether they agree
local function agree(bytes)
  codec.set_native(false)
  local lua_ok, lua_value, lua_next = pcall(codec.unpack, bytes)
  codec.set_native(true)
  local ok, value, next_offset = pcall(codec.unpack, bytes)
  if lua_ok ~= ok then return false end
  return not ok or (lua_next == next_offset and differential.same(lua_value, value))
end

-- loads a fresh copy of the codec while `global` stands in for the extension
local function load_codec_with(global)
  local loaded, installed = package.loaded['colyseus.messagepack.codec'], rawget(_G, 'messagepack')
  package.loaded['colyseus.messagepack.codec'] = nil
  rawset(_G, 'messagepack', global)
  local ok, fresh = pcall(require, 'colyseus.messagepack.codec')
  rawset(_G, 'messagepack', installed)
  package.loaded['colyseus.messagepack.codec'] = loaded
  assert(ok, fresh)
  return fresh
end

return function()
  describe("MessagePack codec", function()
    after(function() codec.set_native(true) end)

    it("decodes natively when the extension is installed", function()
      assert_equal(rawget(_G, 'messagepack') ~= nil, codec.set_native(true))
      assert_equal(false, codec.set_native(false))
    end)

    it("ignores a `messagepack` global it can't use", function()
      local impostors = {
        false,
        "messagepack",
        {},
        { decode = "not a function" },
        -- the extension before it had the `ext` option
        { decode = function() error("extension types are not supported") end },
        -- some other library under the same name
        { decode = function() return { type = 0, data = "\0" } end },
        { decode = function() return nil end },
      }
      for _, impostor in ipairs(impostors) do
        local fresh = load_codec_with(impostor)
        assert_equal(false, fresh.native)
        assert_equal(false, fresh.set_native(true))
        assert_equal(msgpack.UNDEFINED, fresh.unpack(UNDEFINED_FIELD).b)
      end
    end)

    for _, path in ipairs(PATHS) do
      describe(path, function()
        before(function() codec.set_native(path == "native") end)

        -- a room recording what its handlers for `types` receive
        local function make_room(...)
          local room = Room.new("codec")
          local received = {}
          for _, message_type in ipairs({ ... }) do
            room:on_message(message_type, function(message)
              received[#received + 1] = { type = message_type, message = message }
            end)
          end
          return room, received
        end

        it("decodes from an offset and returns the next one", function()
          local frame = "\13\164move" .. unhex("82a178cb4025000000000000a17914")
          local value, next_offset = codec.unpack(frame, 7)
          assert_equal(10.5, value.x)
          assert_equal(20, value.y)
          assert_equal(#frame + 1, next_offset)
        end)

        it("decodes undefined", function()
          local value = codec.unpack(UNDEFINED_FIELD)
          assert_equal(1, value.a)
          assert_equal(msgpack.UNDEFINED, value.b)
        end)

        it("decodes a Date", function()
          local value = codec.unpack(DATE)
          assert_equal(1731782400, value.seconds)
          assert_equal(123000000, value.nanoseconds)
        end)

        it("drops nulls and extension types it doesn't know", function()
          local value, next_offset = codec.unpack(unhex("9301c0d40500")) -- [1, null, ext(5)]
          assert_equal(1, value[1])
          assert_equal(nil, value[2])
          assert_equal(nil, value[3])
          assert_equal(7, next_offset)
        end)

        it("rounds 64-bit integers once", function()
          assert_equal(3063231530869673472, (codec.unpack(unhex("cf2a82c8d8fe434d98"))))
          assert_equal(-3063231530869673472, (codec.unpack(unhex("d3d57d372701bcb268"))))
          assert_equal(-1, (codec.unpack(unhex("d3ffffffffffffffff"))))
          assert_equal(-4294967297, (codec.unpack(unhex("d3fffffffeffffffff"))))
        end)

        it("stops after one value", function()
          local value, next_offset = codec.unpack("\1\2")
          assert_equal(1, value)
          assert_equal(2, next_offset)
        end)

        it("raises on a truncated payload", function()
          assert_error(function() codec.unpack(unhex("9201")) end)
        end)

        it("delivers ROOM_DATA by string and by number type", function()
          local room, received = make_room("move", 5)
          room:_on_batch_message("\13\164move" .. UNDEFINED_FIELD)
          room:_on_batch_message("\13\5" .. DATE)
          assert_equal(2, #received)
          assert_equal("move", received[1].type)
          assert_equal(msgpack.UNDEFINED, received[1].message.b)
          assert_equal(5, received[2].type)
          assert_equal(1731782400, received[2].message.seconds)
        end)

        it("delivers ROOM_DATA without a payload", function()
          local room, received = make_room("ping")
          room:_on_batch_message("\13\164ping")
          assert_equal(1, #received)
          assert_equal("ping", received[1].type)
          assert_equal(nil, received[1].message)
        end)

        it("delivers a falsy or zero payload as itself", function()
          local room, received = make_room("a")
          room:_on_batch_message("\13\161a\194") -- false
          room:_on_batch_message("\13\161a\0")   -- 0
          room:_on_batch_message("\13\161a\160") -- ""
          room:_on_batch_message("\13\161a\192") -- null
          assert_equal(4, #received)
          assert_equal(false, received[1].message)
          assert_equal(0, received[2].message)
          assert_equal("", received[3].message)
          assert_equal(nil, received[4].message)
        end)

        it("delivers a TIMED ROOM_DATA after its time prefix", function()
          local room, received = make_room("move")
          -- 141 = ROOM_DATA | TIMED, then [uint32 sNow][uint32 inputSeq]
          room:_on_batch_message(string.char(141, 64, 226, 1, 0, 7, 0, 0, 0) .. "\164move" .. UNDEFINED_FIELD)
          assert_equal(1, #received)
          assert_equal(1, received[1].message.a)
        end)

        it("delivers every message of a frame that carries several", function()
          local room, received = make_room("a", "b", "c")
          room:_on_batch_message("\13\161a" .. UNDEFINED_FIELD .. "\13\161b" .. DATE .. "\13\161c\7")
          assert_equal(3, #received)
          assert_equal("a", received[1].type)
          assert_equal(msgpack.UNDEFINED, received[1].message.b)
          assert_equal("b", received[2].type)
          assert_equal(123000000, received[2].message.nanoseconds)
          assert_equal("c", received[3].type)
          assert_equal(7, received[3].message)
        end)

        it("resolves a request with the decoded response", function()
          local room = Room.new("codec")
          room.connection = { state = "OPEN", send = function() end }
          local responses = {}
          room:request("a", nil, function(response, err) responses[#responses + 1] = { response, err } end)
          room:request("b", nil, function(response, err) responses[#responses + 1] = { response, err } end)
          room:request("c", nil, function(response, err) responses[#responses + 1] = { response, err } end)
          room:_on_batch_message("\22\0\0" .. UNDEFINED_FIELD) -- OK
          room:_on_batch_message("\22\1\0")                    -- OK, no payload
          room:_on_batch_message("\22\2\1\164nope")            -- REJECTED
          assert_equal(3, #responses)
          assert_equal(msgpack.UNDEFINED, responses[1][1].b)
          assert_equal(nil, responses[2][1])
          assert_equal("nope", responses[3][2])
        end)
      end)
    end

    if HAS_NATIVE then
      describe("native against lua", function()
        it("agrees on everything the server's encoder writes", function()
          assert_true(#server_payloads > 70)
          for _, payload in ipairs(server_payloads) do
            assert_true(agree(unhex(payload[2])), payload[1])
          end
        end)

        it("agrees past the 16-bit length formats", function()
          assert_true(agree("\219\0\1\17\112" .. string.rep("d", 70000)))  -- str 32
          assert_true(agree("\198\0\1\17\112" .. string.rep("\0", 70000))) -- bin 32
          assert_true(agree("\221\0\1\17\112" .. string.rep("\7", 70000))) -- array 32
          assert_true(agree("\223\0\1\17\112" .. string.rep("\7\7", 70000))) -- map 32, one key
        end)

        it("agrees on generated, damaged and random input", function()
          local checked, mismatch, stats = differential.run(20261130, 5000)
          assert_equal(nil, mismatch)
          assert_equal(5000, checked)
          -- the run means nothing unless it reached all three outcomes
          assert_true(stats.native > 1000)
          assert_true(stats.fallback > 500)
          assert_true(stats.raised > 100)
        end)
      end)
    end
  end)
end
