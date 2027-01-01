# Open Fairways

An original 3D golf game made with Godot 4. It has four courses, rounds of
9 or 18 holes, a championship season with four original majors, a three-click swing meter, a realistic golfer, wind, spin, and ball physics
based on real carry distances.

Everything is made from scratch for this project: the courses, the golfer,
the trees, the sounds and the menus. Nothing is copied from another game.

![Open Fairways](screenshots/round6/golden_hour_sun_shafts.png)

> **Beta (January 1, 2027).** This is the first beta. It's fully playable, but
> expect rough edges and please report anything odd. New in this beta: a
> Driving range and a Short game mode, cart rides to your ball (also in
> championships), a calmer HUD with at most three prompts (hold H for every
> control), crowd reactions and celebrations, landing and putt cameras, a
> birdie card, a Low graphics setting for slow laptops, and a Mac version for
> Apple-chip Macs. Not yet tested on a real Windows PC, a real Mac or a real
> controller.

## Download and play

The ready-to-play builds are in the [`builds/`](builds) folder:

- **Windows:** [`builds/OpenFairways-windows.zip`](builds/OpenFairways-windows.zip)
- **Linux:** [`builds/OpenFairways-linux.zip`](builds/OpenFairways-linux.zip)
- **macOS (Apple chip: M1, M2 and later):** [`builds/OpenFairways-macOS-apple-chip.zip`](builds/OpenFairways-macOS-apple-chip.zip). It doesn't run on older Intel Macs; a version for both kinds of Mac is too big for GitHub's 100 MB file limit, so it isn't in `builds/`.

On GitHub, open the zip and press the download button (the arrow at the top
right of the file view). More pictures are in [`screenshots/`](screenshots).

### Windows

1. Unzip `OpenFairways-windows.zip` anywhere.
2. Double-click `OpenFairways.exe`.
3. Choose a mode on the top row, pick a course or an event, then press Play.

Windows may show a "Windows protected your PC" box the first time, because the
exe isn't signed. Click "More info", then "Run anyway".

Graphics has four levels. Ultra (best on a strong graphics card) adds bounced light, longer and sharper shadows, smoother edges and the densest grass. High is the middle ground. If it runs slowly, choose Balanced. If Balanced is still slow (an older laptop), choose Low: the same world as Balanced, drawn at a lower resolution and scaled up, so it looks softer but runs faster; menus and text stay sharp.

**Laptops.** On a laptop with built-in graphics (Intel Iris or UHD, AMD
Radeon Graphics) the game sets itself up the first time you start it: it
switches to the lighter OpenGL renderer and restarts once, so the screen
may flash. It remembers this with a small `override.cfg` file next to the
exe (delete it to undo). It then runs in laptop mode: two sun-shadow passes
instead of four and sun shadows that end 150 m out, 2x edge smoothing,
lighter tree models and thinner grass far from the camera, and the 3D
picture drawn at a slightly lower resolution (never below 70 %) only while
the laptop can't keep up, then back to full resolution. Menus and text stay
sharp. You no longer need the `--rendering-method gl_compatibility` line.

Light sets the time of day: Midday, Morning or Golden hour (low warm sun, long shadows and sun shafts through the trees on Ultra).

Around every hole the course is alive: clouds drift, gusts roll across the grass and trees, other groups play the next hole over, carts drive the paths, greenkeepers mow and sprinklers spray, there's a clubhouse, houses and a far-off town, butterflies and falling leaves, and boats and gulls out at sea on Halcyon Bluffs. Lower graphics levels show less of it.

### Linux

Unzip `OpenFairways-linux.zip`, then run `./OpenFairways.x86_64` (you may need
`chmod +x OpenFairways.x86_64` first).

### macOS

1. Unzip `OpenFairways-macOS-apple-chip.zip` (double-click it). In the
   `OpenFairways` folder you get `Open Fairways.app`.
2. Move it to your Applications folder if you like.
3. The first time, open it like this, because the app isn't signed by an
   Apple developer account:
   - Right-click (or Control-click) `Open Fairways.app`, choose Open, then
     Open again in the box that appears.
   - If macOS only offers "Move to Trash" or "Done", click Done, then open
     System Settings > Privacy & Security, scroll down to the line about
     "Open Fairways" and click Open Anyway, then Open.
4. After that it opens with a normal double-click.

On a Mac with an Apple chip (M1, M2 and later) the game runs on the full
renderer (Metal) in laptop mode. On an Intel Mac it switches to the lighter
OpenGL renderer each time it starts, so the screen may flash once.

### From the source

Open `project.godot` in Godot 4.7 and press Play (F5).

## Controls

| Action | Keyboard / mouse | Gamepad |
| --- | --- | --- |
| Swing | Click (Space or left mouse) to start, click to set power, click on the line | A, A, A |
| Aim | A / D or arrow keys, or drag with right mouse | Left stick / D-pad |
| Club | Q / E or mouse wheel (on the green: putt range) | LB / RB |
| Spin | W / S (top spin, back spin) | D-pad up / down |
| Shape | Z draw / X fade (press again for straight) | LT / RT |
| Shot type | F (normal, low punch, or a high flop with the wedges) | Right stick up |
| Yardage book | Hold V | Hold right stick down |
| Landing view | C (press again: how the ball sits) | Y |
| Replay | R | B |
| Gimme | G (free play, inside 2 feet) | Left stick click |
| Next target | N (driving range) | Left stick click |
| Mulligan | M (free play) | Pause menu |
| Unplayable | U | Pause menu |
| Pick up | K (Stableford) | |
| Caddie tips | T (free play) | Right stick click |
| Scorecard | Tab | Back / View |
| Speed up the ball | Hold Space while it flies | Hold A |
| Pause | Esc or P | Start / Menu |
| Controls card | H or F1 (tap to open or close, or hold to look and let go) | X |
| Fullscreen | F11 (also in Settings) | |

Free roam, in the cart: W / S (RT / LT) drive, A / D (left stick) steer,
hold G (RB) to drive to your ball, M (left stick click) the course map,
B (LB) the horn, N (Y) the next hole, Space (A) to play the shot or skip a
cart ride. In every menu, A picks and B backs out; the start menu's
Controls button shows all of these on one card, with tips for a first round.

On screen, a slim bar at the foot of the screen shows only the two or three
keys the moment needs (aiming: swing, aim and club; putting: putt, aim and
length; in the cart: drive, steer and drive to your ball), with a small
"H Controls" tag for the rest. After you use a controller the bar shows its
buttons instead, and the keys again once you touch the keyboard or mouse.
Your very first round shows one short tip on how to swing, which fades by
itself; the caddie's line fades after ten seconds. In photo mode, H steps
from the short key line to every key and then hides it.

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

Each click counts where the marker was at the moment you clicked, even if
the game is running slowly. A second click within a split second (a double
click) is ignored, and the click that closes the controls panel or a menu
never starts a swing. The bar flashes and clicks to show each click landed.

The lie matters: rough takes distance and spin off, sand takes more, and you
can't hit the driver off the ground. Some balls in the rough sit up (almost a
fairway lie), some come out as fliers; now and then one on the fairway finishes
in an old divot and comes out lower with less spin. A draw or fade with a long
club is harder to time: mistime it and it curves more than a straight swing.
Back spin makes a wedge check up on the green; top spin lets it run.

On the green you have a putter with five ranges and a grid that shows the
slope. The club card reads the putt: how far the hole sits uphill or downhill,
how long the putt plays and how much it breaks. The putt line shows most of
the roll on Easy, two thirds on Standard and less on Tour. Settings > Putting
aids sets the full read, the grid and read without the line, or none.

## The courses

Each course is built on the classic formats of a different kind of big
championship, using generic golf-design templates (no real course is copied):

- **Halcyon Bluffs** (par 71, 6,941 yd): firm clifftop links. Small, deep pot
  bunkers (some right in the fairway), wind, blind tee shots over ridges, a
  Redan par 3 (a diagonal green falling away to the back left), a Biarritz par
  3 (a long green with a swale through the middle), a Punchbowl green, a tiny
  "postage stamp" par 3 ringed by pot bunkers (Lantern Hill, 7th), a drivable
  par 4, a cliff-top par 3 carrying an ocean inlet to a green on the far
  headland (Low Tide, 15th), a long par 4 hugging the cliff edge along an old
  stone wall (Cliff Walk, 17th) and a burn crossing the 18th.
- **Cedar Hollow** (par 72, 7,485 yd): an inland invitational. Tree-lined
  doglegs, quick sloping greens and a back nine where water decides it: a long
  par 4 with a pond by the green, a short par 3 over a creek with a bank of
  flowering shrubs behind the green (Kingfisher, 12th), two reachable
  par 5s with water in front and a par 3 over a pond.
- **Sunstone Canyon** (par 70, 7,530 yd): a national-open setup in the desert.
  Narrow fairways, punishing rough, long par 4s, a 245-yard par 3, a drivable
  par 4, a Redan, and a Cape hole where you choose how much water to carry.
- **Ironwood Ridge** (par 72, 7,730 yd): big mountain parkland among tall pines.
  Long par 4s, big drops from the tees, a Cape hole, a drivable par 4 with water
  by the green (Snowmelt, 6th), an island-green par 3 with a timber bulkhead and
  a footbridge (Cold Spring, 12th) and snow-capped peaks on the horizon.

Every hole now has back, middle and forward tee pads with markers and a tee
sign showing a map of the hole, a first cut of rough, closely mown chipping
areas around the greens, greens with tiers and false fronts, bunkers placed
where drives land, yardage markers, hazard stakes and cart paths with
footbridges. Hole designs follow general design principles (strategy, angles,
risk and reward), written up in `notes/round7-design-principles.md`. No real
course or hole is copied.

Each hole opens with a hole card (number, par, yardage, a map and a tip). After every tee shot a stat line shows carry, total, ball speed and height, and the end of a round shows your stats.

## Modes

The MODE row at the top of the start menu steps through these; a line under
it says what each one is.

| Mode | What it is |
| --- | --- |
| Free play: play a round | 18 holes, the front 9 or the back 9 on any course, for 1 to 4 players, stroke play or Stableford. Counts for your records; a round can be carried on later. |
| Championship | The Four Crowns (below). |
| Driving range | The long game. Each course has its own range: a grass tee line with mats in the bays beside you, a pyramid of balls, side nets, and target greens with coloured flags and distance boards at 50, 100, 150, 200, 250 and 300 yards. Hit as many balls as you like with any club (Q / E); after each ball a small read-out shows carry, total, ball speed, launch angle, peak height, curve and how far off line it finished, with the shot tracer in the air. N (left stick click, or Next target in the pause menu) moves to the next target and picks the club for it. Nothing is scored; your longest carry goes on the Records page. |
| Short game | Chips, pitches and putts around any green: keys 1 to 4 pick 100 yards, 50 yards, a chip from just off the green or a 20-foot putt, N the next hole. Every ball comes back to the same spot. |
| Match play | One against one, hole by hole, with a computer rival. |
| Challenges | Five balls at one target: closest to the pin on a par 3, or the longest drive on a par 5. Your best on each course is kept. |
| Free roam | Drive a cart round the course and play any hole you like. Nothing is scored. |
| Records | Your bests on every course, your career, the championships, the range and your achievements. |

## Championship mode

Pick **Championship** on the start screen (the top row) to play for the
**Four Crowns**, four original championships played in season order:

| Championship | Course | Trophy |
| --- | --- | --- |
| The Founders Invitational | Cedar Hollow | the Founders Bowl |
| The Summit Championship | Ironwood Ridge | the Summit Shield |
| The Seaboard Open | Halcyon Bluffs | the Lighthouse Trophy |
| The Continental Championship | Sunstone Canyon | the Continental Spire |

Win all four to hold the Four Crowns. The card on the right of the start
screen shows which you have won and your best finishes.

- **Length:** *Final round* is 18 holes on Championship Sunday, starting a
  couple of shots off the lead. *Quick 9* is Sunday's back nine. *Full event*
  is four rounds of 18 with a cut (top 24 and ties) after round two.
- **Field:** Amateur, Pro or Legend. About forty invented golfers play the
  same holes as you; their scores are simulated hole by hole as you go.
- **Championship setup:** tougher pin positions near the edges of the
  greens (a new set each round), slightly steeper greens and more wind.
- **On the course:** a live leaderboard, a news ticker with the field's
  birdies and bogeys, your caddy's advice for every shot ("152 to the pin,
  plays 160 into the wind. Smooth 8-iron, about 93%."), crowds lining the
  holes and a caddy at your side. Fans drink beer and water, eat hot dogs,
  shuffle about and walk between holes, and marshals raise QUIET signs while
  you set up.
- **The big moments:** the gallery goes quiet and leans in while a putt
  tracks at the hole, an "ooooh" building as it closes in; a long putt or
  chip that drops brings a roar sized to the moment (polite applause for a
  tap-in par, a big two-wave roar for an eagle), a lip-out an "oh... awww".
  Your golfer thrusts a fist in the air, points to the gallery or waves; a
  bogey drops his head. The caddy throws both arms up for an eagle, offers
  a high five, points out the line before long putts and has a word for you
  on the next tee. Galleries on other holes roar now and then; in free play
  other groups' spectators clap far off.
- **A clean screen:** the panels fade out during the hole flyover, during
  your swing only the club card and power bar stay, and in ball flight the
  screen is clear so you can watch the ball.
- A tie for the lead goes to a sudden-death playoff on the 18th. Win and the
  trophy is presented on the green.

Your titles and best finishes are saved with the settings.

Each course is built from a fixed seed, so it is the same every time you play.

## How it works (for when you want to learn)

Open the folder in Godot 4.7 (free from godotengine.org) and press F5 to run
it. Every script has comments. The main pieces:

| File | What it does |
| --- | --- |
| `scripts/main.gd` | Starts the game, shows the start menu, saves settings. |
| `scripts/perf.gd` | Laptop mode: spots built-in graphics, picks the lighter renderer, adjusts the 3D resolution to the frame rate. |
| `scripts/start_menu.gd` | The start screen with the course preview behind it. |
| `scripts/game.gd` | The round: holes, turns, the swing, scoring. A state machine. |
| `scripts/course_catalog.gd` | The four courses: hole lengths, pars, colours, trees. |
| `scripts/championship.gd` | Championship mode: the four events, the invented field, the hole-by-hole field simulation, the cut, playoffs and saved progress. |
| `scripts/broadcast_hud.gd` | Championship HUD: live leaderboard, tee captions, news ticker, caddy advice line. |
| `scripts/results_screen.gd` | End of a championship round or event: standings, the Four Crowns. |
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
| `scripts/camera_rig.gd` | Aim, flight, landing and flyover cameras, eased by a damped spring so every move starts and stops smoothly. |
| `scripts/hud.gd` | Swing meter, wind, minimap, scorecard, menus. |
| `scripts/sfx.gd` | Plays the sounds. |
| `shaders/` | How the ground, grass, trees, water and sky are drawn. |
| `tools/make_sounds.py` | Makes every sound effect with maths (Python + numpy). |
| `tools/make_bird_sounds.py` | Makes the bird calls the same way. |
| `tools/make_moment_sounds.py` | Makes the gallery's "ooh", roars, lip-out and gasp, the cup rattle and the flushed-strike crack the same way. |
| `tools/build_golfer.py` | Builds `assets/golfer.glb` (body, skeleton, clothes) from MakeHuman's free base mesh. |
| `tools/blender_clubs.py` | Blender script that models the smooth club heads in `assets/clubs.glb`. |
| `tools/autotest.gd` | A computer player that plays every hole to check they work. |
| `tools/input_test.gd` | Checks the swing clicks: double clicks, click timing, clicks on the controls panel. |
| `tools/menu_nav_test.gd` | Drives every menu page, Settings and the pause menu with key and pad events; every setting saves and loads. |
| `tools/bounce_probe.gd` | Counts hops, small bounces and sharp turns as the ball lands and rolls. |

Command-line options for testing (start a championship straight away, let
the game play itself, save screenshots) are listed at the top of
`scripts/main.gd`, for example
`godot --path . -- --championship 1 --length 1 --autoplay`. Add
`--seconds 100 --frametimes` to print how long frames take in each part of
a shot, with the draw calls and triangles. `--autoplay --hold --breakdown`
switches parts of the picture off one at a time and prints what each
costs; `--laptop` and `--desktop` force laptop mode on or off.

A good first file to read is `ball_physics.gd`: it's the heart of the game
and is about real physics you can check against a launch monitor.

## Building it yourself

In Godot: Project > Export > Windows (or Linux or macOS) > Export Project. You need Godot's
export templates (Editor > Manage Export Templates > Download).

To rebuild the golfer model you need the MakeHuman data folder
(`makehuman/data` from github.com/makehumancommunity/makehuman) and Python
with numpy and Pillow:

    python3 tools/build_golfer.py <path to makehuman/data> assets/golfer.glb
    blender -b --python tools/blender_clubs.py -- assets/clubs.glb

## Credits

See `CREDITS.txt`.
