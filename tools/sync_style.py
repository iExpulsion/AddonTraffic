"""Copies the MaterialCraftUI style kit into !AddonTraffic/UI/Style.lua. AddonTraffic ships the built-in Material
look only, so no skins come along.

    py -I -X utf8 tools/sync_style.py

MATERIALCRAFTUI overrides where the MaterialCraftUI repo is (default: next to this repo).
"""
import os, runpy, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LIB = os.environ.get('MATERIALCRAFTUI', os.path.join(ROOT, '..', 'MaterialCraftUI'))
sys.argv = [sys.argv[0], ROOT, '!AddonTraffic']
runpy.run_path(os.path.join(LIB, 'tools', 'sync_style.py'), run_name='__main__')
