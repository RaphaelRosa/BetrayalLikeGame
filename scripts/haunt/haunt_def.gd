## One hand-made haunt: what wakes up, what each side has to do about it, and how
## long they have. Content, not logic — the same contract [RoomDef], [ItemDef],
## [EventDef], [CurseDef] and [FoeDef] have.
##
## [codeblock]
##   tome         the story, read once when the reveal card comes up
##   spawns       what goes on the board, and where
##   goals        one per HauntSide — the whole of what winning means
##   doom_rounds  how many rounds the heroes get before the dungeon wins by default
## [/codeblock]
##
## [b]Nothing here crosses the wire.[/b] A haunt is named by the curse that broke
## the track ([member HauntCatalog.REVEAL]) and both of those are facts every peer
## already holds, so the reveal, the spawns, the goals and the doom are all
## derived. That is why a haunt can be an enormous change to the match and still
## add not one byte to the protocol.
##
## [b]Both sides must be able to win.[/b] A haunt is two goals, not one goal and a
## failure state, and [method validation_errors] refuses one that only names a
## side. That is the rule that keeps a haunt from being a puzzle with a timer.
class_name HauntDef
extends RefCounted

## Spawn somewhere the haunt names for itself.
##
## [constant WHERE_BREAKING] is the room the curse that broke the track was drawn
## in — the tabletop's "the omen room", and the reason the reveal feels like a
## consequence of where you were rather than a thing that happened to the table.
## [constant WHERE_ENTRANCE] is the way out, which is the other end of every
## escape and the fallback when there is no breaking room to speak of.
const WHERE_BREAKING := &"breaking_room"
const WHERE_ENTRANCE := &"entrance"
const WHERES: Array[StringName] = [WHERE_BREAKING, WHERE_ENTRANCE]

## The most rounds a haunt may be given. Not balance — a bound. Once the
## exploration cap is gone the doom is the ONLY thing that ends a match nobody
## wins, so a haunt authored without one, or with an absurd one, is a match the
## headless harness can never finish.
const MAX_DOOM_ROUNDS := 12

var id: StringName = &""
var display_name: String = "—"

## The story, read once. Shown to everybody, because there is no hidden
## information yet — see [HauntSide].
var tome: String = ""

## What goes on the board the moment the haunt begins. Each entry is
## [code]{"foe": StringName, "where": StringName, "mortal": bool, "count": int}[/code].
##
## Order matters and is part of the contract: [member Foe.foe_id] is spawn order,
## exactly as [member DungeonRoom.room_id] is placement order, so every peer walks
## this array once and arrives at the same ids.
var spawns: Array[Dictionary] = []

## One goal per [constant HauntSide.ALL], keyed by side. See [HauntGoal].
var goals: Dictionary[StringName, Dictionary] = {}

## Rounds the heroes get, counted from the round the haunt began in. Past it, the
## dungeon has outlasted them.
var doom_rounds: int = 4


static func from_dict(data: Dictionary) -> HauntDef:
	var def := HauntDef.new()
	def.id = data.get("id", &"")
	def.display_name = String(data.get("name", "—"))
	def.tome = String(data.get("tome", ""))
	def.doom_rounds = int(data.get("doom_rounds", 4))
	for spawn: Dictionary in data.get("spawns", []):
		def.spawns.append(spawn)
	for side: StringName in data.get("goals", {}):
		def.goals[side] = data["goals"][side]
	return def


#region Queries

func goal_of(side: StringName) -> Dictionary:
	return goals.get(side, {})


## How many of this foe the haunt puts on the board, across every spawn line.
func spawn_count(foe_id: StringName) -> int:
	var total := 0
	for spawn in spawns:
		if StringName(spawn.get("foe", &"")) == foe_id:
			total += maxi(1, int(spawn.get("count", 1)))
	return total


func spawns_foe(foe_id: StringName) -> bool:
	return spawn_count(foe_id) > 0


## Whether every one of this foe the haunt spawns can actually be destroyed.
##
## All of them, not any: a haunt that put down two and marked only one mortal has
## a slay goal that can never be met, and that is precisely the mistake worth
## catching in a table rather than in a playtest.
func spawns_mortal(foe_id: StringName) -> bool:
	var found := false
	for spawn in spawns:
		if StringName(spawn.get("foe", &"")) != foe_id:
			continue
		if not bool(spawn.get("mortal", false)):
			return false
		found = true
	return found


static func spawn_foe(spawn: Dictionary) -> StringName:
	return StringName(spawn.get("foe", &""))


static func spawn_where(spawn: Dictionary) -> StringName:
	return StringName(spawn.get("where", WHERE_BREAKING))


static func spawn_count_of(spawn: Dictionary) -> int:
	return maxi(1, int(spawn.get("count", 1)))


static func spawn_is_mortal(spawn: Dictionary) -> bool:
	return bool(spawn.get("mortal", false))

#endregion


func describe() -> String:
	var what: PackedStringArray = []
	for spawn in spawns:
		what.append("%dx %s" % [spawn_count_of(spawn), spawn_foe(spawn)])
	return "%s (%s, doom %d)" % [id, ", ".join(what) if not what.is_empty() else "no foes",
		doom_rounds]


## Authoring check, run by the `--haunt` harness. Everything here is a mistake
## that would otherwise reach a match as a side that cannot win, a monster that
## never appears, or a match that never ends.
func validation_errors() -> Array[String]:
	var errors: Array[String] = []
	if id == &"":
		errors.append("a haunt has no id")
	if display_name == "—":
		errors.append("%s has no name" % id)
	if tome.is_empty():
		# The one thing the table is told when the match changes shape. A haunt with
		# no tome reveals itself as a rules change and nothing else.
		errors.append("%s has no tome" % id)

	if doom_rounds < 1:
		errors.append("%s has a doom of %d rounds; the heroes need at least one" % [
			id, doom_rounds])
	elif doom_rounds > MAX_DOOM_ROUNDS:
		errors.append("%s has a doom of %d rounds; nothing over %d ever ends" % [
			id, doom_rounds, MAX_DOOM_ROUNDS])

	for spawn in spawns:
		var foe_id := spawn_foe(spawn)
		if not FoeCatalog.has(foe_id):
			errors.append("%s spawns unknown foe %s" % [id, foe_id])
		if not WHERES.has(spawn_where(spawn)):
			errors.append("%s spawns %s at unknown place %s" % [id, foe_id, spawn_where(spawn)])
		if int(spawn.get("count", 1)) < 1:
			errors.append("%s spawns %d of %s; use a positive count" % [
				id, int(spawn.get("count", 1)), foe_id])

	# BOTH SIDES, ALWAYS. A haunt that names only the heroes' goal is a puzzle the
	# dungeon cannot win and therefore one the heroes cannot lose; a haunt that
	# names only the dungeon's is a trap with no way out. Either way it is not a
	# game, and the shape of this table is the only place to say so.
	for side in HauntSide.ALL:
		var goal := goal_of(side)
		if goal.is_empty():
			errors.append("%s gives %s nothing to do" % [id, side])
			continue
		var kind := HauntGoal.kind_of(goal)
		if not HauntGoal.is_known(kind):
			errors.append("%s gives %s unknown goal %s" % [id, side, kind])
			continue
		errors.append_array(HauntGoal.authoring_errors("%s's %s" % [id, side], goal, self))
	for side: StringName in goals:
		if not HauntSide.is_known(side):
			errors.append("%s names unknown side %s" % [id, side])
	return errors
