"""Launchpad icon for the DrangedAddons manager: the game's inv_misc_rune_06 (file ID 134419).

Usage: python tools/make_icon.py <inv_misc_rune_06.blp or .png>
  source: the 64x64 file from the game install (OST's tools/casc.py reads it:
  Casc(r"D:\\Games\\World of Warcraft", "wowf").read(134419)).

Writes icon.ico (64/48/32/16, RGBA so the manager's WPF decoder accepts it). In game the
addon uses Interface\\Icons\\INV_Misc_Rune_06 directly, so there's no icon.tga.
"""
import os
import sys

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

src = Image.open(sys.argv[1]).convert("RGBA")
if src.size != (64, 64):
    src = src.resize((64, 64), Image.LANCZOS)
src.save(os.path.join(ROOT, "icon.ico"), sizes=[(64, 64), (48, 48), (32, 32), (16, 16)])
print("wrote icon.ico")
