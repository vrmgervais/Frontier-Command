# Models

The game ships with the free KayKit **Medieval Hexagon** and **Adventurers**
packs (version 1.0, CC0, by Kay Lousberg, kaylousberg.com).

| Folder | Contents |
|---|---|
| `kaykit/characters/` | One `.glb` per character, animations included |
| `kaykit/buildings/` | Building `.gltf` + `.bin` files and their shared texture |
| `kaykit/scenery/` | Trees, stumps, rocks, carried goods |
| `kaykit/items/` | Weapons and shields, used for the upgrade icons |

Which file is used by what is set in the `model` entry of each file in
`data/units`, `data/heroes` and `data/buildings`, and in `data/scenery/scenery.json`.

Build, train and hero icons are photographed from these models when the game
runs, so changing a model changes its icon too.

## Changing a model

1. Copy the new files into a folder under `assets/`. A `.gltf` needs its `.bin`
   and texture beside it.
2. Edit the `model` entry:

```json
"model": {
  "parts": [
    {"path": "res://assets/kaykit/buildings/building_barracks_{team}.gltf",
     "scale": 1.75, "rotate": 0, "offset": [0, 0, 0]}
  ]
}
```

| Key | Meaning |
|---|---|
| `{team}` | Replaced with `blue`, `red`, or `yellow` (neutral) |
| `parts` | One or more models placed together |
| `scale`, `rotate`, `offset` | Size, turn in degrees, shift in tiles |
| `hide` | Names of parts inside the model to switch off (spare weapons) |
| `team_parts` | Names of parts painted flat in the team colour |
| `animations` | Clip names for `idle`, `walk`, `attack`, `work`, `death` |
| `construction` | Models shown in turn while a building goes up |
| `carry` | Models a worker shows while carrying `gold` or `wood` |

Also adjust `height` (buildings) or `bar_height` (units) so health bars sit
above the model. If a file is missing, the game logs a warning and draws the old
code-built shape instead.
