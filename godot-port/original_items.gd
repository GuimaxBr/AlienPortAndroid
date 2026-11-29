extends Node3D
# Original medkit and ammo bag semantics; the current solo rifle capacity is provisional.
const USE_RADIUS:=1.5
const AMMO_COST:=20
const MEDKIT_HEAL:=50
const HEAL_RATE:=10.0
const NAMES={"asw_pickup_medkit":"KIT MEDICO","asw_ammo_drop":"MUNICAO","asw_pickup_pdw":"PDW","asw_pickup_welder":"SOLDADOR","asw_pickup_fire_extinguisher":"EXTINTOR"}
var entries: Dictionary={}
var medkits:=0
var extinguisher_ammo:=0
var extinguisher_selected:=false
var welder_owned:=false
var tool_cooldown:=0.0
var spray_fx: CPUParticles3D
var healing:=0
var heal_clock:=0.0
var collected:=0
var notice:=""
var notice_left:=0.0

func _ready() -> void:
    spray_fx=CPUParticles3D.new()
    spray_fx.emitting=false
    spray_fx.amount=32
    spray_fx.lifetime=.45
    spray_fx.one_shot=false
    spray_fx.spread=27
    spray_fx.gravity=Vector3(0,-1.5,0)
    spray_fx.initial_velocity_min=4
    spray_fx.initial_velocity_max=8
    var mesh:=SphereMesh.new()
    mesh.radius=.055
    mesh.height=.11
    mesh.radial_segments=6
    mesh.rings=3
    spray_fx.mesh=mesh
    var mat:=StandardMaterial3D.new()
    mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
    mat.albedo_color=Color(.8,.9,.95,.55)
    mat.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
    spray_fx.material_override=mat
    spray_fx.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(spray_fx)

func configure(models: Node3D) -> void:
    entries.clear()
    for id in models.entries:
        var row: Dictionary=models.entries[id]
        if not NAMES.has(row.cls):
            continue
        var keys: Dictionary=row.keys
        var units:=clampi(int(keys.get("percent_remaining",100)),0,9999) if row.cls=="asw_ammo_drop" else maxi(1,int(keys.get("BulletsInGun",1)))
        entries[id]={"node":row.node,"cls":row.cls,"units":units,"initial":units,"clips":clampi(int(keys.get("Clips",0)),0,16)}
    reset()
    print("ALIENPORT_ORIGINAL_ITEMS placed=",entries.size())

func reset() -> void:
    medkits=0
    extinguisher_ammo=0
    extinguisher_selected=false
    welder_owned=false
    tool_cooldown=0
    spray_fx.emitting=false
    healing=0
    heal_clock=0
    collected=0
    notice=""
    notice_left=0
    for row in entries.values():
        row.units=row.initial
        row.node.visible=row.units>0

func _nearest(point: Vector3) -> int:
    var best:=USE_RADIUS
    var selected:=-1
    for id in entries:
        var row: Dictionary=entries[id]
        if int(row.units)<=0 or not is_instance_valid(row.node):
            continue
        var target: Vector3=row.node.global_transform*row.node.get_aabb().get_center()
        var dist:=point.distance_to(target)
        if dist>=best:
            continue
        var q:=PhysicsRayQueryParameters3D.create(point,target,1)
        q.hit_back_faces=true
        if not get_world_3d().direct_space_state.intersect_ray(q).is_empty():
            continue
        selected=id
        best=dist
    return selected

func hint(point: Vector3) -> String:
    var id:=_nearest(point)
    var prefix:=""
    if id>=0:
        var row: Dictionary=entries[id]
        if row.cls=="asw_ammo_drop":
            prefix="E: MUNICAO (%d%%)"%row.units
        elif row.cls=="asw_pickup_medkit":
            prefix="E: PEGAR KIT MEDICO"
        elif row.cls in ["asw_pickup_fire_extinguisher","asw_pickup_welder","asw_pickup_pdw"]:
            prefix="E: PEGAR "+String(NAMES[row.cls])
        else:
            prefix=String(NAMES[row.cls])+" (uso pendente)"
    if extinguisher_ammo>0:
        prefix+=(" | " if not prefix.is_empty() else "")+"3: EXTINTOR %d%s"%[extinguisher_ammo," (ATIVO)" if extinguisher_selected else ""]
    if welder_owned:
        prefix+=(" | " if not prefix.is_empty() else "")+"G/H: SOLDAR/CORTAR"
    if medkits>0:
        prefix+=(" | " if not prefix.is_empty() else "")+"Q: KIT MEDICO x%d"%medkits
    if healing>0:
        prefix+=(" | " if not prefix.is_empty() else "")+"CURANDO +%d"%healing
    if notice_left>0:
        prefix+=(" | " if not prefix.is_empty() else "")+notice
    return prefix

func interact(point: Vector3,combat: Node3D) -> bool:
    if combat.health<=0:
        return false
    var id:=_nearest(point)
    if id<0:
        return false
    return _take(id,combat)

func _take(id: int,combat) -> bool:
    if not entries.has(id) or combat.health<=0:
        return false
    var row: Dictionary=entries[id]
    if int(row.units)<=0:
        return false
    match row.cls:
        "asw_ammo_drop":
            if int(row.units)<AMMO_COST or combat.reserve>=combat.reserve_cap():
                return false
            var amount:=mini(int(combat.magazine_size()),int(combat.reserve_cap())-int(combat.reserve))
            combat.reserve+=amount
            row.units-=AMMO_COST
            notice="+%d MUNICAO"%amount
        "asw_pickup_medkit":
            if medkits>=1:
                return false
            medkits+=1
            row.units-=1
            notice="KIT MEDICO EQUIPADO"
        "asw_pickup_fire_extinguisher":
            if extinguisher_ammo>0:
                return false
            extinguisher_ammo=int(row.units)
            row.units=0
            notice="EXTINTOR EQUIPADO"
        "asw_pickup_pdw":
            if not combat.grant_pdw(int(row.units),int(row.get("clips",0))):
                return false
            row.units=0
            notice="PDW EQUIPADA - 2: SELECIONAR"
        "asw_pickup_welder":
            if welder_owned:
                return false
            welder_owned=true
            row.units=0
            notice="SOLDADOR EQUIPADO"
        _:
            return false
    if int(row.units)<=0:
        row.node.hide()
        collected+=1
    notice_left=2
    return true

func use_medkit(combat) -> bool:
    if combat.health<=0 or combat.health>=100 or healing>0 or medkits<=0:
        return false
    medkits-=1
    healing=MEDKIT_HEAL
    heal_clock=0
    return true

func use_extinguisher(origin: Vector3,direction: Vector3,atmosphere: Node3D) -> bool:
    if extinguisher_ammo<=0 or tool_cooldown>0 or direction.length_squared()<.001:
        return false
    extinguisher_ammo-=1
    tool_cooldown=.1
    atmosphere.spray(origin,direction)
    spray_fx.global_position=origin
    spray_fx.direction=direction.normalized()
    spray_fx.emitting=true
    if extinguisher_ammo==0:
        extinguisher_selected=false
    return true

func tool_step(delta: float,combat: Node3D,atmosphere: Node3D,doors: Node3D,blocked: bool) -> void:
    tool_cooldown=maxf(0,tool_cooldown-delta)
    if blocked or combat.health<=0:
        spray_fx.emitting=false
        return
    var spraying:=extinguisher_selected and extinguisher_ammo>0 and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
    if spraying:
        var origin: Vector3=combat.weapon_visual.muzzle() if combat.weapon_visual.active_equipment=="extinguisher" else combat.player.global_position
        use_extinguisher(origin,combat.aim,atmosphere)
        spray_fx.global_position=origin
        spray_fx.direction=combat.aim.normalized()
    spray_fx.emitting=spraying
    if welder_owned and not extinguisher_selected:
        if Input.is_physical_key_pressed(KEY_G):
            doors.weld(combat.player.global_position,delta,true)
        elif Input.is_physical_key_pressed(KEY_H):
            doors.weld(combat.player.global_position,delta,false)

func step(delta: float,combat) -> void:
    notice_left=maxf(0,notice_left-delta)
    if combat.health<=0:
        healing=0
        return
    if healing<=0:
        return
    if combat.health>=100:
        healing=0
        return
    heal_clock+=delta*HEAL_RATE
    var n:=mini(int(heal_clock),healing)
    if n>0:
        heal_clock-=n
        var amount:=mini(n,100-int(combat.health))
        combat.health+=amount
        healing-=n

class FixtureCombat:
    const MAG=24
    var health:=100
    var reserve:=96
    func magazine_size() -> int:
        return MAG
    func reserve_cap() -> int:
        return 192

func self_test() -> bool:
    var dummy:=FixtureCombat.new()
    var med:=MeshInstance3D.new()
    med.mesh=BoxMesh.new()
    add_child(med)
    var ammo:=MeshInstance3D.new()
    ammo.mesh=BoxMesh.new()
    add_child(ammo)
    var ext:=MeshInstance3D.new()
    ext.mesh=BoxMesh.new()
    add_child(ext)
    var welder:=MeshInstance3D.new()
    welder.mesh=BoxMesh.new()
    add_child(welder)
    entries={37:{"node":ext,"cls":"asw_pickup_fire_extinguisher","units":200,"initial":200},475:{"node":welder,"cls":"asw_pickup_welder","units":1,"initial":1},206:{"node":med,"cls":"asw_pickup_medkit","units":1,"initial":1},476:{"node":ammo,"cls":"asw_ammo_drop","units":100,"initial":100}}
    reset()
    var ok:=_take(206,dummy) and medkits==1 and not med.visible and not _take(206,dummy)
    ok=ok and not use_medkit(dummy)
    dummy.health=40
    ok=ok and use_medkit(dummy) and medkits==0 and healing==50
    for i in range(50):
        step(.1,dummy)
    ok=ok and dummy.health==90 and healing==0
    ok=ok and _take(476,dummy) and dummy.reserve==120 and entries[476].units==80 and ammo.visible
    dummy.reserve=192
    ok=ok and not _take(476,dummy) and entries[476].units==80
    dummy.reserve=0
    for i in range(4):
        ok=ok and _take(476,dummy)
    ok=ok and entries[476].units==0 and not ammo.visible
    ok=ok and _take(37,dummy) and extinguisher_ammo==200 and not ext.visible and not _take(37,dummy)
    ok=ok and _take(475,dummy) and welder_owned and not welder.visible and not _take(475,dummy)
    reset()
    ok=ok and extinguisher_ammo==0 and not welder_owned and ext.visible and welder.visible
    ok=ok and med.visible and ammo.visible and entries[476].units==100 and medkits==0
    entries.clear()
    med.queue_free()
    ammo.queue_free()
    ext.queue_free()
    welder.queue_free()
    print("ALIENPORT_ORIGINAL_ITEMS_FIXTURE ","PASS" if ok else "FAIL")
    return ok
