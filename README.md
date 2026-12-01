<div align="center">
  <a href="https://github.com/colyseus/colyseus">
    <img src="https://github.com/colyseus/colyseus/blob/master/media/logo.svg?raw=true" width="40%" height="100" />
  </a>
  <br>
  <br>
  <a href="https://npmjs.com/package/colyseus">
    <img src="https://img.shields.io/npm/dm/colyseus.svg?style=for-the-badge&logo=data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAQAAAC1+jfqAAAABGdBTUEAALGPC/xhBQAAACBjSFJNAAB6JgAAgIQAAPoAAACA6AAAdTAAAOpgAAA6mAAAF3CculE8AAAAAmJLR0QAAKqNIzIAAAAJcEhZcwAADsQAAA7EAZUrDhsAAAAHdElNRQfjAgETESWYxR33AAAAtElEQVQoz4WQMQrCQBRE38Z0QoTcwF4Qg1h4BO0sxGOk80iCtViksrIQRRBTewWxMI1mbELYjYu+4rPMDPtn12ChMT3gavb4US5Jym0tcBIta3oDHv4Gwmr7nC4QAxBrCdzM2q6XqUnm9m9r59h7Rc0n2pFv24k4ttGMUXW+sGELTJjSr7QDKuqLS6UKFChVWWuFkZw9Z2AAvAirKT+JTlppIRnd6XgaP4goefI2Shj++OnjB3tBmHYK8z9zAAAAJXRFWHRkYXRlOmNyZWF0ZQAyMDE5LTAyLTAxVDE4OjE3OjM3KzAxOjAwGQQixQAAACV0RVh0ZGF0ZTptb2RpZnkAMjAxOS0wMi0wMVQxODoxNzozNyswMTowMGhZmnkAAAAZdEVYdFNvZnR3YXJlAHd3dy5pbmtzY2FwZS5vcmeb7jwaAAAAAElFTkSuQmCC">
  </a>
  <a href="https://discord.gg/RY8rRS7">
    <img src="https://img.shields.io/discord/525739117951320081.svg?style=for-the-badge&colorB=7581dc&logo=discord&logoColor=white">
  </a>
  <h3>
     Colyseus Multiplayer SDK for <a href="https://www.defold.com/">Defold Engine</a> <br/><a href="https://docs.colyseus.io/getting-started/defold">View documentation</a>
  </h3>
</div>

## Faster message decoding (optional)

Add Defold's native [MessagePack extension](https://github.com/defold/extension-messagepack)
to your own `game.project` and the SDK decodes `on_message` and `request`
payloads with it instead of the bundled Lua decoder. Nothing else changes: the
values your handlers receive are the same.

```
dependencies#N = https://github.com/defold/extension-messagepack/archive/1f6c64cb28fcca126dac15e783887337fd725726.zip
```

The extension has no tagged release yet, so pin a commit; it needs `1f6c64c` or
newer. Room state doesn't go through MessagePack, so this only matters for
games that receive large or frequent messages.

## Contributing

In order to start a test server for this project, do the following:

```
git clone https://github.com/colyseus/sdks-test-server
cd sdks-test-server
npm install
npm start
```

## Test suite

This project uses [deftest](https://github.com/britzl/deftest) for testing, the
assertion functions are documented by [@britzl](https://github.com/britzl) here: https://github.com/britzl/deftest#custom-asserts

Tests live in `test/` and are registered in `example/testsuite.script`. The
`auth` and `http` suites are commented out there because they need the test
server from [Contributing](#contributing); the rest run offline.

### From the editor

Open the project in Defold and run `example/testsuite.collection`. Results print
to the console.

### Headless

`make testsuite` builds the engine with `example/testsuite.collection` as the
bootstrap collection (`test/testsuite.ini` supplies that override) and runs it.
It exits non-zero when deftest reports a failure or an error, so it works as a
CI gate.

Two things are needed that Defold doesn't put on your `PATH`:

- **A `bob.jar` matching your editor.** Read `engine_sha1` from
  `/Applications/Defold.app/Contents/Resources/config`, then download
  `https://d.defold.com/archive/stable/<engine_sha1>/bob/bob.jar`.
- **A JDK 25 or newer.** The macOS editor bundles one, which the Makefile picks
  up from `Defold.app` by default; elsewhere it runs `java` from your `PATH`.

```
make testsuite BOB=/path/to/bob.jar
```

`BOB`, `JAVA`, `DEFOLD_APP`, `PLATFORM` and `TEST_BUNDLE` are all overridable.
`PLATFORM` defaults to `arm64-macos` — use `x86_64-macos` on Intel, or
`x86_64-linux` on Linux.

### Writing assertions

deftest injects its assertions into the environment of the `it(...)` body only,
so a helper defined at module level cannot call `assert_equal` — it will be nil
there, and an assertion made any other way does not count toward the test's
tally (deftest reports such a test as *unassertive*, not passed). Register
shared checks as real assertions instead, as `test/predict.lua` and
`test/input.lua` do:

```lua
local telescope = require 'deftest.telescope'

telescope.make_assertion("close",
  function(_, expected, actual, epsilon) return "..." end,   -- failure message
  function(expected, actual, epsilon)                        -- the predicate
    return math.abs(expected - actual) <= (epsilon or 1e-9)
  end)
```

## Contributors

Big thanks to [Björn Ritzl](https://github.com/britzl). Without his efforts on
the WebSocket library this client wouldn't exist.

## License

MIT
