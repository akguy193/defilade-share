# Patriot Air Defense (BLUFOR)

A Defilade mod, version 0.6.4, for DefiladeSE. Single player, BLUFOR only.

## Install

1. Copy this folder to `Defilade/mods/patriot_air_defense`.
2. The Call to Defilade mod must be in `Defilade/mods/call_to_defilade`. The radar tower and Patriot models and
   the launch sound are loaded from there and are not included here. That mod may be switched off.
3. Restart the game, or reload the mods.

## Use

The cards are on the Buildings tab of the purchase panel (F5 opens a small bar with the same buttons).

- **Radar tower**: goes anywhere on open, level ground and sees a circle around it.
- **Spy radar** (new): a flat panel on a trailer. Works like a tower but sees further, twice as far by default.
- **Patriot**: fires at what its linked radars see: aircraft, drones, Scuds, then rocket artillery. The closest
  loaded battery fires first. One missile is kept back for aircraft.
- **Stationary Patriot** (new): the same launcher on a trailer. Costs less, cannot move, and needs a command truck.
- **Command truck** (new): passes the picture of its radars on to every battery linked to it.
- **C-RAM**: stands alone, with its own radar. Shoots down rockets, mortar and artillery shells that would land near it.
- **Link radars**: links the pieces to each other, see below.

## Links

    stationary Patriot -> command truck -> radar - radar - radar
    mobile Patriot     -> radar, or command truck

- A stationary Patriot links only to a command truck, never straight to a radar.
- Radars (towers and spy radars) can be chained. One link to any of them gives the whole chain.
- When a radar is lost, everything behind it is cut off until you link it again.
- When a command truck is lost, its batteries go dark until you link them to another one. A battery may be
  linked to two trucks.

To link many at once: press Link on the command truck (or a radar) and drag a box over the launchers and radars.
Or select first: a normal selection box over a truck, launchers and radars gives one button that links them all.
Several radars are picked with a selection box or by shift-clicking them.

Links are not kept in saved games.

## Settings (F9)

| Setting | Default |
| --- | --- |
| Radar radius | 220 m |
| Spy radar range (new) | 2 x tower |
| Patriot reach | 900 m |
| Reload per missile | 12 s |
| Missiles kept for aircraft | 1 |
| C-RAM cover | 110 m |
| Radar price | 240 RES |
| Spy radar price (new) | 700 RES |
| Command truck price (new) | 300 RES |
| Patriot price | 600 RES |
| Stationary Patriot price (new) | 450 RES |
| C-RAM price | 350 RES |

## Files

- `fire_net.gd`: links, chains, command trucks, and which battery fires. No game classes, so it can be tested alone.
- `main.gd`: cards, placing, linking, drawing, targets.
- `launcher.gd`, `missile.gd`: the Patriot and its missile.
- `cab.gd` (new): stands in for the launcher on the command truck; it never fires.
- `radar.gd`, `gun.gd`, `cram_gun.gd`: the radars, the C-RAM stand and its gun.
- `spy.glb`, `cabin.glb`, `bed.glb` (new): the spy radar, the command truck's cabin, the stationary Patriot's trailer.
- `card_*.png`: the card pictures; `card_spy.png`, `card_cmd.png` and `card_fixed.png` are new.
