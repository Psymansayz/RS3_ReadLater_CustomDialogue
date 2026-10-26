import sys, lupa.lua54 as l
rt = l.LuaRuntime()
load = rt.eval('function(src, name) local f, err = load(src, "@" .. name) return err end')
bad = 0
for p in sys.argv[1:]:
    err = load(open(p, encoding='utf-8').read(), p)
    if err: print(err); bad += 1
print("ok" if not bad else f"{bad} file(s) with errors")
