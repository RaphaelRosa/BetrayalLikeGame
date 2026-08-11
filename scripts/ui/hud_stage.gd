## Which parts of the interface are on screen, and which of them are allowed to be
## on it at the same time.
##
## Before this existed, every overlay set its own [member CanvasItem.visible] the
## moment it had something to say, and nothing anywhere knew what else was already
## up. That works right until two of them want the middle of the screen — and they
## all do, because the middle of the screen is where anything worth looking at
## goes. A turn banner would wipe across a card somebody was reading, with a set of
## dice from the turn before still settling underneath it.
##
## So visibility is taken off the layers and given to one place:
##
## [codeblock]
##   a layer never shows itself.  It answers whether it HAS anything to show,
##   and this decides whether it gets the screen.
## [/codeblock]
##
## [b]Layers that can never coexist share a STACK, and a stack shows exactly one
## thing.[/b] That is the whole of the safety here, and it is structural rather than
## declared: the middle of the screen is one stack, so a turn banner and a curse
## roll and the end of the match cannot all be on it, not because a table says they
## must not but because there is one slot and the highest of them is in it. The
## first version of this file was a list of who-covers-whom, which is a rule you can
## forget to write down — and forgetting produced exactly the bug it was written to
## fix, twice.
##
## [b]Across stacks there is one knob, [enum Takes].[/b] A layer says whether being
## up takes the side panels with it ([constant Takes.TABLE]) or the entire screen
## ([constant Takes.SCREEN]). Covering is not the same as being drawn on top: the
## turn banner is drawn over the header and does not take it away, because a header
## that blinked out five times a round would be worse than the thing this was
## written to fix.
##
## Nothing here knows what a card or a banner IS. It is handed a node and a
## question, and asks the question.
class_name HudStage
extends Control

## Something was taken off the screen or put back on it. The composition root
## ([code]game_hud.gd[/code]) listens, because what being covered MEANS is a
## different answer for each layer: dice from a finished turn are gone for good,
## a card you have not finished reading comes back.
signal layer_changed(layer: StringName, shown: bool)

## What a layer takes off the screen while it is up.
enum Takes {
	NOTHING, ## Coexists with everything outside its own stack.
	TABLE, ## The side panels — the dice and the card — which belong to a turn.
	SCREEN, ## Everything. For the two moments that happen to the table, and the end.
}

## The four places something can be. A stack holds at most one visible thing, and
## that is the guarantee this file exists for.
const STACK_CHROME := &"chrome_stack"
const STACK_LEFT := &"left"
const STACK_RIGHT := &"right"
const STACK_CENTRE := &"centre"

## The side stacks, which is what [constant Takes.TABLE] means in one place rather
## than once per layer.
const SIDE_STACKS: Array[StringName] = [STACK_LEFT, STACK_RIGHT]

## The header, the turn menu, the satchel and the draft panel. The one layer that
## lives in the scene rather than being built in code, because its shape does not
## depend on its contents — the same line every other widget in this game is drawn
## along.
const CHROME := &"chrome"
## A roll on the table, on the left.
const DICE := &"dice"
## A drawn card on the right.
const CARD := &"card"
## A turn changing hands.
const BANNER := &"banner"
## The row of backs a room dealt face down.
const PICK := &"pick"
## The dungeon's dice: the count, the throw and the verdict.
const CURSE := &"curse"
## A half of the match beginning.
const HERALD := &"herald"
## The character sheet: a place you have gone.
const SHEET := &"sheet"
## The Esc menu: the match, set aside for a moment. Leave lives here, and
## Settings will.
const MENU := &"menu"
## The end of the match.
const RESULT := &"result"

## Every layer there is: which stack it sits in, and what it takes while it is up.
##
## [b]The ORDER of this array is three things at once[/b], and that is deliberate —
## one table cannot disagree with itself:
## [codeblock]
##   draw order          later is drawn over earlier
##   rank within a stack later wins the slot
##   tie-break across    later wins when two layers take the same amount
## [/codeblock]
##
## The middle of the screen is one stack and everything that wants it is in there,
## in the order it should win:
## [codeblock]
##   banner  a turn changing hands — the lowest, because it is the only one of
##           these that is merely news
##   pick    three backs the match has STOPPED for. Above the banner, and that
##           is a rule: a card is being shown to a seat and can wait, backs are
##           being asked of it. A seat that opens a door in the first second of
##           its own turn deals itself three cards while the banner announcing
##           that turn is still wiping.
##   curse   the dungeon's dice
##   herald  a half of the match beginning
##   sheet   somewhere you have gone
##   result  the end. Nothing outranks the end.
## [/codeblock]
const LAYERS: Array[Dictionary] = [
	{"id": CHROME, "stack": STACK_CHROME, "takes": Takes.NOTHING},
	# The dice keep their own side. [constant CURSE] is a verdict on the faces in
	# them and takes the table anyway — but it brings its OWN dice, so nothing is
	# ever hidden that the thing hiding it is talking about.
	{"id": DICE, "stack": STACK_LEFT, "takes": Takes.NOTHING},
	{"id": CARD, "stack": STACK_RIGHT, "takes": Takes.NOTHING},
	{"id": BANNER, "stack": STACK_CENTRE, "takes": Takes.TABLE},
	# NOTHING, unlike its neighbours: three backs in the middle of the screen do not
	# need the card on the right taken away, and that card is very often the one
	# whose room dealt them.
	{"id": PICK, "stack": STACK_CENTRE, "takes": Takes.NOTHING},
	{"id": CURSE, "stack": STACK_CENTRE, "takes": Takes.TABLE},
	{"id": HERALD, "stack": STACK_CENTRE, "takes": Takes.SCREEN},
	{"id": SHEET, "stack": STACK_CENTRE, "takes": Takes.SCREEN},
	# Above the sheet: Esc opens it from anywhere, including over the sheet, and
	# a menu that lost the slot to the thing it was opened over is a key that
	# sometimes does not work. Below the result — nothing outranks the end.
	{"id": MENU, "stack": STACK_CENTRE, "takes": Takes.SCREEN},
	{"id": RESULT, "stack": STACK_CENTRE, "takes": Takes.SCREEN},
]

var _nodes: Dictionary[StringName, CanvasItem] = {}
var _asks: Dictionary[StringName, Callable] = {}
var _shown: Dictionary[StringName, bool] = {}
## Which layers are children of this node. Not every layer is — see
## [method add_layer] — and the difference is what a layer's child index has to be
## counted against.
var _adopted: Dictionary[StringName, bool] = {}


static func build() -> HudStage:
	var stage := HudStage.new()
	stage.name = "HudStage"
	stage.set_anchors_preset(Control.PRESET_FULL_RECT)
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return stage


#region The table, read

static func _index_of(layer: StringName) -> int:
	for i in LAYERS.size():
		if LAYERS[i]["id"] == layer:
			return i
	return -1


static func _entry(layer: StringName) -> Dictionary:
	var at := _index_of(layer)
	return LAYERS[at] if at >= 0 else {}


static func stack_of(layer: StringName) -> StringName:
	return _entry(layer).get("stack", &"")


static func takes_of(layer: StringName) -> int:
	return int(_entry(layer).get("takes", Takes.NOTHING))

#endregion


## Puts [param node] under this stage's control. [param ask] is called to find out
## whether that layer has anything to show; it must be cheap and must not itself
## touch visibility.
##
## [param adopt] reparents the node here, which is what makes [constant LAYERS] the
## draw order as well as the ranking. Pass false for a layer that lives in the
## scene — it keeps its place in the tree and only its visibility is taken over.
func add_layer(layer: StringName, node: CanvasItem, ask: Callable, adopt: bool = true) -> void:
	assert(_index_of(layer) >= 0, "HudStage: %s is not a layer" % layer)
	_nodes[layer] = node
	_asks[layer] = ask
	_shown[layer] = node.visible
	if not adopt:
		return
	_adopted[layer] = true
	add_child(node)
	# Sorted by the table rather than by the sequence the caller happened to build
	# them in. A draw order that depends on the order of nine lines in another file
	# is a draw order somebody will eventually get wrong by adding a tenth.
	#
	# Counted over the ADOPTED layers only. A layer's place in the table is not its
	# child index here, because the chrome lives in the scene and takes no seat.
	var index := 0
	for entry in LAYERS:
		var other: StringName = entry["id"]
		if other == layer:
			break
		if _adopted.has(other):
			index += 1
	move_child(node, index)


## Asks every layer what it wants and settles who gets it. Cheap, idempotent, and
## safe to call from anywhere — which it has to be, because the answers change on
## signals from half a dozen different places.
func refresh() -> void:
	var wanted: Dictionary[StringName, bool] = {}
	for entry in LAYERS:
		var layer: StringName = entry["id"]
		var ask: Callable = _asks.get(layer, Callable())
		wanted[layer] = ask.is_valid() and bool(ask.call())

	# One slot per stack, and the LAST wanting member of each takes it. This is the
	# structural half: two layers in one stack cannot both be up, whatever anybody
	# writes anywhere else.
	var tops: Dictionary[StringName, StringName] = {}
	for entry in LAYERS:
		var layer: StringName = entry["id"]
		if wanted[layer]:
			tops[entry["stack"]] = layer

	# Then the one cross-stack knob. The winner is the last-ranked top taking the
	# most, and what it takes is stated once here rather than layer by layer.
	var claim := int(Takes.NOTHING)
	var claimant := &""
	for entry in LAYERS:
		var layer: StringName = entry["id"]
		if tops.get(entry["stack"], &"") != layer:
			continue
		if int(entry["takes"]) >= claim:
			claim = int(entry["takes"])
			claimant = layer

	for entry in LAYERS:
		var layer: StringName = entry["id"]
		var stack: StringName = entry["stack"]
		var show: bool = tops.get(stack, &"") == layer
		if show and layer != claimant:
			if claim == Takes.SCREEN:
				show = stack == stack_of(claimant)
			elif claim == Takes.TABLE:
				show = not SIDE_STACKS.has(stack)
		var node: CanvasItem = _nodes.get(layer)
		if node == null or not is_instance_valid(node):
			continue
		if bool(_shown.get(layer, false)) == show:
			continue
		_shown[layer] = show
		node.visible = show
		# After the node has been changed, not before: a listener that reacts by
		# withdrawing something is reacting to a screen that is already in the state
		# it was told about.
		layer_changed.emit(layer, show)


func is_shown(layer: StringName) -> bool:
	return bool(_shown.get(layer, false))


## Which layer is currently in the middle of the screen, or empty. There is at most
## one, by construction — which is the whole point, and is why this can be a single
## question rather than a list.
func centre() -> StringName:
	for entry in LAYERS:
		var layer: StringName = entry["id"]
		if entry["stack"] == STACK_CENTRE and is_shown(layer):
			return layer
	return &""


## The table agrees with itself.
##
## It is hand-written and meant to be edited, so the ways it can be got wrong are
## worth naming: a layer listed twice, a stack nobody named, and — the one that
## matters — a centre layer that takes NOTHING sitting above one that takes the
## screen, which would be a thing that wins the slot and then lets what it replaced
## keep the screen.
static func authoring_errors() -> Array[String]:
	var errors: Array[String] = []
	var seen: Dictionary[StringName, bool] = {}
	const STACKS: Array[StringName] = [STACK_CHROME, STACK_LEFT, STACK_RIGHT, STACK_CENTRE]
	for entry in LAYERS:
		var layer: StringName = entry["id"]
		if seen.has(layer):
			errors.append("%s is listed twice" % layer)
		seen[layer] = true
		if not STACKS.has(entry["stack"]):
			errors.append("%s sits in %s, which is not a stack" % [layer, entry["stack"]])
		if int(entry["takes"]) < 0 or int(entry["takes"]) > int(Takes.SCREEN):
			errors.append("%s takes something that is not a Takes" % layer)
	# Every stack that can hold more than one thing has to hold everything that can
	# want the middle — a centre-ish layer left in a stack of its own is a layer
	# that can coexist with the middle of the screen, which is the bug.
	for layer in [BANNER, PICK, CURSE, HERALD, SHEET, MENU, RESULT]:
		if stack_of(layer) != STACK_CENTRE:
			errors.append("%s wants the middle and is not in the centre stack" % layer)
	return errors
