## A half of the match beginning, announced.
##
## Twice a match, and both times it is the biggest thing that has happened yet: the
## dungeon opening, and the night the curse track breaks into. Everything else in
## this interface is a thing that happened to one seat; these two happened to the
## whole table, and the screen stops for them.
##
## [b]It has no duration, and that is the point.[/b] A turn banner is a fixed beat
## because a turn changing hands has nothing on it to read. This has the name of the
## night, what it brought with it and what this seat now has to do — and there is no
## right number of seconds for that. So it stays up, and every human peer presses
## Continue for itself; the table moves on when the last of them has. See
## [method MatchController._server_hold_for_herald], which is the same barrier
## [signal Session.all_peers_in_scene] is reached by, with a cap on it for the
## player who walked away.
##
## [b]It is not a bigger turn banner.[/b] A turn changing hands wipes a band across
## the middle horizontally; a half of the match beginning darkens the whole screen
## and opens outwards from nothing. They have to be told apart at a glance from the
## far side of a room, so they move along different axes and neither is a scaled
## copy of the other.
##
## [b]The prose for the first half lives here.[/b] There is one dungeon and it opens
## once, so [constant OPENING] is not catalog content — where the haunt's words come
## off its [member HauntDef.tome], because there are many nights and each has its
## own.
class_name PhaseHerald
extends Control

## Which half is being announced. Only the colour and the words differ; the shape
## is the same because it is the same KIND of moment.
const EXPLORATION := &"exploration"
const HAUNT := &"haunt"

const IN := 0.75
const OUT := 0.55

## Bigger than [constant UiSkin.SIZE_TITLE], which is the biggest thing anywhere
## else. A phase is bigger than a turn and it should be able to say so without
## anybody having to compare it against something.
const SIZE_HERALD := 54

## How wide the rules that frame the title grow to, and how wide the paragraph
## under them is allowed to be. A line of prose longer than about this is a line a
## reader loses their place in.
const RULE_WIDTH := 560.0
const TOME_WIDTH := 720.0

## The first half, in full. Not content in a catalog because there is exactly one
## of it — the entrance is the same tile in every match, and this is what is
## printed over it.
## The eyebrow is EMPTY here and it is not an oversight. It said "THE FIRST HALF"
## for about an hour, which is the interface describing its own structure to a
## player who is trying to be somewhere — nothing in the fiction is called that, and
## nothing above "THE DUNGEON OPENS" needs saying. An empty line is hidden rather
## than drawn blank. The break keeps its eyebrow because that one names an event.
const OPENING := {
	"eyebrow": "",
	"title": "THE DUNGEON OPENS",
	"tome": "One room, six doors and no map. Everything behind them is still folded up in the dark, and it stays that way until somebody is the one who opens it.",
	"footer": "Explore. Draw what you find. The dungeon is counting.",
}

## What is printed over the break, above whichever night was behind it.
const BREAK_EYEBROW := "THE CURSE TRACK BREAKS"
const BREAK_FOOTER := "There is no more exploring. There is only this."

## What the gate says, per phase, one picked at random each time.
##
## [b]The button is in the fiction too.[/b] It said "I have read it" first, which is
## a form telling a player it has received their input — correct, robotic, and
## sitting directly under a paragraph that has just been trying to frighten them.
## The button is the last thing on that screen and the only thing on it anybody
## touches; it gets to be a line of dialogue.
##
## Several of each, because these are read twice a match for the whole life of the
## game and the second time you see a line is when it stops being a line and starts
## being a label.
const READY_LINES: Dictionary[StringName, Array] = {
	EXPLORATION: [
		"I don't know what awaits us",
		"How bad can it be?",
		"Somebody has to go first",
		"Light the lamp, then",
		"We're going in",
		"After you",
	],
	HAUNT: [
		"I have a bad feeling about this…",
		"We're going to need a bigger party",
		"So THAT'S what the bell was for",
		"Nobody panic",
		"I did not sign up for this",
		"Well. That happened",
	],
}

var _wash: ColorRect = null
var _column: VBoxContainer = null
var _eyebrow: Label = null
var _title: Label = null
var _rules: Array[Panel] = []
var _tome: Label = null
var _footer: Label = null
var _continue: Button = null
var _waiting: Label = null
var _tween: Tween = null
var _controller: MatchController = null
## Whether an announcement is in flight. The whole of what this widget knows about
## being on screen — see [HudStage].
var _playing: bool = false
var _stage: HudStage = null
## Which line the gate is wearing this time. Local and unseeded on purpose — see
## the note where it is rolled.
var _rng := RandomNumberGenerator.new()


static func build(controller: MatchController = null, stage: HudStage = null) -> PhaseHerald:
	var herald := PhaseHerald.new()
	herald.name = "PhaseHerald"
	herald.set_anchors_preset(Control.PRESET_FULL_RECT)
	# STOP, unlike the turn banner. This one is a thing the match is WAITING on, and
	# a stray click on the board behind it would be a click on a piece nobody can
	# move yet — the same reasoning the character sheet is drawn under.
	herald.mouse_filter = Control.MOUSE_FILTER_STOP
	herald.visible = false
	herald._stage = stage
	herald._controller = controller
	herald._build()
	return herald


## Whether a half of the match is being announced. [HudStage] asks this and
## nothing else.
func wants_screen() -> bool:
	return _playing


func _build() -> void:
	_rng.randomize()
	# A flat wash rather than the dread shader, and that is deliberate. The dimmer
	# under every other overlay is the curse count said in a way that cannot be
	# counted; this is the moment that count STOPPED meaning anything, so it would
	# be the one place the effect said something untrue.
	_wash = ColorRect.new()
	_wash.name = "Wash"
	_wash.color = Color(0.02, 0.02, 0.03, 0.86)
	_wash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_wash)

	var centre := CenterContainer.new()
	centre.name = "Centre"
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(centre)

	_column = VBoxContainer.new()
	_column.name = "Column"
	_column.alignment = BoxContainer.ALIGNMENT_CENTER
	_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_column.add_theme_constant_override(&"separation", 10)
	centre.add_child(_column)

	_eyebrow = _line("Eyebrow", UiSkin.SIZE_SMALL, UiSkin.INK_DIM)
	_column.add_child(_eyebrow)

	_column.add_child(_rule("RuleTop"))

	_title = _line("Title", SIZE_HERALD, UiSkin.INK_BRIGHT)
	_column.add_child(_title)

	_column.add_child(_rule("RuleBottom"))

	_tome = _line("Tome", UiSkin.SIZE_BODY, UiSkin.INK)
	_tome.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# A wrapping label reports a one-line minimum until it knows how wide it will
	# be, so without a stated width it would lay itself out as one enormous line —
	# the same trap [constant UiSkin.CARD_TEXT_WIDTH] exists for.
	_tome.custom_minimum_size = Vector2(TOME_WIDTH, 0.0)
	_column.add_child(_tome)

	_footer = _line("Footer", UiSkin.SIZE_SMALL, UiSkin.INK_DIM)
	_footer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_footer.custom_minimum_size = Vector2(TOME_WIDTH, 0.0)
	_column.add_child(_footer)

	# The gate. Hidden until the announcement has finished arriving, for the reason
	# [CardStage] holds its Roll button back: a button offered over the top of the
	# thing it dismisses invites a press that skips it.
	_continue = Button.new()
	_continue.name = "ContinueButton"
	# Filled per announcement — see [constant READY_LINES].
	_continue.text = READY_LINES[EXPLORATION][0]
	_continue.custom_minimum_size = Vector2(0.0, 56.0)
	_continue.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_continue.visible = false
	_continue.pressed.connect(_on_continue_pressed)
	UiMotion.wire_hover(_continue)
	_column.add_child(_continue)

	# What the table is waiting on once this peer has answered. Only ever seen in a
	# game with more than one person in it, which is exactly when it is worth saying.
	_waiting = _line("Waiting", UiSkin.SIZE_SMALL, UiSkin.INK_FAINT)
	_waiting.visible = false
	_column.add_child(_waiting)


func _line(node_name: String, size: int, tint: Color) -> Label:
	var label := Label.new()
	label.name = node_name
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override(&"font_size", size)
	label.add_theme_color_override(&"font_color", tint)
	return label


## One of the two hairlines framing the title. They grow out from nothing, which is
## done with [member Control.custom_minimum_size] rather than with a scale or a
## position: this is a child of a [VBoxContainer], and a container owns its
## children's positions but respects their stated minimum — so a width tween is the
## one kind of growth that cannot be re-sorted out from under it.
func _rule(node_name: String) -> Panel:
	var rule := Panel.new()
	rule.name = node_name
	rule.custom_minimum_size = Vector2(0.0, 1.0)
	rule.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rules.append(rule)
	return rule


#region Announcing

## The dungeon opens. Everything printed comes from [constant OPENING].
func open_exploration() -> void:
	_announce(EXPLORATION, UiSkin.GILT, OPENING["eyebrow"], tr(OPENING["title"]),
		tr(OPENING["tome"]), tr(OPENING["footer"]))


## The track broke and the night has a name.
##
## The words are the haunt's own — its [member HauntDef.tome] — and the footer is
## what THIS seat now has to do, which is not the same sentence on both sides of a
## table and will be even less so the day a reveal names a traitor.
##
## The tome goes through [code]tr()[/code] like every other line here. It is
## catalog content rather than a literal written on this screen, which is exactly
## why it was the one string that got missed: the English text is still the key,
## and this is the place the tome is actually READ — the log line
## [method MatchController._begin_haunt] prints a moment later had it right.
func open_haunt(haunt: HauntState, local_slot_id: int) -> void:
	var def := haunt.def() if haunt != null else null
	var side := haunt.side_of(local_slot_id) if haunt != null else HauntSide.HEROES
	var goal := haunt.goal_of(side) if haunt != null else {}
	_announce(HAUNT, UiSkin.DREAD, tr(BREAK_EYEBROW),
		haunt.display_name().to_upper() if haunt != null else tr("THE NIGHT"),
		tr(def.tome) if def != null else tr(BREAK_FOOTER),
		"%s — %s" % [HauntSide.display_name(side), HauntGoal.describe(goal, side)] \
			if not goal.is_empty() else tr(BREAK_FOOTER))


func _announce(kind: StringName, tint: Color, eyebrow: String, title: String,
		tome: String, footer: String) -> void:
	if not is_inside_tree():
		return
	_eyebrow.text = eyebrow
	# Hidden rather than drawn empty: a Label with nothing in it is still a line of
	# height, and the title would sit off centre for no visible reason.
	_eyebrow.visible = not eyebrow.strip_edges().is_empty()
	_eyebrow.add_theme_color_override(&"font_color", tint)
	_title.text = title
	_title.add_theme_color_override(&"font_color",
		UiSkin.INK_BRIGHT if kind == EXPLORATION else tint)
	_tome.text = tome
	_footer.text = footer
	for rule in _rules:
		rule.add_theme_stylebox_override(&"panel", UiSkin.flat(tint, 0))
		rule.custom_minimum_size.x = 0.0

	if _tween != null and _tween.is_valid():
		_tween.kill()
	_playing = true
	_settle()
	_wash.modulate.a = 0.0
	_column.modulate.a = 0.0
	_column.scale = Vector2(1.12, 1.12)
	_column.pivot_offset = _column.size * 0.5

	_tween = create_tween()
	# The dark first, and on its own. Something has to have gone quiet before
	# anything is worth saying into it.
	_tween.tween_property(_wash, "modulate:a", 1.0, IN * 0.5).set_trans(Tween.TRANS_SINE)
	# Then the words, settling DOWN onto their size rather than growing up into it.
	_tween.parallel().tween_property(_column, "modulate:a", 1.0, IN * 0.7) \
		.set_delay(IN * 0.3)
	_tween.parallel().tween_property(_column, "scale", Vector2.ONE, IN) \
		.set_delay(IN * 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	# And the rules open outwards from nothing, last, so the title is framed after
	# it has arrived rather than being boxed in on the way.
	for rule in _rules:
		_tween.parallel().tween_property(rule, "custom_minimum_size:x", RULE_WIDTH, IN) \
			.set_delay(IN * 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_callback(func() -> void: UiMotion.sweep(_title, tint, IN * 1.6))
	# And then it simply stands there. No interval, no timer: what closes this is a
	# button on every human's screen — see the note at the top.
	# Picked here rather than when the button goes up, so it is settled before the
	# announcement has finished arriving and cannot change under a pointer.
	#
	# [b]A local [RandomNumberGenerator], and this is the one place that is allowed.[/b]
	# Everything the SIMULATION does comes off a seeded stream, because two peers
	# that disagree have diverged — but what a button on one machine says is not a
	# fact about the match. Nothing reads it, nothing hashes it, and two players
	# seeing different words on their own screens is the feature.
	var lines: Array = READY_LINES.get(kind, READY_LINES[EXPLORATION])
	_continue.text = tr(String(lines[_rng.randi_range(0, lines.size() - 1)]))
	_tween.tween_callback(_offer_continue.bind(tint))


## Puts the gate up once the announcement has finished arriving.
func _offer_continue(tint: Color) -> void:
	_continue.visible = true
	_continue.disabled = false
	_waiting.visible = false
	UiMotion.sweep(_continue, tint, UiMotion.DWELL)


func _on_continue_pressed() -> void:
	# Dead on the way out, not on the way back. What comes back is everybody ELSE
	# finishing, which may be a while, and a button that stayed live through it
	# would take press after press for no effect.
	_continue.disabled = true
	_continue.visible = false
	# Only said when there is somebody to wait for. In a solo match the press IS the
	# answer and a line about waiting would be a lie about who else is here.
	_waiting.text = "Waiting for the rest of the table…"
	_waiting.visible = Session.human_slots().size() > 1
	if _controller != null:
		_controller.request_ack_herald()


## The table has finished reading. Fades out rather than cutting, and this is the
## only thing that closes a herald in an ordinary match.
func close() -> void:
	if not _playing:
		return
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_continue.visible = false
	_waiting.visible = false
	if not is_inside_tree():
		_close()
		return
	_tween = create_tween()
	_tween.tween_property(_column, "modulate:a", 0.0, OUT * 0.6).set_trans(Tween.TRANS_SINE)
	_tween.parallel().tween_property(_wash, "modulate:a", 0.0, OUT).set_trans(Tween.TRANS_SINE)
	_tween.tween_callback(_close)


## Takes it off screen at once, wherever it had got to. For a match ending under an
## announcement — the result screen is not something to fade a herald over.
func withdraw() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_close()


func _close() -> void:
	_playing = false
	_settle()


## Hands the question of whether this is on screen back to [HudStage], or answers
## it here when there is no stage — which is how [code]--hud[/code] builds one of
## these on its own.
func _settle() -> void:
	if _stage != null:
		_stage.refresh()
	else:
		visible = _playing

#endregion


## What can be got wrong here without anybody noticing: an announcement that takes
## longer to arrive than the server's floor, so the gate would be offered after the
## table was already free to move on. Checked by [code]--hud[/code] alongside the
## skin and the shaders.
static func authoring_errors() -> Array[String]:
	var errors: Array[String] = []
	if IN > MatchController.HERALD_BEAT:
		errors.append("%.2fs to arrive inside a %.2fs floor — the gate is offered too late" % [
			IN, MatchController.HERALD_BEAT])
	# Not the eyebrow: that one is deliberately empty — see [constant OPENING].
	for key in ["title", "tome", "footer"]:
		if String(OPENING.get(key, "")).strip_edges().is_empty():
			errors.append("the opening has no %s" % key)
	for kind: StringName in [EXPLORATION, HAUNT]:
		var lines: Array = READY_LINES.get(kind, [])
		if lines.is_empty():
			errors.append("%s has nothing for its gate to say" % kind)
		for line in lines:
			if String(line).strip_edges().is_empty():
				errors.append("%s has a blank line on its gate" % kind)
	return errors
