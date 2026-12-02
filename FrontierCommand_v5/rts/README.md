# Frontier Command

A small real-time strategy game for **Godot 4.7.2**, in the spirit of the
classic 1990s fantasy RTS, with modern mouse and keyboard controls.

## Run it

1. Unzip.
2. In the Godot Project Manager choose **Import** and pick `project.godot`.
3. Press **F5**.

## Goal

Destroy every enemy building. Workers gather gold and wood, farms raise the food
limit, barracks train soldiers.

| Unit | Needs |
|---|---|
| Worker | Town Hall |
| Footman | Barracks |
| Archer | Barracks + Lumber Mill |
| Knight | Barracks + Blacksmith |

Buildings: Town Hall, Farm, Barracks, Lumber Mill, Blacksmith, Guard Tower.
Difficulty: Easy, Normal, Hard.

| Map | Size |
|---|---|
| Green Valley, River Crossing, Deep Woods | 64 x 64 |
| Twin Lakes, Crossroads, Highland Pass | 96 x 96 |
| Great River | 128 x 96 |
| Vast Wilds, Ring Lake | 128 x 128 |

## Heroes

Pick one in the menu; the computer gets a random one. A fallen hero returns
beside your town hall after 60 seconds. Press **F1** to select your hero and
**F** to use the ability.

| Hero | Style | Ability |
|---|---|---|
| Champion | Tough melee leader | Rallying Cry: heals nearby units |
| Wizard | Ranged splash damage, fragile | Meteor: area damage |
| Ranger | Longest range, fast | Arrow Storm: wide area damage |
| Berserker | Heavy melee damage | Whirlwind: hits everything nearby |

Hero numbers are in `data/heroes/`.

## Controls

| Action | Input |
|---|---|
| Select | Left click or drag a box |
| Add / remove | Shift + click or drag |
| All of a type on screen | Double click or Ctrl + click |
| Control groups | Ctrl + 0-9 set, Shift + 0-9 add, 0-9 recall (twice to jump) |
| Army / idle worker / town hall | F2 / `.` / Backspace |
| Smart order | Right click (move, attack, gather, repair, rally) |
| Queue orders | Hold Shift |
| Attack-move, Move, Stop, Hold, Patrol | A, M, S, H, P |
| Build, Repair, Return cargo | B, R, C |
| Train five | Shift + train |
| Pan camera | Arrows, screen edge, middle drag, minimap |
| Zoom / rotate / reset | Wheel / Q, E / Home |
| Jump to last alert | Space |
| Cancel, then pause menu | Esc |
| Full screen | F11 |

## Project layout

| Folder | Contents |
|---|---|
| `data/` | One JSON file per unit, hero, building, upgrade and map |
| `scripts/sim/` | Game rules: map, pathfinding, units, economy, combat |
| `scripts/view/` | All 3D graphics (reads the sim, never changes it) |
| `scripts/controls/` | Camera, selection, orders |
| `scripts/ui/` | Menu, HUD, minimap |
| `scripts/ai/` | Computer opponent |
| `shaders/` | Surface/fog and water shaders |
| `assets/` | 3D models and how to change them (see its README) |

A new unit or building needs a JSON file with a `model` entry, and a line in
whatever trains or builds it.

## Credits

Models: KayKit Medieval Hexagon and Adventurers packs by Kay Lousberg (CC0).
Full credits are in `CREDITS.md` and on the in-game Credits screen.

## Tests (optional)

```
godot --headless -s tests/sim_test.gd          # AI against AI on every map
godot -s tests/ui_test.gd -- /some/folder      # input test, saves screenshots
```

## Not in this version

Sound, saving and loading, multiplayer, naval and air units.


## World and atmosphere

Everything here is visual only: it never changes pathfinding, combat or the AI.

- **Hills.** `scripts/view/heightmap.gd` builds the ground height. Bases and mines sit on level ground, and each building levels the ground when it is first seen. Water stays level.
- **Foliage.** `scripts/view/foliage.gd` scatters grass, flowers, bushes, reeds, mushrooms and pebbles in irregular patches. Trees lean and vary in size, and sway in the wind.
- **Wildlife.** `scripts/view/wildlife.gd` has deer, rabbits, ducks, bird flocks, butterflies by day and fireflies at night. They run from your units and are only drawn where you can see.
- **Sky.** `scripts/view/atmosphere.gd` runs the day and night cycle, translucent clouds with matching shadows, and weather (clear, cloudy, rain, storm, mist, snow). Rain wets the ground and snow settles on it. Buildings and heroes glow after dark.
- **Menu and pause menu.** Pick a fixed time of day or weather, or let both change. "Clouds overhead" can be switched off in the pause menu.
- **Tuning.** Almost everything is in `data/environment/environment.json`: hill height, day length, colours for each hour, weather chances, animal counts.

## Saving and loading

- **Esc → Save game / Load game** in a match, or **Load game** on the main menu. Six numbered slots, each with a screenshot, map, difficulty, hero, game time and date. Overwrite and Delete ask "Sure?" first.
- **F5** quick save, **F9** quick load. The game also autosaves every 2.5 minutes of game time (slot "Autosave").
- A save holds the whole match: units, buildings, resources, hero respawn timers, fog of war, the AI's state, time of day and weather, the camera and control groups.
- Files live in `user://saves` (on Linux `~/.local/share/godot/app_userdata/<project name>/saves`). Loading never runs code from the file; damaged or mismatched files are ignored.
- Code: `scripts/core/save_store.gd` (files), `World.snapshot()/restore()`, `scripts/ui/save_list.gd` (slot list). Tests: `tests/save_test.gd`, `tests/save_ui_test.gd`.
- Not saved: the view-only wildlife and foliage positions, which are regenerated.
