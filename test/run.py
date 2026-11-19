"""Runs AddonTraffic's offline Lua tests against a mocked 3.3.5 client.

Usage: py -I -X utf8 test/run.py [test.lua ...]   (default: every test/*_test.lua)
Also checks every addon Lua file compiles as Lua 5.1. Needs lupa (py -m pip install lupa).
"""
import glob, os, sys
from lupa import lua51

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
NAME = '!AddonTraffic'
ADDON = os.path.join(REPO, NAME)


def toc_files():
    with open(os.path.join(ADDON, NAME + '.toc'), encoding='utf8') as f:
        return [line.strip().replace('\\', os.sep) for line in f if line.strip() and not line.startswith('#')]


FILES = toc_files()


def syntax():
    L = lua51.LuaRuntime()
    check = L.eval('function(src, name) local f, err = loadstring(src, name) return err end')
    bad = 0
    for path in glob.glob(os.path.join(ADDON, '**', '*.lua'), recursive=True):
        err = check(open(path, encoding='utf8').read(), os.path.relpath(path, REPO))
        if err:
            print('SYNTAX ' + err)
            bad += 1
    return bad


def run(path):
    L = lua51.LuaRuntime(unpack_returned_tuples=True)
    L.execute(open(os.path.join(HERE, 'mock.lua'), encoding='utf8').read())
    L.execute('NS = {}')
    loader = L.eval('function(src, name) local f, err = loadstring(src, name) if not f then error(err) end '
                    'f("' + NAME + '", NS) end')
    for name in FILES:
        loader(open(os.path.join(ADDON, name), encoding='utf8').read(), name)
    L.globals().MOCK.Fire('ADDON_LOADED', NAME)
    L.execute(open(path, encoding='utf8').read())
    return L.globals().MOCK.failures


def main():
    failed = syntax()
    paths = sys.argv[1:] or sorted(glob.glob(os.path.join(HERE, '*_test.lua')))
    for path in paths:
        print(f'== {os.path.basename(path)}')
        failed += run(path)
    print('FAILED: %d' % failed if failed else 'all passed')
    sys.exit(1 if failed else 0)


if __name__ == '__main__':
    main()
