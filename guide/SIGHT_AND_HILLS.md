# Real hills and realistic sight lines: how we did it

This is our own method: where the ground data comes from, how it is prepared, the maths behind the sight lines, and how to test it. It does not describe how Defilade works inside and contains none of its code. Section 5 covers how to connect it to your own mod.

Write **y** for height, and **x** (east) and **z** (south) for the position on the map, all in metres.

## 1. The idea

Everything rests on one question: **how high is the ground at x, z?**

Make one function that answers it, `height(x, z)`, and let everything use it: the ground you see, the ground units stand on, and every sight line. If two parts use different ground, even slightly, you get tanks that are drawn in the open but count as hidden.

## 2. Getting the ground right

1. **Download bare-earth elevation**, not a surface model. A surface model includes roofs and treetops. In the United States we use USGS 3DEP. Ask for more than the map needs, so there is ground to spare at the edges.
2. **Read the picture's true position from its own tags** (in a GeoTIFF: tag 33550 is the pixel size, 33922 is the corner). The server may return a larger area than you asked for. We missed this at first, and every hill was squeezed north to south. Typical heights were 6 m wrong.
3. **Remove single-pixel spikes**, then soften very lightly (about 2 m). Heavy smoothing deletes the small ridges and dips that give cover, so do not use it to fix other problems.
4. **Sample it into a square grid**, one height every 4 m. Subtract one fixed amount from all heights so the lowest ground sits a little above 0. Do not stretch or exaggerate the heights.
5. **Fix only what needs fixing:**
   - *Roads:* level from side to side and eased along their length (about 15 m), with a bank of about 7 m back to the real ground.
   - *Buildings:* level under the building and a few metres around it, blended back over about 8 m.
   - *Bases:* a level area of about 35 m, blended back over about the same distance.
   - *Very steep spots:* ease anything over 30 degrees, except where the ground must stay level.
6. **Leave the rest alone.** The open ground is what makes the hills worth fighting over.

What this did on our map, measured against the original elevation data:

| | First version | Now |
|---|---|---|
| Typical height error | 6.2 m | 0.5 m |
| Lines of 100 to 200 m that are open on the map but blocked in reality | 20 % | 5 % |
| Slope across a road, typical | 2.9 % | 0.2 % |

**Quick check:** streets should be nearly level from side to side, and streams should run along the low ground. If not, the hills are in the wrong place.

## 3. Sight lines

Each rule answers a problem we saw while playing.

### 3.1 The basic test

Draw a straight line from the viewer's eye to the target. Walk along it in small steps. If the ground is above the line anywhere, the view is blocked. Buildings, trees and smoke are a separate test, and both must be clear.

Measure eyes and targets **from the ground under them**, never from 0. We use 1.7 m for a standing soldier and about 2 m for a vehicle.

### 3.2 Forgive a small lip

*Problem:* from the camera above, a tank was plainly in view, but a bump of less than a metre blocked the shot.

*Fix:* if the ground is the only thing in the way, and it rises above the line by no more than a small amount, the view counts as clear. We allow **1.1 m for vehicles and 0.5 m for soldiers**. We tried 1.5 m first, and crests stopped hiding anything. A larger allowance makes hills worthless.

### 3.3 The shot must follow the same rule

*Problem:* units could now see over a lip, but their shells hit it.

*Fix:* when only a forgiven lip is in the way, start the round just past the lip, still on its path to the target. Then **aim it again from that point**. A round aimed for the full distance lands wrong if it starts part-way.

### 3.4 High ground reaches farther, but only where it looks down

*Problem:* one bonus for "high ground" makes no sense on real terrain. A hill with a taller hill in front of it is not a good position.

*Fix:* work out the bonus for each target. Take the height of the viewer's ground above **the target's ground**, and multiply the normal range by a figure from a small table. The target must also be in view. So a hill that overlooks a valley reaches far into the valley, and gains nothing towards the higher ridge behind it.

Starting values to tune yourself:

| Height above the target | Range |
|---|---|
| up to 2 m | normal |
| 6 m | 1.4 times |
| 12 m or more | 1.8 times |

Also set a hard limit in metres, so nobody shoots across the whole map.

To show how good a position is, look out in 24 directions and keep the farthest point that is both in view and in range. That one number tells you whether a hill is worth taking.

### 3.5 Hills hide the enemy

*Problem:* enemies behind a ridge stayed visible to the player.

*Fix:* show an enemy only if at least one friendly unit has a clear line over the ground to them. Three details matter:

- Keep showing them for **3 seconds** after they are lost, or they flicker along a crest.
- Never hide anything high in the air or high in a building.
- Leave out units that are out of action. They should not spot anyone.

### 3.6 The computer player follows the same rules

If only the player's units respect hills, the computer plans attacks as if it can see through them. Give its planning the same ground test.

## 4. Keeping it fast

- Keep the heights in one flat array in memory. A lookup is then a few multiplications.
- Do not use physics rays for the ground. Walking the height grid is cheaper and works from any thread, as long as nothing changes the array during a match.
- Check a long line in wide steps first, then fill in the gaps. Most blocked lines are blocked by something big and end early.
- Remember recent answers, rounded to about 5 m, and forget them all when the list gets long.
- Treat a squad standing together as one pair of eyes: one per 10 m of ground is enough.
- Spread the work out. Check a third of the enemies at a time, and one unit's position per frame.

## 5. Connecting it to your mod

The code below is complete and works by itself in Godot 4. It does not touch the game. Connecting it is your part: use the mod loader's own guide and look at how your copy of the game behaves. Connect one rule at a time, in the order of section 3, and test each before the next.

```gdscript
# land.gd: one square grid of heights, and what can be seen over it. Metres; y is up.
extends RefCounted

const STEP := 1.0                      # how closely a line is checked
const REACH := [[2.0, 1.0], [6.0, 1.4], [12.0, 1.8]]     # height above the target, times normal range

var heights: PackedFloat32Array        # row by row, north-west corner first
var side := 0                          # heights along one edge
var cell := 4.0                        # metres between them
var half := 0.0                        # the grid runs from -half to +half

func setup(values: PackedFloat32Array, count: int, spacing: float) -> void:
	heights = values
	side = count
	cell = spacing
	half = (count - 1) * spacing * 0.5

# Each square is two flat triangles, so this matches a ground mesh cut the same way:
# from the square's north-east corner to its south-west corner.
func height(x: float, z: float) -> float:
	var gx := clampf((x + half) / cell, 0.0, side - 1.001)
	var gz := clampf((z + half) / cell, 0.0, side - 1.001)
	var col := int(gx)
	var row := int(gz)
	var e := gx - col
	var s := gz - row
	var nw := heights[row * side + col]
	var ne := heights[row * side + col + 1]
	var sw := heights[(row + 1) * side + col]
	var se := heights[(row + 1) * side + col + 1]
	if e + s <= 1.0:
		return nw + e * (ne - nw) + s * (sw - nw)
	return se + (1.0 - e) * (sw - se) + (1.0 - s) * (ne - se)

# The most that the ground rises above the straight line between two points. Below 0: all clear.
func rise_over(eye: Vector3, target: Vector3) -> float:
	var most := -INF
	var count := maxi(2, ceili(eye.distance_to(target) / STEP))
	for i in range(1, count):
		var p := eye.lerp(target, float(i) / count)
		most = maxf(most, height(p.x, p.z) - p.y)
	return most

# lip: how much ground in the way is forgiven (1.1 for vehicles, 0.5 for soldiers, 0 for none)
func sees(eye: Vector3, target: Vector3, lip := 0.0) -> bool:
	return rise_over(eye, target) <= lip

# Where a round should start: past the last ground above the line, or at the muzzle if there is none.
# Use it only when sees() says yes, and aim again from the point it gives.
func start_of_shot(muzzle: Vector3, target: Vector3) -> Vector3:
	var far := muzzle.distance_to(target)
	var count := maxi(2, ceili(far / STEP))
	for i in range(count - 1, 0, -1):
		var p := muzzle.lerp(target, float(i) / count)
		if height(p.x, p.z) > p.y:
			return muzzle.lerp(target, minf(float(i + 1) / count, 1.0))
	return muzzle

# How many times the normal range, for ground that lies `above` metres under the viewer's own.
func reach_factor(above: float) -> float:
	if above <= REACH[0][0]:
		return REACH[0][1]
	for i in range(1, REACH.size()):
		if above <= REACH[i][0]:
			return remap(above, REACH[i - 1][0], REACH[i][0], REACH[i - 1][1], REACH[i][1])
	return REACH[-1][1]

# Both are places on the ground, x and z. eye and body: how high the eye and the target are above it.
func can_engage(from: Vector2, to: Vector2, normal_range: float, limit: float, eye := 1.7, body := 1.5, lip := 0.5) -> bool:
	var a := height(from.x, from.y)
	var b := height(to.x, to.y)
	var allowed := maxf(normal_range, minf(normal_range * reach_factor(a - b), limit))
	if from.distance_to(to) > allowed:
		return false
	return sees(Vector3(from.x, a + eye, from.y), Vector3(to.x, b + body, to.y), lip)
```

## 6. Testing

Test the maths on made-up ground before you go near the game:

- Flat ground: everything in range is in view.
- A 10 m ridge between two soldiers: blocked both ways.
- A 1 m bump half-way between two vehicles whose line runs 0.5 m above flat ground: blocked with no allowance, clear with 1.1 m.
- A tall hill looking down on a plain: reaches past the normal range. The same hill with a taller one in front: does not.

Then test in a match, with the game paused:

- Put a tank on each side of a rise. Check what each can see, then let them fire. The shell must reach the target, not only the sight line.
- Walk an enemy over a crest. They should appear once, and disappear about 3 seconds after they are gone.
- Compare the frame rate in a large fight with the sight rules on and off.

**The mistake that cost us the most time:** judging sight from the camera high above. Look from the unit's eye height before you decide that a line is wrong.
