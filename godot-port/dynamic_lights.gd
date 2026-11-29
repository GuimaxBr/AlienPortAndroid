extends Node3D
# Two short-lived native lights + matching baked-world shader pulses.
const LIMIT=2
var world: Node3D
var lights: Array[OmniLight3D]=[]
var slots: Array[Dictionary]=[]
var requested:=0
var peak:=0

func _ready() -> void:
    for i in range(LIMIT):
        var light:=OmniLight3D.new()
        light.shadow_enabled=false
        light.omni_attenuation=2.0
        light.light_specular=.2
        light.visible=false
        add_child(light)
        lights.append(light)
        slots.append({"left":0.0})

func pulse(point: Vector3,color: Color,radius: float,energy: float,duration: float,priority: int=1) -> void:
    if not point.is_finite() or radius<=0 or duration<=0:
        return
    var chosen:=-1
    var score:=INF
    for i in range(LIMIT):
        var s: Dictionary=slots[i]
        if float(s.left)<=0:
            chosen=i
            break
        if int(s.priority)<=priority:
            var cost:=float(s.priority)*10+float(s.left)
            if cost<score:
                chosen=i
                score=cost
    if chosen<0:
        return
    slots[chosen]={"point":point,"color":color,"radius":clampf(radius,.1,8),"energy":clampf(energy,0,3),"duration":clampf(duration,.02,.6),"left":clampf(duration,.02,.6),"priority":priority}
    requested+=1
    _sync()

func step(delta: float) -> void:
    var changed:=false
    for slot in slots:
        if float(slot.left)>0:
            slot.left=maxf(0,float(slot.left)-delta)
            changed=true
    if changed:
        _sync()

func reset() -> void:
    for i in range(LIMIT):
        slots[i]={"left":0.0}
    _sync()

func _sync() -> void:
    var points:=PackedVector4Array()
    var colors:=PackedVector4Array()
    var active:=0
    for i in range(LIMIT):
        var s: Dictionary=slots[i]
        var light:=lights[i]
        light.visible=float(s.left)>0
        if not light.visible:
            points.append(Vector4.ZERO)
            colors.append(Vector4.ZERO)
            continue
        active+=1
        var point: Vector3=s.point
        var c: Color=s.color
        var e:=float(s.energy)*clampf(float(s.left)/float(s.duration),0,1)
        light.global_position=point
        light.light_color=c
        light.light_energy=e
        light.omni_range=float(s.radius)
        points.append(Vector4(point.x,point.y,point.z,float(s.radius)))
        colors.append(Vector4(c.r,c.g,c.b,e))
    peak=maxi(peak,active)
    if is_instance_valid(world):
        world.set_pulses(points,colors)

func self_test() -> bool:
    pulse(Vector3.ZERO,Color.RED,2,1,.2,2)
    pulse(Vector3.ONE,Color.BLUE,3,1,.2,2)
    pulse(Vector3.UP,Color.GREEN,1,1,.1,1)
    var ok:=requested==2 and peak==2 and lights[0].visible and lights[1].visible
    step(.3)
    ok=ok and not lights[0].visible and not lights[1].visible
    reset()
    requested=0
    peak=0
    print("ALIENPORT_PULSE_POOL ","PASS" if ok else "FAIL")
    return ok
