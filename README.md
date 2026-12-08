# Open Fairways

An original 3D golf game made with Godot 4. It has three courses, rounds of
9 or 18 holes, a three-click swing meter, a realistic golfer, wind, spin, and ball physics
based on real carry distances.

Everything is made from scratch for this project: the courses, the golfer,
the trees, the sounds and the menus. Nothing is copied from another game.

![Open Fairways](screenshots/tee-swing.png)

## Download and play

The ready-to-play builds are in the [`builds/`](builds) folder:

- **Windows:** [`builds/OpenFairways-windows.zip`](builds/OpenFairways-windows.zip)
- **Linux:** [`builds/OpenFairways-linux.zip`](builds/OpenFairways-linux.zip)

On GitHub, open the zip and press the download button (the arrow at the top
right of the file view). More pictures are in [`screenshots/`](screenshots).

### Windows

1. Unzip `OpenFairways-windows.zip` anywhere.
2. Double-click `OpenFairways.exe`.
3. Pick a course, 9 or 18 holes and a graphics level, then press Play.

Windows may show a "Windows protected your PC" box the first time, because the
exe isn't signed. Click "More info", then "Run anyway".

Graphics has three levels. Ultra (best on a strong graphics card) adds bounced light, longer and sharper shadows, smoother edges and the densest grass. High is the middle ground. If it runs slowly, choose Balanced.

### Linux

Unzip `OpenFairways-linux.zip`, then run `./OpenFairways.x86_64` (you may need
`chmod +x OpenFairways.x86_64` first).

### From the source

Open `project.godot` in Godot 4.7 and press Play (F5).

## Controls

| Action | Keyboard / mouse | Gamepad |
| --- | --- | --- |
| Swing | Click (Space or left mouse) to start, click to set power, click on the line | A, A, A |
| Aim | A / D or arrow keys, or drag with right mouse | Left stick / D-pad |
| Club | Q / E or mouse wheel (on the green: putt range) | LB / RB |
| Spin | W / S (top spin, back spin) | D-pad up / down |
| Landing view | C | Y |
| Scorecard | Tab | Back / View |
| Speed up the ball | Hold Space while it flies | Hold A |
| Pause | Esc | Start / Menu |
| Controls | H | X |
| Fullscreen | F11 | |

### The swing

The power bar stands upright just right of the middle of the screen, so you can watch it and still see down the fairway.

1. Click once. The golfer starts his backswing and a marker climbs the bar.
2. Click again to lock the power. The faint flag mark shows the power that
   reaches the hole with no wind. If you don't click, the marker drops back
   down and climbs again, so you get another chance.
3. The marker now falls toward the gold line near the bottom. Click when it
   crosses the line. Early pushes and fades the ball right, late pulls and
   draws it left. Right on the line is "Perfect". If you never click, the
   marker drops into the red zone and the shot is a mishit.

The lie matters: rough takes distance and spin off, sand takes more, and you
can't hit the driver off the ground. On the green you have a putter with five
ranges and a grid that shows the slope.

## The courses

- **Halcyon Bluffs:** clifftop links by the ocean. Wind, cliffs and pot bunkers.
- **Cedar Hollow:** tree-lined parkland with ponds and a creek.
- **Sunstone Canyon:** desert target golf with sandy waste areas and mesas.

Each course is built from a fixed seed, so it is the same every time you play.

## How it works (for when you want to learn)

Open the folder in Godot 4.7 (free from godotengine.org) and press F5 to run
it. Every script has comments. The main pieces:

| File | What it does |
| --- | --- |
| `scripts/main.gd` | Starts the game, shows the start menu, saves settings. |
| `scripts/start_menu.gd` | The start screen with the course preview behind it. |
| `scripts/game.gd` | The round: holes, turns, the swing, scoring. A state machine. |
| `scripts/course_catalog.gd` | The three courses: hole lengths, pars, colours, trees. |
| `scripts/hole_layout.gd` | Turns a hole's description into fairway, green, bunkers, water. |
| `scripts/terrain.gd` | Builds the ground heights and mesh. |
| `scripts/hole_world.gd` | Puts the 3D hole together: ground, water, trees, grass, flag. |
| `scripts/landscape.gd` | Scenery around the hole: tall fescue, wildflowers, rocks, shrubs, distant hills and circling birds. |
| `scripts/props.gd` | Tee markers, flagstick, cup, yardage posts, bench and ball washer. |
| `scripts/ball_physics.gd` | The ball: drag, lift from spin, wind, bounce, roll, the cup. |
| `scripts/clubs.gd` | The 14 clubs and how each lie changes a shot. |
| `scripts/shot_maker.gd` | Turns power and accuracy into speed, launch angle and spin. |
| `scripts/golfer.gd` | Poses the golfer's skeleton every frame: swing plane, body turn, arm and leg IK. |
| `scripts/golfer_model.gd` | Loads the golfer model and gives it skin, cloth and eye materials. |
| `scripts/camera_rig.gd` | Aim, flight, landing and flyover cameras. |
| `scripts/hud.gd` | Swing meter, wind, minimap, scorecard, menus. |
| `scripts/sfx.gd` | Plays the sounds. |
| `shaders/` | How the ground, grass, trees, water and sky are drawn. |
| `tools/make_sounds.py` | Makes every sound effect with maths (Python + numpy). |
| `tools/make_bird_sounds.py` | Makes the bird calls the same way. |
| `tools/build_golfer.py` | Builds `assets/golfer.glb` (body, skeleton, clothes) from MakeHuman's free base mesh. |
| `tools/blender_clubs.py` | Blender script that models the smooth club heads in `assets/clubs.glb`. |
| `tools/autotest.gd` | A computer player that plays every hole to check they work. |

A good first file to read is `ball_physics.gd`: it's the heart of the game
and is about real physics you can check against a launch monitor.

## Building it yourself

In Godot: Project > Export > Windows > Export Project. You need Godot's
export templates (Editor > Manage Export Templates > Download).

To rebuild the golfer model you need the MakeHuman data folder
(`makehuman/data` from github.com/makehumancommunity/makehuman) and Python
with numpy and Pillow:

    python3 tools/build_golfer.py <path to makehuman/data> assets/golfer.glb
    blender -b --python tools/blender_clubs.py -- assets/clubs.glb

## Credits

See `CREDITS.txt`.
