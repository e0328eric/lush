-- Pure-Lua regressions for the library embedded by the Glosso executable.
-- Run with: build/lush --no-config tests/library.lua
local checks = 0
local function equal(actual, expected)
    assert(actual == expected, tostring(actual) .. " ~= " .. tostring(expected))
    checks = checks + 1
end
local function rejects(callback, message)
    local ok, problem = pcall(callback)
    assert(not ok and tostring(problem):find(message, 1, true), tostring(problem))
    checks = checks + 1
end
local function evaluation(source, expected_ok, expected_incomplete, filename)
    local ok, message, incomplete = lush.eval(source, filename or "=(library test)", false)
    equal(ok, expected_ok)
    equal(incomplete, expected_incomplete)
    if not ok then assert(type(message) == "string" and #message > 0) end
    return message
end

equal(require("lush"), lush)
equal(1 | 2, 3)
equal(select("#", nil, false, 4), 3)
equal(select(2, "one", "two"), "two")
equal(select("2", "one", "two"), "two")

evaluation("1 +", false, true)
evaluation("if true then", false, true)
evaluation("local function unfinished()", false, true)
evaluation("local text = [=[unfinished", false, true)
evaluation("'unfinished", false, true)
evaluation("local =", false, false, "@filename-<eof>.lua")
evaluation("local x = )", false, false)
evaluation("function broken(]", false, false)
evaluation("'line\nbreak'", false, false)
evaluation("error({reason = 'table errors still have a diagnostic'})", false, false)
evaluation("error(false)", false, false)
evaluation("local hidden = 42; library_persistent = 7", true, false)
equal(hidden, nil)
equal(library_persistent, 7)
evaluation("assert(library_persistent == 7)", true, false)
evaluation("git status", false, false)
evaluation("return '\27Lua binary strings are ordinary data'", true, false)

local data = stream{
    {name = "z", size = 9, present = false},
    {name = "a", size = 1, present = true},
    {name = "m", size = 4},
}
local filtered = (data | where(function(row) return row.size > 1 end)
    | sort_by("name") | select("name", "present")):collect()
equal(#filtered, 2)
equal(filtered[1].name, "m")
equal(filtered[1].present, json.null)
equal(filtered[2].present, false)
equal(data:take(0):count(), 0)
equal(data:skip(1):count(), 2)
equal(data:count(), 3)
equal(stream{1, 2, 3}:where(function() return 0 end):count(), 3)
equal(stream{1, 2, 3}:map(function(n) return n == 2 and false or n end):count(), 3)
local booleans = stream{false, true, false}:sort_by(function(value) return value end):collect()
equal(booleans[1], false)
equal(booleans[3], true)
local absent = stream{{index = 1}, {index = 2, value = json.null}, {index = 3, value = 0}}
    :sort_by("value"):collect()
equal(absent[1].index, 1)
equal(absent[2].index, 2)
equal(absent[3].index, 3)
local stages = where(function(row) return row.size >= 4 end) | select("name")
equal((data | stages):count(), 2)
equal(pipe{data, take(2), count()}, 2)
equal((stream{"a", "b"} | to.text()), "a\nb\n")
local separated = from_lines("a\r\nb\n\n"):collect()
equal(#separated, 3)
equal(separated[1], "a")
equal(separated[2], "b")
equal(separated[3], "")
equal(from_lines(""):count(), 0)
equal(from_lines("\n"):count(), 1)
rejects(function() data:take(-1) end, "nonnegative integer")
rejects(function() data:where("size") end, "Lua function")
rejects(function() return (data | cmd("unused")) end, "encode records")
rejects(function() return data | to.text() end, "JSON")

local roundtrip = {
    object = json.object(),
    list = json.array(),
    missing = json.null,
    text = 'quote " slash \\ newline\n NUL\0 snowman \226\152\131',
    truth = true,
    lie = false,
    number = -12.25e3,
}
local restored = json.decode(json.encode(roundtrip))
equal(restored.text, roundtrip.text)
equal(restored.missing, json.null)
equal(restored.truth, true)
equal(restored.lie, false)
equal(restored.number, roundtrip.number)
equal(json.encode(restored.object), "{}")
equal(json.encode(restored.list), "[]")
equal(json.encode(json.decode("{}")), "{}")
equal(json.encode(json.decode("[]")), "[]")
equal(json.encode(json.decode("null")), "null")
equal(json.encode(json.decode("false")), "false")
equal(json.decode('"\\ud83d\\ude00"'), utf8.char(0x1f600))
equal((from.json('[{"x":false},null]')):collect()[1].x, false)
equal((from_json('[{"x":false},null]')):collect()[2], json.null)
for _, malformed in ipairs({"", "[1,]", '{"x":}', "01", "+1", "1.", "1e", "NaN",
    '"\\ud800"', '"\\udc00"', '"\\uqqqq"', '"\\x"', '"raw\nnewline"', '"\255"'}) do
    rejects(function() json.decode(malformed) end, "JSON")
end
rejects(function() json.encode(0 / 0) end, "non-finite")
rejects(function() json.encode(math.huge) end, "non-finite")
rejects(function() json.encode("\255") end, "UTF-8")
local cycle = {}; cycle.self = cycle
rejects(function() json.encode(cycle) end, "cyclic")
rejects(function() json.encode({[false] = "invalid key"}) end, "keys must be strings")
local nested = {}
for _ = 1, 260 do nested = {nested} end
rejects(function() json.encode(nested) end, "nesting")
rejects(function() json.decode(string.rep("[", 260) .. string.rep("]", 260)) end, "nesting")

rejects(function() cmd.git("a", nil, "b") end, "must not be nil")
rejects(function() cmd("git", nil) end, "must not be nil")
rejects(function() run("git", nil) end, "must not be nil")
rejects(function() capture{"git", [3] = "sparse"} end, "nonempty argument array")
rejects(function() cmd.git("\0") end, "NUL")
rejects(function() cmd("") end, "empty")
local function argv(plan, expected)
    local actual = plan.commands[1]
    equal(#actual, #expected)
    for index, value in ipairs(expected) do equal(actual[index], value) end
end
argv(cmd.git("clone --depth 1 https://example.com/repo"),
    {"git", "clone", "--depth", "1", "https://example.com/repo"})
argv(cmd.git('commit -m "fix the parser"'), {"git", "commit", "-m", "fix the parser"})
argv(cmd.git("commit -m 'say \"hi\"'"), {"git", "commit", "-m", 'say "hi"'})
argv(cmd.git("  log\t--oneline\r\n "), {"git", "log", "--oneline"})
argv(cmd.git([[--name='a b'"c"d "" '']]), {"git", "--name=a bcd", "", ""})
argv(cmd.tool([[C:\Users\me \\server\share $HOME *.txt ; | > 'end\']]),
    {"tool", [[C:\Users\me]], [[\\server\share]], "$HOME", "*.txt", ";", "|", ">", [[end\]]})
argv(cmd.echo("한글 '띄어 쓴 인자'"), {"echo", "한글", "띄어 쓴 인자"})
argv(cmd.git("commit -m", "kept as one argument"), {"git", "commit", "-m", "kept as one argument"})
argv(cmd.git("status", "--short"), {"git", "status", "--short"})
argv(cmd.git("-C", "C:/My Work", "status"), {"git", "-C", "C:/My Work", "status"})
argv(cmd.code{"a file.txt"}, {"code", "a file.txt"})
argv(cmd.git("add", {"a b", 2}, "c d", json.array{"e f"}), {"git", "add", "a b", "2", "c d", "e f"})
argv(cmd.git(""), {"git"})
argv(cmd.git({}), {"git"})
argv(cmd.sleep(1), {"sleep", "1"})
argv(cmd("git", "log --oneline", "a b"), {"git", "log", "--oneline", "a b"})
argv(cmd["my tool"]("x 'y z'"), {"my tool", "x", "y z"})
rejects(function() cmd.git("commit -m 'unfinished") end, "unterminated ' quote")
rejects(function() cmd.git('commit -m "unfinished') end, 'unterminated " quote')
rejects(function() cmd.git("log", {x = 1}) end, "dense lists")
rejects(function() cmd.git({"a", [3] = "hole"}) end, "dense lists")
rejects(function() cmd.git({"a", {"nested"}}) end, "must be a string")
rejects(function() cmd.git({"nul\0"}) end, "NUL")
rejects(function() cmd.git("ok", "nul\0") end, "NUL")
rejects(function() cmd.git():capture(42) end, "input must be bytes")

-- Calling a plan appends arguments, so f "a" "b", which Lua reads as
-- f("a")("b"), builds the same command as f("a", "b").
argv(cmd.git "commit -m" "fix the parser", {"git", "commit", "-m", "fix the parser"})
argv(cmd.git "log --oneline" "-5" "a b", {"git", "log", "--oneline", "-5", "a b"})
argv(cmd.git "add" {"a b", 2} "c d", {"git", "add", "a b", "2", "c d"})
argv(cmd.git("commit -m")("fix it", {"x y"}, 3), {"git", "commit", "-m", "fix it", "x y", "3"})
argv(cmd["my tool"] "x 'y z'" "a b", {"my tool", "x", "y z", "a b"})
argv(cmd.git "status" (), {"git", "status"})
-- A plan called without arguments takes its command line from the next call.
argv(cmd "git" "status --short", {"git", "status", "--short"})
argv(cmd "git" "commit -m" "fix the parser", {"git", "commit", "-m", "fix the parser"})
argv(cmd.git() "status --short" "a b", {"git", "status", "--short", "a b"})
argv(cmd.git()() "log --oneline", {"git", "log", "--oneline"})
-- An empty string or list is still a command line, as in cmd.git("", "a b").
argv(cmd.git "" "a b", {"git", "a b"})
argv(cmd.git {} "a b", {"git", "a b"})
argv(cmd.git {"x"} "a b", {"git", "x", "a b"})
-- Each call returns a new plan and leaves the plan it was called on unchanged.
local log = cmd.git "log"
local short = log "--oneline"
argv(log, {"git", "log"})
argv(short, {"git", "log", "--oneline"})
argv(log "-5", {"git", "log", "-5"})
equal(getmetatable(short), lush.Exec)
equal(rawequal(short, log), false)
short.commands[1][2] = "changed"
argv(log, {"git", "log"})
-- The plan's own fields stay commands and input.
local fields = {}
for key in pairs(cmd "git") do fields[#fields + 1] = key end
equal(#fields, 1)
equal(fields[1], "commands")
-- Input bytes stay with a fed command, and a pending command line stays pending.
local fed = ("input bytes" | cmd "grep") "-i x"
argv(fed, {"grep", "-i", "x"})
equal(fed.input, "input bytes")
local fed_literal = ("input bytes" | cmd.grep "-i") "a b"
argv(fed_literal, {"grep", "-i", "a b"})
equal(fed_literal.input, "input bytes")
rejects(function() return cmd.git "log" (nil) end, "must not be nil")
rejects(function() return cmd.git "log" ("a", nil) end, "must not be nil")
rejects(function() return cmd.git "log" {x = 1} end, "dense lists")
rejects(function() return cmd.git "log" "nul\0" end, "NUL")
rejects(function() return cmd "git" "log 'unfinished" end, "unterminated ' quote")
rejects(function() return (cmd.git "log" | cmd.head "-5") "-n" end, "pipeline")
rejects(function() ls("\0") end, "NUL")
rejects(function() env["\0"] = "value" end, "NUL")
rejects(function() exit(256) end, "between 0 and 255")
local standard_output, standard_error = io.stdout, io.stderr
io.stdout = {flush = function() return nil, "deliberate stdout flush failure" end}
rejects(function() run{"must-not-launch"} end, "deliberate stdout flush failure")
io.stdout = standard_output
io.stderr = {flush = function() return nil, "deliberate stderr flush failure" end}
rejects(function() run{"must-not-launch"} end, "deliberate stderr flush failure")
io.stderr = standard_error

-- A successful submission clears an earlier Lua failure status.
evaluation("error('expected')", false, false)
equal(lush.last_status, 1)
evaluation("assert(true)", true, false)
equal(lush.last_status, 0)

-- Requests survive pcall, even though pcall deliberately catches the private
-- unwind error. Reset the request to zero before this test process finishes.
local ok = pcall(exit, 6)
equal(ok, false)
equal(lush.exit_requested, true)
equal(lush.exit_code, 6)
lush.last_status = 7
evaluation("exit(); error('unreachable')", true, false)
equal(lush.exit_code, 7)
evaluation("exit(0); error('unreachable')", true, false)
equal(lush.exit_code, 0)
print("library: " .. checks .. " checks passed")
