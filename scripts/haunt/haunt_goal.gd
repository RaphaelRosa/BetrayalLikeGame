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
##   4. one arm in progress()                    what [MatchResult] counts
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

## Leave nobody on the heroes' side alive. Args: none — who the heroes are is a
## question about the match rather than about the goal.
##
## The dungeon's counterpart of [constant SLAY], and the reason it is a separate
## kind rather than a slay goal pointed the other way: a monster is destroyed and
## a piece is dead, and those are two different words in two different rosters.
## It is met by an EMPTY board of living heroes, so it inherits the same refusal
## [method FoeRoster.all_slain] makes — a table with nobody on the heroes' side
## has not been slaughtered, it has not been dealt with at all.
const SLAUGHTER := &"slaughter"

## Every known tag. Authoring is validated against this, so `{"kind": &"slya"}` is
## a line of `--haunt` output rather than a side that can never win.
const GOALS: Array[StringName] = [SLAY, OUTLAST, SLAUGHTER]


static func is_known(kind: StringName) -> bool:
	return GOALS.has(kind)


static func kind_of(goal: Dictionary) -> StringName:
	return StringName(goal.get("kind", &""))


## Whether this side has done what it came to do.
##
## [param context] carries everything a goal could need, exactly as
## [method ItemEffects.can_apply]'s does and for the same reason: a new goal that
## needs something else adds a key here instead of changing every call site.
## Keys: [code]board pawns items foes round doom_round[/code], and optionally
## [code]sides[/code] — see [method _side_of].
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
			return foes != null and foes.all_slain(foe_of(goal))
		OUTLAST:
			return int(context.get("round", 0)) > int(context.get("doom_round", 0))
		SLAUGHTER:
			var heroes := _heroes(context)
			# Nobody left to kill is not the same as having killed everybody, exactly
			# as a slay goal aimed at something never spawned is not already met.
			if heroes.is_empty():
				return false
			for pawn in heroes:
				if not pawn.is_dead():
					return false
			return true
	return false


## Which side has won, or empty while it is still a match. The whole of the
## match's ending, asked after every single fact by
## [method MatchController._server_check_verdict].
##
## [b]A pure function of the two goals and the bag[/b], and it lives here rather
## than on the controller for the reason the goals themselves do: it reads the
## simulation, writes nothing, and is the one piece of this layer whose behaviour
## is a four-way matrix — heroes standing or not, against whichever kind each side
## holds. A rule that can only be exercised by playing a match to the right ending
## is a rule with no test behind it, and this one bends twice.
##
## [b]The living are asked first[/b], and that ordering is a rule. A blow that
## destroys the last monster and kills the last hero in the same exchange is a
## win: somebody got there, and it cost everything. Asking the dungeon first would
## make the same exchange a loss, which is a different game.
##
## That argument is about a goal somebody DID something to meet, though, and it
## does not carry to one nobody had to. So there are two bends below and both bend
## around the same word — annihilation.
static func winner(heroes_goal: Dictionary, dungeon_goal: Dictionary,
		context: Dictionary) -> StringName:
	var heroes_stand := false
	for pawn in _heroes(context):
		if not pawn.is_dead():
			heroes_stand = true
			break

	# A dead table cannot be the one still standing at the end. [constant OUTLAST]
	# is met by a number and asks nothing about who is alive to see it, which was
	# harmless while only the dungeon ever held it; handed to the living it would
	# make a wiped-out table win its own doom round.
	if heroes_stand or kind_of(heroes_goal) != OUTLAST:
		if is_met(heroes_goal, context):
			return HauntSide.HEROES

	# Nobody left on their feet loses the night, whatever the dungeon came here to
	# do — the safety net for a haunt whose own goal is a clock rather than a kill.
	# It stands down for one that says this itself, because [constant SLAUGHTER]
	# says it more carefully than this line can: it refuses a table with nobody in
	# it, and this line would hand that table over. A goal answered one line below
	# it is a goal that decides nothing.
	if not heroes_stand and kind_of(dungeon_goal) != SLAUGHTER:
		return HauntSide.DUNGEON
	if is_met(dungeon_goal, context):
		return HauntSide.DUNGEON
	return &""


## What the side is told it must do. One line, printed on the reveal herald and
## again on the ending — a haunt whose objective you have to remember is a haunt
## you lose to your own memory.
##
## [param side] is WHO IS BEING TOLD, and it earns its place on exactly one goal so
## far. [constant OUTLAST] is the dungeon's patience in one haunt and the living's
## endurance in the next, and the sentence that suits the first is an instruction
## to give up in the second. Every call site already had the side in its hand.
## Absent, it answers in the voice the goal is most often asked in.
static func describe(goal: Dictionary, side: StringName = &"") -> String:
	match kind_of(goal):
		SLAY:
			return String(TranslationServer.translate(&"Destroy %s.")) \
					% FoeCatalog.display_name(foe_of(goal))
		OUTLAST:
			if side == HauntSide.HEROES:
				return String(TranslationServer.translate(&"Still be standing when it is finished."))
			return String(TranslationServer.translate(&"Let it finish what it started."))
		SLAUGHTER:
			return String(TranslationServer.translate(&"Leave nobody standing."))
	return "—"


## How far along, printed under the goal on [MatchResult]. Empty when a goal has
## nothing to count — which [constant OUTLAST] has by construction, since its
## progress is the doom clock the header counted all match.
static func progress(goal: Dictionary, context: Dictionary) -> String:
	var foes: FoeRoster = context.get("foes")
	match kind_of(goal):
		SLAY:
			if foes == null:
				return ""
			var foe_id := foe_of(goal)
			return String(TranslationServer.translate(&"%d of %d down")) \
					% [foes.slain_count(foe_id), foes.count(foe_id)]
		SLAUGHTER:
			if context.get("pawns") == null:
				return ""
			var heroes := _heroes(context)
			var down := 0
			for pawn in heroes:
				if pawn.is_dead():
					down += 1
			return String(TranslationServer.translate(&"%d of %d down")) \
					% [down, heroes.size()]
	return ""


## The foe a goal names, or empty for one that names none. Public because the
## server builds the AI's shortlist of swings worth taking out of it — see
## [method MatchController._swings_worth_taking].
static func foe_of(goal: Dictionary) -> StringName:
	return StringName(goal.get("foe", &""))


## Every piece on the heroes' side, in seat order. Empty when the bag carries no
## roster, which is the honest answer rather than a crash: a goal is asked after
## every single fact and must never be the thing that stops one landing.
static func _heroes(context: Dictionary) -> Array[Pawn]:
	var out: Array[Pawn] = []
	var pawns: PawnRoster = context.get("pawns")
	if pawns == null:
		return out
	for pawn in pawns.pawns:
		if _side_of(context, pawn.slot_id) == HauntSide.HEROES:
			out.append(pawn)
	return out


## The same answer [method HauntState.side_of] gives, asked of the array rather
## than of the object that holds it — a goal names nothing in the haunt layer
## above it, so the sides arrive in the bag like the two doom numbers do.
##
## [b]Absent means everybody is a hero[/b], which is exactly what that array says
## today: every entry is [constant HauntSide.HEROES] and no reveal names a
## traitor. The day one does, this key is what the bag grows, and this is the only
## line in this file that has to be true for it.
static func _side_of(context: Dictionary, slot_id: int) -> StringName:
	var sides: Array = context.get("sides", [])
	if slot_id < 0 or slot_id >= sides.size():
		return HauntSide.HEROES
	return StringName(sides[slot_id])


## Authoring rules that belong to a particular goal rather than to haunts in
## general. Run by [method HauntDef.validation_errors], which has already checked
## that the tag itself is known.
static func authoring_errors(who: String, goal: Dictionary, def: HauntDef) -> Array[String]:
	var errors: Array[String] = []
	match kind_of(goal):
		SLAY:
			var foe_id := foe_of(goal)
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
		SLAUGHTER:
			if def.spawns.is_empty():
				# The counterpart of a slay goal aimed at something never spawned. A
				# haunt that puts nothing on the board has handed this side a job with
				# no hands to do it with, and it would read as a very slow doom.
				errors.append("%s must leave nobody standing, with nothing spawned to do it" % who)
	return errors
