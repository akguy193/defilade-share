# Defilade share

- `guide/DEFILADE_REAL_MAP_GUIDE.md` - how to make a real-place map for Defilade. Start here.
- `guide/SIGHT_AND_HILLS.md` - how to prepare real elevation and make sight lines follow the hills, with sample code. The mod in `mod/` does not have these sight rules yet.
- `assets/` - building models and the prompt used to make them. See `assets/README.md`.
- `assets/street/` - generic street kit: lights, signals, signs, fences and walls. Not tested as solid objects in the game. See its own README.
- `mod/` - code of the hometown map mod, a snapshot of version 0.10.0 for Defilade v0.1.275, with new roads, lawns and street furniture. See `mod/README.md`.
  The guide was written for version 0.4.1 and does not cover `apartments.gd`.
- `DefiladeSE/` - the mod loader the mods here need, release 1.2.1, unchanged, by the DefiladeSE contributors (MIT, see its `LICENSE`).
  Copy what is inside this folder into the game folder, next to `Defilade.exe`.
- `defilade_cheat_menu/` - the cheat and sandbox menu, version 1.1.5, unchanged, by the DefiladeSE Team. Goes into `Defilade/mods/`.
- `patriot_air_defense/` - the Patriot Air Defense mod, version 0.6.4, complete. See its own README.

The hometown map code (`mod/`) will not run by itself: map data is deliberately left out.
Build your own data by following the guide.
