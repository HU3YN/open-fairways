class_name Commentary
extends RefCounted
## Round 30: the commentary booth in championships. After each
## shot a short line, in the style of a TV golf broadcast, says what just
## happened: a big drive, a shot close to the flag, a lip-out, a birdie.
## Shown as a caption by BroadcastHud.show_booth. All lines are original
## and talk about the shot, never about the player's looks or feelings.
##
##     var c := Commentary.new()
##     var line := c.line("approach_close", {"ft": 6})

const LINES := {
	"drive_great": [
		"That's a big one, right down the middle.",
		"Struck beautifully, and it ran out a long way.",
		"Perfect position off the tee.",
		"You won't see many better drives than that today.",
	],
	"drive_good": [
		"Fairway found. Job done.",
		"In play and nicely placed.",
		"That's a sensible tee shot.",
		"Plenty of fairway to work with there.",
	],
	"tee_sand": [
		"Drifting... and that's found the sand.",
		"Into the fairway bunker. A tricky one from there.",
	],
	"tee_rough": [
		"Just off the fairway. The lie will tell us a lot.",
		"That's caught the rough. Not ideal.",
	],
	"water": [
		"Oh, that's wet.",
		"Splash. That one will cost a stroke.",
		"The water was always the danger, and it's found it.",
	],
	"oob": [
		"Out of bounds. That's a costly one.",
		"That's gone over the line. Stroke and distance.",
	],
	"approach_close": [
		"What a shot! Inside %d feet.",
		"Right at the flag. That's %d feet for birdie.",
		"Tremendous control. It's settled %d feet away.",
	],
	"approach_green": [
		"Safely on the putting surface.",
		"On the green. Two putts would be fine from there.",
		"That's found the green.",
	],
	"approach_sand": [
		"In the greenside bunker. A delicate one coming up.",
		"Just a touch heavy, and it's in the sand.",
	],
	"lip_out": [
		"Oh! How did that stay out?",
		"It lipped out! So close.",
		"Round the edge and out. Agonising.",
	],
	"pin_out": [
		"Off the flagstick! Inches from going in.",
		"It hit the pin and stayed out. Unlucky.",
		"Clattered the flag. That was nearly in.",
	],
	"pin_in": [
		"Off the pin and in! You can't plan that.",
		"It hit the flag and dropped! What a break!",
	],
	"record_drive": [
		"That's the longest drive of the career. %d yards!",
		"A new personal best off the tee. %d yards!",
	],
	"record_putt": [
		"From %d feet! The longest putt of the career!",
		"Never holed one that long before. %d feet!",
	],
	"lag_good": [
		"Beautiful pace on that one.",
		"Lag putting at its best. A tap-in left.",
	],
	"putt_short_miss": [
		"That one will sting.",
		"A short one missed. That hurts.",
	],
	"ace": [
		"In the hole! A hole in one!",
		"It's gone in! An ace, and the crowd erupts!",
	],
	"chip_in": [
		"Chip-in! What a moment!",
		"It's dropped! Holed from off the green!",
	],
	"long_putt": [
		"From all that way! What a putt!",
		"It's in! %d feet, and never in doubt.",
	],
	"eagle": [
		"Eagle! That's the shot of the day so far.",
		"An eagle! That will shake up the leaderboard.",
	],
	"birdie": [
		"In it goes. Birdie.",
		"That's a birdie, and well earned.",
		"Another one under par. Lovely stuff.",
	],
	"par_save": [
		"Par saved. That's an important one.",
		"Good up-and-down to keep the card clean.",
	],
	"bogey": [
		"A dropped shot there.",
		"Bogey. One to put behind you.",
	],
	"worse": [
		"That hole got away.",
		"A tough hole to forget. On to the next.",
	],
}

var _last := {}


## A line for `kind`, never the same as the last one for that kind. Any
## "%d" in the line is filled with args["ft"].
func line(kind: String, args := {}) -> String:
	var pool: Array = LINES.get(kind, [])
	if pool.is_empty():
		return ""
	var i := randi() % pool.size()
	if pool.size() > 1 and _last.get(kind, -1) == i:
		i = (i + 1) % pool.size()
	_last[kind] = i
	var s: String = pool[i]
	if s.contains("%d"):
		s = s % maxi(1, int(args.get("ft", 1)))
	return s
