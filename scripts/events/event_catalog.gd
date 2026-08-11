## The hand-made event cards. Content, not logic.
##
## Must be byte-identical on every peer: the network layer only ever ships event
## *ids* and an outcome index, never card data — the same contract [RoomCatalog]
## has for rooms and [ItemCatalog] has for items.
##
## A namespace like [NetConfig] rather than an autoload, so it can be used from
## anywhere with no initialization-order concerns.
##
## Run [code]--events[/code] after editing: it validates every entry here, and
## every rung of every ladder, before it checks anything else.
##
## [b]Events come back.[/b] A resolved card goes to the bottom of the deck, so
## the deck never runs dry and a long match sees the same room-shock twice. That
## is the opposite of [CurseCatalog], where the whole point is that there are
## only ever so many.
class_name EventCatalog
extends RefCounted

## Order is irrelevant — [CardDeck] shuffles it from the match seed.
##
## The ladders are written against the die: a roll of N dice averages N, so a
## seat with a trait of 4 and nothing in its satchel lands on the middle rung
## about as often as not. A rung at 6 is a good roll and one at 8 is a very good
## one.
const EVENTS: Array[Dictionary] = [
	{
		"id": &"cold_draught", "name": "A Cold Draught",
		"blurb": "Something on the other side of the wall exhales.",
		"trait": Traits.NERVE, "situation": &"luck",
		"outcomes": [
			{"at": 0, "text": "It gets into your bones and stays there.",
				"shift": {Traits.NERVE: -1}},
			{"at": 3, "text": "You stand very still until it passes."},
			{"at": 6, "text": "You find the crack, and what is written beside it.",
				"shift": {Traits.WITS: 1}},
		],
	},
	{
		"id": &"rats", "name": "Something In The Straw",
		"blurb": "It was not asleep. It was waiting to see what you would do.",
		"trait": Traits.MIGHT, "situation": &"combat",
		"outcomes": [
			{"at": 0, "text": "It goes for the soft parts and gets some.",
				"shift": {Traits.MIGHT: -1}},
			{"at": 4, "text": "You put a boot through it and it decides against."},
			{"at": 7, "text": "You kill it, and it was carrying somebody's things.",
				"item": true},
		],
	},
	{
		"id": &"rotten_floor", "name": "Rotten Boards",
		"blurb": "The floor here has been holding its breath for a hundred years.",
		"trait": Traits.SPEED, "situation": &"climb",
		"outcomes": [
			{"at": 0, "text": "You go through to the knee and come up wrong.",
				"shift": {Traits.SPEED: -1}},
			{"at": 3, "text": "You catch the joist and haul yourself off it."},
			{"at": 6, "text": "You cross it lightly, and take what fell through before you.",
				"item": true},
		],
	},
	{
		"id": &"whispering_wall", "name": "The Whispering Wall",
		"blurb": "Names, mostly. One of them is nearly yours.",
		"trait": Traits.WITS, "situation": &"lore",
		"outcomes": [
			{"at": 0, "text": "You listen too long and cannot stop hearing it.",
				"shift": {Traits.NERVE: -1}},
			{"at": 4, "text": "You make out nothing and are glad of it."},
			{"at": 7, "text": "You make out enough. The dungeon is smaller than it looks.",
				"shift": {Traits.WITS: 1}},
		],
	},
	{
		"id": &"locked_strongbox", "name": "A Strongbox",
		"blurb": "Iron, and somebody else's initials.",
		"trait": Traits.WITS, "situation": &"lock",
		"outcomes": [
			{"at": 0, "text": "The lock takes a finger's worth of skin and stays shut.",
				"shift": {Traits.MIGHT: -1}},
			{"at": 3, "text": "It will not open, and you will not carry it."},
			{"at": 5, "text": "It opens.", "item": true},
		],
	},
	{
		"id": &"guttering_sconce", "name": "The Sconce Gutters",
		"blurb": "You have a moment to decide what to look at.",
		"trait": Traits.NERVE, "situation": &"search",
		"outcomes": [
			{"at": 0, "text": "The dark arrives before you are ready for it.",
				"shift": {Traits.NERVE: -1}},
			{"at": 3, "text": "You get your bearings before it goes out."},
			{"at": 6, "text": "In the last of the light you see where somebody hid something.",
				"item": true},
		],
	},
	{
		"id": &"hanging_rope", "name": "A Rope, Still Swinging",
		"blurb": "Whoever used it was here recently, or the air here never settles.",
		"trait": Traits.NERVE, "situation": &"luck",
		"outcomes": [
			{"at": 0, "text": "You look up. You should not have looked up.",
				"shift": {Traits.NERVE: -1}},
			{"at": 4, "text": "You cut it down and coil it out of the way."},
			{"at": 7, "text": "You cut it down and keep it. Rope is rope.", "item": true},
		],
	},
	{
		"id": &"the_stair_that_isnt", "name": "The Stair That Is Not There",
		"blurb": "You have already taken the step before you notice.",
		"trait": Traits.SPEED, "situation": &"escape",
		"outcomes": [
			{"at": 0, "text": "You land badly and the room laughs about it.",
				"shift": {Traits.SPEED: -1, Traits.NERVE: -1}},
			{"at": 3, "text": "You get a hand to the wall in time."},
			{"at": 6, "text": "You ride it down and come up steadier than you went in.",
				"shift": {Traits.NERVE: 1}},
		],
	},
	{
		"id": &"debt_collector", "name": "Somebody Else's Debt",
		"blurb": "A hand out of the dark, palm up, patient.",
		"trait": Traits.MIGHT, "situation": &"defence",
		"outcomes": [
			{"at": 0, "text": "You pay it. You did not have it to pay.",
				"shift": {Traits.MIGHT: -1}},
			{"at": 4, "text": "You stare it down and it withdraws to think."},
			{"at": 7, "text": "You take the hand off at the wrist, and what it was holding.",
				"item": true},
		],
	},
	{
		"id": &"black_water", "name": "Black Water",
		"blurb": "Ankle-deep, and warmer than it has any business being.",
		"trait": Traits.MIGHT, "situation": &"climb",
		"outcomes": [
			{"at": 0, "text": "It takes your footing and some of your strength with it.",
				"shift": {Traits.MIGHT: -1}},
			{"at": 3, "text": "You wade it and shake most of it off."},
			{"at": 6, "text": "You wade it, and something knocks against your shin on the way.",
				"item": true},
		],
	},
	{
		"id": &"a_face_you_know", "name": "A Face You Know",
		"blurb": "It is on the wall, and it was not painted from life.",
		"trait": Traits.NERVE, "situation": &"lore",
		"outcomes": [
			{"at": 0, "text": "You recognise it. That is the whole of the problem.",
				"shift": {Traits.NERVE: -1, Traits.WITS: -1}},
			{"at": 4, "text": "You put your back to it and keep it there."},
			{"at": 7, "text": "You look at it properly, and it is only paint.",
				"shift": {Traits.NERVE: 1}},
		],
	},
	{
		"id": &"a_second_wind", "name": "A Second Wind",
		"blurb": "Clean air from somewhere. There is no reason for it and you take it anyway.",
		"outcomes": [
			{"at": 0, "text": "You breathe, and it is the first proper breath since the gate.",
				"shift": {Traits.NERVE: 1}},
		],
	},
]

static var _by_id: Dictionary[StringName, EventDef] = {}
static var _all: Array[EventDef] = []


static func _ensure_built() -> void:
	if not _by_id.is_empty():
		return
	for data in EVENTS:
		var def := EventDef.from_dict(data)
		_by_id[def.id] = def
		_all.append(def)


static func all() -> Array[EventDef]:
	_ensure_built()
	return _all


static func size() -> int:
	return EVENTS.size()


static func all_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for def in all():
		ids.append(def.id)
	return ids


static func get_def(event_id: StringName) -> EventDef:
	_ensure_built()
	return _by_id.get(event_id)


static func has_event(event_id: StringName) -> bool:
	_ensure_built()
	return _by_id.has(event_id)


## Translated on the way out — the English name is the key. Embedded names (log
## lines, captions) are past a [Control]'s auto-translate.
static func display_name(event_id: StringName) -> String:
	var def := get_def(event_id)
	if def == null:
		return "—"
	return String(TranslationServer.translate(StringName(def.display_name)))


## Authoring check, run by the `--events` harness.
static func validation_errors() -> Array[String]:
	_ensure_built()
	var errors: Array[String] = []
	var seen := {}
	for data in EVENTS:
		var event_id: StringName = data["id"]
		if seen.has(event_id):
			errors.append("duplicate event id %s" % event_id)
		seen[event_id] = true
	for def in _all:
		errors.append_array(def.validation_errors())

	# Fewer cards than event rooms would mean a match that saw every event room
	# drew the same card twice before it had seen them all, which reads as a bug
	# rather than as a shallow deck.
	var rooms := RoomCatalog.rooms_with(RoomSymbol.EVENT).size()
	if EVENTS.size() < rooms:
		errors.append("%d event cards for %d event rooms" % [EVENTS.size(), rooms])
	return errors
