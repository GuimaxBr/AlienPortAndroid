extends Node3D
# Optional original actor scenes. Keep physical capsules separate from visuals.
var animation: AnimationPlayer
var active_clip := ""
var imported := false
var wanted_yaw := 0.0
var yaw_initialized := false
var reaction_left := 0.0
var reaction_direction := Vector3.ZERO
var base_y := 0.0
var reactions := 0
var action_left := 0.0
var action_priority := 0
var action_clip := ""
var locomotion := "idle"
var skeletal := false

func attach_original(asset: String, feet_offset: float) -> bool:
    var preferred := asset.trim_suffix(".glb")+"_skeletal.glb"
    var model: Node
    for candidate in [preferred,asset]:
        if not ResourceLoader.exists(candidate,"PackedScene"):
            continue
        var scene := load(candidate) as PackedScene
        if scene == null:
            continue
        model = scene.instantiate()
        var anim := _find_animation(model)
        if candidate == preferred and (anim == null or not anim.has_animation("run") or not anim.has_animation("idle")):
            model.free()
            model = null
            continue
        skeletal = candidate == preferred
        break
    if model == null:
        return false
    add_child(model)
    position.y = -feet_offset
    base_y = position.y
    animation = _find_animation(model)
    if animation != null:
        for clip in ["idle", "run"]:
            if animation.has_animation(clip):
                animation.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
        set_motion(Vector3.ZERO, false)
    imported = true
    print("ALIENPORT_ACTOR asset=", asset, " skeletal=",skeletal," clips=", animation.get_animation_list() if animation != null else [])
    return true

func _find_animation(node: Node) -> AnimationPlayer:
    if node is AnimationPlayer:
        return node as AnimationPlayer
    for child in node.get_children():
        var found := _find_animation(child)
        if found != null:
            return found
    return null

func set_motion(direction: Vector3, moving: bool) -> void:
    if direction.length_squared() > 0.001:
        wanted_yaw = atan2(-direction.z, direction.x)
        if not yaw_initialized:
            rotation.y = wanted_yaw
            yaw_initialized = true
    locomotion = "run" if moving else "idle"
    if action_left <= 0:
        _play_locomotion()

func _play_locomotion() -> void:
    if animation != null and animation.has_animation(locomotion) and locomotion != active_clip:
        animation.play(locomotion,0.12,1.0)
        active_clip = locomotion

func play_action(clip: String,duration: float,priority: int) -> bool:
    if animation == null or not animation.has_animation(clip) or duration <= 0:
        return false
    if action_left > 0 and priority < action_priority:
        return false
    var length := animation.get_animation(clip).length
    animation.get_animation(clip).loop_mode = Animation.LOOP_NONE
    animation.play(clip,.06,length/duration)
    action_left = duration
    action_priority = priority
    action_clip = clip
    active_clip = clip
    return true

func cancel_action() -> void:
    action_left = 0
    action_priority = 0
    action_clip = ""
    active_clip = ""
    _play_locomotion()

func react(direction: Vector3) -> void:
    reaction_direction = Vector3(direction.x,0,direction.z).normalized()
    reaction_left = .16
    reactions += 1
    play_action("hurt",.2,1)

func clear_reaction() -> void:
    reaction_left = 0
    position = Vector3(0,base_y,0)

func _process(delta: float) -> void:
    if action_left > 0:
        action_left = maxf(0,action_left-delta)
        if action_left <= 0:
            cancel_action()
    if yaw_initialized:
        rotation.y = lerp_angle(rotation.y,wanted_yaw,1.0-exp(-18.0*delta))
    if reaction_left > 0:
        reaction_left = maxf(0,reaction_left-delta)
        position = Vector3(0,base_y,0)+reaction_direction*sin(PI*reaction_left/.16)*.095

func self_test() -> bool:
    # A small in-memory animation library tests arbitration without private imports.
    animation = AnimationPlayer.new()
    add_child(animation)
    var lib := AnimationLibrary.new()
    for label in ["idle","run","hurt","reload","attack"]:
        var clip := Animation.new()
        clip.length = 1.0
        lib.add_animation(label,clip)
    animation.add_animation_library("",lib)
    set_motion(Vector3.FORWARD,true)
    if active_clip != "run" or not play_action("reload",1.2,3):
        return false
    set_motion(Vector3.RIGHT,false)
    if active_clip != "reload" or play_action("hurt",.2,1):
        return false
    _process(1.21)
    if active_clip != "idle" or action_left != 0:
        return false
    if not play_action("attack",.85,2):
        return false
    cancel_action()
    if active_clip != "idle":
        return false
    print("ALIENPORT_ACTION_FIXTURE_PASS")
    return true
