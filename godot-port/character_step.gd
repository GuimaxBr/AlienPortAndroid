extends RefCounted
# Source-style short step approximation. Every leg is a swept capsule test.
const MAX_STEP := .38
const MIN_RISE := .025

static func try_step(actor: CharacterBody3D, delta: float) -> bool:
    if not actor.is_on_floor() or delta <= 0:
        return false
    var motion := Vector3(actor.velocity.x,0,actor.velocity.z)*delta
    if motion.length_squared()<.00001:
        return false
    var pose := actor.global_transform
    var wall := KinematicCollision3D.new()
    if not actor.test_move(pose,motion,wall,.001,false) or wall.get_normal().y >= .67:
        return false
    var up := Vector3.UP*MAX_STEP
    if actor.test_move(pose,up,null,.001,false):
        return false
    var raised := pose.translated(up)
    var forward := motion.normalized()*maxf(motion.length(),.15)
    if actor.test_move(raised,forward,null,.001,false):
        return false
    var ahead := raised.translated(forward)
    var landing := KinematicCollision3D.new()
    if not actor.test_move(ahead,Vector3.DOWN*(MAX_STEP+.12),landing,.001,false):
        return false
    if landing.get_normal().y < .67:
        return false
    var destination := ahead.translated(landing.get_travel())
    var rise := destination.origin.y-pose.origin.y
    if rise < MIN_RISE or rise > MAX_STEP+.001:
        return false
    actor.global_transform = destination
    actor.velocity.y = 0
    actor.set_meta("steps_up",int(actor.get_meta("steps_up",0))+1)
    return true
