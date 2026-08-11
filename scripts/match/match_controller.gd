## Server-authoritative turn loop and dungeon exploration. Lives at the fixed
## path [code]/root/Game/MatchController[/code] on every peer — identical node
## paths are what makes its RPCs resolve.
##
## The scoring is still a PLACEHOLDER. The shape is not, and it is the shape
## every future system should copy:
##
##   1. Clients never mutate state. They send intents ([code]_srv_*[/code]).
##   2. The server validates, mutates, then broadcasts facts ([code]_clt_*[/code]).
##   3. AI seats submit through the SAME server-side funnel as humans, so no
##      downstream code branches on human-vs-AI.
##   4. Nothing is sent until every peer confirms its scene is loaded.
##
## [b]The board is grown, not generated.[/b] Every peer starts from the same
## fixed entrance tile and applies the same ordered stream of placement facts.
## Nothing but room ids, origins and rotations ever crosses the wire, and the
## ORDER of those facts is part of the contract — they are all reliable RPCs on
## this one node, so the transport already guarantees it.
##
## [b]A turn.[/b] The seat on the clock gets its character's speed as a budget of
## ACTIONS and spends them in any order it likes. A step into a neighbouring room
## is one action; opening a door of the room it stands in is one action, drafts a
## room, and walks the piece through into it. Neither ends the turn — the turn
## ends when the seat says so, or when it has nothing left it could legally do.
##
## So speed is simply how much a character gets done, walking somewhere is paid
## for out of the same pocket as opening the door once you get there, and
## exploring carries you along with it instead of letting you strip every door of
## the tile you are standing on.
##
## [b]And the room you walk into is a card.[/b] Every room says in its corner what
## happens the first time somebody discovers it — an event, an item, or a curse —
## and DRAWING ONE STOPS YOU WHERE YOU STAND for the rest of the turn. Curses are
## kept, they mark whoever took them, and every one of them raises the number the
## curse roll has to beat at the end of that turn. See [code]docs/events.md[/code].
## [PawnRoster] holds the pieces and the same fact-replay contract as the board.
##
## [b]And then the curse roll comes up short.[/b] There is NO round cap on the
## exploration — the tabletop has none, and a match that stopped on a number was
## ending on something that had not happened. It ends when the track breaks, and
## then the second half begins: a [HauntState] is DERIVED from the curse that
## broke it, monsters go on the board, damage stops being clamped above the skull,
## and each side has something it must do before the doom runs out. Not one byte
## of that crosses the wire. See [code]docs/haunt.md[/code].
class_name MatchController
extends Node

signal turn_changed(slot_id: int, round_number: int)
signal turn_resolved(slot_id: int, points: int, text: String)
signal match_over(standings: Array, winner: StringName)
signal log_line(text: String)

## A piece moved, or a seat's action budget changed. Emitted on every peer.
signal pawns_changed()
## A satchel changed: something found, used, handed over or thrown away.
signal items_changed()

## Dice hit the table. Carries the roll every peer just built from the same faces.
signal dice_rolled(roll: TraitRoll)
## A trait clip moved: somebody was hurt, or patched up.
signal trait_changed(slot_id: int, trait_id: StringName, delta: int)

## A room dealt cards face down, or took them away again. [param count] of 0 means
## the offer is over — one was picked, and the card itself follows on
## [signal card_drawn].
signal cards_offered(slot_id: int, symbol: StringName, count: int)
## A room's symbol turned a card over. [param card_id] is empty when the deck it
## came from had nothing left.
signal card_drawn(slot_id: int, symbol: StringName, card_id: StringName)
## Somebody took a curse, or the curse roll settled. The dread moved.
signal curses_changed()
## The dungeon's dice are owed. [param slot_id] is the seat holding them, or -1
## when the debt has just been paid.
signal curse_roll_owed(slot_id: int)
## The dungeon's dice are on the table and have not been read yet. Emitted a whole
## [constant ROLL_BEAT] before the verdict, which is the entire reason the two are
## separate facts — see [method server_curse_roll].
signal curse_thrown(faces: PackedByteArray, threshold: int)
## The curse roll was read. [param broken] is true only on the roll that broke it.
signal curse_rolled(total: int, threshold: int, broken: bool)

## The dungeon is open and the first turn is about to begin. Emitted on every peer
## from a fact every peer already has, so nothing is sent for it.
signal exploration_begun()
## Every human peer has said it has finished reading the announcement, or the cap
## ran out. The one part of a phase change that IS sent — see
## [method _server_hold_for_herald].
signal herald_closed()

## The track broke and the night has a name. Emitted on every peer at the moment
## the haunt is derived — there is no fact behind it, which is the point.
signal haunt_begun(haunt_id: StringName)
## A monster moved, was hurt, went down or got back up.
signal foes_changed()
## The dungeon's own turn has begun. Announced exactly as a seat's is — it is the
## one turn in the round with nobody's name on it, and it used to arrive as a line
## in a log nobody has open.
signal dungeon_turn_begun(round_number: int)
## Blows were exchanged. [param damage] is what the loser took, and [param on_foe]
## says which of the two lost — attacking and winning are different questions.
signal attack_resolved(slot_id: int, foe_id: int, on_foe: bool, damage: int)

## A room was placed or a door was sealed: the board changed shape.
signal board_changed()
## A drafted room is waiting on the active seat to choose a placement.
signal draft_offered(def_id: StringName, option_count: int)
## The active seat is previewing a different one of the offered placements.
signal draft_choice_changed(index: int)
## The pending draft resolved, one way or another.
signal draft_cleared()

## How long the results stay up before the server pulls everyone back to lobby.
##
## Long enough to READ, which five seconds was not. The end of a match is the one
## screen in the game with something on it nobody can go and look up afterwards —
## which side won, who was still standing, what the night was called — and
## [MatchResult] counts this number down in words so the return is something the
## table watches arrive rather than something that happens to it.
const POST_GAME_SECONDS := 14.0

## How long one monster's action is left to be looked at.
##
## The dungeon's turn is the only stretch of a match in which nobody is being
## waited on, so without a beat between actions the whole of it lands in one frame
## and reads as the board rearranging itself. Held by the SERVER, for the reason
## [constant CARD_BEAT] and [constant ROLL_BEAT] are: a pause each peer took for
## itself is a pause each takes at a different moment.
const FOE_BEAT := 0.7

## How long the table is given to read a card before the clock moves on.
##
## A turn that drew a card does not roll straight into the next one. Drawing
## HALTS the pawn that drew it, so without this the card and the next seat's turn
## arrive in the same breath — and at a real table the thing that just happened to
## somebody is the thing everybody else is looking at. This is the pause a person
## dealing cards makes without being asked.
##
## Held by the SERVER, not by each client's HUD, for the reason everything else
## here is: a pause every peer takes for itself is a pause every peer takes at a
## different moment, and the seat whose machine was quickest would be moving while
## the others were still reading. [CardStage] times its own withdrawal off
## [method card_beat] rather than off a constant of its own, so a card comes off
## the stage exactly as the next turn begins.
const CARD_BEAT := 3.0

## The same beat, for a card nobody at a keyboard drew.
##
## [b]The seat that drew a card is the one reading it, and it sets its own pace.[/b]
## A human seat's card was turned over by somebody who had to press a back, throw
## the dice and watch the rung light — a stretch of real time, most of it spent
## looking at the card — so the table has already been given the card by the time
## this beat starts, and [constant CARD_BEAT] is the tail of it.
##
## An AI seat gives none of that. Its whole ritual is three think delays and the
## card is on screen for as long as the beat says and not a moment more, which at
## three seconds meant a card that mattered — a curse, an event that cost somebody
## two points of Might — arrived and left before it had been read. So a card with
## nobody behind it is held for longer, and that is the whole of the difference.
##
## [b]This is not a rule branching on human-vs-AI.[/b] Nothing about what is legal,
## what is rolled or what is scored reads it. It is a question about who is
## READING, asked in the one place the answer changes anything — the same
## distinction that decides whether [CardStage] offers a dismiss button. See
## [method card_beat], which is where it is asked.
const AI_CARD_BEAT := 8.0

## How long the dice sit on the table before the event is resolved.
##
## The whole reason a roll is a button rather than something the draw does to you.
## An event that rolled itself the instant it was drawn showed you a card, a set
## of faces and a verdict in one frame — three things arriving together, none of
## which you saw happen. Now the card comes up, you throw, the dice land, and a
## moment later the ladder lights.
##
## Long enough to read the faces and add them up, which is the arithmetic the
## whole die is designed around — see [Dice]. Held by the SERVER for the same
## reason [constant CARD_BEAT] is: a pause each peer takes for itself is a pause
## each takes at a different moment.
const ROLL_BEAT := 1.9

## The SHORTEST a half of the match may take to begin: long enough for
## [PhaseHerald] to have finished arriving before anybody can wave it away.
##
## [b]The rest of it is not a duration at all.[/b] A phase changing is the one
## moment in a match with real reading on it — the name of the night, what it
## brought with it, and what this seat now has to do — and no number is the right
## number for that. So the table is held until every human peer has said it has
## finished reading. See [method _server_hold_for_herald].
const HERALD_BEAT := 1.5

## How long the table may be held waiting on somebody who is not coming back.
##
## The gate is a barrier, and every barrier needs one of these or a player who
## walked away takes the match with them. Generous, because it happens twice in a
## match and the cost of cutting somebody off mid-sentence is worse than the cost
## of waiting; finite, because the alternative is a hung match.
const HERALD_LIMIT := 60.0

## How long the dungeon's verdict stands before the turn moves on.
##
## Only for a roll that HELD. A roll that broke gets [constant HERALD_BEAT]
## instead, because what follows it is a whole second half of a match rather than
## the next seat's turn — the relief is a moment and the dread is an event.
const CURSE_BEAT := 1.5

## How long the dice a turn ENDS on are left on the table.
##
## The seat's last act is a throw — see the note on scoring in
## [method _server_end_turn] — and the next seat's banner takes the side panels
## with it, so without this the dice landed and were wiped off in the same breath.
## They were, briefly, the only roll in the game nobody ever saw.
##
## Only paid while there is something to see: the placeholder score stands down
## once the haunt begins, and so does this.
const RESOLVE_BEAT := 1.2

## How long a turn is allowed to simply have begun before anybody acts in it.
##
## The header changes, the highlight moves to a new piece and the camera settles
## on it. All three used to happen in the same frame as that seat's first move,
## which read as the board doing several things at once for no stated reason.
##
## It is also exactly how long [TurnBanner] takes to sweep in, say whose turn it
## is and sweep out again — [constant TurnBanner.DURATION] IS this number, and
## that is the point rather than a coincidence. A banner shorter than the beat
## would leave a gap of nothing before the piece moved; a banner longer than it
## would have a piece moving underneath the announcement of its own turn.
const TURN_BEAT := 1.3

## How many face-down cards a room's symbol deals.
##
## A room used to hand you the top of the deck. Three backs and a choice is the
## same draw with a decision wrapped round it — and the decision is real even
## though it cannot be informed, because it is YOURS. Picking the middle one and
## watching it be the worst of three is a story; being dealt the worst of one is
## an outcome.
##
## Fewer are dealt when fewer are left. A deck with one card in it offers one, and
## a choice of one is not a choice — but it is honest, and the alternative is
## pretending there is more deck than there is.
const CARDS_OFFERED := 3

## Seat order for the whole match. Derived from [member Session.match_seed], so
## every peer computes the same array without a single packet.
var turn_order: Array[int] = []
var round_number: int = 0
var current_slot_id: int = -1
var scores: Dictionary[int, int] = {}
var is_running: bool = false

## Pending draft. Mirrored on every peer — the server broadcasts which room was
## drafted and every peer recomputes the legal placements for itself, because
## they all hold the same board. Only the choice needs to be told.
var pending_door_id: int = -1
var pending_def_id: StringName = &""
var pending_options: Array[RoomPlacement] = []
var pending_choice: int = 0

## The last roll made, on every peer. Mirrored rather than sent back: the faces
## were broadcast, so every peer builds the identical [TraitRoll] from them.
var last_roll: TraitRoll = null

## The faces of the last CURSE roll, on every peer. Mirrored beside
## [member last_roll] and for the same reason, but kept separate because the two
## are not the same kind of throw: a curse roll tests nobody's character, takes no
## modifier from anything carried, and is therefore not a [TraitRoll]. The dice
## still have to be shown, and this is what shows them.
var last_curse_faces: PackedByteArray = PackedByteArray()

## The last card a room's symbol turned over, on every peer, and what it came to.
## Mirrored for the HUD banner alone — nothing about the rules reads it.
var last_card_symbol: StringName = RoomSymbol.NONE
var last_card_id: StringName = &""
var last_card_text: String = ""
## Which seat the card on the table happened to. Mirrored beside the other three
## because a card is not only a thing to read — an event's dice are ITS seat's to
## throw, and every peer has to know whose button that is.
var last_card_slot_id: int = -1
## Whether that card's dice have been thrown. True from the moment the faces
## arrive until the rung lights — [constant ROLL_BEAT] of it — which is a state
## the ladder alone cannot tell apart from "not thrown yet".
var last_card_thrown: bool = false
## Which rung of an event's ladder the roll landed on, or -1 for a card that has
## not been resolved — which every card is at the moment it is drawn, and every
## card that is not an event stays. Mirrored beside the three above and read by
## the card UI alone: an event card is shown twice, once as a test and once with
## the rung it came to marked, and this is the difference between the two.
var last_card_outcome: int = -1

## Whether the turn on the clock has turned a card over. Mirrored on every peer by
## the same two facts ([code]_clt_begin_turn[/code] clears it,
## [code]_clt_draw_card[/code] sets it), so the decision it drives needs nothing
## sent: [b]a turn that drew a card throws no score dice.[/b] The ritual ends
## card → curse roll → transition, and a trait roll landing after the curse roll
## read as the card's dice arriving out of order — which is exactly how it was
## reported, twice. A card turn is worth the card; [code]--flow[/code] asserts
## that nothing rolls once the turn's card is done.
var _card_turn: bool = false

## Whether the dungeon is the one on the clock, on every peer. Derived from the two
## facts that bracket it — [code]_clt_dungeon_turn[/code] and the next
## [code]_clt_begin_turn[/code] — exactly as [member _turn_open] is.
var dungeon_turn: bool = false
## Which monster is acting right now, or -1. Mirrored so the camera can follow the
## dungeon's turn the way it follows a seat's: [BoardView] frames whoever is on the
## clock, and for these rounds that is not a pawn.
var acting_foe_id: int = -1

var _order_index: int = -1
var _awaiting_ai: bool = false
## Whether a turn is actually running, on EVERY peer. False between a turn
## resolving and the next one beginning — which is a single frame most of the
## time and [constant CARD_BEAT] when a card came up. Derived from the two facts
## that bracket a turn, never sent.
var _turn_open: bool = false
## Cards dealt face down and waiting to be picked from. Mirrored on every peer —
## and this one IS broadcast, because how many are on the table cannot be derived
## from anything a client holds: the deck's remaining size is server-private, and
## that is exactly what decides whether three backs or one goes down.
##
## What they ARE is not sent. That is the whole point of a face-down card: only
## the one that is chosen is ever named.
var pending_pick_slot: int = -1
var pending_pick_symbol: StringName = RoomSymbol.NONE
var pending_pick_count: int = 0

## Server-only. The cards behind those backs, in the order they were dealt.
var _offered_cards: Array[StringName] = []

## Server-only. The event whose dice have not been thrown yet, and whose seat owes
## the throw. The authoritative half of what [method owes_roll] derives on every
## peer — a client can work out that a roll is owed, but only the server may act
## on one arriving.
var _owed_roll_slot: int = -1
var _owed_roll_event: StringName = &""

## The seat holding the dungeon's dice, on EVERY peer, or -1.
##
## Broadcast rather than derived, and it is the one piece of turn state that has
## to be. [member CurseTrack.pending_roll] says a roll is owed at the END of the
## turn; whether the turn has actually reached its end is a decision the server
## made, and no client can see it being made.
##
## The curse roll used to fire the instant a turn was handed in — the dice, the
## verdict and the next seat's turn in one frame, for the one throw in the game
## the whole table is on the wrong side of. Now it is a button.
var owed_curse_slot: int = -1
## Whether those dice have left the hand yet, on every peer.
##
## The exact counterpart of [member last_card_thrown] and it exists for the same
## reason: between the faces landing and the dungeon answering there is a whole
## [constant ROLL_BEAT] in which a roll is still owed by [member owed_curse_slot]
## and must not be offered again. Without it the button comes back while the dice
## it threw are still settling.
##
## [member owed_curse_slot] stays set through all of it — the seat is still dealing
## with the dungeon's dice and its turn menu has no business being live — and only
## this says whether there is anything left to press.
var last_curse_thrown: bool = false
## Server-only. What the turn was going to be logged as, held while its curse roll
## is owed so the eventual end still reads as the thing the seat actually did.
var _owed_curse_flavour: String = tr("ends the turn")
## Server-only. True from the moment the dice leave the hand to the moment the
## dungeon has answered — a whole [constant ROLL_BEAT], during which
## [member owed_curse_slot] is already -1 (the button is gone) and
## [member CurseTrack.pending_roll] is still true (nothing has been settled).
##
## Without it that window is a hole: a seat that submitted End Turn again inside it
## would find a roll still pending and be handed the dice a second time, and the
## dungeon would be counted twice for one turn. Found by a harness that prods
## itself on every signal, which is exactly the kind of client this has to survive.
var _curse_in_flight: bool = false
## Server-only. Which seat's turn is currently being wound up, or -1.
##
## [method _server_end_turn] awaits — the table reads the card that ended the turn
## before the dungeon's dice come out — and anything that awaits inside a function a
## client can call at will needs a door that shuts behind it. Cleared when the turn
## is handed on, and again when the curse gate returns, because the throw comes back
## through the same function.
var _ending_slot: int = -1
## Server-only. Set when a phase begins and spent by [method _server_hold_for_herald].
var _herald_to_watch: bool = false
## Which announcement is on screen, counted on EVERY peer. Bumped in the two places
## a herald opens, both of which every peer runs from the same fact — so nothing is
## sent for it and an acknowledgement can name which announcement it is answering.
##
## Without it, a player who pressed Continue on the dungeon opening would have
## answered the haunt reveal in advance.
var herald_serial: int = 0
## Server-only. Which peers have said they have finished reading the announcement
## [member herald_serial] is on. Keyed by peer id rather than by seat, because it is
## a question about who is at a KEYBOARD — a seat has no eyes.
var _herald_acks: Dictionary[int, bool] = {}

## Server-only. Set when a card goes out and cleared when the hold is spent —
## see [constant CARD_BEAT]. There is no separate "currently holding" flag,
## because [member _turn_open] already is one: the hold happens after a turn has
## resolved and before the next begins, which is exactly the window that closes.
##
## The seat beside it is who turned the card over, and it is kept because HOW LONG
## the table is held depends on whether anybody was behind it — see
## [method card_beat]. It is its own field rather than a sentinel in the flag
## because -1 is a legitimate answer: the reveal card belongs to no seat at all
## when the track was forced rather than rolled.
var _card_to_read: bool = false
var _card_to_read_slot: int = -1
var _board: BoardGrid = null
var _pawns: PawnRoster = null
var _items: Inventory = null
var _curses: CurseTrack = null
var _foes: FoeRoster = null
var _haunt: HauntState = null

# --- server-only ---
var _deck: RoomDeck = null
var _item_deck: ItemDeck = null
## The event and curse decks. Server-only for the same reason the other two are:
## clients learn what was drawn from the fact, and the undrawn order should stay
## secret. Events go back to the bottom when they resolve; curses never do.
var _event_deck: CardDeck = null
var _curse_deck: CardDeck = null
## Seat that opened the door the draft currently in flight came from.
var _exploring_slot_id: int = -1
## The one legitimate source of randomness in a roll. Server-only, and its own
## stream so that adding a roll somewhere cannot shift the deck order or the seat
## order — see [method server_roll].
var _roll_rng: RandomNumberGenerator = null

@onready var _ai_director: AIDirector = $AIDirector


func _ready() -> void:
	_derive_turn_order()
	for slot_id in turn_order:
		scores[slot_id] = 0

	# Connect BEFORE announcing. Session defers the barrier release by a frame,
	# but this peer may well be the last one the server was waiting on, so the
	# release can arrive almost immediately after we report in.
	Session.all_peers_in_scene.connect(_on_all_peers_in_scene, CONNECT_ONE_SHOT)
	Session.state_changed.connect(_on_session_state_changed)
	_ai_director.action_ready.connect(_on_ai_action_ready)

	log_line.emit(tr("Loading… waiting for all %d players.") % Session.seat_count)
	Session.notify_scene_ready()


## The board. Starts as the entrance tile alone — the same tile at the same spot
## in every match — and grows as doors are opened.
##
## Built lazily rather than in _ready(): child nodes run _ready() BEFORE their
## parent, so [BoardView] can ask for the board before this node has started.
func get_board() -> BoardGrid:
	if _board == null:
		_board = BoardGrid.create_starting_board()
	return _board


## The pieces. One per seat, all on the entrance, in every match. Built lazily
## for the same reason as the board, and from the same seats on every peer, so
## nothing about the starting roster has to be sent.
func get_pawns() -> PawnRoster:
	if _pawns == null:
		_pawns = PawnRoster.create(Session.slots)
	return _pawns


## The satchels. One empty one per seat, built lazily for the same reason as the
## board and the roster, and filled only by broadcast facts.
func get_items() -> Inventory:
	if _items == null:
		_items = Inventory.create(Session.slots)
	return _items


## The curses the table has taken, and how close the dungeon is to acting on
## them. Built lazily for the same reason as everything above, and filled only by
## broadcast facts.
func get_curses() -> CurseTrack:
	if _curses == null:
		_curses = CurseTrack.create(Session.slots)
	return _curses


## The monsters. Empty until a haunt puts something on the board, and built
## lazily for the same reason as everything above. Filled by no fact at all: the
## reveal is derived, so every peer spawns the same foes in the same order from
## the same [HauntDef] at the same moment.
func get_foes() -> FoeRoster:
	if _foes == null:
		_foes = FoeRoster.create()
	return _foes


## Which night this is, whose side everybody is on, and how it ended. Derived
## from the curse that broke the track — see [HauntState].
func get_haunt() -> HauntState:
	if _haunt == null:
		_haunt = HauntState.create(Session.slots)
	return _haunt


## Everything a goal could need to say whether it has been met. One bag rather
## than a fixed argument list, for the reason [method effect_context]'s is — and
## deliberately WITHOUT the [HauntState] itself, so that [HauntGoal] names nothing
## above it. The two numbers it would have asked for are here instead, and so is
## the sides array: [HauntGoal] falls back to "everybody is a hero" without it,
## which is true today and would quietly stay true the day a reveal names a
## traitor. The seam closes here or it does not close at all.
func goal_context(round_no: int) -> Dictionary:
	return {
		"board": get_board(), "pawns": get_pawns(), "items": get_items(),
		"foes": get_foes(), "round": round_no, "doom_round": get_haunt().doom_round(),
		"sides": get_haunt().sides,
	}


## Everything an effect could need to decide whether it can fire and to fire it.
## One bag rather than a fixed argument list, so a new effect that needs
## something else adds a key rather than changing every call site — see
## [ItemEffects].
func effect_context(slot_id: int) -> Dictionary:
	return {"board": get_board(), "pawns": get_pawns(), "items": get_items(), "slot_id": slot_id}


## How many dice this seat would put on the table for this roll: what its trait is
## worth right now, plus whatever the satchel adds to that particular task, plus
## whatever its curses do to it — which may well be to take dice away.
##
## Answerable on ANY peer, and it has to be — the server rolls, but the HUD has to
## be able to tell a player what they are about to throw, and both must agree.
## Every half is already a public fact: the trait index, every item held and every
## curse taken.
func dice_for_roll(slot_id: int, trait_id: StringName, situation: StringName = &"") -> int:
	return Dice.dice_for(get_pawns().trait_value(slot_id, trait_id)
		+ get_items().roll_bonus(slot_id, situation)
		+ get_curses().roll_bonus(slot_id, situation))


## How long a card turned over by [param slot_id] holds the table.
##
## Answerable on ANY peer, and it has to be for the same reason
## [method dice_for_roll] does: the server decides how long to wait and
## [CardStage] decides how long to leave the card up, and a card that withdrew
## before the wait was over would leave the table looking at nothing, while one
## that outstayed it would still be up as the next seat started moving. One
## number, asked twice.
##
## A seat with nobody at it gets [constant AI_CARD_BEAT], and so does the seat -1
## that a forced reveal belongs to. Everything a peer needs to answer this is
## already mirrored: whether a seat has a human in it is in the snapshot.
func card_beat(slot_id: int) -> float:
	var slot := Session.get_slot(slot_id)
	return CARD_BEAT if slot != null and not slot.is_ai() else AI_CARD_BEAT


## Identical on every peer: same seed in, same order out.
func _derive_turn_order() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = Session.match_seed
	var ids: Array[int] = []
	for i in Session.slots.size():
		ids.append(i)
	turn_order = NetConfig.deterministic_shuffle(ids, rng)


#region Local intent (called by the HUD)
# Every one of these funnels into the single _srv_submit_action wire entry, so
# there is exactly one untrusted door into this node no matter how many verbs
# the UI grows.

## Whether the local seat may act right now.
##
## [member _turn_open] is what closes the gap between one turn resolving and the
## next beginning — a gap that used to be a single frame and is now up to
## [constant CARD_BEAT] while the table reads a card. It is DERIVED on every peer
## from two facts everybody already receives, [code]_clt_resolve_turn[/code] and
## [code]_clt_begin_turn[/code], rather than broadcast: a pause that had to be sent
## would be a second copy of a truth the ordering already carries.
func can_act_locally() -> bool:
	return is_running and _turn_open and Session.is_local_slot(current_slot_id)


func has_pending_draft() -> bool:
	return pending_door_id != -1


## True while the local seat is the one being asked where to put a drafted room.
func is_choosing_locally() -> bool:
	return can_act_locally() and has_pending_draft()


func request_end_turn() -> void:
	_submit({"kind": "end_turn", "flavour": tr("ends the turn")})


## Step the local seat's piece into a neighbouring room. One action.
func request_move_pawn(room_id: int) -> void:
	_submit({"kind": "move", "room": room_id})


## Open a door of the room the local seat's piece is standing in. One action, and
## it drafts a room that has to be placed before anything else can happen.
func request_open_door(door_id: int) -> void:
	_submit({"kind": "explore", "door": door_id})


## Turn over one of the face-down cards a room dealt. Free, and not an action: the
## room is already being turned over, and this is which part of it.
func request_pick_card(index: int) -> void:
	_submit({"kind": "pick_card", "index": index})


## Throw the dice an event card is waiting on. Free, and not an action: the card
## already took the rest of the turn when it was drawn.
## Throws the dungeon's dice. The one roll in the game the whole table is on the
## wrong side of, and the seat on the clock is the one holding them.
func request_curse_roll() -> void:
	_submit({"kind": "curse_roll"})


## "I have finished reading the announcement." Sent by every human peer, and the
## table moves on when the last of them has — see [method _server_hold_for_herald].
##
## [b]This does NOT go through [code]_srv_submit_action[/code][/b], and it is the
## only intent in this file that does not. That entry resolves ownership of the
## ACTIVE SEAT, and this is not a turn action: it is answered by everybody at once,
## including five peers whose turn it very much is not. It is the same shape as
## [method Session.notify_scene_ready], which is the other barrier in this project
## and is a peer question rather than a seat one for the same reason.
func request_ack_herald() -> void:
	if Net.is_server():
		_server_ack_herald(Net.local_peer_id(), herald_serial)
	else:
		_srv_ack_herald.rpc_id(NetConfig.HOST_PEER_ID, herald_serial)


func request_roll() -> void:
	_submit({"kind": "roll"})


## Spend a charge of a carried item. Free — the charge is the cost.
func request_use_item(item_uid: int) -> void:
	_submit({"kind": "use", "item": item_uid})


## Hand an item to a seat standing in the same room. Free, like putting something
## down on the table.
func request_give_item(item_uid: int, to_slot_id: int) -> void:
	_submit({"kind": "give", "item": item_uid, "to": to_slot_id})


## Put an item down where the piece is standing. Free, and the only way to make
## room in a full satchel. It stays in that room for whoever passes through next.
func request_drop_item(item_uid: int) -> void:
	_submit({"kind": "drop", "item": item_uid})


## Pick something up off the floor of the room the piece is standing in. Costs an
## action — see the note on [method _server_take_item].
func request_take_item(item_uid: int) -> void:
	_submit({"kind": "take", "item": item_uid})


## Swing at a monster standing in the same room. One action, exactly like a step
## and a door — a fight is a thing you spend a turn on, not a thing that happens
## to a turn.
func request_attack(foe_id: int) -> void:
	_submit({"kind": "attack", "foe": foe_id})


func request_choose_placement(index: int) -> void:
	_submit({"kind": "choose", "choice": index})


func request_confirm_placement() -> void:
	_submit({"kind": "place"})


func _submit(action: Dictionary) -> void:
	if not can_act_locally():
		return
	if Net.is_server():
		_server_submit_action(Net.local_peer_id(), action)
	else:
		_srv_submit_action.rpc_id(NetConfig.HOST_PEER_ID, action)

#endregion


#region Queries about the seat on the clock
# All of these describe current_slot_id rather than the local seat, so a peer can
# render whose turn it is and what they can do with it. The HUD only offers them
# as buttons when can_act_locally() is also true.

## The piece belonging to the seat on the clock, or null between turns.
func active_pawn() -> Pawn:
	return get_pawns().get_pawn(current_slot_id)


## Actions left in this turn's budget. A step and a door cost one each.
func active_actions_left() -> int:
	return get_pawns().actions_left(current_slot_id)


## Rooms the active piece may step into: linked-door neighbours, while it still
## has an action left. Empty once the budget is spent.
func move_targets() -> PackedInt32Array:
	return get_pawns().move_targets(get_board(), current_slot_id)


## Doors the active piece could open: frontier doors of the room it stands in,
## while it still has an action left.
func doors_here() -> Array[DungeonDoor]:
	return get_pawns().doors_here(get_board(), current_slot_id)


## The oldest door the active piece could open, or -1 if it is standing nowhere
## useful. Opening a door needs a pawn in the room: that is what makes WHICH door
## a decision at all.
func next_frontier_door_id() -> int:
	var here := doors_here()
	return here[0].door_id if not here.is_empty() else -1


## Whether the card on the table is still waiting on somebody's dice.
##
## Derived on every peer rather than broadcast, out of three things they all
## already hold: an event card is up, its rung has not been lit yet, and the card
## is one that asks for a roll at all. Sending a fourth fact to say so would be a
## second copy of a truth the first three already carry.
##
## Answers -1 when nothing is owed, and otherwise the seat that owes it — an
## event's dice belong to the seat it happened to, not to whoever is on the clock,
## and after a halt those are briefly not the same seat.
##
## [member last_card_thrown] is why this is four conditions and not three. Between
## the faces arriving and the rung lighting there is a whole
## [constant ROLL_BEAT] in which the ladder is still unlit — and without it that
## reads as a roll still owed, so the button comes back while the dice it threw
## are still settling in front of it.
func owes_roll() -> int:
	if last_card_symbol != RoomSymbol.EVENT or last_card_outcome >= 0 or last_card_thrown:
		return -1
	var def := EventCatalog.get_def(last_card_id)
	if def == null or not def.rolls():
		return -1
	return last_card_slot_id


## Whether the local seat is the one holding the dice.
func owes_roll_locally() -> bool:
	var owed := owes_roll()
	return owed >= 0 and Session.is_local_slot(owed)


## Whether the local seat has the DUNGEON's dice still in its hand.
##
## Two conditions and it takes both, exactly like [method owes_roll]: between the
## faces landing and the dungeon answering, the seat is still the one holding them
## and there is nothing whatever left to press.
func owes_curse_locally() -> bool:
	return owed_curse_slot >= 0 and not last_curse_thrown \
		and Session.is_local_slot(owed_curse_slot)


## What is lying on the floor where the active piece is standing.
func floor_here() -> Array[Item]:
	return get_items().floor_items(get_pawns().room_of(current_slot_id))


## Whether the active seat could pick something up: an action to spend, space to
## put it, and something on this floor to take.
func can_take() -> bool:
	var pawn := active_pawn()
	return pawn != null and pawn.can_act() \
		and get_items().has_room(current_slot_id) and not floor_here().is_empty()


## Seats the active piece could hand something to: sharing its room, and with a
## satchel that has space. Never itself.
func give_targets() -> PackedInt32Array:
	var out := PackedInt32Array()
	var here := get_pawns().room_of(current_slot_id)
	if here == -1:
		return out
	for slot_id in get_pawns().by_room().get(here, PackedInt32Array()):
		if slot_id != current_slot_id and get_items().has_room(slot_id):
			out.append(slot_id)
	return out


## Monsters the active piece could swing at: the ones standing in its room, while
## it still has an action left. Empty for the whole first half of a match.
func attack_targets() -> PackedInt32Array:
	return _attackable_by(current_slot_id)


## Whether [param slot_id] may swing at [param foe_id] right now: its piece is
## standing in the same room, that piece has an action, and the monster is still
## on the board. A stunned one counts — it is flipped over, not gone, and hitting
## something that cannot hit back is most of what a stun is for.
func can_attack(slot_id: int, foe_id: int) -> bool:
	var pawn := get_pawns().get_pawn(slot_id)
	var foe := get_foes().get_foe(foe_id)
	return pawn != null and foe != null and pawn.can_act() \
		and foe.is_standing() and foe.room_id == pawn.room_id


## Anything at all the active seat could still do. False is what ends the turn —
## see [method _server_after_action].
##
## A usable item counts even though using one is free and costs no budget. It has
## to: the turn ends the instant the budget hits zero, so without this a
## [constant ItemEffects.EXTRA_ACTION] item could never be spent at nought
## actions, which is precisely when it is worth anything. Still bounded — a use
## always burns a charge, and charges are finite.
func has_action_left(slot_id: int) -> bool:
	return get_pawns().has_action(get_board(), slot_id) \
		or (slot_id == current_slot_id and can_take()) \
		or not _attackable_by(slot_id).is_empty() \
		or not get_items().usable_items(slot_id, effect_context(slot_id)).is_empty()


## Monsters this seat could swing at, whether or not it is the one on the clock.
## Cornered is a real position: a piece with nowhere to go and nothing to open
## still has something it can do, and a turn that ended anyway would be a piece
## standing still while something hit it.
func _attackable_by(slot_id: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var pawn := get_pawns().get_pawn(slot_id)
	if pawn == null or not pawn.can_act():
		return out
	for foe in get_foes().in_room(pawn.room_id):
		out.append(foe.foe_id)
	return out


## Of those, the ones worth swinging at: whatever this seat is not outmatched by,
## plus anything its side was sent here to destroy.
##
## A subset of a legal list rather than a new kind of legality — the same shape
## [code]targets_with_doors[/code] has, so an agent that reads it still cannot
## submit anything the server would drop, and a seat that ignores it is playing
## badly rather than illegally.
##
## [b]This is where the AI gets a notion of what its side is FOR[/b], and it is
## built here rather than in [AIAgent] for the reason every other shortlist is:
## the goal, the satchel and the monster's Might are all server-side questions the
## agent would otherwise have to learn to ask. Nothing downstream branches on
## human-vs-AI — this is a list, and a human is shown the same monsters lit up.
##
## Without it, a haunt whose living must ENDURE is played by seats that walk up to
## a Might 5 monster and take turns losing to it, which is the opposite of the
## night they were given. With it, a haunt whose living must SLAY still walks up
## to the one thing they were sent for, however badly that goes.
func _swings_worth_taking(slot_id: int, swings: PackedInt32Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	if swings.is_empty():
		return out
	var haunt := get_haunt()
	var goal := haunt.goal_of(haunt.side_of(slot_id))
	var sent_for: StringName = HauntGoal.foe_of(goal) \
		if HauntGoal.kind_of(goal) == HauntGoal.SLAY else &""
	var mine := dice_for_roll(slot_id, Traits.MIGHT, &"combat")
	for foe_id in swings:
		var foe := get_foes().get_foe(foe_id)
		if foe == null:
			continue
		# Even odds count as worth it. The fight is an opposed roll on the same die,
		# so equal dice is a coin toss that costs one action — and a seat that only
		# ever swung when it was ahead would never swing at all.
		if foe.def_id == sent_for or foe.combat_dice() <= mine:
			out.append(foe_id)
	return out

#endregion


#region Server: the turn loop

func _on_all_peers_in_scene() -> void:
	is_running = true
	log_line.emit(tr("All %d seats filled. Match seed %d.") % [Session.seat_count, Session.match_seed])
	var board := get_board()
	log_line.emit(tr("The party stands on %s. %d doors lead out.") % [
		RoomCatalog.display_name(board.rooms[0].def_id), board.frontier_doors().size(),
	])
	pawns_changed.emit()
	# The dungeon opens. Emitted on every peer out of a fact every peer already has
	# — the barrier released — so the first half of a match announces itself with
	# nothing crossing the wire for it.
	herald_serial += 1
	exploration_begun.emit()
	if not Net.is_server():
		return
	_ai_director.rebuild(Session.match_seed)
	# And the table is held on it until everybody has read it, so nobody's first
	# turn begins under the announcement of the match starting.
	_herald_acks.clear()
	_herald_to_watch = true
	await _server_hold_for_herald()
	if is_running:
		_server_begin_turn(0, 1)


func _server_begin_turn(order_index: int, round_no: int) -> void:
	# Belt and braces. A turn cannot end with a card face down or dice unthrown, so
	# these should already be clear — but "should already be" is how a turn loop
	# wedges, and an offer nobody can pick from is a match that never gets to round
	# two.
	_owed_roll_slot = -1
	_owed_roll_event = &""
	if pending_pick_slot != -1:
		for card_id in _offered_cards:
			_server_deck_for(pending_pick_symbol).bottom(card_id)
		_offered_cards.clear()
		pending_pick_slot = -1
		pending_pick_symbol = RoomSymbol.NONE
		if Net.is_online():
			_clt_clear_offer.rpc()
		else:
			_clt_clear_offer()
	# THE ONLY THING THAT ENDS A MATCH. There is no round cap on the exploration —
	# the tabletop has none, and stopping on a number ended a match on something
	# that had not happened. So the first half runs until the curse roll comes up
	# short (or until there is nothing left behind any door, see
	# [method server_force_break]), and the second half runs until one side has
	# done what it came to do or the doom passes.
	if _server_check_verdict(round_no):
		return
	if Net.is_online():
		_clt_begin_turn.rpc(order_index, round_no)
	else:
		_clt_begin_turn(order_index, round_no)


## Wire entry for a client's turn action. Resolves ownership, then hands over to
## the same funnel the AI uses.
func _server_submit_action(peer_id: int, action: Dictionary) -> void:
	if not is_running:
		return
	var slot := Session.get_slot(current_slot_id)
	# Authority check: only the peer that owns the ACTIVE seat may act.
	if slot == null or slot.peer_id != peer_id:
		return
	_server_perform(current_slot_id, action)


## The ONE place a turn action is applied. Humans arrive here after their peer id
## was checked; AI seats arrive here directly. Nothing below this line knows the
## difference.
func _server_perform(slot_id: int, action: Dictionary) -> void:
	if not _turn_open:
		# Between one turn resolving and the next beginning. Most of the time that
		# is a single frame; when a card came up it is CARD_BEAT, and an action
		# accepted during it would be a seat playing on over the top of the thing
		# everybody else is still reading.
		return
	var kind := String(action.get("kind", ""))
	if pending_pick_slot == slot_id and kind != "pick_card":
		# Three of this seat's cards are face down, and nothing else it might do is
		# legal until one is up. The halt does not arrive until a card is TURNED
		# OVER, so without this a seat could be dealt a choice and simply walk away
		# from it on the budget it still had.
		return
	if (owed_curse_slot == slot_id or _curse_in_flight) and kind != "curse_roll":
		# This seat has already handed the turn in and is holding the dungeon's dice,
		# or has thrown them and the dungeon has not answered yet. Without this it
		# could hand in a turn it still had budget for and then go on spending it
		# while the whole table waited on the throw.
		return
	match kind:
		"move":
			_server_move_pawn(slot_id, int(action.get("room", -1)))
		"attack":
			_server_attack(slot_id, int(action.get("foe", -1)))
		"explore":
			_server_open_door(slot_id, int(action.get("door", -1)))
		"pick_card":
			_server_pick_card(slot_id, int(action.get("index", -1)))
		"roll":
			_server_settle_event(slot_id)
		"curse_roll":
			_server_settle_curse(slot_id)
		"use":
			_server_use_item(slot_id, int(action.get("item", -1)))
		"give":
			_server_give_item(slot_id, int(action.get("item", -1)), int(action.get("to", -1)))
		"drop":
			_server_drop_item(slot_id, int(action.get("item", -1)))
		"take":
			_server_take_item(slot_id, int(action.get("item", -1)))
		"choose":
			_server_choose_placement(slot_id, int(action.get("choice", 0)))
		"place":
			_server_confirm_placement(slot_id, int(action.get("choice", -1)))
		_:
			if has_pending_draft():
				return # Finish placing the drafted room first.
			_server_end_turn(slot_id, action)


## The one place a turn is ENDED — humans and AI both arrive here. Neither moving
## nor opening a door comes through here: a turn is a budget of actions, and only
## saying so or running out of anything legal to do finishes it.
func _server_end_turn(slot_id: int, action: Dictionary) -> void:
	if not is_running or slot_id != current_slot_id:
		return
	if pending_pick_slot == slot_id or _owed_roll_slot == slot_id:
		# A card still face down, or dice on one still unthrown. A seat cannot walk
		# away from its own room — it has already been halted by it, and leaving
		# either unfinished would drop the one thing the turn was spent on.
		return
	if owed_curse_slot == slot_id or _curse_in_flight:
		return # Already waiting on the dungeon's dice, or on its answer. See below.
	if _ending_slot == slot_id:
		return # Already winding this turn up, and there are awaits below.
	_ending_slot = slot_id

	# [b]The card is read FIRST, before anything else about the end of the turn.[/b]
	#
	# A curse card halts the pawn that drew it, so the turn ends in the same breath
	# — and the dungeon's dice used to arrive in that breath too, taking the middle
	# of the screen off the very card that had caused them. Nobody ever read the
	# curse they were about to be counted for. The beat the table already spends on
	# a card is spent here instead, and the roll follows it as the last thing in the
	# turn, which is what it is.
	await _server_hold_for_card()
	if not is_running or slot_id != current_slot_id:
		_ending_slot = -1
		return

	# The curse roll is the LAST thing that happens inside the turn, and it is made
	# once however many curses came up in it — the tabletop's rule, and the reason
	# the debt is a flag on the track rather than a roll at the moment of drawing.
	#
	# [b]And it is thrown by hand.[/b] The turn does not end here: it stops, the
	# dungeon's dice are put in front of the seat on the clock, and nothing happens
	# until somebody throws them. Exactly the shape an event's dice have, and for a
	# stronger reason — this is the one roll the whole table is on the wrong side
	# of, and it used to arrive, resolve and hand over to the next seat inside a
	# single frame.
	if get_curses().pending_roll:
		_owed_curse_flavour = String(action.get("flavour", tr("ends the turn")))
		owed_curse_slot = slot_id
		# Cleared, because the throw comes back through this same function and has to
		# get past the guard at the top of it.
		_ending_slot = -1
		_awaiting_ai = false
		_ai_director.cancel()
		if Net.is_online():
			_clt_owe_curse_roll.rpc(slot_id)
		else:
			_clt_owe_curse_roll(slot_id)
		var holder := Session.get_slot(slot_id)
		if holder != null and holder.is_ai():
			# Asked once, here, rather than from [method _server_after_action]: this
			# state is entered from a turn ENDING rather than from an action, and a
			# seat that pressed End Turn twice would otherwise stack two throws.
			_server_request_ai_turn(slot_id)
		return

	_awaiting_ai = false
	_exploring_slot_id = -1
	_ai_director.cancel()

	# And if the dungeon has nothing left to reveal, it stops waiting. Checked
	# AFTER the roll so a turn that would have broken it honestly still does.
	if _server_exploration_exhausted():
		server_force_break()

	# Scoring is STILL a placeholder — a turn is worth what the seat rolls at the
	# end of it, regardless of what was done with the turn. What is no longer a
	# placeholder is the machinery: this is a real roll on real dice, so the whole
	# path is exercised on every turn of every match rather than waiting for the
	# first event card to find out whether it works.
	#
	# It is rolled BEFORE the resolve fact goes out, and both are reliable RPCs on
	# this one node, so every peer has the dice before it is asked what they were
	# worth.
	#
	# It stands down once the haunt begins. The match has a real outcome now, so a
	# placeholder score is no longer worth anything — and a meaningless throw at the
	# end of every turn would be competing for the table's attention with the dice
	# that decide the fights.
	#
	# And it stands down on any turn that drew a card, for the same reason at a
	# smaller scale: the ritual ends card → curse roll → transition, and a trait
	# roll thrown after that read — to the person it was reported by, twice — as
	# the card's dice landing out of order. A card turn is worth the card.
	var scored := not get_haunt().running() and not _card_turn
	if scored:
		server_roll(slot_id, Traits.NERVE, &"luck")
	var flavour := String(action.get("flavour", tr("acts")))
	if Net.is_online():
		_clt_resolve_turn.rpc(slot_id, flavour)
	else:
		_clt_resolve_turn(slot_id, flavour)
	# And the dice that turn was worth are left where they landed for a moment. See
	# [constant RESOLVE_BEAT] — the next seat's banner takes the side panels with it,
	# so this is the whole of the time those dice have.
	if scored:
		await get_tree().create_timer(RESOLVE_BEAT).timeout
		if not is_running:
			_ending_slot = -1
			return

	var next_index := _order_index + 1
	var next_round := round_number
	if next_index >= turn_order.size():
		next_index = 0
		next_round += 1

	# A half of the match beginning takes the screen before anything else does. Only
	# the forced break reaches this line with one pending — a break that was ROLLED
	# has already been waited out by [method _server_settle_curse], which is where
	# the dice that caused it are.
	await _server_hold_for_herald()
	if not is_running:
		_ending_slot = -1
		return

	# The round is over and the dungeon has not had a go. Its turn sits BETWEEN
	# rounds rather than inside the seat order, so [member turn_order] stays seats
	# only and stays derived from the seed — the dungeon is a state of the loop, not
	# an entry in the rota.
	if next_index == 0 and get_haunt().running():
		await _server_dungeon_turn(round_number)
		if not is_running:
			_ending_slot = -1
			return
	_ending_slot = -1
	_server_begin_turn(next_index, next_round)


## Waits out [constant HERALD_BEAT] if a half of the match has just begun.
##
## Same shape as [method _server_hold_for_card] and cleared FIRST for the same
## reason: a haunt begins once, and a second call must not buy it a second
## announcement.
## Holds the table on a phase announcement until every human peer has read it.
##
## [b]The wait is a barrier, not a duration.[/b] A number was tried first and there
## is no right one: three seconds is too long to sit through twice and far too
## short to read the name of the night, what it brought and what you now have to do.
## So the announcement stays up and each human peer answers for itself, exactly the
## way [signal Session.all_peers_in_scene] is reached.
##
## Two things keep it from hanging. [constant HERALD_LIMIT] is the cap, and the
## set of peers being waited on is re-read every frame rather than snapshotted —
## so a peer that drops mid-announcement stops being waited for, and a seat that
## turns into an AI one on the way is nobody's to answer.
func _server_hold_for_herald() -> void:
	if not _herald_to_watch or not is_inside_tree():
		_herald_to_watch = false
		return
	_herald_to_watch = false
	# The floor: long enough that the announcement has finished arriving before the
	# fastest hand in the room can wave it away for everybody else.
	await get_tree().create_timer(HERALD_BEAT).timeout
	var until := Time.get_ticks_msec() + int(HERALD_LIMIT * 1000.0)
	while is_running and is_inside_tree() and Time.get_ticks_msec() < until:
		if _all_readers_acked():
			break
		await get_tree().process_frame
	if Net.is_online():
		_clt_close_herald.rpc()
	else:
		_clt_close_herald()


## Whether everybody who could be reading has said they are done.
##
## Asked of the PEERS, not of the seats. An AI seat has no eyes, a human who has
## dropped has no screen, and a seat that has been taken over mid-announcement is
## answered by whoever is in it now.
func _all_readers_acked() -> bool:
	for slot in Session.human_slots():
		if not _herald_acks.has(slot.peer_id):
			return false
	return true


## Records one peer's "I have read it". Ignores an answer to a previous
## announcement, which is what [member herald_serial] is for.
func _server_ack_herald(peer_id: int, serial: int) -> void:
	if not Net.is_server() or serial != herald_serial:
		return
	_herald_acks[peer_id] = true


## Waits out the card beat if a card went out during this turn.
##
## Returns immediately when there is nothing to read, which is most turns. The
## seat is cleared FIRST so that a second call cannot stack a second beat onto the
## same card.
func _server_hold_for_card() -> void:
	var slot_id := _card_to_read_slot
	var held := _card_to_read
	_card_to_read = false
	_card_to_read_slot = -1
	if not held or not is_inside_tree():
		return
	await get_tree().create_timer(card_beat(slot_id)).timeout


func _server_finish_match() -> void:
	is_running = false
	_ai_director.cancel()
	var standings := _build_standings()
	# The winner is a side, not a seat, and it is the one thing about the ending
	# that is NOT derivable: the verdict was the server's reading of the goals at
	# one particular moment, and a peer re-reading them after the fact would be
	# scoring the match a second time.
	var winner := get_haunt().winner
	if Net.is_online():
		_clt_match_over.rpc(standings, String(winner))
	else:
		_clt_match_over(standings, String(winner))

	Session.server_end_match()
	await get_tree().create_timer(POST_GAME_SECONDS).timeout
	if is_inside_tree():
		Session.server_return_to_lobby()

#endregion


#region Server: spending a turn

## Steps a piece one room. Cheap, frequent, and NOT the end of the turn — the
## budget is what limits it. The wire carries the destination only: every peer
## charges the action itself in [method _clt_move_pawn].
func _server_move_pawn(slot_id: int, room_id: int) -> void:
	if not is_running or slot_id != current_slot_id or has_pending_draft():
		return
	if not get_pawns().can_move_to(get_board(), slot_id, room_id):
		return
	if Net.is_online():
		_clt_move_pawn.rpc(slot_id, room_id)
	else:
		_clt_move_pawn(slot_id, room_id)


## Charges one action, on every peer. This is the ONLY place the budget goes
## down, whatever it was spent on — which is also why nothing about the budget
## ever crosses the wire: every peer runs this handler at the same point in the
## same ordered stream of facts.
func _spend_action(slot_id: int) -> void:
	get_pawns().spend(slot_id)
	pawns_changed.emit()


## Run on the server after every action. A seat out of budget — or with budget
## but nowhere to spend it — has nothing it could do, so its turn ends rather
## than sitting on the clock waiting for a button that would do nothing.
##
## It is also where an AI is asked for its NEXT action inside the same turn:
## unlike a human it has no UI to press again. Bounded by the budget, which only
## ever goes down.
func _server_after_action(slot_id: int) -> void:
	if not Net.is_server() or not is_running or slot_id != current_slot_id:
		return
	# A blow that finished the night must not leave a turn running on top of it.
	# Cheap enough to ask after every single action — see [method _haunt_winner].
	if _server_check_verdict(round_number):
		return
	if has_pending_draft():
		return # The drafted room has to be placed before anything else.
	var slot := Session.get_slot(slot_id)
	if pending_pick_slot == slot_id:
		# Three backs on the table and nothing else may happen until one of them is
		# turned over. Same shape as the owed roll below, and for the same reason:
		# the turn stays open with no budget in it, a human clicks a card, and an
		# AI is asked so that its choice arrives after a pause rather than in the
		# frame the backs went down.
		if slot != null and slot.is_ai():
			_server_request_ai_turn(slot_id)
		return
	if _owed_roll_slot == slot_id:
		# Dice owed on the card in front of this seat. The turn stays open with no
		# budget in it — a human presses the button, and an AI is asked, which is
		# what puts a think delay in front of its throw instead of resolving in the
		# same frame the card appeared.
		if slot != null and slot.is_ai():
			_server_request_ai_turn(slot_id)
		return
	if owed_curse_slot == slot_id:
		# The dungeon's dice are already in front of this seat and an AI has already
		# been asked for them, in [method _server_end_turn]. Nothing else may happen
		# until they land.
		return
	if not has_action_left(slot_id):
		_server_end_turn(slot_id, {"flavour": tr("has done all it can")})
		return
	if slot != null and slot.is_ai():
		_server_request_ai_turn(slot_id)

#endregion


#region Server: dice
# The ONLY place randomness enters a roll. Everything downstream — item effects,
# and every event and attack still to be written — is handed the RESULT and is
# forbidden its own die, because it runs inside a _clt_* handler on every peer and
# would diverge on the first use.

## Rolls for [param slot_id] and broadcasts the faces. Returns the total, which is
## what a caller on the server acts on.
##
## Server only. The dice come off [member _roll_rng], which is seeded from the
## match seed and is its OWN stream: a roll added somewhere new must not shift the
## room deck, the item pool or the seat order, or every existing replay would
## change for a reason unrelated to any of them.
##
## Only the faces cross the wire. The number of dice does not, because every peer
## can already compute it — [method dice_for_roll] is arithmetic over the trait
## index and the satchel, both of which are facts everybody has.
func server_roll(slot_id: int, trait_id: StringName, situation: StringName = &"") -> int:
	if not Net.is_server():
		return 0
	var faces := Dice.roll(_server_rng(), dice_for_roll(slot_id, trait_id, situation))
	if Net.is_online():
		_clt_roll.rpc(slot_id, String(trait_id), String(situation), faces)
	else:
		_clt_roll(slot_id, String(trait_id), String(situation), faces)
	return Dice.total(faces)


## Hurts or heals one seat's trait. Positive [param delta] heals, negative
## damages. Server only; returns how far the clip actually moved.
##
## Refuses to broadcast a shift that would do nothing, so [signal trait_changed]
## always means something changed and a caller that burned a charge on a trait
## already at its ceiling finds out here rather than after the fact.
func server_shift_trait(slot_id: int, trait_id: StringName, delta: int) -> int:
	if not Net.is_server():
		return 0
	var pawn := get_pawns().get_pawn(slot_id)
	if pawn == null or not pawn.can_shift(trait_id, delta, is_lethal()):
		return 0
	if Net.is_online():
		_clt_shift_trait.rpc(slot_id, String(trait_id), delta)
	else:
		_clt_shift_trait(slot_id, String(trait_id), delta)
	return delta


## The one legitimate source of randomness on the server. Seeded from the match
## seed and its OWN stream, so a roll added somewhere new cannot shift the room
## deck, the item pool, the card decks or the seat order — every existing replay
## would otherwise change for a reason unrelated to any of them.
func _server_rng() -> RandomNumberGenerator:
	if _roll_rng == null:
		_roll_rng = RandomNumberGenerator.new()
		_roll_rng.seed = hash("rolls:%d" % Session.match_seed)
	return _roll_rng


## The curse roll: the tabletop's haunt roll, made at the end of any turn a curse
## came up in. [constant CurseTrack.ROLL_DICE] dice against the number of curses
## the whole table has drawn, and it has to BEAT that number.
##
## [b]Not a trait roll.[/b] Nobody's character is being tested — the dungeon is
## being counted — so it carries no seat, no trait and no situation, and it is its
## own fact rather than a [TraitRoll]. Nothing a player carries can help.
##
## Server only, like every other roll. Only the faces cross the wire; the
## threshold is [member CurseTrack.drawn], which every peer already has.
##
## [b]The throw and the verdict are two facts, a whole [constant ROLL_BEAT] apart.[/b]
## That is the same split an event's dice have and it matters more here: this is the
## roll the entire table is on the wrong side of, and the dice landing, the number
## being read and the night starting used to happen in one frame. Now the dice land,
## everybody adds them up, and only then does the dungeon answer.
func server_curse_roll() -> void:
	if not Net.is_server() or not get_curses().pending_roll:
		return
	var faces := Dice.roll(_server_rng(), CurseTrack.ROLL_DICE)
	if Net.is_online():
		_clt_curse_roll.rpc(faces)
	else:
		_clt_curse_roll(faces)


## The dungeon's dice, thrown by the seat holding them, and everything that
## follows from where they land.
##
## The whole shape of the moment lives here, because the whole point of it is that
## the parts arrive one at a time: the dice, then a beat to add them up, then the
## verdict, then — if it broke — the night itself, before the turn is allowed to
## end. Held on the SERVER so the table watches it together.
func _server_settle_curse(slot_id: int) -> void:
	if not Net.is_server() or owed_curse_slot != slot_id:
		return
	# Shut the door behind the throw before anything is awaited — see
	# [member _curse_in_flight]. [member owed_curse_slot] deliberately STAYS set: the
	# seat is still dealing with the dungeon's dice for the whole of the throw and
	# the answer, and its turn menu has no business coming back for the two beats in
	# between. What says there is nothing left to press is
	# [member last_curse_thrown], which [method _clt_curse_roll] sets.
	_curse_in_flight = true
	server_curse_roll()
	await get_tree().create_timer(ROLL_BEAT).timeout
	if not is_running:
		_curse_in_flight = false
		return
	if Net.is_online():
		_clt_settle_curse.rpc()
	else:
		_clt_settle_curse()

	# Relief is a moment; dread is an event. A roll that held is read and moved on
	# from, and one that broke is followed by [method _server_hold_for_herald] on
	# the way out of the turn — which is a great deal longer.
	if not get_curses().broken:
		await get_tree().create_timer(CURSE_BEAT).timeout
		if not is_running:
			_curse_in_flight = false
			return
	# And only now does the seat stop holding them — a moment before the turn ends,
	# so the menu never comes back for a frame in between.
	_curse_in_flight = false
	owed_curse_slot = -1
	if Net.is_online():
		_clt_owe_curse_roll.rpc(-1)
	else:
		_clt_owe_curse_roll(-1)
	_server_end_turn(slot_id, {"flavour": _owed_curse_flavour})


## Whether damage may take a piece all the way to the skull.
##
## The tabletop lets nobody die while the house is still just a house, and turns
## lethal the moment the haunt begins. This was written as a QUESTION rather than
## a constant against exactly this day: every clamp in [Traits] already read it,
## so a whole half of the match became deadly by this one line learning an answer.
func is_lethal() -> bool:
	return get_haunt().running()


## Whether a broken curse roll actually turns the dungeon on the party.
##
## True. The clock was always real — curses accumulate, the roll is made, and
## [member CurseTrack.broken] flips the first time it comes up short — and this is
## the line that put something on the other side of it. It stays a method rather
## than a constant because [code]--events[/code] and the exploration harnesses want
## to reason about a match that stops at the break.
func haunt_enabled() -> bool:
	return true

#endregion


#region The haunt
# The second half of the match. It begins the first time the curse roll comes up
# short, and everything about it — which night, which monsters, where they stand,
# what each side has to do — is DERIVED on every peer out of the one fact that was
# already being sent. See docs/haunt.md.
#
# Only three things here are broadcast, and each is a decision rather than a
# consequence: the forced break, a monster's step, and an exchange of blows.

## Turns the break into a night, on every peer, out of content alone.
##
## Called from both handlers that can break the track — the roll and the forced
## break — because a haunt beginning is one thing that happens for two reasons,
## and [method HauntState.begin] refuses a second call.
##
## [b]Nothing is sent.[/b] The curse that broke it is on the track, the reveal is a
## table, the spawns are on the [HauntDef] and the rooms are on the board. Every
## peer walks the same list in the same order and arrives at the same monsters
## with the same ids. This is the whole argument for keeping a haunt content.
func _begin_haunt() -> void:
	var curses := get_curses()
	var haunt := get_haunt()
	if not haunt_enabled() or not curses.broken or haunt.begun():
		return
	var haunt_id := HauntCatalog.reveal(curses.last_curse)
	if not haunt.begin(haunt_id, round_number, curses.last_curse,
			curses.last_slot, curses.last_room):
		return
	haunt.populate(get_foes())

	var def := haunt.def()
	log_line.emit("— %s —" % haunt.display_name())
	log_line.emit(tr(def.tome) if def != null else "")
	for foe in get_foes().standing():
		var room := get_board().get_room(foe.room_id)
		log_line.emit(tr("%s is in %s.") % [
			foe.display_name(),
			RoomCatalog.display_name(room.def_id) if room != null else tr("the dark"),
		])
	log_line.emit("%s: %s" % [
		HauntSide.display_name(HauntSide.HEROES),
		HauntGoal.describe(haunt.goal_of(HauntSide.HEROES), HauntSide.HEROES),
	])
	# The reveal is held on a barrier rather than a card beat. It used to borrow the
	# card's, on the grounds that a reveal is a card and the biggest one in the game
	# — but nothing ever put it on the card stage, so what that bought was a pause
	# with the board in it. [PhaseHerald] is what goes in this one, and it stays up
	# until every human peer has read it.
	herald_serial += 1
	if Net.is_server():
		_herald_acks.clear()
		_herald_to_watch = true
	haunt_begun.emit(haunt.haunt_id)
	foes_changed.emit()
	pawns_changed.emit() # Damage is no longer clamped: every sheet reads differently.


## Whether there is anything left behind any door.
##
## Server only — it asks the room deck, which is server-private. This is the whole
## reason a match cannot hang now that the round cap is gone: exploration is the
## only thing that draws curses, curses are the only thing that breaks the track,
## and the track breaking is the only thing that starts the half of the match that
## can end. When exploring stops being possible, so does waiting.
func _server_exploration_exhausted() -> bool:
	if not Net.is_server() or get_curses().broken:
		return false
	return _server_deck().is_empty() or get_board().frontier_doors().is_empty()


## Breaks the track with no roll, because there was nothing left to roll for.
##
## Server only, and it IS a fact rather than a derivation: the room deck is
## server-private, so no client can work out that it has run out. Compare
## [method _begin_haunt], which is derived precisely because it can be.
func server_force_break() -> void:
	if not Net.is_server() or get_curses().broken:
		return
	if Net.is_online():
		_clt_force_break.rpc()
	else:
		_clt_force_break()


## Whether either side has finished, and if so ends the match. Returns true when
## the match is over, so every caller can simply stop.
##
## Idempotent and cheap, which is what lets it be asked after every single action
## rather than at tidy moments — a fight that ends a match must not leave a turn
## running on top of it.
func _server_check_verdict(round_no: int) -> bool:
	if not Net.is_server() or not is_running:
		return false
	var haunt := get_haunt()
	if haunt.over():
		return true
	if not haunt.running():
		return false
	var winner := _haunt_winner(round_no)
	if winner == &"":
		return false
	if Net.is_online():
		_clt_haunt_over.rpc(String(winner))
	else:
		_clt_haunt_over(String(winner))
	_server_finish_match()
	return true


## Who has won, or empty while it is still a match.
##
## The ordering — the living asked first, and the two places that bends — is
## [method HauntGoal.winner], beside the goals it reads. It is a pure function of
## the two goals and the bag, so it is a rule the harness can drive through its
## whole matrix rather than one that could only be reached by playing a match to
## exactly the right ending. This half is the part that is not pure: which round
## it is, and whose monsters are on the board.
func _haunt_winner(round_no: int) -> StringName:
	var haunt := get_haunt()
	return HauntGoal.winner(haunt.goal_of(HauntSide.HEROES),
		haunt.goal_of(HauntSide.DUNGEON), goal_context(round_no))


## Seats on a side with a piece still standing.
func _living_seats(side: StringName) -> PackedInt32Array:
	var out := PackedInt32Array()
	for slot_id in get_haunt().seats_on(side):
		if not get_pawns().is_dead(slot_id):
			out.append(slot_id)
	return out

#endregion


#region Server: the dungeon's turn
# One per round, after the last seat, and it is a STATE OF THE LOOP rather than an
# entry in turn_order — the seat order stays seats-only and stays derived from the
# match seed, so adding the dungeon changed nothing about how a match is set up.
#
# Every monster gets its Speed as actions and spends them exactly as a seat does:
# a step to a linked neighbour is one, a swing is one. It walks the door graph and
# never the walls, for the same reason a piece does.

## Runs the whole dungeon turn and returns when it is finished. Server only; each
## action is broadcast as it is taken.
func _server_dungeon_turn(round_no: int) -> void:
	if not Net.is_server() or not get_haunt().running():
		return
	if Net.is_online():
		_clt_dungeon_turn.rpc(round_no)
	else:
		_clt_dungeon_turn(round_no)
	# The same beat a seat's turn gets before its first action, and for the same
	# reason: the header changes, the banner wipes across and the camera goes to
	# whatever is about to move. All three used to happen in the frame the first
	# monster stepped, which read as the board rearranging itself.
	await get_tree().create_timer(TURN_BEAT).timeout
	if not is_running or not get_haunt().running() or not is_inside_tree():
		return

	for foe in get_foes().standing():
		while foe.can_act():
			if not is_running or not get_haunt().running() or not is_inside_tree():
				return
			if not _server_foe_action(foe):
				break
			await get_tree().create_timer(FOE_BEAT).timeout
			if _server_check_verdict(round_no):
				return


## One monster's action: hit something here, or take a step towards something.
## Returns false when there is nothing left for it to do, which ends its turn
## early rather than burning the rest of a budget on nothing.
func _server_foe_action(foe: Foe) -> bool:
	var quarry := _foe_quarry(foe)
	if quarry == -1:
		return false
	if get_pawns().room_of(quarry) == foe.room_id:
		_server_resolve_attack(quarry, foe.foe_id, true)
		return true

	# Not here. The route is a BFS over the DOOR graph — the same search a piece's
	# walk animation follows — so a monster comes round through the doorways rather
	# than through the wall it is standing against.
	var route := get_board().route(foe.room_id, get_pawns().room_of(quarry))
	if route.size() < 2:
		return false
	if Net.is_online():
		_clt_move_foe.rpc(foe.foe_id, route[1])
	else:
		_clt_move_foe(foe.foe_id, route[1])
	return true


## What this monster is going for: the living hero it can reach in the fewest
## rooms, ties going to the lowest [member Pawn.slot_id].
##
## Deterministic, and it has to be even though only the server ever asks — the AI
## is not the only thing that would notice a monster changing its mind, the replay
## fingerprints would.
func _foe_quarry(foe: Foe) -> int:
	var best := -1
	var best_distance := -1
	for slot_id in _living_seats(HauntSide.HEROES):
		var route := get_board().route(foe.room_id, get_pawns().room_of(slot_id))
		if route.is_empty():
			continue # Nothing links the two; it cannot get there at all.
		var distance := route.size()
		if best == -1 or distance < best_distance:
			best = slot_id
			best_distance = distance
	return best

#endregion


#region Server: blows
# An attack is the tabletop's opposed roll and nothing more: both sides throw
# Might, the higher total hurts the lower by the DIFFERENCE, and a tie hurts
# nobody. Who attacked decides only who paid an action for it — winning a fight
# you did not start is entirely possible, and it is one of the better things that
# can happen to a cornered piece.

## Wire-side of the attack verb. The seat swings; who wins is not its business.
func _server_attack(slot_id: int, foe_id: int) -> void:
	if not is_running or slot_id != current_slot_id or has_pending_draft():
		return
	if not can_attack(slot_id, foe_id):
		return
	_server_resolve_attack(slot_id, foe_id, false)


## Rolls both halves and broadcasts them together.
##
## [b]One fact for the whole exchange.[/b] Both sets of faces cross the wire and
## the damage does not, because the damage is arithmetic every peer can do on
## dice it can all see — the same call [method _clt_curse_roll] makes when it
## sends the faces and lets each peer decide whether they broke. A roll and what
## it meant are still two things; here the second is a subtraction rather than a
## verdict, and a subtraction does not need an authority.
func _server_resolve_attack(slot_id: int, foe_id: int, by_foe: bool) -> void:
	if not Net.is_server():
		return
	var foe := get_foes().get_foe(foe_id)
	if foe == null or not foe.is_standing():
		return
	# The seat's half goes through dice_for_roll, so a satchel and a curse both
	# count towards a swing on exactly the terms they count towards anything else.
	# The monster's does not: it carries nothing and is cursed by nothing.
	var hero_faces := Dice.roll(_server_rng(),
		dice_for_roll(slot_id, Traits.MIGHT, &"combat"))
	var foe_faces := Dice.roll(_server_rng(), foe.combat_dice())
	if Net.is_online():
		_clt_attack.rpc(slot_id, foe_id, by_foe, hero_faces, foe_faces)
	else:
		_clt_attack(slot_id, foe_id, by_foe, hero_faces, foe_faces)


## Takes [param steps] of damage out of one seat, spread across the traits it
## comes off.
##
## The split is [method Traits.split_damage] — deterministic, so it runs here
## inside a [code]_clt_*[/code] handler on every peer with nothing sent, exactly
## like a curse's bite and an event's outcome. Applied in [constant Traits.ALL]
## order and as one shift per trait, so a hit of three is two log lines at worst
## rather than three.
func _hurt_pawn(slot_id: int, steps: int, physical: bool = true) -> void:
	var pawn := get_pawns().get_pawn(slot_id)
	if pawn == null or steps <= 0:
		return
	var split := Traits.split_damage(pawn.trait_values(), steps, physical)
	for trait_id in Traits.ALL:
		var take := int(split.get(trait_id, 0))
		if take > 0:
			_shift_and_log(slot_id, trait_id, -take)

#endregion


#region Server: satchels
# Only Search costs an action. Using, giving and discarding are free, because
# each of them strictly reduces something the seat holds — charges or items — so
# no seat can take an unbounded number of them in one turn. That bound is what
# lets the AI be re-asked after every one of them without the turn hanging.
#
# None of these ends a turn, and none of them keeps one alive either: a seat with
# no budget has already had its turn ended by the time it could reach for one.

## Spends a charge. Checked with [method ItemEffects.can_apply] BEFORE the
## broadcast, so a charge is never burned on an effect that would do nothing.
func _server_use_item(slot_id: int, item_uid: int) -> void:
	if not is_running or slot_id != current_slot_id or has_pending_draft():
		return
	var item := get_items().find(slot_id, item_uid)
	if item == null or not item.can_be_used():
		return
	var def := item.def()
	if not ItemEffects.can_apply(def.effect, def.effect_args, effect_context(slot_id)):
		return
	if Net.is_online():
		_clt_use_item.rpc(slot_id, item_uid)
	else:
		_clt_use_item(slot_id, item_uid)


## Hands an item over. Both pieces must be standing in the same room — that is
## the whole rule, and it is checked here rather than in the HUD.
func _server_give_item(slot_id: int, item_uid: int, to_slot_id: int) -> void:
	if not is_running or slot_id != current_slot_id or has_pending_draft():
		return
	if get_items().find(slot_id, item_uid) == null:
		return
	if not give_targets().has(to_slot_id):
		return
	if Net.is_online():
		_clt_give_item.rpc(slot_id, to_slot_id, item_uid)
	else:
		_clt_give_item(slot_id, to_slot_id, item_uid)


func _server_drop_item(slot_id: int, item_uid: int) -> void:
	if not is_running or slot_id != current_slot_id or has_pending_draft():
		return
	if get_items().find(slot_id, item_uid) == null:
		return
	if Net.is_online():
		_clt_drop_item.rpc(slot_id, item_uid)
	else:
		_clt_drop_item(slot_id, item_uid)


## Picks something up off the floor. The ONE satchel verb that costs an action.
##
## It has to. Every other one is free because it strictly reduces what the seat
## holds, which is what bounds how many a turn can contain — and the server
## re-asks an AI after every action it takes. Picking up ADDS, so free drops and
## free pick-ups would be a loop with nothing to stop it. Charging for it also
## makes floor loot a real trade against searching rather than a strictly better
## version of it.
func _server_take_item(slot_id: int, item_uid: int) -> void:
	if not is_running or slot_id != current_slot_id or has_pending_draft():
		return
	if not can_take():
		return
	if get_items().find_on_floor(get_pawns().room_of(slot_id), item_uid) == null:
		return
	if Net.is_online():
		_clt_take_item.rpc(slot_id, item_uid)
	else:
		_clt_take_item(slot_id, item_uid)


func _server_item_deck() -> ItemDeck:
	if _item_deck == null:
		_item_deck = ItemDeck.build(Session.match_seed)
	return _item_deck

#endregion


#region Server: exploration and the draft
# Opening a door costs ONE action, the same as a step, and does not end the turn.
# It does tie the turn up until the drafted room is placed — that is the one
# decision a draft can produce, and it has to be finished before anything else.
#
# A piece has to be standing in the room the door belongs to, and it WALKS
# THROUGH: the action buys the door and the step past it together. That is what
# stops a seat parked on the entrance stripping all six of its doors in a turn —
# after the first one it is somewhere else, opening that room's doors instead.
# Exploration is a journey, not a starburst.

func _server_open_door(slot_id: int, door_id: int) -> void:
	if not is_running or slot_id != current_slot_id or has_pending_draft():
		return
	# Standing at the door earns the right to open it and the budget pays for it.
	# Both checked here and not in the HUD, because the HUD is not trusted.
	if not get_pawns().can_open(get_board(), slot_id, door_id):
		return
	_exploring_slot_id = slot_id
	_server_offer_from_deck(door_id)


## Draws until something can actually be placed here. Three outcomes, and the
## player is only ever asked about the third:
##   nothing in the deck fits  -> the door is a dead end, seal it
##   exactly one way to place  -> no decision to make, place it
##   several ways              -> offer the choice of where it goes
##
## [b]Cycling the deck is this function's business, never the player's.[/b] A
## room that fits nowhere here goes to the bottom on the way past
## ([method RoomDeck.next_offer]) and another is drawn, so what finally reaches
## the player is always placeable. Rejecting a room you have been shown is not
## an option, because the only unplaceable ones were filtered out before you
## ever saw one.
func _server_offer_from_deck(door_id: int) -> void:
	var offer := _server_deck().next_offer(get_board(), door_id)
	var options: Array[RoomPlacement] = offer["options"]
	if options.is_empty():
		_broadcast_seal(door_id)
	elif options.size() == 1:
		_broadcast_place(door_id, options[0])
	else:
		_broadcast_offer(door_id, offer["def_id"])


func _server_choose_placement(slot_id: int, index: int) -> void:
	if not has_pending_draft() or slot_id != _exploring_slot_id:
		return
	if index < 0 or index >= pending_options.size() or index == pending_choice:
		return
	if Net.is_online():
		_clt_set_choice.rpc(index)
	else:
		_clt_set_choice(index)


## [param index] of -1 means "whatever is currently previewed", which is what a
## human clicking Place sends. An AI names its pick outright in the same action,
## sparing it a round trip through the preview it cannot see anyway.
func _server_confirm_placement(slot_id: int, index: int = -1) -> void:
	if not has_pending_draft() or slot_id != _exploring_slot_id:
		return
	var chosen := pending_choice if index < 0 else index
	if chosen < 0 or chosen >= pending_options.size():
		return
	_broadcast_place(pending_door_id, pending_options[chosen])


## An exploration finished — the room landed, or the door turned out to be a dead
## end. It cost one action, which the [code]_clt_*[/code] handler already charged
## on every peer; all that is left is to turn over whatever the new room has
## printed in its corner, release the draft, and see whether the seat can still do
## anything.
##
## [param discovered_room_id] is the room that just appeared, or -1 when the door
## was sealed instead. A sealed door discovers nothing: the piece never left, and
## the room it is standing in was turned over long ago.
func _server_finish_exploration(discovered_room_id: int) -> void:
	if not Net.is_server() or _exploring_slot_id == -1:
		return
	var explorer := _exploring_slot_id
	_exploring_slot_id = -1
	_server_discover(explorer, discovered_room_id)
	# A drop could have moved things on while the draft was up.
	if explorer == current_slot_id:
		_server_after_action(explorer)


func _server_deck() -> RoomDeck:
	if _deck == null:
		_deck = RoomDeck.build(Session.match_seed)
	return _deck


func _broadcast_offer(door_id: int, def_id: StringName) -> void:
	if Net.is_online():
		_clt_offer_draft.rpc(door_id, String(def_id))
	else:
		_clt_offer_draft(door_id, String(def_id))


func _broadcast_place(door_id: int, placement: RoomPlacement) -> void:
	if Net.is_online():
		_clt_place_room.rpc(door_id, String(placement.def_id), placement.origin, placement.rotation)
	else:
		_clt_place_room(door_id, String(placement.def_id), placement.origin, placement.rotation)


func _broadcast_seal(door_id: int) -> void:
	if Net.is_online():
		_clt_seal_door.rpc(door_id)
	else:
		_clt_seal_door(door_id)

#endregion


#region Server: discovery — the room's symbol
# A room is DISCOVERED exactly once, by whoever opened the door onto it, in the
# same breath as stepping through. There is no second way in: a room already on
# the board has already been turned over, so walking back into it does nothing.
# That is what makes exploring the risk and moving the safe thing to do.
#
# The symbol itself is content ([RoomDef.symbol], identical on every peer and
# never sent). Everything the symbol makes you DRAW comes off a server-only deck,
# which is the only part that has to be broadcast — the same split the item pool
# has always had.

## Turns over whatever is printed in the corner of a room that has just appeared.
func _server_discover(slot_id: int, room_id: int) -> void:
	if not Net.is_server() or room_id < 0:
		return
	var room := get_board().get_room(room_id)
	if room == null:
		return
	var symbol := RoomCatalog.symbol_of(room.def_id)
	# Only the deck symbols come through here: a BOON has no deck and no secret,
	# so it was already applied on every peer inside [method _clt_place_room].
	if RoomSymbol.draws_card(symbol):
		_server_offer_cards(slot_id, symbol)


## Deals the backs.
##
## Draws up to [constant CARDS_OFFERED] off the symbol's deck and holds them —
## only the count goes out, never the ids. A room with nothing to give (an emptied
## deck, or a full satchel in front of an item room) deals nothing and says so on
## the spot, which is the same "turns the room over and finds nothing" it always
## was and, importantly, does not halt the piece.
func _server_offer_cards(slot_id: int, symbol: StringName) -> void:
	_offered_cards.clear()
	# An item room in front of a full satchel has nothing for this seat. Checked
	# before the deal rather than after the pick, so nobody is offered a choice
	# between three things they cannot carry.
	var wanted := CARDS_OFFERED
	if symbol == RoomSymbol.ITEM and not get_items().has_room(slot_id):
		wanted = 0
	for _i in wanted:
		# Annotated rather than inferred: the three decks are separate classes with
		# the same shape and no common base to name, so [method _server_deck_for]
		# hands back a Variant and the type has to be stated here.
		var drawn: StringName = _server_deck_for(symbol).draw()
		if drawn == &"":
			break
		_offered_cards.append(drawn)

	if _offered_cards.is_empty():
		_broadcast_card(slot_id, symbol, &"")
		return

	pending_pick_slot = slot_id
	pending_pick_symbol = symbol
	if Net.is_online():
		_clt_offer_cards.rpc(slot_id, String(symbol), _offered_cards.size())
	else:
		_clt_offer_cards(slot_id, String(symbol), _offered_cards.size())


## A back was turned over. The other two go back UNDER the deck.
##
## Under rather than on top, and back rather than gone: a hand you did not take is
## not a hand that was destroyed, and putting it under is the only placement that
## does not let a seat learn the top of the deck by declining it. It also keeps
## every count honest — thirteen curses is still thirteen curses.
func _server_pick_card(slot_id: int, index: int) -> void:
	if pending_pick_slot != slot_id or _offered_cards.is_empty():
		return
	if index < 0 or index >= _offered_cards.size():
		return
	var symbol := pending_pick_symbol
	var chosen: StringName = _offered_cards[index]
	for i in _offered_cards.size():
		if i != index:
			_server_deck_for(symbol).bottom(_offered_cards[i])
	_offered_cards.clear()
	pending_pick_slot = -1
	pending_pick_symbol = RoomSymbol.NONE

	if Net.is_online():
		_clt_clear_offer.rpc()
	else:
		_clt_clear_offer()
	_server_take_card(slot_id, symbol, chosen)

	# And back into the turn loop. The discovery used to finish inside
	# [method _server_finish_exploration], which called this on the way out; now it
	# finishes HERE, one player decision later, so this is where the turn has to be
	# picked back up. Without it the match simply stops after the first card.
	if slot_id == current_slot_id:
		_server_after_action(slot_id)


## Whichever deck a symbol deals from. The three are server-only for the same
## reason [RoomDeck] is — the undrawn order should stay secret — which is why the
## pick is a position and never an id.
func _server_deck_for(symbol: StringName) -> Variant:
	match symbol:
		RoomSymbol.CURSE:
			return _server_curse_deck()
		RoomSymbol.EVENT:
			return _server_event_deck()
	return _server_item_deck()


## The chosen card, turned face up and put into play.
func _server_take_card(slot_id: int, symbol: StringName, card_id: StringName) -> void:
	_broadcast_card(slot_id, symbol, card_id)
	if symbol == RoomSymbol.EVENT:
		_server_begin_event(slot_id, card_id)


## Takes the top of the item pool, or nothing. An empty id is a real answer, not
## a failure: a full satchel or an empty pool means the room simply has nothing
## for this seat, and nothing drawn means nothing to stop it walking on.
func _server_draw_item(slot_id: int) -> StringName:
	if not get_items().has_room(slot_id) or get_items().pool_left() <= 0:
		return &""
	return _server_item_deck().draw()


## An event card is face up. Does NOT roll for it.
##
## The dice are the seat's to throw — see [method _server_settle_event]. An event
## that rolled itself the moment it was turned over delivered a card, a set of
## faces and a verdict in the same frame; a player saw the result of three things
## and none of them happening.
##
## An event with no roll has nothing to wait for and resolves on the spot: its one
## outcome simply happens, which is what makes it a card that is not a test.
func _server_begin_event(slot_id: int, event_id: StringName) -> void:
	var def := EventCatalog.get_def(event_id)
	if def == null:
		return
	# Discarded to the bottom the moment it is drawn, so the deck never runs dry.
	# Rooms are geometry and may exist once; a draught under a door is a draught
	# under a door, and the next room is welcome to have one too.
	_server_event_deck().bottom(event_id)

	if not def.rolls():
		_server_resolve_event(slot_id, def, 0)
		return
	# Owed. The turn cannot end and no other action is taken until it is thrown —
	# see [method _server_after_action], which is also where an AI seat is asked to
	# get on with it.
	_owed_roll_slot = slot_id
	_owed_roll_event = event_id


## The seat threw. Rolls, shows the dice, waits, then resolves.
##
## The wait is the whole point of splitting this from the draw: the faces are
## broadcast first and stand on the table for [constant ROLL_BEAT] before the rung
## they add up to is lit. Two facts, in the order they happen, with a beat between
## them — instead of one frame in which everything was already true.
func _server_settle_event(slot_id: int) -> void:
	if _owed_roll_slot != slot_id or _owed_roll_event == &"":
		return
	var def := EventCatalog.get_def(_owed_roll_event)
	if def == null:
		_owed_roll_slot = -1
		_owed_roll_event = &""
		return
	# Cleared BEFORE the wait, so a second press arriving during it is dropped by
	# the guard above rather than throwing the dice twice.
	_owed_roll_slot = -1
	_owed_roll_event = &""

	var index := def.outcome_index(server_roll(slot_id, def.trait_id, def.situation))
	await get_tree().create_timer(ROLL_BEAT).timeout
	if not is_running or not is_inside_tree():
		return
	_server_resolve_event(slot_id, def, index)
	# The turn was held open for the throw and has nothing left in it now.
	if slot_id == current_slot_id:
		_server_after_action(slot_id)


## Broadcasts the rung, and whatever it turned up.
##
## The OUTCOME INDEX crosses the wire even though a peer holding the dice could
## work it out. That is deliberate and it is the same call [method
## server_shift_trait] makes: a roll and what the roll MEANT are two facts, and
## the second one is the server's verdict rather than an inference every peer is
## trusted to repeat. Everything the rung then does — trait shifts, the text — is
## content, and none of that is sent.
func _server_resolve_event(slot_id: int, def: EventDef, index: int) -> void:
	if Net.is_online():
		_clt_event_outcome.rpc(slot_id, String(def.id), index)
	else:
		_clt_event_outcome(slot_id, String(def.id), index)

	# A good turn of a card can turn something up, and the pool is server-only, so
	# it rides the same fact a room's own item symbol does.
	if bool(def.outcome(index).get("item", false)):
		_broadcast_card(slot_id, RoomSymbol.ITEM, _server_draw_item(slot_id))


func _broadcast_card(slot_id: int, symbol: StringName, card_id: StringName) -> void:
	if Net.is_online():
		_clt_draw_card.rpc(slot_id, String(symbol), String(card_id))
	else:
		_clt_draw_card(slot_id, String(symbol), String(card_id))
	# Only a card that EXISTS is worth holding for. A symbol whose deck had nothing
	# left is a line in the log and nothing on screen, and pausing the table in
	# front of nothing is the most annoying pause there is.
	if card_id != &"":
		_card_to_read = true
		_card_to_read_slot = slot_id


func _server_event_deck() -> CardDeck:
	if _event_deck == null:
		_event_deck = CardDeck.build(EventCatalog.all_ids(), "events", Session.match_seed)
	return _event_deck


func _server_curse_deck() -> CardDeck:
	if _curse_deck == null:
		_curse_deck = CardDeck.build(CurseCatalog.all_ids(), "curses", Session.match_seed)
	return _curse_deck

#endregion


#region Server: AI

## A seat may flip to AI mid-turn when its human drops. If that seat is the one
## we are waiting on, hand it to the director instead of stalling forever.
func _on_session_state_changed() -> void:
	if not Net.is_server() or not is_running or _awaiting_ai:
		return
	var slot := Session.get_slot(current_slot_id)
	if slot != null and slot.is_ai():
		_ai_director.ensure_agent(slot.slot_id, Session.match_seed)
		_server_request_ai_turn(slot.slot_id)


## Everything the agent is allowed to know, already narrowed to what is legal for
## it right now. An agent that can only pick from this list can never submit an
## action the server would drop — and a dropped AI action is a stalled turn.
func _server_request_ai_turn(slot_id: int) -> void:
	_awaiting_ai = true
	var board := get_board()
	var pawns := get_pawns()

	var here := PackedInt32Array()
	for door in pawns.doors_here(board, slot_id):
		here.append(door.door_id)

	var targets := pawns.move_targets(board, slot_id)
	# Neighbours that still have something to open. Walking towards one of these
	# is the difference between exploring and pacing the same two rooms.
	var worth_it := PackedInt32Array()
	for room_id in targets:
		for door in board.doors_of(room_id):
			if door.is_frontier():
				worth_it.append(room_id)
				break

	# Items it could actually fire, already filtered by can_apply, each tagged with
	# what it would do so the agent can prefer one without knowing any rules. The
	# args ride along verbatim: an effect that grows a new one must not also need a
	# change here to stay visible.
	var usable: Array = []
	for item in get_items().usable_items(slot_id, effect_context(slot_id)):
		var def := item.def()
		usable.append({
			"uid": item.item_uid,
			"effect": String(def.effect),
			"args": def.effect_args.duplicate(),
		})

	# Traits sitting on their lowest living value. The agent is told WHICH are in
	# trouble rather than the whole sheet, for the same reason it is handed
	# move_targets rather than the board: it should be choosing, not deducing.
	var critical := PackedStringArray()
	var pawn := pawns.get_pawn(slot_id)
	if pawn != null:
		for trait_id in Traits.ALL:
			if int(pawn.trait_index.get(trait_id, Traits.DEAD_INDEX)) <= Traits.MIN_LIVING_INDEX:
				critical.append(String(trait_id))

	# Somebody else's leavings, lying where this piece is standing.
	var floor_uids := PackedInt32Array()
	for item in floor_here():
		floor_uids.append(item.item_uid)

	# Monsters it could swing at from where it is standing — already filtered to the
	# legal ones, exactly like move_targets and doors_here. An agent that can only
	# pick from these lists can never submit an action the server would drop.
	var swings := _attackable_by(slot_id)
	var cornered := swings.size() > 0 and targets.is_empty() and here.is_empty()

	_ai_director.request_turn(slot_id, {
		"round": round_number,
		"attack_targets": swings,
		"swings_worth_it": _swings_worth_taking(slot_id, swings),
		"cornered": cornered,
		"haunt": String(get_haunt().haunt_id),
		"scores": scores.duplicate(),
		"turn_order": turn_order.duplicate(),
		"pawn_room": pawns.room_of(slot_id),
		"actions_left": pawns.actions_left(slot_id),
		"move_targets": targets,
		"targets_with_doors": worth_it,
		"doors_here": here,
		"pick_cards": pending_pick_count if pending_pick_slot == slot_id else 0,
		"owes_roll": _owed_roll_slot == slot_id,
		"owes_curse": owed_curse_slot == slot_id,
		"can_take": can_take(),
		"critical_traits": critical,
		"floor_here": floor_uids,
		"carried": get_items().count(slot_id),
		"usable_items": usable,
		"pending_options": pending_options.size() if has_pending_draft() else 0,
		"pending_room": String(pending_def_id),
	})


func _on_ai_action_ready(slot_id: int, action: Dictionary) -> void:
	if not Net.is_server():
		return
	var slot := Session.get_slot(slot_id)
	if slot == null or not slot.is_ai():
		return # A human dropped into this seat while the agent was thinking.
	_awaiting_ai = false
	_server_perform(slot_id, action)


## Ask the agent again once a draft lands in front of an AI seat: choosing a
## placement is a second decision, made through the same funnel as the first.
func _server_ask_ai_to_place() -> void:
	if not Net.is_server() or not has_pending_draft():
		return
	var slot := Session.get_slot(_exploring_slot_id)
	if slot != null and slot.is_ai():
		_server_request_ai_turn(slot.slot_id)

#endregion


#region RPCs

@rpc("any_peer", "call_remote", "reliable")
func _srv_submit_action(action: Dictionary) -> void:
	if not Net.is_server():
		return
	_server_submit_action(multiplayer.get_remote_sender_id(), action)


## The second wire entry into this node, and the only one that is not a turn
## action — see [method request_ack_herald] for why it is allowed to be its own
## door. Untrusted like the first: the sender is resolved here and the serial is
## re-checked on the way in.
@rpc("any_peer", "call_remote", "reliable")
func _srv_ack_herald(serial: int) -> void:
	if not Net.is_server():
		return
	_server_ack_herald(multiplayer.get_remote_sender_id(), serial)


## An announcement is over. Sent rather than derived because the thing that ended
## it was a set of button presses on other people's machines, which is the one kind
## of fact no peer can work out for itself.
@rpc("authority", "call_local", "reliable")
func _clt_close_herald() -> void:
	herald_closed.emit()


@rpc("authority", "call_local", "reliable")
func _clt_begin_turn(order_index: int, round_no: int) -> void:
	_order_index = order_index
	round_number = round_no
	current_slot_id = turn_order[order_index]
	_awaiting_ai = false
	_turn_open = true
	# A turn cannot begin with the dungeon's dice still owed — the previous one
	# could not have ended. Cleared anyway, on every peer, for the reason the offer
	# above it is: "should already be" is how a turn loop wedges.
	owed_curse_slot = -1
	last_curse_thrown = false
	# The dungeon's turn is over the moment a seat's begins. Derived from the two
	# facts that bracket it rather than sent, exactly like [member _turn_open].
	dungeon_turn = false
	acting_foe_id = -1
	# The card belongs to the turn it was drawn in. Cleared on every peer at the
	# same moment, from the same fact, so the banner never outlives its own turn.
	last_card_symbol = RoomSymbol.NONE
	last_card_id = &""
	last_card_text = ""
	last_card_outcome = -1
	last_card_slot_id = -1
	last_card_thrown = false
	_card_turn = false
	# The budget is a fact of the turn, not of the wire: every peer hands the same
	# seat the same number of rooms because they all hold the same roster.
	get_pawns().begin_turn(current_slot_id)
	turn_changed.emit(current_slot_id, round_number)
	pawns_changed.emit()

	if not Net.is_server():
		return

	# A piece that has been killed still comes round on the clock, and its turn is
	# that it does not get up. Handled as an ordinary turn that ends immediately
	# rather than by skipping the seat, so the round still advances, the dungeon
	# still gets its turn at the wrap, and the doom still runs — a table cannot win
	# by having nobody left to take a turn.
	if get_pawns().is_dead(current_slot_id):
		await get_tree().create_timer(TURN_BEAT).timeout
		if is_running and current_slot_id == turn_order[order_index]:
			_server_end_turn(current_slot_id, {"flavour": tr("does not get up")})
		return

	var slot := Session.get_slot(current_slot_id)
	if slot != null and slot.is_ai():
		# A beat before the first action, so a turn CHANGING is a thing that
		# happens on its own rather than the first half of the next thing. The
		# header swaps, the highlight moves, the camera settles — and only then
		# does a piece start moving.
		await get_tree().create_timer(TURN_BEAT).timeout
		if is_running and current_slot_id == turn_order[order_index]:
			_server_request_ai_turn(current_slot_id)


## The turn is over and was worth something. The POINTS are not sent: they are the
## roll the server just broadcast, and a fact that can be derived must not also be
## a second copy of itself, free to disagree with the first.
@rpc("authority", "call_local", "reliable")
func _clt_resolve_turn(slot_id: int, flavour: String) -> void:
	# Shut on every peer the moment the turn is over, and not reopened until the
	# next one begins. Between the two the table may be reading a card — see
	# [constant CARD_BEAT] — and nobody may act, including the seat that has just
	# finished and may still have budget it chose not to spend.
	_turn_open = false
	var points := 0
	var throwless := get_haunt().running() or _card_turn
	if throwless:
		# The placeholder score has stood down — see [method _server_end_turn]. A turn
		# in the second half is worth what it did, not what it rolled at the end; a
		# turn that drew a card is worth the card. Mirrored here off the same facts
		# the server decided by, so no peer goes looking for dice that never landed.
		pass
	elif last_roll != null and last_roll.slot_id == slot_id:
		points = last_roll.total()
	else:
		# The server rolls immediately before broadcasting this, on the same node,
		# over a reliable channel — so the dice are always already here.
		push_error("MatchController: seat %d resolved with no roll to score" % slot_id)

	scores[slot_id] = int(scores.get(slot_id, 0)) + points
	var slot := Session.get_slot(slot_id)
	var who := slot.display_name if slot != null else tr("Seat %d") % slot_id
	turn_resolved.emit(slot_id, points, flavour)
	if throwless:
		log_line.emit("%s %s." % [who, flavour])
	else:
		log_line.emit(tr("%s %s. (+%d)") % [who, flavour, points])


## A piece stepped through a linked door. The action is charged HERE, on every
## peer, which is why the budget never needs to cross the wire.
@rpc("authority", "call_local", "reliable")
func _clt_move_pawn(slot_id: int, room_id: int) -> void:
	if not get_pawns().move_to(get_board(), slot_id, room_id):
		# The server only ever broadcasts moves it just validated, so this means
		# this peer's board or roster is not the server's. Say so loudly, but do
		# not stall: a desynced piece is a bug, a hung match is worse.
		push_error("MatchController: seat %d cannot reach room %d — pieces have diverged" % [
			slot_id, room_id])
	else:
		_spend_action(slot_id)
		var slot := Session.get_slot(slot_id)
		var who := slot.display_name if slot != null else tr("Seat %d") % slot_id
		var room := get_board().get_room(room_id)
		log_line.emit(tr("%s moves into %s. (%d left)") % [
			who, RoomCatalog.display_name(room.def_id) if room != null else tr("the dark"),
			get_pawns().actions_left(slot_id),
		])
	if Net.is_server():
		_server_after_action(slot_id)


## Dice hit the table. The FACES are the fact — not the total, and not the number
## of dice: a total cannot be rerolled, and the count is arithmetic every peer can
## already do off the trait index and the satchel.
##
## Nothing is decided here. A roll is a number the caller on the server then acts
## on; what it MEANT arrives as its own fact, so the two can be read separately in
## the log and neither has to be trusted to imply the other.
@rpc("authority", "call_local", "reliable")
func _clt_roll(slot_id: int, trait_id: String, situation: String, faces: PackedByteArray) -> void:
	var trait_name := StringName(trait_id)
	var task := StringName(situation)
	# BOTH sources, or the line the player reads would not add up to the dice in
	# front of them — a curse takes and gives on exactly the same terms an item
	# does, and [method dice_for_roll] already sums the two.
	var bonus := get_items().roll_bonus(slot_id, task) + get_curses().roll_bonus(slot_id, task)
	last_roll = TraitRoll.create(slot_id, trait_name, task, faces,
		get_pawns().trait_value(slot_id, trait_name), bonus)
	# Dice thrown FOR the card on the table. Noted on every peer from the fact that
	# just arrived rather than sent, and it is what separates "nobody has thrown
	# yet" from "the dice are on the table and settling" — two states that both
	# have an unlit ladder, and only the first of which wants a button under it.
	if slot_id == last_card_slot_id and last_card_outcome < 0:
		last_card_thrown = true

	var slot := Session.get_slot(slot_id)
	var who := slot.display_name if slot != null else tr("Seat %d") % slot_id
	log_line.emit(tr("%s rolls %s") % [who, last_roll.describe()])
	dice_rolled.emit(last_roll)


## A trait clip moved. Positive heals, negative damages; the STEPS cross the wire
## and the resulting value does not, because the track is content and identical on
## every peer — sending the value would be a second copy of the truth, free to
## disagree with the first.
@rpc("authority", "call_local", "reliable")
func _clt_shift_trait(slot_id: int, trait_id: String, delta: int) -> void:
	if _shift_and_log(slot_id, StringName(trait_id), delta) == 0:
		# The server only ever broadcasts a shift it just checked could move, so
		# this means this peer's pieces are not the server's.
		push_error("MatchController: seat %d's %s cannot move %d — pieces have diverged" % [
			slot_id, trait_id, delta])
		return
	pawns_changed.emit()


## Moves a clip and says so. The shared tail of every path that hurts or mends
## somebody: the broadcast one above, and the two DERIVED ones — a curse's bite
## and an event's outcome — which need no fact of their own because the card id
## already says what they do, and a card is content.
##
## Returns how far the clip actually moved, which is zero when it was against a
## stop. A caller that needs that to be an error says so; a card that hits a piece
## already at the bottom of its track is simply a card that did nothing.
func _shift_and_log(slot_id: int, trait_id: StringName, delta: int) -> int:
	# Read BEFORE the shift. A blow is split across two traits and applied as two
	# shifts, so without this the second one announces a death the first one already
	# caused — and a piece cannot die twice however hard it is hit.
	var was_dead := get_pawns().is_dead(slot_id)
	var moved := get_pawns().shift_trait(slot_id, trait_id, delta, is_lethal())
	if moved == 0:
		return 0
	var who := _seat_name(slot_id)
	var pawn := get_pawns().get_pawn(slot_id)
	log_line.emit(tr("%s %s %d %s. (now %d)") % [
		who, tr("recovers") if moved > 0 else tr("loses"), absi(moved),
		Traits.display_name(trait_id), pawn.trait_value(trait_id) if pawn != null else 0,
	])
	if pawn != null and pawn.is_dead() and not was_dead:
		log_line.emit(tr("%s is dead.") % who)
	trait_changed.emit(slot_id, trait_id, moved)
	return moved


## A charge was spent. The effect runs HERE, on every peer, from state they all
## already share — it is deterministic and takes no randomness, so its outcome
## never has to be sent. See [ItemEffects].
@rpc("authority", "call_local", "reliable")
func _clt_use_item(slot_id: int, item_uid: int) -> void:
	var item := get_items().find(slot_id, item_uid)
	if item == null:
		push_error("MatchController: seat %d has no item #%d — satchels have diverged" % [
			slot_id, item_uid])
		return
	var def := item.def()
	var told := tr("%s uses %s to %s.") % [
		_seat_name(slot_id), item.display_name(),
		ItemEffects.describe(def.effect, def.effect_args),
	]
	if ItemEffects.apply(def.effect, def.effect_args, effect_context(slot_id)):
		get_items().consume(slot_id, item_uid)
		log_line.emit(told)
		items_changed.emit()
		pawns_changed.emit() # An effect may have moved the piece or paid it back.
	if Net.is_server():
		_server_after_action(slot_id)


@rpc("authority", "call_local", "reliable")
func _clt_give_item(from_slot_id: int, to_slot_id: int, item_uid: int) -> void:
	# Read the name before the transfer, while we still know whose it is.
	var handed := get_items().find(from_slot_id, item_uid)
	var handed_name := handed.display_name() if handed != null else tr("something")
	if get_items().transfer(from_slot_id, to_slot_id, item_uid):
		log_line.emit(tr("%s hands %s to %s.") % [
			_seat_name(from_slot_id), handed_name, _seat_name(to_slot_id)])
		items_changed.emit()
	else:
		push_error("MatchController: seat %d cannot hand #%d to %d — satchels have diverged" % [
			from_slot_id, item_uid, to_slot_id])
	if Net.is_server():
		_server_after_action(from_slot_id)


## Put down where the piece is standing. Which room that is never crosses the
## wire — every peer holds the same roster, so every peer works it out.
@rpc("authority", "call_local", "reliable")
func _clt_drop_item(slot_id: int, item_uid: int) -> void:
	var room_id := get_pawns().room_of(slot_id)
	var item := get_items().drop(slot_id, item_uid, room_id)
	if item == null:
		push_error("MatchController: seat %d has no item #%d — satchels have diverged" % [
			slot_id, item_uid])
	else:
		var room := get_board().get_room(room_id)
		log_line.emit(tr("%s leaves %s in %s.") % [
			_seat_name(slot_id), item.display_name(),
			RoomCatalog.display_name(room.def_id) if room != null else tr("the dark"),
		])
		items_changed.emit()
	if Net.is_server():
		_server_after_action(slot_id)


## Picked up off the floor. Costs an action, unlike the other satchel verbs.
@rpc("authority", "call_local", "reliable")
func _clt_take_item(slot_id: int, item_uid: int) -> void:
	var room_id := get_pawns().room_of(slot_id)
	var taken := get_items().find_on_floor(room_id, item_uid)
	if taken != null and get_items().take(slot_id, item_uid, room_id):
		log_line.emit(tr("%s picks up %s.") % [_seat_name(slot_id), taken.display_name()])
		items_changed.emit()
		_spend_action(slot_id)
	else:
		push_error("MatchController: seat %d cannot pick up #%d — floors have diverged" % [
			slot_id, item_uid])
	if Net.is_server():
		_server_after_action(slot_id)


## A room's symbol turned a card over.
##
## ONE fact for all three symbols, because all three do the same thing to the
## turn: whoever drew it stops where they stand. What the card IS differs, and
## every bit of that difference is content already on every peer — only which card
## came off the deck had to be told.
##
## An empty [param card_id] means the deck had nothing to give: a full satchel, an
## emptied pool, a curse deck that has run out. Nothing was drawn, so nothing
## stops — a room that turns up empty-handed is not a trap.
## A room dealt its cards face down. Only how MANY and what kind — never which,
## which is the whole of what a face-down card is.
##
## The count has to be sent: it comes off how much of a server-private deck is
## left, and that is the one thing about a deck a client cannot work out. Compare
## [method owes_roll], which is derived precisely because it can be.
@rpc("authority", "call_local", "reliable")
func _clt_offer_cards(slot_id: int, symbol: String, count: int) -> void:
	pending_pick_slot = slot_id
	pending_pick_symbol = StringName(symbol)
	pending_pick_count = count
	cards_offered.emit(slot_id, pending_pick_symbol, count)


## The backs are off the table, either because one was picked or because the turn
## moved on without them. What was picked arrives as an ordinary
## [method _clt_draw_card] straight after.
@rpc("authority", "call_local", "reliable")
func _clt_clear_offer() -> void:
	pending_pick_slot = -1
	pending_pick_symbol = RoomSymbol.NONE
	pending_pick_count = 0
	cards_offered.emit(-1, RoomSymbol.NONE, 0)


@rpc("authority", "call_local", "reliable")
func _clt_draw_card(slot_id: int, symbol: String, card_id: String) -> void:
	var mark := StringName(symbol)
	var drawn := StringName(card_id)
	last_card_symbol = mark
	last_card_id = drawn
	last_card_text = ""
	last_card_outcome = -1
	last_card_slot_id = slot_id
	last_card_thrown = false
	if drawn == &"":
		# WHY there was nothing is derivable on every peer — a full satchel and an
		# emptied pool are both public facts — so the server never has to say.
		var why := tr("there is nothing in it")
		if mark == RoomSymbol.ITEM and not get_items().has_room(slot_id):
			why = tr("has no hand free for what is in it")
		elif mark == RoomSymbol.CURSE:
			why = tr("the dungeon has nothing left to give it")
		log_line.emit(tr("%s turns the room over and %s.") % [_seat_name(slot_id), why])
		card_drawn.emit(slot_id, mark, drawn)
		return

	match mark:
		RoomSymbol.ITEM:
			var found := get_items().add(slot_id, drawn)
			if found == null:
				push_error("MatchController: seat %d cannot carry %s — satchels have diverged" % [
					slot_id, drawn])
			else:
				last_card_text = found.def().blurb
				log_line.emit(tr("%s finds %s here.") % [_seat_name(slot_id), found.display_name()])
				items_changed.emit()
		RoomSymbol.CURSE:
			var curse := CurseCatalog.get_def(drawn)
			# The room rides along because it is the OMEN ROOM: where the haunt's
			# monsters appear, if this is the curse that ends up breaking the track.
			# Derived here rather than sent — every peer holds the roster.
			if curse == null or not get_curses().take(
					slot_id, drawn, get_pawns().room_of(slot_id)):
				push_error("MatchController: seat %d cannot take curse %s — the dread has diverged" % [
					slot_id, drawn])
			else:
				last_card_text = curse.blurb
				log_line.emit(tr("%s takes %s — %s. (%d on the table)") % [
					_seat_name(slot_id), curse.display_name,
					curse.describe_standing(), get_curses().drawn,
				])
				# The bite is DERIVED, not broadcast. The curse id already says what
				# taking it costs, and a card is content: sending the trait change
				# would be a second copy of the truth, free to disagree with the first.
				_shift_and_log(slot_id, curse.bite_trait(), -curse.bite_steps())
				curses_changed.emit()
		RoomSymbol.EVENT:
			var event := EventCatalog.get_def(drawn)
			last_card_text = event.blurb if event != null else ""
			# The mirrored text stays English — it is a KEY the card view's label
			# auto-translates. The log embeds it in a sentence, so it translates here.
			log_line.emit("%s — %s" % [EventCatalog.display_name(drawn), tr(last_card_text)])

	# THE BRAKE, and the reason exploring is a risk rather than a free action:
	# drawing a card stops you moving for the rest of the turn. See
	# [method PawnRoster.halt] — the free satchel verbs survive it, the budget does
	# not, and the turn ends itself a moment later unless there is something free
	# left to do.
	get_pawns().halt(slot_id)
	pawns_changed.emit()
	# From here to the next _clt_begin_turn this is a CARD TURN, on every peer: no
	# score dice are thrown for it and none scored — see _clt_resolve_turn.
	_card_turn = true
	card_drawn.emit(slot_id, mark, drawn)


## Which rung of the event's ladder the roll landed on.
##
## The index crosses the wire even though a peer holding the dice could work it
## out, for the same reason [method server_shift_trait] sends a delta: a roll and
## what the roll MEANT are two facts, and the second is the server's verdict
## rather than an inference every peer is trusted to repeat identically.
##
## What the rung then DOES is applied here, on every peer, out of the catalog —
## exactly like an [ItemEffects] arm inside [method _clt_use_item], and safe for
## exactly the same reason: it is deterministic and it takes no dice of its own.
@rpc("authority", "call_local", "reliable")
func _clt_event_outcome(slot_id: int, event_id: String, index: int) -> void:
	var def := EventCatalog.get_def(StringName(event_id))
	if def == null:
		push_error("MatchController: no event %s — the catalogs have diverged" % event_id)
		return
	var outcome := def.outcome(index)
	last_card_symbol = RoomSymbol.EVENT
	last_card_id = def.id
	last_card_text = String(outcome.get("text", ""))
	last_card_outcome = index
	last_card_slot_id = slot_id
	log_line.emit("  %s" % tr(last_card_text))
	# In Traits.ALL order rather than the dictionary's — a Dictionary's iteration
	# order is not part of its contract, and two peers must apply the same shifts
	# in the same order for the same reason they must hash them in the same one.
	for shift in EventDef.shifts_of(outcome):
		_shift_and_log(slot_id, shift[0], int(shift[1]))
	pawns_changed.emit()
	card_drawn.emit(slot_id, RoomSymbol.EVENT, def.id)


## The dungeon's dice are owed, or have just been paid. The one piece of turn state
## that is sent rather than derived — see [member owed_curse_slot].
@rpc("authority", "call_local", "reliable")
func _clt_owe_curse_roll(slot_id: int) -> void:
	owed_curse_slot = slot_id
	last_curse_thrown = false
	if slot_id >= 0:
		log_line.emit(tr("%s holds the dungeon's dice. Six against %d.") % [
			_seat_name(slot_id), get_curses().threshold()])
	curse_roll_owed.emit(slot_id)


## The dungeon's dice are on the table. NOTHING is decided here: the faces are
## mirrored and shown, and the number they came to is left to be added up.
##
## A whole [constant ROLL_BEAT] separates this from [method _clt_settle_curse], and
## that pause is the entire reason they are two calls.
@rpc("authority", "call_local", "reliable")
func _clt_curse_roll(faces: PackedByteArray) -> void:
	last_curse_faces = faces
	last_curse_thrown = true
	var threshold := get_curses().threshold()
	if threshold == 1:
		log_line.emit(tr("The dungeon is counted: %s against %d curse.") % [
			Dice.describe(faces), threshold])
	else:
		log_line.emit(tr("The dungeon is counted: %s against %d curses.") % [
			Dice.describe(faces), threshold])
	curse_thrown.emit(faces, threshold)


## And the dungeon answers. Every peer compares the same mirrored faces against the
## same count and reaches the same verdict, so this call carries nothing at all.
@rpc("authority", "call_local", "reliable")
func _clt_settle_curse() -> void:
	var curses := get_curses()
	var threshold := curses.threshold()
	var total := Dice.total(last_curse_faces)
	var broke := curses.settle_roll(total)
	if broke:
		log_line.emit(tr("It comes up short. %s") % (
			tr("Something has been waiting a long time for that.")
			if haunt_enabled() else tr("Something notices. Nothing comes of it — yet.")))
	else:
		log_line.emit(tr("It holds. %d against %d — for now.") % [total, threshold])
	curse_rolled.emit(total, threshold, broke)
	curses_changed.emit()
	if broke:
		_begin_haunt()


## The dungeon has nothing left behind any door, so it stops waiting.
##
## A fact rather than a derivation, and the only part of the reveal that is: the
## room deck is server-private, so no client can see that it has run out. What
## happens NEXT is derived on every peer exactly as it is after an honest roll —
## which is why this handler is two lines and a call.
@rpc("authority", "call_local", "reliable")
func _clt_force_break() -> void:
	if not get_curses().force_break():
		return
	log_line.emit(tr("There is nothing left behind any door. The waiting is over."))
	curse_rolled.emit(0, get_curses().threshold(), true)
	curses_changed.emit()
	_begin_haunt()


## One side finished. The winner is the server's reading of the goals at the
## moment it read them, so unlike almost everything else here it is SENT: a peer
## re-deriving it after the fact would be scoring the match a second time, off
## state that has since moved on.
@rpc("authority", "call_local", "reliable")
func _clt_haunt_over(winner: String) -> void:
	var side := StringName(winner)
	if not get_haunt().finish(side):
		return
	log_line.emit(tr("The night ends. %s.") % (tr("What is left of the party walks out")
		if side == HauntSide.HEROES else tr("The dungeon keeps them")))
	foes_changed.emit()
	pawns_changed.emit()


## The dungeon's turn began: every monster gets its budget and every stunned one
## spends this turn getting back up. The budget never crosses the wire, for the
## same reason a seat's never does — every peer runs this handler at the same
## point in the same ordered stream of facts.
@rpc("authority", "call_local", "reliable")
func _clt_dungeon_turn(round_no: int) -> void:
	get_foes().begin_dungeon_turn()
	# The dungeon's turn is a state of the loop rather than an entry in
	# [member turn_order] — but it is still a TURN, and it now says so the way every
	# other one does: a banner, and a camera that follows whatever is moving. Both
	# read this pair, and both are cleared by the next seat's [method _clt_begin_turn].
	dungeon_turn = true
	acting_foe_id = -1
	log_line.emit(tr("Round %d: the dungeon moves.") % round_no)
	dungeon_turn_begun.emit(round_no)
	foes_changed.emit()


## A monster stepped through a linked door. The action is charged HERE, on every
## peer, which is why its budget never needs to be sent.
@rpc("authority", "call_local", "reliable")
func _clt_move_foe(foe_id: int, room_id: int) -> void:
	# Noted before the move, so the camera is already on the piece by the time it
	# starts walking rather than catching up with it afterwards.
	acting_foe_id = foe_id
	var foe := get_foes().get_foe(foe_id)
	if foe == null or not get_foes().move_to(get_board(), foe_id, room_id):
		push_error("MatchController: foe %d cannot reach room %d — monsters have diverged" % [
			foe_id, room_id])
	else:
		get_foes().spend(foe_id)
		var room := get_board().get_room(room_id)
		log_line.emit(tr("%s moves into %s.") % [
			foe.display_name(),
			RoomCatalog.display_name(room.def_id) if room != null else tr("the dark"),
		])
	foes_changed.emit()


## Blows. Both sets of faces are the fact; who was hurt and by how much is
## arithmetic every peer does on dice it can all see.
##
## [param by_foe] decides only who paid for the swing. The exchange itself is
## symmetrical — the higher total hurts the lower by the difference, whoever
## started it — which is the tabletop's rule and the reason a cornered piece is
## not simply a piece that is about to die.
@rpc("authority", "call_local", "reliable")
func _clt_attack(slot_id: int, foe_id: int, by_foe: bool,
		hero_faces: PackedByteArray, foe_faces: PackedByteArray) -> void:
	var foe := get_foes().get_foe(foe_id)
	if foe == null:
		push_error("MatchController: no foe %d — monsters have diverged" % foe_id)
		return
	# Built as a TraitRoll so the seat's half is an ordinary roll everywhere it is
	# read: the log describes it with its bonuses, and the dice on the table are the
	# ones the player was told they would throw.
	var bonus := get_items().roll_bonus(slot_id, &"combat") \
		+ get_curses().roll_bonus(slot_id, &"combat")
	last_roll = TraitRoll.create(slot_id, Traits.MIGHT, &"combat", hero_faces,
		get_pawns().trait_value(slot_id, Traits.MIGHT), bonus)

	var who := _seat_name(slot_id)
	var hero_total := Dice.total(hero_faces)
	var foe_total := Dice.total(foe_faces)
	log_line.emit(tr("%s %s %s — %s against %s.") % [
		foe.display_name() if by_foe else who, tr("lunges at") if by_foe else tr("swings at"),
		who if by_foe else foe.display_name(),
		Dice.describe(foe_faces if by_foe else hero_faces),
		Dice.describe(hero_faces if by_foe else foe_faces),
	])
	dice_rolled.emit(last_roll)

	var damage := absi(hero_total - foe_total)
	var on_foe := hero_total > foe_total
	if damage == 0:
		log_line.emit(tr("  Nothing in it. Neither gives ground."))
	elif on_foe:
		match get_foes().hurt(foe_id, damage):
			Foe.SLAIN:
				log_line.emit(tr("  %d through it. %s comes apart.") % [damage, foe.display_name()])
			Foe.STUNNED:
				log_line.emit(tr("  %d through it. %s goes down, and will get back up.") % [
					damage, foe.display_name()])
			_:
				log_line.emit(tr("  %d through it.") % damage)
	else:
		log_line.emit(tr("  %s takes %d.") % [who, damage])
		_hurt_pawn(slot_id, damage)

	# Whoever swung pays for it, win or lose. Charged here on every peer, like every
	# other action in the game.
	if by_foe:
		get_foes().spend(foe_id)
	else:
		_spend_action(slot_id)
	attack_resolved.emit(slot_id, foe_id, on_foe, damage)
	foes_changed.emit()
	pawns_changed.emit()
	if Net.is_server() and not by_foe:
		_server_after_action(slot_id)


## A room was drafted and there is more than one way to place it. Every peer
## recomputes the options from its own board — identical input, identical list —
## so the wire only carries which room it is.
@rpc("authority", "call_local", "reliable")
func _clt_offer_draft(door_id: int, def_id: String) -> void:
	pending_door_id = door_id
	pending_def_id = StringName(def_id)
	pending_options = get_board().legal_placements(door_id, RoomCatalog.get_def(pending_def_id))
	pending_choice = 0
	log_line.emit(tr("Drafted %s — %d ways to fit it.") % [
		RoomCatalog.display_name(pending_def_id), pending_options.size(),
	])
	draft_offered.emit(pending_def_id, pending_options.size())
	if Net.is_server():
		_server_ask_ai_to_place()


@rpc("authority", "call_local", "reliable")
func _clt_set_choice(index: int) -> void:
	pending_choice = index
	draft_choice_changed.emit(index)


@rpc("authority", "call_local", "reliable")
func _clt_place_room(door_id: int, def_id: String, origin: Vector2i, rotation: int) -> void:
	var description := _door_description(door_id)
	var room := get_board().place(RoomCatalog.get_def(StringName(def_id)), origin, rotation)
	_clear_pending()
	if room == null:
		# The server only ever broadcasts placements it just validated, so this
		# means this peer's board is not the server's. Say so loudly, but still
		# release the turn: a desynced board is a bug, a hung match is worse.
		push_error("MatchController: rejected placement of %s at %s — board has diverged" % [
			def_id, origin])
	else:
		board_changed.emit()
		# You go through the door you open — it is not a choice, so it is not a
		# separate action and it costs nothing extra. Derived on every peer from
		# the placement fact itself, which is why it needs no broadcast of its
		# own: the new room was placed against the opened door, so every peer
		# works out the same destination from facts it already has.
		var slot := Session.get_slot(current_slot_id)
		get_pawns().place_in(current_slot_id, room.room_id)
		log_line.emit(tr("%s opens onto %s. %s steps through.") % [
			description, RoomCatalog.display_name(room.def_id),
			slot.display_name if slot != null else tr("Seat %d") % current_slot_id,
		])
		# A BOON is the one symbol resolved here rather than by the server: it has
		# no deck, so everything about it — who discovered, which trait, one step
		# up — is already content plus this placement fact, and a fact that can be
		# derived must not be sent. It does not halt: the brake is on the card.
		var def := RoomCatalog.get_def(room.def_id)
		if def != null and def.symbol == RoomSymbol.BOON:
			if _shift_and_log(current_slot_id, def.boon_trait, 1) == 0:
				log_line.emit(tr("%s has nothing left to give — %s is already at their best.") % [
					def.display_name, Traits.display_name(def.boon_trait)])
	# Opening the door was the action; it is charged when the draft resolves, so
	# that a door and a step cost the same and neither can be taken for free.
	_spend_action(current_slot_id)
	if Net.is_server():
		# Stepping into a room for the first time is DISCOVERING it, and that is
		# what turns its symbol over. Which room it was is derived here rather than
		# remembered: the placement fact already says.
		_server_finish_exploration(room.room_id if room != null else -1)


@rpc("authority", "call_local", "reliable")
func _clt_seal_door(door_id: int) -> void:
	var description := _door_description(door_id)
	get_board().seal_door(door_id)
	_clear_pending()
	board_changed.emit()
	log_line.emit(tr("%s is bricked up — nothing fits behind it.") % description)
	_spend_action(current_slot_id)
	if Net.is_server():
		# Nothing appeared, so nothing was discovered. The action is still spent.
		_server_finish_exploration(-1)


@rpc("authority", "call_local", "reliable")
func _clt_match_over(standings: Array, winner: String) -> void:
	is_running = false
	current_slot_id = -1
	_clear_pending()
	match_over.emit(standings, StringName(winner))
	log_line.emit(tr("Match over. Returning to the lobby…"))

#endregion


func _clear_pending() -> void:
	if not has_pending_draft():
		return
	pending_door_id = -1
	pending_def_id = &""
	pending_options = []
	pending_choice = 0
	draft_cleared.emit()


func _seat_name(slot_id: int) -> String:
	var slot := Session.get_slot(slot_id)
	return slot.display_name if slot != null else tr("Seat %d") % slot_id


func _door_description(door_id: int) -> String:
	var door := get_board().get_door(door_id)
	if door == null:
		return tr("A door")
	var room := get_board().get_room(door.room_id)
	var where := RoomCatalog.display_name(room.def_id) if room != null else tr("the dungeon")
	return tr("The %s door of %s") % [BoardConfig.direction_name(door.dir), where]


func _build_standings() -> Array:
	var rows: Array = []
	for slot in Session.slots:
		rows.append({
			"slot": slot.slot_id,
			"name": slot.display_name,
			"score": int(scores.get(slot.slot_id, 0)),
			"side": String(get_haunt().side_of(slot.slot_id)),
			"dead": get_pawns().is_dead(slot.slot_id),
		})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["score"]) > int(b["score"]))
	return rows
