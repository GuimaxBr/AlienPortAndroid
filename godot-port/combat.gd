extends Node3D
# Prototype gameplay, independent of the Source runtime.
const ActorVisual = preload("res://actor_visual.gd")
const WeaponVisual = preload("res://weapon_visual.gd")
const EnemyProfiles = preload("res://enemy_profiles.gd")
const AlienHazards = preload("res://alien_hazards.gd")
var hazards: Node3D
var dynamic_lights: Node3D
var bsp_collision: Node3D
var detonated := 0
var infestation_left := 0.0
var infestation_tick := 0.0
const MAG := 24
const DAMAGE := 20
const SHOT_INTERVAL := 0.16
const RELOAD_TIME := 1.2
const RANGE := 15.24
# Reactive Drop equipment list: 80 rounds, 7 base damage, .035s fire, 1s reload.
const PDW_MAG:=80
const PDW_DAMAGE:=7
const PDW_INTERVAL:=.035
const PDW_RELOAD:=1.0
const PDW_RANGE:=400*.0254
var pdw_owned:=false
var weapon_type:="rifle"
var saved_rifle:=Vector2i(MAG,96)
var saved_pdw:=Vector2i.ZERO
var ammo := MAG
var reserve := 96
var health := 100
var kills := 0
var hit_reactions := 0
var damage_feedback := 0.0
var cooldown := 0.0
var reload_left := 0.0
var player: CharacterBody3D
var camera: Camera3D
var enemies: Array[CharacterBody3D] = []
var aim := Vector3.FORWARD
var weapon_visual: Node3D
var tracer: MeshInstance3D
var tracer_time := 0.0
var test_target: CharacterBody3D
var test_phase := 0
var test_ticks := 0
var headless := false
var death_reported := false
var test_death_ticks := 0
var navigation: Node3D
var game_audio: Node3D
var marine_visual: Node3D
var corpses: Array[Dictionary] = []
var mission_automation := false
var remote_control:=false
var retired := 0

func configure(actor: CharacterBody3D, view: Camera3D, automated: bool) -> void:
    player = actor
    camera = view
    headless = automated
    hazards = AlienHazards.new()
    add_child(hazards)
    weapon_visual = WeaponVisual.new()
    add_child(weapon_visual)
    weapon_visual.configure(player,self)
    tracer = MeshInstance3D.new()
    tracer.visible = false
    var beam := BoxMesh.new()
    beam.size = Vector3(0.025, 0.025, 1.0)
    tracer.mesh = beam
    var material := StandardMaterial3D.new()
    material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    material.albedo_color = Color(1, 0.8, 0.2)
    tracer.material_override = material
    add_child(tracer)

func _create_enemy(point: Vector3, species: String = "drone") -> CharacterBody3D:
    var profile: Dictionary = EnemyProfiles.profile(species)
    var enemy := CharacterBody3D.new()
    enemy.name = species.capitalize()+"Prototype"
    enemy.collision_layer = 4
    enemy.collision_mask = 1 | 2 | 4 | 16 | 32
    enemy.floor_snap_length = 0.0 if species=="buzzer" else 0.2
    if species=="buzzer":
        enemy.motion_mode=CharacterBody3D.MOTION_MODE_FLOATING
    enemy.set_meta("hp",int(profile.hp))
    enemy.set_meta("species",species)
    enemy.set_meta("base_speed",float(profile.speed))
    enemy.set_meta("attack_damage",int(profile.damage))
    enemy.set_meta("attack_interval",float(profile.interval))
    enemy.set_meta("attack_reach",float(profile.reach))
    enemy.set_meta("attack_pending",0.0)
    enemy.set_meta("facing",Vector3.RIGHT)
    enemy.set_meta("attack_cd", 0.0)
    enemy.set_meta("route_cd", 0.0)
    enemy.set_meta("route", PackedVector3Array())
    enemy.set_meta("far_time",0.0)
    add_child(enemy)
    enemy.global_position = point
    var collision := CollisionShape3D.new()
    var capsule := CapsuleShape3D.new()
    capsule.radius = float(profile.radius)
    capsule.height = float(profile.height)
    collision.shape = capsule
    enemy.add_child(collision)
    var visual := MeshInstance3D.new()
    var mesh := CapsuleMesh.new()
    mesh.radius = float(profile.radius)
    mesh.height = float(profile.height)
    visual.mesh = mesh
    var material := StandardMaterial3D.new()
    material.albedo_color = Color(0.65, 0.1, 0.07)
    material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    visual.material_override = material
    enemy.add_child(visual)
    var original := ActorVisual.new()
    original.name = "OriginalVisual"
    enemy.add_child(original)
    if original.attach_original("res://"+species+".glb",float(profile.height)*.5):
        visual.hide()
    enemies.append(enemy)
    return enemy

func spawn_enemies(count: int) -> int:
    var space := get_world_3d().direct_space_state
    for i in range(32):
        if enemies.size() >= count:
            break
        var angle := TAU * float(i) / 32.0
        var offset := Vector3(cos(angle), 0, sin(angle)) * (3.0 + float(i % 3))
        var candidate := player.global_position + offset
        var query := PhysicsRayQueryParameters3D.create(candidate + Vector3.UP * 1.5, candidate - Vector3.UP * 2.0, 1)
        query.hit_back_faces = true
        var hit := space.intersect_ray(query)
        if hit.is_empty():
            continue
        var normal: Vector3 = hit.normal
        var point: Vector3 = hit.position
        if normal.y < 0.65 or absf(point.y - player.global_position.y) > 1.5:
            continue
        point += Vector3.UP * 0.48
        var ray := PhysicsRayQueryParameters3D.create(player.global_position, point, 1)
        ray.hit_back_faces = true
        if not space.intersect_ray(ray).is_empty():
            continue
        var close := false
        for other in enemies:
            if other.global_position.distance_to(point) < 1.5:
                close = true
                break
        if not close:
            _create_enemy(point)
    print("ALIENPORT_COMBAT_SPAWN count=", enemies.size())
    return enemies.size()

func spawn_at(authored_point: Vector3, spawner_id: int = -1, speed_scale: float = 1.0, alien_class: String = "") -> bool:
    if enemies.size() >= 8:
        return false
    var space := get_world_3d().direct_space_state
    var species := EnemyProfiles.available_species(alien_class)
    var profile: Dictionary = EnemyProfiles.profile(species)
    # Project elevated spawners to a nearby floor for the current ground-drone approximation.
    for i in range(9):
        var offset := Vector3.ZERO if i == 0 else Vector3(cos(TAU*(i-1)/8.0),0,sin(TAU*(i-1)/8.0))*.65
        var point := authored_point+offset
        var ray := PhysicsRayQueryParameters3D.create(point+Vector3.UP*1.5,point-Vector3.UP*7,1)
        ray.hit_back_faces = true
        var hit := space.intersect_ray(ray)
        if hit.is_empty() or hit.normal.y < .65:
            continue
        if not hit.collider is StaticBody3D or String(hit.collider.name) != "WorldCollision":
            continue
        point = hit.position+Vector3.UP*(float(profile.height)*.5+.04)
        if player.global_position.distance_to(point) < 1.8:
            continue
        var capsule := CapsuleShape3D.new()
        capsule.radius = float(profile.radius)
        capsule.height = float(profile.height)
        var q := PhysicsShapeQueryParameters3D.new()
        q.shape = capsule
        q.transform = Transform3D(Basis.IDENTITY,point)
        q.collision_mask = 1|2|4|16|32
        if not space.intersect_shape(q,1).is_empty():
            continue
        var enemy := _create_enemy(point,species)
        enemy.set_meta("spawner_id",spawner_id)
        enemy.set_meta("speed_scale",speed_scale)
        enemy.set_meta("source_class",alien_class)
        return true
    return false

# Only authored mission director calls this; no effect on the small combat fixture.
func retire_distant(delta: float) -> int:
    var count := 0
    for i in range(enemies.size()-1,-1,-1):
        var enemy := enemies[i]
        var distance := enemy.global_position.distance_to(player.global_position)
        var far_time := 0.0
        if distance>34.0:
            far_time = float(enemy.get_meta("far_time",0.0))+delta
        enemy.set_meta("far_time",far_time)
        if far_time<6.0:
            continue
        var query := PhysicsRayQueryParameters3D.create(player.global_position,enemy.global_position,1)
        query.hit_back_faces = true
        if get_world_3d().direct_space_state.intersect_ray(query).is_empty():
            continue
        # Retire only a distant, occluded enemy. This is not a kill or a respawn.
        enemies.remove_at(i)
        enemy.collision_layer=0
        enemy.collision_mask=0
        remove_child(enemy)
        enemy.queue_free()
        count+=1
    retired+=count
    return count

func reset_round() -> void:
    remote_control=false
    if is_instance_valid(dynamic_lights):
        dynamic_lights.reset()
    for enemy in enemies:
        remove_child(enemy)
        enemy.queue_free()
    enemies.clear()
    for entry in corpses:
        entry.visual.queue_free()
    corpses.clear()
    if marine_visual != null:
        marine_visual.cancel_action()
    pdw_owned=false
    weapon_type="rifle"
    saved_rifle=Vector2i(MAG,96)
    saved_pdw=Vector2i.ZERO
    weapon_visual.select_equipment("rifle")
    ammo = MAG
    reserve = 96
    health = 100
    kills = 0
    retired = 0
    detonated = 0
    infestation_left = 0
    infestation_tick = 0
    hazards.clear()
    damage_feedback = 0.0
    cooldown = 0.0
    reload_left = 0.0
    tracer_time = 0.0
    tracer.hide()
    aim = Vector3.FORWARD
    weapon_visual.reset()
    death_reported = false
    print("ALIENPORT_ROUND_RESET health=", health, " ammo=", ammo, " reserve=", reserve)

func magazine_size() -> int:
    return PDW_MAG if weapon_type=="pdw" else MAG

func reserve_cap() -> int:
    return 400 if weapon_type=="pdw" else 192

func reload_duration() -> float:
    return PDW_RELOAD if weapon_type=="pdw" else RELOAD_TIME

func grant_pdw(loaded: int,clips: int) -> bool:
    if pdw_owned or health<=0:
        return false
    pdw_owned=true
    saved_pdw=Vector2i(clampi(loaded,0,PDW_MAG),clampi(clips*PDW_MAG,0,400))
    return true

func switch_weapon(next: String) -> bool:
    if next==weapon_type:
        return true
    if health<=0 or next not in ["rifle","pdw"] or (next=="pdw" and not pdw_owned):
        return false
    if is_instance_valid(weapon_visual) and not weapon_visual.select_equipment(next):
        return false
    if weapon_type=="rifle":
        saved_rifle=Vector2i(ammo,reserve)
    else:
        saved_pdw=Vector2i(ammo,reserve)
    var stored:=saved_pdw if next=="pdw" else saved_rifle
    ammo=stored.x
    reserve=stored.y
    weapon_type=next
    if is_instance_valid(game_audio):
        game_audio.pdw_step(1.0)
    reload_left=0
    cooldown=.2
    if is_instance_valid(marine_visual):
        marine_visual.cancel_action()
    return true

func _advance_reload(delta: float) -> void:
    if reload_left<=0:
        return
    reload_left=maxf(0,reload_left-delta)
    if reload_left<=0:
        var amount:=mini(magazine_size()-ammo,reserve)
        ammo+=amount
        reserve-=amount

func reload() -> void:
    if health <= 0:
        return
    if reload_left <= 0.0 and ammo < magazine_size() and reserve > 0:
        reload_left = reload_duration()
        if marine_visual != null:
            marine_visual.play_action("reload",reload_duration(),3)
        if game_audio != null:
            game_audio.trigger("reload",player.global_position)

func shoot(direction: Vector3) -> bool:
    if health <= 0 or reload_left > 0.0 or cooldown > 0.0:
        return false
    if ammo == 0:
        reload()
        return false
    if direction.length_squared() < 0.0001:
        return false
    aim = direction.normalized()
    ammo -= 1
    cooldown = maxf(0,cooldown+PDW_INTERVAL) if weapon_type=="pdw" else SHOT_INTERVAL
    var origin := player.global_position
    if game_audio != null:
        if weapon_type=="pdw":
            game_audio.pdw_fire(origin)
        else:
            game_audio.trigger("shot",origin)
    var end := origin + aim * (PDW_RANGE if weapon_type=="pdw" else RANGE)
    var query := PhysicsRayQueryParameters3D.create(origin, end, 1 | 4, [player.get_rid()])
    query.hit_back_faces = true
    var hit := get_world_3d().direct_space_state.intersect_ray(query)
    var alien_hit:=_apply_hit(hit,aim,PDW_DAMAGE if weapon_type=="pdw" else DAMAGE)
    if not hit.is_empty():
        end=hit.position
    weapon_visual.fire(aim,hit,alien_hit)
    var muzzle: Vector3 = weapon_visual.muzzle()
    if is_instance_valid(dynamic_lights):
        dynamic_lights.pulse(muzzle,Color(1,.67,.24),2.8,1.35,.085,1)
        if not hit.is_empty():
            dynamic_lights.pulse(hit.position+hit.normal*.08,Color(.4,1,.25) if alien_hit else Color(1,.65,.24),1.2,.65,.09,0)
    # Keep tracer start behind the actual hit if target is extremely close.
    if (end-origin).dot(muzzle-origin) <= (muzzle-origin).length_squared():
        muzzle = origin
    var distance := muzzle.distance_to(end)
    if distance > 0.01:
        tracer.global_position = (muzzle + end) * 0.5
        tracer.look_at(end, Vector3.UP)
        tracer.scale = Vector3(1, 1, distance)
        tracer.visible = true
        tracer_time = 0.06
    return true

func _apply_hit(hit: Dictionary,direction: Vector3,base_damage: int) -> bool:
    var alien_hit := false
    if not hit.is_empty():
        var target: Variant = hit.collider
        if is_instance_valid(bsp_collision) and target is StaticBody3D and target.has_meta("breakable_id"):
            bsp_collision.damage(int(target.get_meta("breakable_id")),base_damage)
        if target is CharacterBody3D and enemies.has(target):
            alien_hit = true
            var species := String(target.get_meta("species","drone"))
            var damage := EnemyProfiles.hit_damage(species,direction,target.get_meta("facing",Vector3.RIGHT),base_damage)
            var hp := int(target.get_meta("hp")) - damage
            target.set_meta("hp", hp)
            if hp <= 0:
                if game_audio != null:
                    game_audio.trigger("death",target.global_position)
                enemies.erase(target)
                var visual: Node3D = target.get_node("OriginalVisual")
                if visual.play_action("death",1.35,10):
                    visual.clear_reaction()
                    visual.reparent(self,true)
                    corpses.append({"visual":visual,"left":1.4})
                    if corpses.size()>6:
                        corpses.pop_front().visual.queue_free()
                target.collision_layer = 0
                target.collision_mask = 0
                target.queue_free()
                kills += 1
            else:
                target.get_node("OriginalVisual").react(direction)
                hit_reactions += 1
    return alien_hit

func remote_shoot(origin: Vector3,direction: Vector3) -> bool:
    if health<=0 or not origin.is_finite() or direction.length_squared()<.001:
        return false
    var forward:=direction.normalized()
    # Reference mission difficulty 5 gives 25 damage in the original turret.
    var end:=origin+forward*RANGE
    var q:=PhysicsRayQueryParameters3D.create(origin,end,1|4,[player.get_rid()])
    q.hit_back_faces=true
    var hit:=get_world_3d().direct_space_state.intersect_ray(q)
    _apply_hit(hit,forward,25)
    if not hit.is_empty():
        end=hit.position
    if game_audio!=null:
        game_audio.trigger("shot",origin)
    if is_instance_valid(dynamic_lights):
        dynamic_lights.pulse(origin,Color(1,.67,.24),2.8,1.35,.085,1)
    var distance:=origin.distance_to(end)
    if distance>.01:
        tracer.global_position=(origin+end)*.5
        tracer.look_at(end,Vector3.UP if absf(forward.y)<.99 else Vector3.RIGHT)
        tracer.scale=Vector3(1,1,distance)
        tracer.show()
        tracer_time=.06
    return true

func step(delta: float) -> void:
    if is_instance_valid(game_audio):
        game_audio.pdw_step(delta)
    if is_instance_valid(dynamic_lights):
        dynamic_lights.step(delta)
    for i in range(corpses.size()-1,-1,-1):
        corpses[i].left -= delta
        if corpses[i].left <= 0:
            corpses[i].visual.queue_free()
            corpses.remove_at(i)
    weapon_visual.step(delta,aim)
    damage_feedback = maxf(0,damage_feedback-delta)
    if health <= 0:
        tracer.hide()
        weapon_visual.reset()
        reload_left = 0.0
        if not death_reported:
            death_reported = true
            print("ALIENPORT_DEATH health=0 kills=", kills)
        return
    hazards.step(delta,self)
    if infestation_left>0:
        infestation_left=maxf(0,infestation_left-delta)
        infestation_tick-=delta
        if infestation_tick<=0:
            infestation_tick=1.0
            apply_player_damage(3,player.global_position)
    if health<=0:
        return
    cooldown = maxf(-delta if weapon_type=="pdw" else 0.0, cooldown - delta)
    tracer_time -= delta
    tracer.visible = tracer_time > 0.0
    _advance_reload(delta)
    if headless:
        if test_phase >= 3 or mission_automation:
            _step_enemies(delta)
        return
    if health <= 0:
        return
    if not remote_control:
        update_mouse_aim(get_viewport().get_mouse_position())
        if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
            shoot(aim)
        if Input.is_physical_key_pressed(KEY_R):
            reload()
    _step_enemies(delta)

func update_mouse_aim(mouse: Vector2) -> void:
    var ray_start := camera.project_ray_origin(mouse)
    var ray_dir := camera.project_ray_normal(mouse)
    var pick := PhysicsRayQueryParameters3D.create(ray_start,ray_start+ray_dir*camera.far,4)
    var hit := get_world_3d().direct_space_state.intersect_ray(pick)
    if not hit.is_empty() and enemies.has(hit.collider):
        var target: Vector3 = hit.collider.global_position
        var direction := target-player.global_position
        if direction.length_squared() > .001:
            aim = direction.normalized()
            weapon_visual.update_pose(aim)
            return
    if absf(ray_dir.y) > 0.001:
        var t := (player.global_position.y - ray_start.y) / ray_dir.y
        var target := ray_start + ray_dir * t
        var direction := target - player.global_position
        direction.y = 0
        if direction.length_squared() > 0.001:
            aim = direction.normalized()
            weapon_visual.update_pose(aim)
    
func _steering(enemy: CharacterBody3D, offset: Vector3, stop_distance: float = 0.9) -> Vector3:
    if offset.length() <= stop_distance:
        return Vector3.ZERO
    var desired := offset.normalized()
    var space := get_world_3d().direct_space_state
    for angle in [0.0, 0.55, -0.55, 1.1, -1.1, 1.57, -1.57]:
        var direction := desired.rotated(Vector3.UP, angle)
        var probe := enemy.global_position + direction * 0.65
        var wall := PhysicsRayQueryParameters3D.create(enemy.global_position, probe, 1)
        wall.hit_back_faces = true
        if not space.intersect_ray(wall).is_empty():
            continue
        var floor_query := PhysicsRayQueryParameters3D.create(probe + Vector3.UP * 0.3, probe - Vector3.UP * 1.2, 1)
        floor_query.hit_back_faces = true
        var floor_hit := space.intersect_ray(floor_query)
        if not floor_hit.is_empty() and floor_hit.normal.y > 0.55:
            return direction * float(enemy.get_meta("base_speed",2.0)) * float(enemy.get_meta("speed_scale",1.0))
    return Vector3.ZERO

func _step_enemies(delta: float) -> void:
    if health <= 0:
        return
    for item in enemies.duplicate():
        var enemy: CharacterBody3D = item
        var offset: Vector3 = player.global_position - enemy.global_position
        offset.y = 0
        var route_cd := maxf(0.0, float(enemy.get_meta("route_cd")) - delta)
        var path: PackedVector3Array = enemy.get_meta("route")
        if route_cd <= 0.0:
            path = PackedVector3Array()
            if navigation != null and offset.length() > 1.5:
                var query := PhysicsRayQueryParameters3D.create(enemy.global_position, player.global_position, 1)
                query.hit_back_faces = true
                if not get_world_3d().direct_space_state.intersect_ray(query).is_empty():
                    path = navigation.route(enemy.global_position, player.global_position)
            route_cd = 0.5
        while path.size() > 1 and Vector2(path[0].x - enemy.global_position.x, path[0].z - enemy.global_position.z).length() < 0.55:
            path.remove_at(0)
        enemy.set_meta("route", path)
        enemy.set_meta("route_cd", route_cd)
        var desired := offset
        if not path.is_empty():
            desired = path[0] - enemy.global_position
            desired.y = 0.0
        var reach := float(enemy.get_meta("attack_reach",1.0))
        var interval := float(enemy.get_meta("attack_interval",.85))
        var species := String(enemy.get_meta("species","drone"))
        var pending := float(enemy.get_meta("attack_pending",0.0))
        if species=="mortar":
            reach=7.0
        var move := Vector3.ZERO if pending>0 else _steering(enemy, desired, 0.2 if not path.is_empty() else reach-.1)
        if species=="buzzer":
            move=_fly_velocity(enemy,offset)
        if move.length_squared()>.01:
            enemy.set_meta("facing",move.normalized())
        enemy.velocity.x = move.x
        enemy.velocity.z = move.z
        enemy.velocity.y = move.y if species=="buzzer" else (enemy.velocity.y - 9.8 * delta if not enemy.is_on_floor() else 0.0)
        var before := enemy.global_position
        enemy.move_and_slide()
        if game_audio != null and species!="buzzer":
            game_audio.footstep("drone",enemy,before)
        enemy.get_node("OriginalVisual").set_motion(move, Vector2(enemy.velocity.x, enemy.velocity.z).length() > 0.1)
        offset = player.global_position - enemy.global_position
        offset.y = 0
        var attack_cd := maxf(0.0, float(enemy.get_meta("attack_cd")) - delta)
        if pending>0:
            pending=maxf(0,pending-delta)
            if pending==0:
                if species=="boomer":
                    if hazards.launch(enemy.global_position,enemy.global_position,2.2,.12,28,false):
                        _detonate(enemy)
                        continue
                elif species=="mortar":
                    if _can_strike(enemy,reach+.18):
                        hazards.launch(enemy.global_position,player.global_position,1.65,1.05,22,true)
                elif _can_strike(enemy,reach+.18):
                    _apply_enemy_hit(enemy)
                    if species=="parasite":
                        infestation_left=3.1
                        infestation_tick=1.0
                attack_cd=interval
        elif attack_cd<=0 and _can_strike(enemy,reach):
            var windup: float = EnemyProfiles.windup(species)
            if windup>0:
                pending=windup
                var facing := offset.normalized()
                enemy.set_meta("facing",facing)
                enemy.get_node("OriginalVisual").set_motion(facing,false)
                enemy.get_node("OriginalVisual").play_action("attack",windup+interval*.5,2)
            else:
                _apply_enemy_hit(enemy)
                enemy.get_node("OriginalVisual").play_action("attack",interval,2)
                attack_cd=interval
        enemy.set_meta("attack_pending",pending)
        enemy.set_meta("attack_cd", attack_cd)

func _fly_velocity(enemy: CharacterBody3D, horizontal: Vector3) -> Vector3:
    # Low altitude hover; floor and ceiling queries constrain vertical movement.
    var point := enemy.global_position
    var space := get_world_3d().direct_space_state
    var down := PhysicsRayQueryParameters3D.create(point+Vector3.UP*.1,point-Vector3.UP*3,1)
    down.hit_back_faces=true
    var floor := space.intersect_ray(down)
    var up := PhysicsRayQueryParameters3D.create(point,point+Vector3.UP*2,1)
    up.hit_back_faces=true
    var roof := space.intersect_ray(up)
    var vertical := 0.0
    if not floor.is_empty() and floor.normal.y>.55:
        vertical=clampf((float(floor.position.y)+1.05-point.y)*3,-1.5,1.5)
    else:
        vertical=-.7
    if not roof.is_empty() and float(roof.position.y)-point.y<.55:
        vertical=minf(vertical,-.4)
    if horizontal.length()<.85:
        return Vector3.UP*vertical
    var direction := horizontal.normalized()
    for angle in [0.0,.55,-.55,1.1,-1.1]:
        var candidate := direction.rotated(Vector3.UP,float(angle))
        var wall := PhysicsRayQueryParameters3D.create(point,point+candidate*.6,1)
        wall.hit_back_faces=true
        if space.intersect_ray(wall).is_empty():
            return candidate*float(enemy.get_meta("base_speed",2.5))+Vector3.UP*vertical
    return Vector3.UP*vertical

func _can_strike(enemy: CharacterBody3D, reach: float) -> bool:
    var offset := player.global_position-enemy.global_position
    if Vector2(offset.x,offset.z).length()>=reach or absf(offset.y)>=1.0:
        return false
    var query := PhysicsRayQueryParameters3D.create(enemy.global_position,player.global_position,1)
    query.hit_back_faces=true
    return get_world_3d().direct_space_state.intersect_ray(query).is_empty()

func _apply_enemy_hit(enemy: CharacterBody3D) -> void:
    apply_player_damage(int(enemy.get_meta("attack_damage",8)),enemy.global_position)

func apply_player_damage(amount: int, origin: Vector3) -> void:
    if health<=0 or amount<=0:
        return
    health=maxi(0,health-amount)
    damage_feedback=.3
    if marine_visual!=null:
        marine_visual.play_action("hurt",.25,1)
    if game_audio!=null:
        game_audio.trigger("attack",origin)

func _detonate(enemy: CharacterBody3D) -> void:
    enemies.erase(enemy)
    enemy.collision_layer=0
    enemy.collision_mask=0
    enemy.queue_free()
    detonated+=1

func special_fixture() -> bool:
    # Use actual player position and floor, no private model dependency.
    reset_round()
    var point := player.global_position
    if not hazards.launch(point,point,1.65,.1,22,true):
        return false
    hazards.step(.11,self)
    if health!=78 or hazards.hits!=1 or hazards.impacts!=1:
        return false
    hazards.step(.3,self)
    if not hazards.hazards.is_empty() or health!=78:
        return false
    if not hazards.launch(point,point,2.2,.1,28,false):
        return false
    hazards.step(.11,self)
    if health!=50 or hazards.hits!=2:
        return false
    if hazards.blast_damage(point,point+Vector3.RIGHT*3,2.2,28)!=0:
        return false
    infestation_left=3.1
    infestation_tick=1.0
    step(1.0)
    if health!=47:
        return false
    reset_round()
    if not hazards.hazards.is_empty() or infestation_left!=0 or health!=100:
        return false
    var flyer := _create_enemy(point+Vector3(0,0,2),"buzzer")
    var flight := _fly_velocity(flyer,Vector3.ZERO)
    if not flight.is_finite() or absf(flight.y)>1.5 or flyer.motion_mode!=CharacterBody3D.MOTION_MODE_FLOATING:
        return false
    reset_round()
    print("ALIENPORT_SPECIAL_ATTACK_PASS mortar=22 blast=28 infestation=3 hover=true reset=true")
    return true

func smoke_step() -> void:
    test_ticks += 1
    if test_phase == 0 and test_ticks >= 5:
        if enemies.is_empty():
            _fail("no test target")
            return
        test_target = enemies[0]
        test_phase = 1
    if test_phase == 1:
        if is_instance_valid(test_target) and enemies.has(test_target):
            shoot(test_target.global_position - player.global_position)
        elif kills == 1:
            if ammo != MAG - 3:
                _fail("unexpected ammo after target death")
                return
            reload()
            test_phase = 2
        else:
            _fail("target lost")
    elif test_phase == 2 and reload_left <= 0.0:
        if ammo != MAG or reserve != 93:
            _fail("reload mismatch")
            return
        print("ALIENPORT_COMBAT_PASS kills=", kills, " ammo=", ammo, " reserve=", reserve)
        test_phase = 3
        if spawn_enemies(1) != 1:
            _fail("contact test spawn")
            return
        test_target = enemies[0]
        test_target.set_meta("initial_distance", test_target.global_position.distance_to(player.global_position))
    elif test_phase == 3 and health < 100:
        if health != 92:
            _fail("contact damage mismatch")
            return
        print("ALIENPORT_CONTACT_PASS health=", health, " initial_distance=", test_target.get_meta("initial_distance"), " final_distance=", test_target.global_position.distance_to(player.global_position))
        test_phase = 4
    elif test_phase == 4 and health == 0:
        var before := ammo
        cooldown = 0.0
        if shoot(Vector3.FORWARD) or ammo != before:
            _fail("dead player could fire")
            return
        test_death_ticks = test_ticks
        test_phase = 5
        print("ALIENPORT_DEATH_PASS shots_disabled=true")
    if test_ticks > 1600 and test_phase < 5:
        _fail("combat timeout")

func _fail(message: String) -> void:
    push_error("ALIENPORT_COMBAT_FAIL " + message)
    get_tree().quit(1)
