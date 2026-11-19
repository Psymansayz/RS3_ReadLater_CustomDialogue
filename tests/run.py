"""Runs the plugin's offline tests: each test_*.lua in this folder, in a fresh Lua 5.4 (lupa), with the
plugin's root on package.path (so require("src/ui/reader") works) and TESTS_DIR set to this folder.

    python tests/run.py                  every test, then a summary
    python tests/run.py test_search.lua  just these

A test passes if it runs to the end without an error. Exits 1 if any failed.
"""
import glob
import os
import sys

import lupa.lua54 as lua

TESTS_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(TESTS_DIR)


def run(path):
    runtime = lua.LuaRuntime(encoding=None)
    runtime.globals().package.path = (ROOT.replace("\\", "/") + "/?.lua").encode()
    runtime.globals().TESTS_DIR = TESTS_DIR.replace("\\", "/").encode()
    # The game's own global chat types (seen in game: the CHATTYPELOG debug log).
    runtime.execute(b"ChatType = { GENERAL = 0, PUBLIC = 2, NPC_CHAT = 116 }")
    try:
        runtime.execute(open(path, "rb").read())
        return None
    except Exception as e:
        message = e.args[0] if e.args else e
        return message.decode("latin-1") if isinstance(message, bytes) else str(message)


def main(names):
    paths = [os.path.join(TESTS_DIR, n) for n in names] if names else sorted(glob.glob(os.path.join(TESTS_DIR, "test_*.lua")))
    failed = []
    for path in paths:
        error = run(path)
        name = os.path.basename(path)
        if error is not None:
            failed.append(name)
            print(f"FAIL {name}: {error}")
    print(f"{len(paths) - len(failed)} of {len(paths)} passed")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
