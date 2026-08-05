## Everything a side can be trying to DO, and the single place a new haunt's win
## condition is added.
##
## [b]This file is the extension point[/b], and it is deliberately the same shape
## as [ItemEffects]: a goal is a tag on the [HauntDef] rather than a script, so the
## whole vocabulary is here and adding to it is mechanical.
##
## [codeblock]
##   1. const MY_GOAL := &"my_goal"              add the tag
##   2. add it to GOALS                          so authoring can validate it
##   3. one arm in is_met() and one in describe()
##   4. one arm in progress()                    what the HUD counts
##   5. an authoring rule in authoring_errors()  if it has one
## [/codeblock]
##
## Goals READ the simulation and never write to it. That is stricter than
## [ItemEffects], which mutates, and it is what lets a goal be asked after every
## single fact without any risk of it becoming one: a verdict is a question, and
## asking a question twice must give the same answer.
##
## [b]No randomness, ever[/b], for exactly the reason [ItemEffects] has none. A
## goal is evaluated inside a [code]_clt_*[/code] handler on every peer, and one
## that rolled its own die would decide the match differently on each of them.
class_name HauntGoal
extends RefCounted

## Destroy every foe of a named kind. Args: [code]foe[/code], a [FoeCatalog] id.
## Only meaningful against a foe the haunt spawned MORTAL — a stunned monster gets
## back up, so a slay goal aimed at one can never be met. Checked in
## [method authoring_errors].
const SLAY := &"slay"

## Still be here when the clock runs out. Args: none — the length is
## [member HauntDef.doom_rounds], because a doom belongs to the haunt rather than
## to one side of it.
##
## This is the goal with no verb. It is met by the ABSENCE of the other side's
## win, which is why it needs no progress of its own and why it is the natural
## second goal of any haunt whose first one is a task.
const OUTLAST := &"outlast"

## Every known tag. Authoring is validated against this, so `{"kind": &"slya"}` is
## a line of `--haunt` output rather than a side that can never win.
const GOALS: Array[StringName] = [SLAY, OUTLAST]


static func is_known(kind: StringName) -> bool:
	return GOALS.has(kind)


static func kind_of(goal: Dictionary) -> StringName:
	return StringName(goal.get("kind", &""))


## Whether this side has done what it came to do.
##
## [param context] carries everything a goal could need, exactly as
## [method ItemEffects.can_apply]'s does and for the same reason: a new goal that
## needs something else adds a key here instead of changing every call site.
## Keys: [code]board pawns items foes round doom_round[/code].
##
## Note what is NOT in that bag: the [HauntState] itself. A goal is handed the two
## numbers it needs rather than the object that holds them, so this file names
## nothing in the haunt layer above it — [HauntDef] asks these questions, and a
## goal that could ask back would be a cycle.
static func is_met(goal: Dictionary, context: Dictionary) -> bool:
	var foes: FoeRoster = context.get("foes")
	match kind_of(goal):
		SLAY:
			# Every one of them, not just the first. A haunt that spawns two of a
			# kind means two, and the goal should not have to say so twice.
			return foes != null and foes.all_slain(_foe_of(goal))
		OUTLAST:
			return int(context.get("round", 0)) > int(context.get("doom_round", 0))
	return false


## What the side is told it must do. One line, printed on the reveal card and kept
## in the HUD banner for the rest of the match — a haunt whose objective you have
## to remember is a haunt you lose to your own memory.
static func describe(goal: Dictionary) -> String:
	match kind_of(goal):
		SLAY:
			return "Destroy %s." % FoeCatalog.display_name(_foe_of(goal))
		OUTLAST:
			return "Let it finish what it started."
	return "—"


## How far along, for the banner. Empty when a goal has nothing to count — which
## [constant OUTLAST] has by construction, since its progress is the doom clock
## the banner already shows.
static func progress(goal: Dictionary, context: Dictionary) -> String:
	var foes: FoeRoster = context.get("foes")
	match kind_of(goal):
		SLAY:
			if foes == null:
				return ""
			var foe_id := _foe_of(goal)
			return "%d of %d down" % [foes.slain_count(foe_id), foes.count(foe_id)]
	return ""


static func _foe_of(goal: Dictionary) -> StringName:
	return StringName(goal.get("foe", &""))


## Authoring rules that belong to a particular goal rather than to haunts in
## general. Run by [method HauntDef.validation_errors], which has already checked
## that the tag itself is known.
static func authoring_errors(who: String, goal: Dictionary, def: HauntDef) -> Array[String]:
	var errors: Array[String] = []
	match kind_of(goal):
		SLAY:
			var foe_id := _foe_of(goal)
			if not FoeCatalog.has(foe_id):
				errors.append("%s must destroy unknown foe %s" % [who, foe_id])
				return errors
			if not def.spawns_foe(foe_id):
				# A goal aimed at something the haunt never puts on the board is a
				# side that wins the instant the haunt begins.
				errors.append("%s must destroy %s, which this haunt never spawns" % [
					who, foe_id])
			elif not def.spawns_mortal(foe_id):
				# THE STUN RULE, and the reason it is checked here. A foe that is only
				# ever stunned gets back up, so "destroy it" is a goal that can be
				# worked towards forever and never reached — and it looks exactly like
				# a hard haunt until somebody reads the table.
				errors.append("%s must destroy %s, which this haunt spawns unslayable; mark it mortal" % [
					who, foe_id])
	return errors
