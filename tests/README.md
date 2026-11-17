# Offline tests

Lua tests for the plugin, run outside the game against mocks of the RS3 plugin API and PrettyUI. They
check the plugin's logic; how things look and behave in game still needs checking there.

## Setup

Python 3 with [lupa](https://pypi.org/project/lupa/) (Lua 5.4):

```
python -m venv .venv
.venv/Scripts/pip install lupa
```

## Running

From the repository root:

```
.venv/Scripts/python tests/run.py                   # every test, then a summary
.venv/Scripts/python tests/run.py test_search.lua   # just these
.venv/Scripts/python tests/luacheck.py main.lua src/*/*.lua   # syntax check
```

A test passes if it runs to the end without an error.

## Notes

- Tests are plain Lua: each sets up the mocks it needs, then `require`s the plugin's modules.
- `TESTS_DIR` (set by `run.py`) is this folder; `fonts.txt` is the game's font list, which some tests
  read.
- The game's Lua has no `os` library; tests that depend on timing set `os = nil` to match.
