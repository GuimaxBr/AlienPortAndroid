extends Node3D
# PC-first gameplay prototype. Collision is the visible world mesh, not Source brush parity.
const FOREST_WALK_TEST := false
const FOREST_COMBAT_TEST := false
var forest_combat_ticks := 0
var forest_min_health := 100
const ForestWalkTest = preload("res://forest_walk_test.gd")
const CharacterStep = preload("res://character_step.gd")
var forest_walk: Node3D
const EXPLORATION_TEST := false # Headless physical route diagnostic only.
const ExplorationProbe = preload("res://exploration_probe.gd")
var exploration: Node3D
const PC_AUTOPLAY := false # Enable only for controlled graphical validation.
const SPEED := 4.064
const HEIGHT := 1.22
const RADIUS := 0.254
const GRAVITY := 9.8
var camera: Camera3D
var player: CharacterBody3D
var label: Label
var spawn := Vector3.ZERO
var center := Vector3.ZERO
var zoom := 18.0
var mesh_count := 0
var entity_count := 0
var world_mesh: MeshInstance3D
var elapsed := 0.0
var frames := 0
var sample_time := 0.0
var samples: Array[float] = []
var headless := false
var ticks := 0
var test_start := Vector3.ZERO
var test_grounded := false
var ready_to_play := false
var combat: Node3D
const Combat = preload("res://combat.gd")
const ActorVisual = preload("res://actor_visual.gd")
const MapNavigation = preload("res://map_navigation.gd")
const MapEvents = preload("res://map_events.gd")
const DoorManager = preload("res://door_manager.gd")
const WorldLighting = preload("res://world_lighting.gd")
const GameAudio = preload("res://game_audio.gd")
const Mission = preload("res://mission.gd")
const SoloMenu = preload("res://solo_menu.gd")
const GameHUD = preload("res://game_hud.gd")
const Supplies = preload("res://supplies.gd")
var supplies: Node3D
const ForestProgress = preload("res://forest_progress.gd")
const SpawnDirector = preload("res://spawn_director.gd")
const MapProps = preload("res://map_props.gd")
const AmbientEffects = preload("res://ambient_effects.gd")
var ambient_effects: Node3D
const WaterEffects=preload("res://water_effects.gd")
var water_effects: Node3D
const StaticBatch = preload("res://static_batch.gd")
var static_batch: Node3D
var static_prop_light: Node3D
var map_props: Node3D
const ExtraModels=preload("res://extra_models.gd")
var extra_models: Node3D
const OriginalItems=preload("res://original_items.gd")
const MapComputers=preload("res://map_computers.gd")
var original_items: Node3D
var map_computers: Node3D
const BspCollision=preload("res://bsp_collision.gd")
var bsp_collision: Node3D
var spawn_director: Node3D
var spawn_test_done := false
var stress_ticks := 0
var forest_progress: Node3D
var authored_active := false
var hud: CanvasLayer
var solo_menu: CanvasLayer
var started := false
var mission: Node3D
var game_audio: Node3D
var world_lighting: Node3D
var map_lights: Node3D
var map_projectors: Node3D
var map_scenery: Node3D
var map_details: Node3D
const DynamicLights=preload("res://dynamic_lights.gd")
var dynamic_lights: Node3D
const ContactShadows=preload("res://contact_shadows.gd")
var contact_shadows: Node3D
const MapFog=preload("res://map_fog.gd")
var map_fog: Node
const MapColor=preload("res://map_color.gd")
var map_color: Node
var door_manager: Node3D
var map_events: Node3D
var navigation: Node3D
var marine_visual: Node3D
var home := Vector3.ZERO
var reset_pending := false
var round_index := 1
var reset_verify_ticks := 0
var victory_phase := 0
var victory_ticks := 0
var victory_away := false

func _ready() -> void:
    headless = DisplayServer.get_name() == "headless" or PC_AUTOPLAY
    if headless and FOREST_WALK_TEST:
        Engine.physics_ticks_per_second = 240
        Engine.time_scale = 4.0
        Engine.max_fps = 60
    elif headless and EXPLORATION_TEST:
        # Twice wall-clock speed, same nominal 1/60s physics integration.
        Engine.physics_ticks_per_second = 120
        Engine.time_scale = 2.0
        Engine.max_fps = 60
    var map_path:="res://map.glb"
    if FileAccess.file_exists("res://prop_normals.json") and ResourceLoader.exists("res://map_visual.glb","PackedScene"):
        var normals: Variant=JSON.parse_string(FileAccess.get_file_as_string("res://prop_normals.json"))
        var original_info: Variant=JSON.parse_string(FileAccess.get_file_as_string("res://map_info.json"))
        if normals is Dictionary and original_info is Dictionary and normals.get("map_sha256")==original_info.get("map_sha256") and int(normals.get("matched",0))>0:
            map_path="res://map_visual.glb"
            print("ALIENPORT_PROP_NORMALS matched=",normals.matched," total=",normals.total," vertices=",normals.vertices)
    if FileAccess.file_exists("res://static_lighting.json") and ResourceLoader.exists("res://map_prop_lit.glb","PackedScene"):
        var vertex_lighting: Variant=JSON.parse_string(FileAccess.get_file_as_string("res://static_lighting.json"))
        if vertex_lighting is Dictionary and int(vertex_lighting.get("matched",0))==300:
            map_path="res://map_prop_lit.glb"
    var scene := load(map_path) as PackedScene
    if scene == null:
        _fail("Missing imported map.glb")
        return
    var map_root := scene.instantiate()
    add_child(map_root)
    _inspect(map_root)
    if world_mesh == null or world_mesh.mesh == null:
        _fail("World mesh not found")
        return
    var shape := world_mesh.mesh.create_trimesh_shape()
    if shape == null:
        _fail("World collision generation failed")
        return
    shape.backface_collision = true
    var body := StaticBody3D.new()
    body.name = "WorldCollision"
    body.collision_layer = 1
    body.collision_mask = 0
    add_child(body)
    body.global_transform = world_mesh.global_transform
    var col := CollisionShape3D.new()
    col.shape = shape
    body.add_child(col)
    var prop_info: Variant=JSON.parse_string(FileAccess.get_file_as_string("res://map_info.json"))
    var prop_materials:=preload("res://prop_materials.gd").new()
    add_child(prop_materials)
    if not prop_info is Dictionary or not prop_materials.install(map_root,String(prop_info.get("map_sha256",""))):
        _fail("Original prop materials invalid")
        return
    if headless and not prop_materials.self_test():
        _fail("Prop alpha fixture failed")
        return
    static_prop_light=preload("res://static_prop_light.gd").new()
    add_child(static_prop_light)
    if not static_prop_light.install(map_root,String(prop_info.get("map_sha256",""))):
        _fail("Static prop lighting invalid")
        return
    if headless and not static_prop_light.verify():
        _fail("Static prop lighting transform fixture failed")
        return
    if headless and DisplayServer.get_name()!="headless":
        var prop_shader_ok: bool=await static_prop_light.shader_fixture()
        if not prop_shader_ok:
            _fail("Static prop GPU fixture failed")
            return
    static_batch = StaticBatch.new()
    add_child(static_batch)
    static_batch.install(map_root)
    if headless and not static_batch.verify():
        _fail("Static batch transform mismatch")
        return
    navigation = MapNavigation.new()
    add_child(navigation)
    var info: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://map_info.json"))
    if not info is Dictionary:
        _fail("Missing map metadata")
        return
    if headless:
        var fixture := MapEvents.new()
        add_child(fixture)
        var passed: bool = fixture.self_test()
        fixture.queue_free()
        if not passed:
            _fail("Map event fixture failed")
            return
    map_events = MapEvents.new()
    add_child(map_events)
    door_manager = DoorManager.new()
    add_child(door_manager)
    if headless:
        door_manager.start_fixture()
    if FileAccess.file_exists("res://map_events.json"):
        var event_data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://map_events.json"))
        if event_data is Dictionary and event_data.get("map_sha256") == info.get("map_sha256"):
            if headless and String(info.get("map_sha256","")) == "24e9660643a1142542778850345f27f352413978695ce931624469a072da9ec6":
                var original_io := MapEvents.new()
                add_child(original_io)
                var valid: bool = original_io.original_objective_test(event_data)
                var progress_fixture := ForestProgress.new()
                add_child(progress_fixture)
                valid = valid and progress_fixture.fixture(event_data,original_io)
                progress_fixture.queue_free()
                original_io.queue_free()
                if not valid:
                    _fail("Original objective chain failed")
                    return
            map_events.configure(event_data)
            door_manager.configure(event_data,map_root,map_events)
            print("ALIENPORT_IO_MAP entities=", map_events.defs.size(), " outputs=", map_events.outputs.size(), " volumes=", map_events.volumes.size(), " doors=", map_events.doors.size())
    if not map_events.loaded:
        print("ALIENPORT_IO pending original metadata")
    spawn_director = SpawnDirector.new()
    add_child(spawn_director)
    if headless and not preload("res://enemy_profiles.gd").self_test():
        _fail("Enemy profile fixture failed")
        return
    if headless and not spawn_director.self_test():
        _fail("Spawn queue fixture failed")
        return
    if map_events.loaded and not headless and FileAccess.file_exists("res://mission_layout.json"):
        var layout: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://mission_layout.json"))
        if layout is Dictionary and layout.get("map_sha256") == info.get("map_sha256"):
            forest_progress = ForestProgress.new()
            add_child(forest_progress)
            authored_active = forest_progress.configure(layout,map_events)
            if not authored_active:
                forest_progress.queue_free()
            else:
                spawn_director.configure(layout)
            print("ALIENPORT_AUTHORED_MISSION active=",authored_active)
    bsp_collision=BspCollision.new()
    add_child(bsp_collision)
    if headless and not bsp_collision.self_test():
        _fail("BSP collision fixture failed")
        return
    if headless:
        var clip_ok: bool=await bsp_collision.physics_fixture()
        if not clip_ok:
            _fail("BSP clip physics fixture failed")
            return
    if FileAccess.file_exists("res://brush_collision.json"):
        var brush_data: Variant=JSON.parse_string(FileAccess.get_file_as_string("res://brush_collision.json"))
        if brush_data is Dictionary and brush_data.get("map_sha256")==info.get("map_sha256"):
            if not bsp_collision.configure(brush_data,map_events):
                _fail("BSP collision layout invalid")
                return
    navigation.build(world_mesh, shape, bsp_collision)
    extra_models=ExtraModels.new()
    add_child(extra_models)
    if headless and not extra_models.self_test():
        _fail("Extra model fixture failed")
        return
    if not extra_models.configure(String(info.get("map_sha256",""))):
        _fail("Extra model layout mismatch")
        return
    map_props = MapProps.new()
    add_child(map_props)
    if map_events.loaded:
        map_props.configure(map_root,map_events)
        map_props.active = authored_active
        map_props.step()
    ambient_effects=AmbientEffects.new()
    add_child(ambient_effects)
    if headless and not ambient_effects.self_test():
        _fail("Ambient pool fixture failed")
        return
    if FileAccess.file_exists("res://environment_layout.json"):
        var atmosphere: Variant=JSON.parse_string(FileAccess.get_file_as_string("res://environment_layout.json"))
        if atmosphere is Dictionary and atmosphere.get("map_sha256")==info.get("map_sha256"):
            ambient_effects.configure(atmosphere,map_events)
    water_effects=WaterEffects.new()
    add_child(water_effects)
    if headless and not water_effects.self_test():
        _fail("Water pool fixture failed")
        return
    if FileAccess.file_exists("res://particle_layout.json"):
        var water_data: Variant=JSON.parse_string(FileAccess.get_file_as_string("res://particle_layout.json"))
        if water_data is Dictionary and water_data.get("map_sha256")==info.get("map_sha256"):
            var water_textures: Dictionary={}
            if FileAccess.file_exists("res://particle_textures.json"):
                var candidate: Variant=JSON.parse_string(FileAccess.get_file_as_string("res://particle_textures.json"))
                if candidate is Dictionary and candidate.get("map_sha256")==info.get("map_sha256"):
                    water_textures=candidate
            water_effects.configure(water_data,map_events,water_textures)
    game_audio = GameAudio.new()
    add_child(game_audio)
    game_audio.configure()
    if FileAccess.file_exists("res://ambient_audio.json"):
        var ambient_data: Variant=JSON.parse_string(FileAccess.get_file_as_string("res://ambient_audio.json"))
        if ambient_data is Dictionary and ambient_data.get("map_sha256")==info.get("map_sha256"):
            game_audio.configure_ambient(ambient_data)
    if headless:
        var action_fixture := ActorVisual.new()
        add_child(action_fixture)
        var action_ok: bool = action_fixture.self_test()
        action_fixture.queue_free()
        if not action_ok:
            _fail("Actor action fixture failed")
            return
        var mount_fixture := preload("res://weapon_visual.gd").new()
        add_child(mount_fixture)
        var mount_ok: bool = mount_fixture.mount_fixture()
        mount_fixture.queue_free()
        if not mount_ok:
            _fail("Rifle hand mount fixture failed")
            return
    if headless and not game_audio.self_test():
        _fail("Audio fixture failed")
        return
    world_lighting = WorldLighting.new()
    world_lighting.static_props=static_prop_light
    add_child(world_lighting)
    world_lighting.install(world_mesh,String(info.get("map_sha256","")))
    dynamic_lights=DynamicLights.new()
    add_child(dynamic_lights)
    dynamic_lights.world=world_lighting
    contact_shadows=ContactShadows.new()
    add_child(contact_shadows)
    if DisplayServer.get_name()!="headless":
        var shadow_ok: bool=await contact_shadows.shader_fixture()
        if not shadow_ok:
            _fail("Contact shadow shader failed")
            return
    if headless and not dynamic_lights.self_test():
        _fail("Dynamic light pool failed")
        return
    if DisplayServer.get_name() != "headless":
        var shader_ok: bool = await world_lighting.shader_fixture()
        if not shader_ok:
            _fail("Lightmap shader fixture failed")
            return
    if DisplayServer.get_name() != "headless":
        var flame_ok: bool = await ambient_effects.shader_fixture()
        if not flame_ok:
            _fail("Flame shader fixture failed")
            return
    if DisplayServer.get_name()!="headless":
        var water_ok: bool=await water_effects.shader_fixture()
        if not water_ok:
            _fail("Water shader fixture failed")
            return
    var p: Array = info.get("camera_center", [0, 0, 0])
    spawn = Vector3(float(p[0]), float(p[1]), float(p[2]))
    print("ALIENPORT_MAP meshes=", mesh_count, " linked=", entity_count, " world_faces=", shape.get_faces().size() / 3, " authored_spawn=", spawn)
    camera = Camera3D.new()
    camera.projection = Camera3D.PROJECTION_ORTHOGONAL
    camera.size = zoom
    camera.far = 1500.0
    add_child(camera)
    camera.current = true
    center = spawn
    _update_camera()
    var light := DirectionalLight3D.new()
    light.rotation_degrees = Vector3(-55, -35, 0)
    light.shadow_enabled = false
    add_child(light)
    var env := WorldEnvironment.new()
    env.environment = Environment.new()
    env.environment.background_mode = Environment.BG_COLOR
    env.environment.background_color = Color(0.04, 0.05, 0.07)
    env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    env.environment.ambient_light_color = Color(0.75, 0.75, 0.75)
    env.environment.ambient_light_energy = 0.7
    add_child(env)
    map_lights=preload("res://map_lights.gd").new()
    add_child(map_lights)
    map_projectors=preload("res://map_projectors.gd").new()
    add_child(map_projectors)
    if headless and not map_lights.self_test():
        _fail("Map beam direction fixture failed")
        return
    if FileAccess.file_exists("res://map_light_layout.json") and FileAccess.file_exists("res://light_styles.json"):
        var light_layout: Variant=JSON.parse_string(FileAccess.get_file_as_string("res://map_light_layout.json"))
        var light_styles: Variant=JSON.parse_string(FileAccess.get_file_as_string("res://light_styles.json"))
        if light_layout is Dictionary and light_styles is Dictionary and light_layout.get("map_sha256")==info.get("map_sha256") and light_styles.get("map_sha256")==info.get("map_sha256"):
            if not map_lights.configure(light_layout,light_styles,map_events,world_lighting,camera):
                _fail("Map light layout invalid")
                return
            if not map_projectors.configure(light_layout,map_events,world_lighting):
                _fail("Projected light layout invalid")
                return
            if not map_lights.install_sky(env.environment):
                _fail("Sky texture missing")
                return
            if headless:
                var io_fixture: Variant=JSON.parse_string(FileAccess.get_file_as_string("res://map_events.json"))
                if not map_lights.style_fixture(io_fixture):
                    _fail("Map light style fixture failed")
                    return
    map_scenery=preload("res://map_scenery.gd").new()
    add_child(map_scenery)
    if FileAccess.file_exists("res://scenery_layout.json"):
        var scenery_layout: Variant=JSON.parse_string(FileAccess.get_file_as_string("res://scenery_layout.json"))
        if not scenery_layout is Dictionary or scenery_layout.get("map_sha256")!=info.get("map_sha256") or not map_scenery.configure(scenery_layout,map_events):
            _fail("Scenery layout invalid")
            return
        if headless and not map_scenery.self_test():
            _fail("Scenery fixture failed")
            return
    map_details=preload("res://map_details.gd").new()
    add_child(map_details)
    if not map_details.configure(String(info.get("map_sha256",""))):
        _fail("Detail prop layout invalid")
        return
    map_fog=MapFog.new()
    add_child(map_fog)
    if headless and not map_fog.self_test():
        _fail("Fog state fixture failed")
        return
    if DisplayServer.get_name()!="headless":
        var fog_ok: bool=await map_fog.shader_fixture()
        if not fog_ok:
            _fail("Fog shader fixture failed")
            return
    map_color=MapColor.new()
    add_child(map_color)
    if headless and not map_color.self_test():
        _fail("Color LUT state fixture failed")
        return
    if DisplayServer.get_name()!="headless":
        var color_ok: bool=await map_color.shader_fixture()
        if not color_ok:
            _fail("Color LUT shader fixture failed")
            return
    var fog_layout: Dictionary={}
    if FileAccess.file_exists("res://fog_layout.json"):
        var fog_data: Variant=JSON.parse_string(FileAccess.get_file_as_string("res://fog_layout.json"))
        if fog_data is Dictionary and fog_data.get("map_sha256")==info.get("map_sha256"):
            fog_layout=fog_data
            map_fog.configure(fog_data,env.environment,map_events)
            map_fog.reset(spawn)
            print("ALIENPORT_FOG_MAP controllers=",map_fog.profiles.size()," volumes=",map_fog.volumes.size()," active=",map_fog.active)
    if FileAccess.file_exists("res://color_layout.json"):
        var color_data: Variant=JSON.parse_string(FileAccess.get_file_as_string("res://color_layout.json"))
        if color_data is Dictionary and color_data.get("map_sha256")==info.get("map_sha256"):
            map_color.configure(color_data,fog_layout,env.environment)
            map_color.reset(spawn)
    var canvas := CanvasLayer.new()
    add_child(canvas)
    label = Label.new()
    label.position = Vector2(16, 14)
    label.add_theme_color_override("font_color", Color.WHITE)
    label.add_theme_color_override("font_shadow_color", Color.BLACK)
    label.add_theme_constant_override("shadow_offset_x", 2)
    label.add_theme_constant_override("shadow_offset_y", 2)
    canvas.add_child(label)
    # Wait for the static body to enter the physics space before probing floor.
    await get_tree().physics_frame
    await get_tree().physics_frame
    extra_models.settle_corpses()
    original_items=OriginalItems.new()
    add_child(original_items)
    if headless and not original_items.self_test():
        _fail("Original items fixture failed")
        return
    original_items.configure(extra_models)
    map_computers=MapComputers.new()
    add_child(map_computers)
    if headless and not map_computers.self_test():
        _fail("Computer fixture failed")
        return
    if not map_computers.configure(String(info.get("map_sha256","")),extra_models,map_events,camera):
        _fail("Computer layout invalid")
        return
    _spawn_player()

func _inspect(node: Node) -> void:
    if node is MeshInstance3D:
        mesh_count += 1
        if String(node.name).to_lower() == "world":
            world_mesh = node as MeshInstance3D
        if String(node.name).begins_with("entity_"):
            entity_count += 1
    for child in node.get_children():
        _inspect(child)

func _fail(message: String) -> void:
    push_error("ALIENPORT_FAIL " + message)
    get_tree().quit(1)

func _spawn_player() -> void:
    var query := PhysicsRayQueryParameters3D.create(spawn + Vector3.UP * 0.25, spawn - Vector3.UP * 6.0, 1)
    query.hit_back_faces = true
    var hit := get_world_3d().direct_space_state.intersect_ray(query)
    if hit.is_empty():
        _fail("No floor near authored spawn")
        return
    var floor_pos: Vector3 = hit.position
    player = CharacterBody3D.new()
    player.name = "MarinePrototype"
    player.collision_layer = 2
    player.collision_mask = 1|8|32
    player.floor_snap_length = 0.2
    player.floor_max_angle = deg_to_rad(48)
    add_child(player)
    player.global_position = floor_pos + Vector3.UP * (HEIGHT * 0.5 + 0.04)
    var capsule := CapsuleShape3D.new()
    capsule.radius = RADIUS
    capsule.height = HEIGHT
    var col := CollisionShape3D.new()
    col.shape = capsule
    player.add_child(col)
    var marker := MeshInstance3D.new()
    var mesh := CapsuleMesh.new()
    mesh.radius = RADIUS
    mesh.height = HEIGHT
    marker.mesh = mesh
    var material := StandardMaterial3D.new()
    material.albedo_color = Color(0.2, 0.8, 0.38)
    material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    marker.material_override = material
    player.add_child(marker)
    marine_visual = ActorVisual.new()
    player.add_child(marine_visual)
    if marine_visual.attach_original("res://marine.glb", HEIGHT * 0.5):
        marker.hide()
    else:
        print("ALIENPORT_ACTOR marine placeholder")
    # Keep spatial hearing near the Marine, not 22m above at the tactical camera.
    var listener := AudioListener3D.new()
    player.add_child(listener)
    listener.position = Vector3.UP*.25
    listener.rotation.y = camera.rotation.y
    listener.make_current()
    if headless:
        if not listener.is_current() or listener.global_position.distance_to(player.global_position)>.26:
            _fail("Player audio listener unavailable")
            return
        print("ALIENPORT_AUDIO_LISTENER_PASS")
    home = player.global_position
    supplies = Supplies.new()
    add_child(supplies)
    if not headless:
        supplies.setup(home,forest_progress if authored_active else null)
    mission = Mission.new()
    add_child(mission)
    if headless and not mission.self_test():
        _fail("Mission fixture failed")
        return
    mission.configure(home,4)
    test_start = player.global_position
    ready_to_play = true
    solo_menu = SoloMenu.new()
    add_child(solo_menu)
    solo_menu.play_requested.connect(_resume_play)
    solo_menu.quit_requested.connect(func(): get_tree().quit())
    label.hide()
    hud = GameHUD.new()
    add_child(hud)
    if headless:
        if not solo_menu.opened:
            _fail("Menu not visible")
            return
        solo_menu.play_button.pressed.emit()
        if solo_menu.opened or not started:
            _fail("Menu play failed")
            return
        print("ALIENPORT_MENU_PASS")
    print("ALIENPORT_SPAWN floor=", floor_pos, " normal=", hit.normal, " player=", player.global_position)

func _resume_play() -> void:
    started = true
    solo_menu.close_menu()
    hud.show()

func _update_camera() -> void:
    camera.position = center + Vector3(0, 18, 13)
    camera.look_at(center)
    camera.size = zoom

func _physics_process(delta: float) -> void:
    if not ready_to_play or not started or solo_menu.opened:
        return
    ticks += 1
    if headless and FOREST_WALK_TEST:
        _forest_walk_step(delta)
        return
    if headless and EXPLORATION_TEST:
        _exploration_step(delta)
        return
    if headless and not door_manager.fixture_step(delta):
        _fail("Door physics fixture failed")
        return
    if reset_pending and combat != null:
        reset_pending = false
        combat.reset_round()
        supplies.reset()
        original_items.reset()
        map_computers.reset()
        ambient_effects.reset()
        map_lights.reset()
        map_projectors.reset()
        map_scenery.reset()
        map_details.reset()
        water_effects.reset()
        contact_shadows.reset()
        game_audio.stop_all()
        player.set_meta("step_distance",0.0)
        if map_events.loaded:
            map_events.reset()
            bsp_collision.reset()
            door_manager.reset_doors()
            map_props.step()
        player.global_position = home
        map_fog.reset(home)
        map_color.reset(home)
        player.velocity = Vector3.ZERO
        player.collision_mask = 1 | 4 | 8 | 32
        center = home
        round_index += 1
        var spawned: int = 0 if authored_active else combat.spawn_enemies(4)
        mission.configure(home,spawned)
        if authored_active:
            mission.marker.hide()
            forest_progress.reset()
            spawn_director.reset()
        print("ALIENPORT_RESET round=", round_index, " enemies=", spawned, " home=", player.global_position)
        if headless:
            if spawned != 4 or combat.health != 100 or combat.ammo != 24 or combat.reserve != 96 or combat.kills != 0 or player.global_position.distance_to(home) > 0.001:
                _fail("Reset state mismatch")
                return
            reset_verify_ticks = 1
    var direction := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
    if not headless:
        direction += Vector2(float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)), float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W)))
        direction = direction.limit_length()
    elif ticks > 30 and ticks <= 90:
        direction = Vector2(1, 0)
    elif ticks > 90 and ticks <= 150:
        direction = Vector2(0, -1)
    if headless and ticks == 30:
        if not map_projectors.rows.is_empty() and not map_projectors.self_test():
            _fail("Projected depth fixture failed")
            return
        test_grounded = player.is_on_floor()
        test_start = player.global_position
        print("ALIENPORT_SETTLE grounded=", test_grounded, " position=", test_start)
        _test_world_obstacle()
        _probe_authored_escape()
        var live_test:=preload("res://live_interactions_test.gd").new()
        add_child(live_test)
        if not live_test.run(navigation,player,original_items,map_computers,ambient_effects,door_manager):
            _fail("Live authored interaction test failed")
            return
        live_test.queue_free()
    if headless and victory_phase > 0:
        direction = Vector2.ZERO
        if victory_phase == 1:
            direction = Vector2(1,0)
        elif victory_phase == 2 and mission.state == Mission.State.EXTRACTION:
            var offset := home - player.global_position
            direction = Vector2(offset.x,offset.z).normalized()
    if combat != null and (combat.health <= 0 or _mission_terminal()):
        direction = Vector2.ZERO
    if map_computers.busy():
        direction=Vector2.ZERO
    player.velocity.x = direction.x * SPEED
    player.velocity.z = direction.y * SPEED
    if not player.is_on_floor():
        player.velocity.y -= GRAVITY * delta
    else:
        player.velocity.y = 0.0
    var before := player.global_position
    if not CharacterStep.try_step(player,delta):
        player.move_and_slide()
    game_audio.footstep("marine",player,before)
    if map_events.loaded:
        if combat == null or combat.health > 0:
            map_events.touch(player.global_position, Vector3(RADIUS, HEIGHT * 0.5, RADIUS))
        map_events.step(delta)
        bsp_collision.step()
        game_audio.ambient_step(map_events)
        if authored_active and (combat == null or combat.health > 0):
            door_manager.auto_open_near(player.global_position)
        door_manager.step(delta)
        map_props.step()
    ambient_effects.step(delta,player.global_position)
    if not map_lights.entries.is_empty():
        map_lights.step(delta,player.global_position)
    map_projectors.step(player.global_position)
    map_scenery.step(delta,player.global_position)
    map_details.set_light_style(map_lights.style_mask)
    map_details.step(delta,player.global_position)
    water_effects.step(delta,player.global_position,camera)
    contact_shadows.step(delta,player,combat.enemies if is_instance_valid(combat) else [])
    map_fog.step(delta,player.global_position)
    map_color.step(player.global_position)
    var movement := Vector3(player.velocity.x, 0, player.velocity.z)


    var facing := movement
    if combat != null and not headless:
        facing = combat.aim
    marine_visual.set_motion(facing, movement.length_squared() > 0.05)
    if player.global_position.y < spawn.y - 20.0:
        _fail("Player fell below map")
        return
    if (headless and ticks == 151) or (not headless and ticks == 30):
        combat = Combat.new()
        add_child(combat)
        combat.configure(player, camera, headless)
        combat.navigation = navigation
        combat.dynamic_lights = dynamic_lights
        combat.bsp_collision = bsp_collision
        combat.game_audio = game_audio
        combat.marine_visual = marine_visual
        var count: int = 0 if authored_active else combat.spawn_enemies(1 if headless else 4)
        mission.configure(home,4 if headless else count)
        if authored_active:
            mission.marker.hide()
        player.collision_mask = 1 | 4 | 8 | 32
    if combat != null:
        if headless or not _mission_terminal():

            var welding: bool=not headless and not original_items.extinguisher_selected and original_items.welder_owned and (Input.is_physical_key_pressed(KEY_G) or Input.is_physical_key_pressed(KEY_H)) and not map_computers.busy()
            var tool_visual: String="extinguisher" if original_items.extinguisher_selected else ("welder" if welding else combat.weapon_type)
            combat.weapon_visual.select_equipment(tool_visual)
            combat.remote_control=map_computers.busy() or original_items.extinguisher_selected or welding
            if not headless and original_items.extinguisher_selected and not map_computers.busy():
                combat.update_mouse_aim(get_viewport().get_mouse_position())
            combat.step(delta)
            if not headless:
                supplies.step(delta,combat)
                original_items.step(delta,combat)
                original_items.tool_step(delta,combat,ambient_effects,door_manager,map_computers.busy())
                map_computers.step(delta,player,combat)
        elif map_computers.busy():
            map_computers.leave()
        if authored_active:
            forest_progress.step(delta,combat.health,player.global_position)
            forest_progress.update_guide(delta,player.global_position,navigation)
            if not forest_progress.terminal():
                spawn_director.step(delta,map_events,combat)
        else:
            mission.advance(combat.health,combat.kills,player.global_position)
        if headless and ticks == 156:
            if not combat.enemies.is_empty():
                var target: CharacterBody3D = combat.enemies[0]
                combat.update_mouse_aim(camera.unproject_position(target.global_position))
                var expected := (target.global_position-player.global_position).normalized()
                if combat.aim.dot(expected) < .99:
                    _fail("Mouse aim projection failed")
                    return
                print("ALIENPORT_MOUSE_AIM_PASS dot=",combat.aim.dot(expected))
        if headless and round_index == 1:

            combat.smoke_step()
            if combat.test_phase == 5 and combat.death_reported:
                if mission.state != Mission.State.FAILED:
                    _fail("Mission failure not registered")
                    return

                reset_pending = true
        if headless and reset_verify_ticks > 0 and victory_phase == 0:
            reset_verify_ticks += 1
            if reset_verify_ticks == 30:
                if not player.is_on_floor():
                    _fail("Reset player did not settle")
                    return
                if not door_manager.fixture_result:
                    _fail("Door fixture incomplete")
                    return
                var req: Dictionary = game_audio.requests
                if int(req.get("shot",0)) != 3 or int(req.get("reload",0)) != 1 or int(req.get("death",0)) != 1 or int(req.get("attack",0)) < 1 or int(req.get("marine",0)) < 1 or int(req.get("drone",0)) < 1:
                    _fail("Audio event integration mismatch")
                    return
                print("ALIENPORT_AUDIO_EVENTS_PASS requests=",req," original_played=",game_audio.played)
                if mission.state != Mission.State.ACTIVE:
                    _fail("Mission reset mismatch")
                    return
                print("ALIENPORT_MISSION_RESET_PASS")
                print("ALIENPORT_RESET_PASS grounded=", player.is_on_floor(), " round=", round_index)
                victory_phase = 1
                print("ALIENPORT_VICTORY_TEST start")
        if headless and victory_phase > 0:
            _victory_step()
            if victory_phase == 3:
                if not spawn_test_done:
                    var door_test: int = door_manager.original_test_step(delta) if map_events.loaded else 1
                    if door_test < 0:
                        _fail("Original door pair test failed")
                        return
                    if door_test == 0:
                        return
                    spawn_test_done = true
                    if not map_props.self_test():
                        _fail("Animated prop fixture failed")
                        return
                    if not _test_spawn_director():
                        _fail("Physical spawner fixture failed")
                        return
                    supplies.setup(home)
                    if supplies.items.size() != 2 or not supplies.self_test(combat):
                        _fail("Supply fixture failed")
                        return
                    if not combat.special_fixture():
                        _fail("Special attack fixture failed")
                        return
                    if combat.spawn_enemies(8) != 8:
                        _fail("Stress spawn count mismatch")
                        return
                    print("ALIENPORT_STRESS_START enemies=8")
                stress_ticks += 1
                # Controlled load test only, keep all eight agents alive for three seconds.
                combat.health = 100
                if combat.enemies.size() != 8:
                    _fail("Stress population mismatch")
                    return
                if stress_ticks==20 and not _test_pdw():
                    _fail("PDW combat fixture failed")
                    return
                if stress_ticks==10 and not _test_remote_shot():
                    _fail("Remote turret shot fixture failed")
                    return
                if stress_ticks < 180:
                    return
                print("ALIENPORT_STRESS_PASS enemies=",combat.enemies.size()," ticks=",stress_ticks)
                combat.reset_round()
                game_audio.shutdown()
                set_physics_process(false)
                await get_tree().create_timer(0.35).timeout
                await get_tree().process_frame
                get_tree().quit(0)
    if headless and ticks == 150:
        var distance := Vector2(player.global_position.x - test_start.x, player.global_position.z - test_start.z).length()
        print("ALIENPORT_MOVEMENT grounded_initial=", test_grounded, " grounded_final=", player.is_on_floor(), " distance_m=", distance, " position=", player.global_position)
        if not test_grounded or distance < 0.2:
            _fail("Movement smoke test failed")
            return
        print("ALIENPORT_MOVEMENT_PASS")
        navigation.probe(test_start, player.global_position)
        _test_world_obstacle()

func _test_spawn_director() -> bool:
    # Test actual collision-safe spawn on real world floor, after victory.
    # Scan deterministic candidate locations; a valid point must pass the
    # same actual floor/capsule checks as an authored spawn.
    for i in range(16):
        var angle:=TAU*float(i%8)/8.0
        var point:=player.global_position+Vector3(cos(angle),0,sin(angle))*(3.0 if i<8 else 4.5)
        spawn_director.configure({"spawners":[{"id":9999,"position":[point.x,point.y,point.z]}]})
        map_events.spawn_requests.clear()
        map_events.spawn_requests.append(9999)
        spawn_director.step(.1,map_events,combat)
        if spawn_director.spawned==0:
            if not combat.enemies.is_empty() or not map_events.spawn_requests.is_empty():
                return false
            continue
        if spawn_director.spawned != 1 or combat.enemies.size() != 1 or not map_events.spawn_requests.is_empty():
            return false
        combat.reset_round()
        print("ALIENPORT_PHYSICAL_SPAWN_PASS candidate=",i)
        return true
    return false

func _test_pdw() -> bool:
    # Exercise the actual imported dual mesh and original authored ammunition.
    if not ResourceLoader.exists("res://pdw_right_hand.glb","PackedScene"):
        print("ALIENPORT_PDW_FIXTURE skip=private_resources_absent")
        return true
    var rifle_ammo: int=combat.ammo
    var rifle_reserve: int=combat.reserve
    if not combat.grant_pdw(1,5) or not combat.switch_weapon("pdw"):
        return false
    var visual: Node3D=combat.weapon_visual
    var ok: bool=combat.ammo==1 and combat.reserve==400 and visual.active_equipment=="pdw" and visual.equipment.pdw_left.node.visible
    combat.cooldown=0
    var direction:=Vector3.FORWARD
    ok=ok and combat.shoot(direction) and combat.ammo==0 and not visual.left_shot
    if is_instance_valid(game_audio.pdw_voice):
        ok=ok and game_audio.pdw_voice.playing
        game_audio.pdw_step(.2)
        ok=ok and not game_audio.pdw_voice.playing
    combat.reload()
    combat._advance_reload(.5)
    ok=ok and combat.ammo==0 and combat.reload_left>.0
    combat._advance_reload(.5)
    ok=ok and combat.ammo==80 and combat.reserve==320
    combat.cooldown=0
    ok=ok and combat.shoot(direction) and combat.ammo==79 and visual.left_shot
    ok=ok and combat.switch_weapon("rifle") and combat.ammo==rifle_ammo and combat.reserve==rifle_reserve
    ok=ok and combat.switch_weapon("pdw") and combat.ammo==79 and combat.reserve==320
    ok=ok and combat.switch_weapon("rifle") and combat.ammo==rifle_ammo and combat.reserve==rifle_reserve
    ok=ok and visual.select_equipment("extinguisher") and visual.active_equipment=="extinguisher"
    ok=ok and visual.select_equipment("welder") and visual.active_equipment=="welder"
    ok=ok and visual.select_equipment("rifle")
    combat.pdw_owned=false
    print("ALIENPORT_PDW_FIXTURE ","PASS" if ok else "FAIL"," independent_ammo=",combat.ammo==rifle_ammo," both_hands=",visual.left_hand_index>=0)
    return ok

func _test_remote_shot() -> bool:
    # Enemies are now registered in the physics space (ten simulation frames).
    for enemy in combat.enemies:
        for j in range(8):
            var bearing:=TAU*float(j)/8.0
            var origin: Vector3=enemy.global_position+Vector3(cos(bearing),0,sin(bearing))*.9
            var direction: Vector3=enemy.global_position-origin
            var ray:=PhysicsRayQueryParameters3D.create(origin,enemy.global_position,1|4,[player.get_rid()])
            var hit:=get_world_3d().direct_space_state.intersect_ray(ray)
            if hit.is_empty() or hit.collider!=enemy:
                continue
            var hp_before:=int(enemy.get_meta("hp"))
            var ammo_before: int=combat.ammo
            var reserve_before: int=combat.reserve
            var ok: bool=combat.remote_shoot(origin,direction)
            ok=ok and int(enemy.get_meta("hp"))==hp_before-25 and combat.ammo==ammo_before and combat.reserve==reserve_before
            enemy.set_meta("hp",hp_before)
            print("ALIENPORT_REMOTE_SHOT_", "PASS" if ok else "FAIL"," damage=25 marine_ammo_unchanged=",combat.ammo==ammo_before)
            return ok
    return false

func _victory_step() -> void:
    if victory_phase == 3:
        return
    victory_ticks += 1
    if victory_ticks > 900 or combat.health <= 0:
        _fail("Victory playthrough failed")
        return
    if victory_phase == 1 and player.global_position.distance_to(home) > 2.0:
        victory_phase = 2
        victory_away = true
    if mission.state == Mission.State.ACTIVE:
        var nearest: CharacterBody3D
        var best := INF
        for enemy in combat.enemies:
            var distance := player.global_position.distance_to(enemy.global_position)
            if distance >= best:
                continue
            var q := PhysicsRayQueryParameters3D.create(player.global_position,enemy.global_position,1)
            q.hit_back_faces = true
            if get_world_3d().direct_space_state.intersect_ray(q).is_empty():
                nearest = enemy
                best = distance
        if nearest != null:
            combat.shoot(nearest.global_position-player.global_position)
    if mission.state == Mission.State.SUCCESS:
        if combat.kills != 4 or not combat.enemies.is_empty() or combat.ammo != 12 or not victory_away or player.global_position.distance_to(home) > 1.0:
            _fail("Victory state mismatch")
            return
        if combat.weapon_visual.shots != 15 or combat.weapon_visual.impacts != 15 or combat.hit_reactions != 10:
            _fail("Weapon effect event mismatch")
            return
        print("ALIENPORT_WEAPON_FX_PASS shots=",combat.weapon_visual.shots," impacts=",combat.weapon_visual.impacts," reactions=",combat.hit_reactions)
        print("ALIENPORT_VICTORY_PASS kills=",combat.kills," ammo=",combat.ammo," health=",combat.health," extraction_distance=",player.global_position.distance_to(home)," ticks=",victory_ticks)
        victory_phase = 3

func _forest_walk_step(delta: float) -> void:
    if ticks < 30:
        player.velocity.y = 0.0 if player.is_on_floor() else player.velocity.y-GRAVITY*delta
        player.move_and_slide()
        return
    if forest_walk == null:
        var source := "res://mission_layout.json" if FileAccess.file_exists("res://mission_layout.json") else "res://panel_probe.json"
        var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(source))
        var info: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://map_info.json"))
        if not data is Dictionary or data.get("map_sha256") != info.get("map_sha256"):
            _fail("Walk diagnostic metadata mismatch")
            return
        forest_progress = ForestProgress.new()
        add_child(forest_progress)
        if not forest_progress.configure(data,map_events):
            _fail("Walk diagnostic panel mismatch")
            return
        map_props.active = true
        forest_walk = ForestWalkTest.new()
        add_child(forest_walk)
        forest_walk.configure(forest_progress,navigation,player)
        if FOREST_COMBAT_TEST:
            spawn_director.configure(data)
            supplies.setup(home,forest_progress)
            combat = Combat.new()
            add_child(combat)
            combat.configure(player,camera,true)
            combat.navigation = navigation
            combat.dynamic_lights = dynamic_lights
            combat.bsp_collision = bsp_collision
            combat.game_audio = game_audio
            combat.marine_visual = marine_visual
            combat.mission_automation = true
            player.collision_mask = 1|4|8|32
            print("ALIENPORT_FOREST_COMBAT_START spawners=",spawn_director.positions.size()," supplies=",supplies.items.size())
    map_events.touch(player.global_position,Vector3(RADIUS,HEIGHT*.5,RADIUS))
    map_events.step(delta)
    bsp_collision.step()
    game_audio.ambient_step(map_events)
    ambient_effects.step(delta,player.global_position)
    if not map_lights.entries.is_empty():
        map_lights.step(delta,player.global_position)
    map_projectors.step(player.global_position)
    map_scenery.step(delta,player.global_position)
    map_details.set_light_style(map_lights.style_mask)
    map_details.step(delta,player.global_position)
    water_effects.step(delta,player.global_position,camera)
    contact_shadows.step(delta,player,combat.enemies if is_instance_valid(combat) else [])
    map_fog.step(delta,player.global_position)
    map_color.step(player.global_position)
    door_manager.auto_open_near(player.global_position)
    door_manager.step(delta)
    map_props.step()
    var direction := Vector2.ZERO
    if FOREST_COMBAT_TEST:
        forest_combat_ticks += 1
        combat.step(delta)
        spawn_director.step(delta,map_events,combat)
        supplies.step(delta,combat)
        forest_min_health = mini(forest_min_health,combat.health)
        if combat.health <= 0 or forest_combat_ticks>16000:
            _fail("Forest combat failed health=%d kills=%d" % [combat.health,combat.kills])
            return
        var hold := _forest_combat_aim()
        if not hold:
            direction = forest_walk.step(delta,combat.health)
    else:
        direction = forest_walk.step(delta)
    if forest_walk.result != 0:
        if FOREST_COMBAT_TEST:
            print("ALIENPORT_FOREST_COMBAT_RESULT outcome=",forest_walk.result," kills=",combat.kills," health=",combat.health," min_health=",forest_min_health," ammo=",combat.ammo," reserve=",combat.reserve," pickups=",supplies.collected," spawned=",spawn_director.spawned," requests=",spawn_director.received," attempts=",spawn_director.attempts," skipped=",spawn_director.skipped," pending=",spawn_director.pending.size()," peak=",spawn_director.peak_active," retired=",spawn_director.retired," repeated=",spawn_director.repeated)
            if forest_walk.result==1 and (combat.kills<1 or spawn_director.peak_active>8 or spawn_director.spawned != combat.kills+spawn_director.retired+combat.detonated+combat.enemies.size()):
                _fail("Forest combat coverage missing")
                return
        print("ALIENPORT_COMBAT_LIGHT_ROUTE pulses=",dynamic_lights.requested," peak_lights=",dynamic_lights.peak," peak_shadows=",contact_shadows.peak)
        if FOREST_COMBAT_TEST and (dynamic_lights.requested<=0 or dynamic_lights.peak>2 or contact_shadows.peak<1 or contact_shadows.peak>9):
            _fail("Combat light and shadow coverage failed")
            return
        print("ALIENPORT_DETAIL_ROUTE cells_visited=",map_details.visited.size()," peak=",map_details.peak," style_states=",map_details.style_seen.size())
        if map_details.total>0 and map_details.visited.is_empty():
            _fail("Detail route coverage failed")
            return
        print("ALIENPORT_PROJECTOR_ROUTE visited=",map_projectors.visited.size()," peak=",map_projectors.peak_active," rays=",map_projectors.ray_count)
        if not map_projectors.rows.is_empty() and (map_projectors.visited.size()!=2 or map_projectors.peak_active>2):
            _fail("Projected light route coverage failed")
            return
        print("ALIENPORT_WATER_ROUTE emitters_visited=",water_effects.visited.size()," peak_active=",water_effects.peak_active," peak_particles=",water_effects.peak_particles)
        if not water_effects.placements.is_empty() and (water_effects.visited.is_empty() or water_effects.peak_particles<=0 or water_effects.peak_particles>208):
            _fail("Water route coverage failed")
            return
        print("ALIENPORT_FOREST_STEP_COUNT steps=",player.get_meta("steps_up",0))
        set_physics_process(false)
        game_audio.shutdown()
        await get_tree().create_timer(.35).timeout
        get_tree().quit(0 if forest_walk.result == 1 else 1)
        return
    player.velocity.x = direction.x*SPEED
    player.velocity.z = direction.y*SPEED
    player.velocity.y = 0.0 if player.is_on_floor() else player.velocity.y-GRAVITY*delta
    if not CharacterStep.try_step(player,delta):
        player.move_and_slide()
    marine_visual.set_motion(Vector3(direction.x,0,direction.y),direction.length_squared()>.01)

func _forest_combat_aim() -> bool:
    var target: CharacterBody3D
    var best := 15.0
    for enemy in combat.enemies:
        var distance := player.global_position.distance_to(enemy.global_position)
        if distance>=best:
            continue
        var ray := PhysicsRayQueryParameters3D.create(player.global_position,enemy.global_position,1)
        ray.hit_back_faces = true
        if get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
            best=distance
            target=enemy
    if target == null:
        if combat.ammo<6 and combat.reserve>0:
            combat.reload()
        return false
    if combat.ammo==0:
        combat.reload()
    else:
        combat.shoot(target.global_position-player.global_position)
    # Pause briefly for nearby targets, not distant inaccessible enemies.
    return best<5.0 and (combat.ammo>0 or combat.reserve>0 or combat.reload_left>0)

func _exploration_step(delta: float) -> void:
    # Open doors only for this isolated traversal diagnostic. No gameplay change.
    if ticks == 1:
        for id in door_manager.bodies:
            map_events.door_input(id,"open")
    door_manager.step(delta)
    if ticks < 150:
        player.velocity = Vector3(0,-GRAVITY*delta,0)
        player.move_and_slide()
        return
    if exploration == null:
        exploration = ExplorationProbe.new()
        add_child(exploration)
        var dest := Vector3.ZERO
        for v in map_events.volumes:
            if int(v.id) == 25:
                dest = Vector3((v.min[0]+v.max[0])*.5,(v.min[1]+v.max[1])*.5,(v.min[2]+v.max[2])*.5)
        var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(dest+Vector3.UP*2,dest-Vector3.UP*4,1))
        if not hit.is_empty():
            dest = hit.position+Vector3.UP*.45
        if not exploration.configure(navigation,player,dest):
            _fail("Exploration route unavailable")
            return
    var direction: Vector2 = exploration.direction(player)
    if exploration.result != 0:
        set_physics_process(false)
        game_audio.shutdown()
        await get_tree().create_timer(.35).timeout
        get_tree().quit(0 if exploration.result == 1 else 1)
        return
    player.velocity.x = direction.x*SPEED
    player.velocity.z = direction.y*SPEED
    player.velocity.y = 0.0 if player.is_on_floor() else player.velocity.y-GRAVITY*delta
    player.move_and_slide()
    marine_visual.set_motion(Vector3(direction.x,0,direction.y),direction.length_squared()>.01)

func _probe_authored_escape() -> void:
    if not map_events.loaded:
        return
    for v in map_events.volumes:
        if int(v.id) != 25:
            continue
        var dest := Vector3((v.min[0]+v.max[0])*.5,(v.min[1]+v.max[1])*.5,(v.min[2]+v.max[2])*.5)
        var q := PhysicsRayQueryParameters3D.create(dest+Vector3.UP*2,dest-Vector3.UP*4,1)
        var hit := get_world_3d().direct_space_state.intersect_ray(q)
        if not hit.is_empty():
            dest = hit.position+Vector3.UP*.45
        var route: PackedVector3Array = navigation.route(home,dest)
        var length := 0.0
        for i in range(1,route.size()):
            length += route[i-1].distance_to(route[i])
        print("ALIENPORT_AUTHORED_ESCAPE_ROUTE points=",route.size()," length_m=",length," destination=",dest)

func _test_world_obstacle() -> void:
    # Test collision against authored map geometry, without moving the player.
    var space := get_world_3d().direct_space_state
    var origin := player.global_position
    var nearest := INF
    var motion := Vector3.ZERO
    for i in range(32):
        var angle := TAU * float(i) / 32.0
        var direction := Vector3(cos(angle), 0.0, sin(angle))
        var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * 30.0, 1)
        query.hit_back_faces = true
        var hit := space.intersect_ray(query)
        if hit.is_empty():
            continue
        var normal: Vector3 = hit.normal
        var position: Vector3 = hit.position
        var distance := origin.distance_to(position)
        if absf(normal.y) < 0.5 and distance > RADIUS and distance < nearest:
            nearest = distance
            motion = direction * (distance + 0.4)
    if motion == Vector3.ZERO:
        print("ALIENPORT_OBSTACLE_SKIP no_nearby_wall")
        return
    var collision := KinematicCollision3D.new()
    var blocked := player.test_move(player.global_transform, motion, collision)
    var collider := collision.get_collider() if blocked else null
    var world_hit: bool = collider is StaticBody3D and (String(collider.name) == "WorldCollision" or (is_instance_valid(bsp_collision) and bsp_collision.is_ancestor_of(collider)))
    print("ALIENPORT_OBSTACLE ray_distance_m=", nearest, " blocked=", blocked, " world_collision=", world_hit, " collider=", collider.name if is_instance_valid(collider) else "none")
    if not blocked or not world_hit:
        _fail("World obstacle collision test failed")
    else:
        print("ALIENPORT_OBSTACLE_PASS")

func _mission_terminal() -> bool:
    return forest_progress.terminal() if authored_active else mission.terminal()

func _mission_status() -> String:
    return forest_progress.status(player.global_position) if authored_active else mission.status(combat.kills)

func _process(delta: float) -> void:
    if not ready_to_play or not started or solo_menu.opened:
        return
    center = center.lerp(player.global_position, minf(delta * 10.0, 1.0))
    _update_camera()
    frames += 1
    elapsed += delta
    if DisplayServer.get_name() != "headless" and elapsed > 2.0:
        var real_delta := delta / Engine.time_scale
        samples.append(real_delta * 1000.0)
        sample_time += real_delta
        if sample_time >= 3.0:
            samples.sort()
            var p95 := samples[mini(samples.size() - 1, int(samples.size() * 0.95))]
            print("ALIENPORT_PC_PERF fps=", float(samples.size()) / sample_time, " p95_ms=", p95, " draws=", Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), " primitives=", Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
            samples.clear()
            sample_time = 0.0
    if FOREST_WALK_TEST:
        return
    label.text = "AlienPort | PC prototype\nWASD / setas: mover | roda: zoom\nFPS: %d | Chao: %s" % [Engine.get_frames_per_second(), str(player.is_on_floor())]
    if combat != null:
        label.text += "\nMouse: mirar e atirar | R: recarregar\nVida: %d | Municao: %d / %d | Abates: %d" % [combat.health, combat.ammo, combat.reserve, combat.kills]
        label.text += "\nForest Entrance | Solo offline\n" + _mission_status()
        label.text += "\nRodada: %d | F5: reiniciar" % round_index
        if map_events.loaded:
            label.text += "\n" + map_events.summary()
        if combat.health <= 0:
            label.text += "\nMARINE ELIMINADO - F5 para reiniciar"
        var door_hint := ""
        var door_id: int = door_manager.nearby(player.global_position)
        if door_id >= 0 and not _mission_terminal():
            door_hint = "PORTA BLOQUEADA" if map_events.locks.has(door_id) else ("PORTA SOLDADA %d%%"%int(float(door_manager.seals.get(door_id,0))*100) if float(door_manager.seals.get(door_id,0))>0 else "E: acionar porta")
        if authored_active:
            var panel_hint: String = forest_progress.hint(player.global_position)
            if not panel_hint.is_empty():
                door_hint = panel_hint
        if authored_active and not _mission_terminal():
            var computer_hint: String=map_computers.hint(player.global_position)
            var item_hint: String=original_items.hint(player.global_position)
            if combat.pdw_owned:
                item_hint+=(" | " if not item_hint.is_empty() else "")+"1: RIFLE / 2: PDW"
            if not computer_hint.is_empty():
                door_hint=computer_hint
            if not item_hint.is_empty():
                door_hint+=(" | " if not door_hint.is_empty() else "")+item_hint
        var supply_notice: String = supplies.message()
        if not supply_notice.is_empty() and not _mission_terminal():
            door_hint += (" | " if not door_hint.is_empty() else "") + supply_notice
        hud.refresh(combat,_mission_status(),_mission_terminal(),door_hint,label.text)
        if map_computers.turret_active():
            hud.crosshair.position=get_viewport().get_visible_rect().size*.5-Vector2(8,18)
            hud.guide.hide()
        elif authored_active:
            hud.guide_target(camera,forest_progress.guide_point,not forest_progress.terminal())
        else:
            hud.guide_target(camera,home,mission.state == Mission.State.EXTRACTION)

func _unhandled_input(event: InputEvent) -> void:
    if camera == null or not ready_to_play:
        return
    if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_ESCAPE:
        if is_instance_valid(map_computers) and map_computers.busy():
            map_computers.leave()
            get_viewport().set_input_as_handled()
            return
        if started:
            if solo_menu.opened:
                _resume_play()
            else:
                solo_menu.show_menu(true)
                game_audio.stop_all()
                hud.hide()
        get_viewport().set_input_as_handled()
        return
    if solo_menu.opened:
        return
    if event is InputEventMouseMotion and map_computers.turret_active():
        map_computers.mouse_motion(event.relative)
        get_viewport().set_input_as_handled()
        return
    if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F4:
        static_batch.toggle()
        return

    if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F3:
        hud.toggle_debug()
        return
    if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_E:
        if combat != null and not _mission_terminal():
            if map_computers.busy():
                map_computers.leave()
            elif authored_active and forest_progress.interact(player.global_position):
                pass
            elif authored_active and map_computers.interact(player.global_position):
                pass
            elif authored_active and original_items.interact(player.global_position,combat):
                pass
            else:
                door_manager.interact(player.global_position,authored_active)
        return
    if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode in [KEY_1,KEY_2]:
        if combat!=null and not _mission_terminal() and not map_computers.busy():
            original_items.extinguisher_selected=false
            combat.switch_weapon("rifle" if event.physical_keycode==KEY_1 else "pdw")
        return
    if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode==KEY_3:
        if combat!=null and not _mission_terminal() and not map_computers.busy() and original_items.extinguisher_ammo>0:
            original_items.extinguisher_selected=not original_items.extinguisher_selected
        return
    if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode==KEY_Q:
        if combat!=null and not _mission_terminal() and not map_computers.busy():
            original_items.use_medkit(combat)
        return
    if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_M:
        game_audio.toggle()
        return
    if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F7:
        map_color.toggle()
        return
    if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F6:
        map_fog.toggle()
        return
    if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_L:

        world_lighting.toggle()
        return
    if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F5:
        reset_pending = true
        return
    if event is InputEventMouseButton and event.pressed:
        if event.button_index == MOUSE_BUTTON_WHEEL_UP:
            zoom = maxf(4.0, zoom * 0.9)
        elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
            zoom = minf(40.0, zoom * 1.1)
        _update_camera()
