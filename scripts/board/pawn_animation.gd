## The two clips a piece needs: standing there, and being moved.
##
## [b]Why this is code and not a [code].tres[/code].[/b] Every pack vendored so far
## ships rigged characters and no animation whatsoever — a bind-pose "Take 001" and
## nothing else. So the clips have to come from somewhere, and an [AnimationLibrary]
## built here is the same call [RoomView] already makes for floors and walls:
## presentation that is cheap to generate is generated, and only the things an
## artist must author by hand — the models themselves — are scenes.
##
## [b]Rig-independent by construction.[/b] A swing is authored as an angle about an
## axis in the SKELETON's space ("rotate the thigh about the left-right axis"), and
## converted per bone into the parent-relative rotation an animation track actually
## stores. That conversion is the whole point: Synty rigs run the bone's own axis
## down its length and are inconsistent about which way, so a hand-authored
## quaternion that looks like a walk on one bone is a bone snapped sideways on the
## next. Read [method _swing_track] before changing any number below.
##
## Everything is expressed relative to the bone's REST pose, so a clip never has to
## know how tall a character is or how its arms are set — which is what lets one
## library drive all twelve models.
class_name PawnAnimation
extends RefCounted

const LIBRARY := &""

## Standing on a tile. The piece is not doing anything, and should still be alive.
const IDLE := &"idle"
## Crossing the board. Played for exactly as long as the piece is walking.
const WALK := &"walk"

## One full stride, in seconds. Paired with [constant PawnView.MOVE_SPEED]: one
## stride has to cover about one stride's worth of ground, or the feet skate.
## Change either and check the other.
const WALK_LENGTH := 0.55
const IDLE_LENGTH := 3.2

## Axes in the skeleton's own space. A character is authored facing +Z, so a leg
## swings about X and the body twists about Y.
const _SWING := Vector3.RIGHT
const _TWIST := Vector3.UP
const _LEAN := Vector3.BACK

## How far the arms come down out of the bind pose. Not quite 1.0: a figure with
## its arms welded to its sides reads as a corpse, and the last few degrees are
## what keeps a silhouette.
const _ARMS_DOWN := 0.88
## How far the forearms come in from there. Small — a visible elbow, not a pose.
const _ELBOW := 0.16

## Bone names are the pack's, verbatim, casing included — the Synty rig mixes
## `UpperArm_L` with `lowerarm_l` and a lookup that guesses wrong silently animates
## nothing at all. [method missing_bones] is what catches a rig that does not match.
const HIPS := &"Pelvis"
const REQUIRED: Array[StringName] = [
	HIPS, &"spine_01", &"spine_02", &"spine_03", &"head",
	&"UpperArm_L", &"UpperArm_R", &"lowerarm_l", &"lowerarm_r",
	&"Hand_L", &"Hand_R",
	&"Thigh_L", &"Thigh_R", &"calf_l", &"calf_r",
]

## The arm chains, shoulder → wrist. Read to work out which way each arm points
## in the bind pose, which is the only way to bring it down without guessing.
const _ARMS: Array[Array] = [
	[&"UpperArm_L", &"lowerarm_l", &"Hand_L"],
	[&"UpperArm_R", &"lowerarm_r", &"Hand_R"],
]


## The bones this expects and [param skeleton] does not have. Empty means the rig
## is drivable. A caller that gets a non-empty list should fall back rather than
## play a clip that moves nothing.
static func missing_bones(skeleton: Skeleton3D) -> Array[StringName]:
	var missing: Array[StringName] = []
	for bone_name in REQUIRED:
		if skeleton.find_bone(String(bone_name)) < 0:
			missing.append(bone_name)
	return missing


## Wires a whole instantiated model up to move, and returns the player driving it
## — or null if there was no rig here to drive.
##
## Everything a caller has to get right about attaching these clips is in here
## rather than in each caller: finding the rig, refusing a rig that does not match
## the pack ([method missing_bones]), throwing away the model's OWN
## [AnimationPlayer], and addressing bone tracks relative to [param owner] rather
## than to wherever in the model the skeleton happens to sit.
##
## [b]The imported player is dropped, not reused.[/b] It holds one bind-pose take
## nobody wants, and two players driving one skeleton is a fight over every bone.
##
## [param owner] is the node the player is parented to and that bone paths are
## resolved from — the piece on the board for [PawnView], the turntable pivot for
## [CharacterPortrait]. It is not necessarily [param art]'s parent, and it must not
## be assumed to be: a portrait spins the pivot and would spin the clips with it.
static func attach(owner: Node3D, art: Node3D) -> AnimationPlayer:
	var skeleton := find_skeleton(art)
	if skeleton == null:
		return null
	var missing := missing_bones(skeleton)
	if not missing.is_empty():
		push_warning("PawnAnimation: rig under %s is missing %s; leaving it still" % [
			art.name, missing])
		return null
	for imported in find_players(art):
		imported.get_parent().remove_child(imported)
		imported.free()

	var player := AnimationPlayer.new()
	player.name = "Animator"
	# root_node is relative to the PLAYER, and the player is a child of the owner,
	# so ".." lands on the owner and bone tracks are addressed from there.
	player.root_node = NodePath("..")
	player.add_animation_library(LIBRARY, build_library(skeleton, path_within(owner, skeleton)))
	player.autoplay = String(IDLE)
	owner.add_child(player)
	return player


static func find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node
	for child in node.get_children():
		var found := find_skeleton(child)
		if found != null:
			return found
	return null


static func find_players(node: Node) -> Array[AnimationPlayer]:
	var found: Array[AnimationPlayer] = []
	if node is AnimationPlayer:
		found.append(node)
	for child in node.get_children():
		found.append_array(find_players(child))
	return found


## Path from [param root] down to [param node], walked through parent links rather
## than asked of the scene tree — a view is assembled BEFORE it is added to one,
## which is the contract that keeps it independent of _ready() ordering.
static func path_within(root: Node, node: Node) -> NodePath:
	var parts := PackedStringArray()
	var walk := node
	while walk != null and walk != root:
		parts.append(String(walk.name))
		walk = walk.get_parent()
	parts.reverse()
	return NodePath("/".join(parts))


## Both clips, ready to hand to an [AnimationPlayer] whose `root_node` reaches
## [param skeleton] at [param skeleton_path].
static func build_library(skeleton: Skeleton3D, skeleton_path: NodePath) -> AnimationLibrary:
	var library := AnimationLibrary.new()
	library.add_animation(IDLE, _build_idle(skeleton, skeleton_path))
	library.add_animation(WALK, _build_walk(skeleton, skeleton_path))
	return library


## Breathing, a slow look around, and a bob small enough that you notice it only
## when it stops. A piece that is perfectly still reads as a piece that has crashed.
static func _build_idle(skeleton: Skeleton3D, path: NodePath) -> Animation:
	var clip := Animation.new()
	clip.length = IDLE_LENGTH
	clip.loop_mode = Animation.LOOP_LINEAR
	var t := IDLE_LENGTH

	_bob_track(clip, skeleton, path, HIPS, [
		[0.0, 0.0], [t * 0.5, -0.006], [t, 0.0],
	])
	_swing_track(clip, skeleton, path, &"spine_01", _SWING, [
		[0.0, 0.0], [t * 0.35, 1.6], [t * 0.7, -0.4], [t, 0.0],
	])
	_swing_track(clip, skeleton, path, &"spine_03", _SWING, [
		[0.0, 0.0], [t * 0.4, 1.1], [t * 0.75, -0.3], [t, 0.0],
	])
	_swing_track(clip, skeleton, path, &"head", _TWIST, [
		[0.0, 0.0], [t * 0.3, 3.5], [t * 0.6, 0.0], [t * 0.8, -3.0], [t, 0.0],
	])
	_settle_arms(clip, skeleton, path, [
		[0.0, 0.0], [t * 0.5, 2.2], [t, 0.0],
	], [
		[0.0, 0.0], [t * 0.5, -2.2], [t, 0.0],
	], _LEAN)
	return clip


## One stride. Legs lead, arms counter-swing, the hips rise twice per stride
## because both feet pass under the body once each.
static func _build_walk(skeleton: Skeleton3D, path: NodePath) -> Animation:
	var clip := Animation.new()
	clip.length = WALK_LENGTH
	clip.loop_mode = Animation.LOOP_LINEAR
	var t := WALK_LENGTH
	var half := t * 0.5

	_swing_track(clip, skeleton, path, &"Thigh_L", _SWING, [
		[0.0, -24.0], [half, 20.0], [t, -24.0],
	])
	_swing_track(clip, skeleton, path, &"Thigh_R", _SWING, [
		[0.0, 20.0], [half, -24.0], [t, 20.0],
	])
	# The knee only ever bends one way. Peaks a quarter-stride after the thigh, so
	# the foot tucks up as the leg comes through rather than dragging.
	_swing_track(clip, skeleton, path, &"calf_l", _SWING, [
		[0.0, 4.0], [t * 0.25, 42.0], [half, 2.0], [t * 0.75, 10.0], [t, 4.0],
	])
	_swing_track(clip, skeleton, path, &"calf_r", _SWING, [
		[0.0, 2.0], [t * 0.25, 10.0], [half, 4.0], [t * 0.75, 42.0], [t, 2.0],
	])
	_settle_arms(clip, skeleton, path, [
		[0.0, 18.0], [half, -18.0], [t, 18.0],
	], [
		[0.0, -18.0], [half, 18.0], [t, -18.0],
	], _SWING)
	_swing_track(clip, skeleton, path, &"spine_02", _TWIST, [
		[0.0, 4.0], [half, -4.0], [t, 4.0],
	])
	_bob_track(clip, skeleton, path, HIPS, [
		[0.0, 0.0], [t * 0.25, 0.018], [half, 0.0], [t * 0.75, 0.018], [t, 0.0],
	])
	return clip


## A rotation track for one bone, authored in DEGREES about [param axis] in the
## skeleton's space.
##
## An [constant Animation.TYPE_ROTATION_3D] track stores the bone's rotation
## relative to its PARENT, so an axis that means anything to an author ("swing the
## leg forwards") has to be carried down into that parent's frame first — which is
## what [method _global_rest] is for. Skip this and every clip has to be re-authored
## per bone by trial and error, and re-authored again the day a pack with a
## different rig arrives.
##
## [param base] is a parent-space rotation already applied to the bone — the arms
## coming down out of the bind pose — that the swing is layered on top of.
static func _swing_track(clip: Animation, skeleton: Skeleton3D, path: NodePath,
		bone_name: StringName, axis: Vector3, keys: Array,
		base: Quaternion = Quaternion.IDENTITY) -> void:
	var bone := skeleton.find_bone(String(bone_name))
	if bone < 0:
		return
	var parent := skeleton.get_bone_parent(bone)
	var parent_basis := _global_rest(skeleton, parent).basis
	var local_axis := (parent_basis.inverse() * axis).normalized()
	if local_axis.is_zero_approx():
		return
	var rest := skeleton.get_bone_rest(bone).basis.get_rotation_quaternion()

	var track := clip.add_track(Animation.TYPE_ROTATION_3D)
	clip.track_set_path(track, _bone_path(path, bone_name))
	for key: Array in keys:
		clip.rotation_track_insert_key(track, float(key[0]),
			Quaternion(local_axis, deg_to_rad(float(key[1]))) * base * rest)


## A vertical position track for one bone, authored as a fraction of how high that
## bone stands in the rest pose — so the same number is the same visible bob on a
## 1.8 m peasant and a 2.1 m wizard, and neither depends on the units the pack
## happened to be exported in.
static func _bob_track(clip: Animation, skeleton: Skeleton3D, path: NodePath,
		bone_name: StringName, keys: Array) -> void:
	var bone := skeleton.find_bone(String(bone_name))
	if bone < 0:
		return
	var rest := skeleton.get_bone_rest(bone).origin
	var reach := absf(_global_rest(skeleton, bone).origin.y)
	if is_zero_approx(reach):
		return

	var track := clip.add_track(Animation.TYPE_POSITION_3D)
	clip.track_set_path(track, _bone_path(path, bone_name))
	for key: Array in keys:
		clip.position_track_insert_key(track, float(key[0]),
			rest + Vector3.UP * reach * float(key[1]))


## Both arms: down out of the bind pose, a bend at the elbow, and whatever the
## clip wants them doing on top of that.
##
## The forearms are settled but never swung. Their swing axis would have to be
## expressed in the upper arm's frame, and the upper arm has just been rotated
## eighty degrees out of the frame that axis was computed in — so a forearm swing
## would be about an axis that no longer means what it says. A straight-ish arm
## swinging from the shoulder is right at the distance this board is seen from.
static func _settle_arms(clip: Animation, skeleton: Skeleton3D, path: NodePath,
		left_keys: Array, right_keys: Array, axis: Vector3) -> void:
	for i in _ARMS.size():
		var chain: Array = _ARMS[i]
		var upper: StringName = chain[0]
		var lower: StringName = chain[1]
		var hand: StringName = chain[2]
		_swing_track(clip, skeleton, path, upper, axis,
			left_keys if i == 0 else right_keys,
			_settle(skeleton, upper, hand, _ARMS_DOWN))
		_swing_track(clip, skeleton, path, lower, axis, [[0.0, 0.0]],
			_settle(skeleton, lower, hand, _ELBOW))


## Brings one bone out of the bind pose, as a parent-space rotation.
##
## [b]The bind pose is a T.[/b] Arms straight out sideways is how a character is
## modelled and rigged; it is not a pose anybody stands in, and a clip that only
## nudges the shoulder a couple of degrees leaves every piece on the board
## standing there like a scarecrow. Both clips start from here instead.
##
## Which way to turn is DERIVED, not written down: the arm's direction is taken
## from where the wrist sits relative to the shoulder in the rest pose, and the
## rotation is the one that carries that direction towards straight down. Get it
## from the rig and left/right, arms-forward rigs and A-pose rigs all come out
## right; hard-code a sign and half of them lift their arms over their heads.
static func _settle(skeleton: Skeleton3D, bone_name: StringName, tip_name: StringName,
		fraction: float) -> Quaternion:
	var bone := skeleton.find_bone(String(bone_name))
	var tip := skeleton.find_bone(String(tip_name))
	if bone < 0 or tip < 0:
		return Quaternion.IDENTITY
	var along := _global_rest(skeleton, tip).origin - _global_rest(skeleton, bone).origin
	if along.is_zero_approx():
		return Quaternion.IDENTITY
	var axis := along.cross(Vector3.DOWN)
	if axis.is_zero_approx():
		return Quaternion.IDENTITY
	var parent := skeleton.get_bone_parent(bone)
	var parent_basis := _global_rest(skeleton, parent).basis
	var local_axis := (parent_basis.inverse() * axis.normalized()).normalized()
	if local_axis.is_zero_approx():
		return Quaternion.IDENTITY
	return Quaternion(local_axis, along.angle_to(Vector3.DOWN) * fraction)


## A bone's rest transform in the skeleton's own space, walked up through the
## parents rather than asked of the engine — one composition, no version-specific
## helper, and it is the same maths either way.
static func _global_rest(skeleton: Skeleton3D, bone: int) -> Transform3D:
	var out := Transform3D.IDENTITY
	var walk := bone
	# Bounded by the bone count: a cycle in the parent chain would otherwise hang.
	var guard := skeleton.get_bone_count() + 1
	while walk >= 0 and guard > 0:
		out = skeleton.get_bone_rest(walk) * out
		walk = skeleton.get_bone_parent(walk)
		guard -= 1
	return out


static func _bone_path(skeleton_path: NodePath, bone_name: StringName) -> NodePath:
	return NodePath("%s:%s" % [skeleton_path, bone_name])
