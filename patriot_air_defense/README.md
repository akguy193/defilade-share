# Patriot Air Defense (BLUFOR)

A Defilade mod, version 0.5.3, for DefiladeSE. Single player, BLUFOR only.

## Install

1. Copy this folder to `Defilade/mods/patriot_air_defense`.
2. The Call to Defilade mod must be in `Defilade/mods/call_to_defilade`. The radar and Patriot models and
   the launch sound are loaded from there and are not included here. That mod may be switched off.
3. Restart the game, or reload the mods.

## Use

The cards are on the Buildings tab of the purchase panel (F5 opens a small bar with the same buttons).

- **Radar tower**: goes anywhere on open, level ground and sees a circle around it.
- **Patriot**: fires at what its linked towers see: aircraft, drones, Scuds, then rocket artillery. The closest
  loaded battery fires first. One missile is kept back for aircraft.
- **C-RAM**: stands alone, with its own radar. Shoots down rockets, mortar and artillery shells that would land near it.
- **Link radars**: links Patriots and C-RAMs to a tower, or towers to each other. A Patriot gets every tower on
  the same chain. When a tower is lost, everything behind it is cut off until you link it again.

Ranges, prices and reload time are in the F9 settings. Links are not kept in saved games.

## Files

- `fire_net.gd`: links, chains, and which battery fires. No game classes, so it can be tested alone.
- `main.gd`: cards, placing, linking, drawing, targets.
- `launcher.gd`, `missile.gd`: the Patriot and its missile.
- `radar.gd`, `gun.gd`, `cram_gun.gd`: the tower, the C-RAM stand and its gun.
