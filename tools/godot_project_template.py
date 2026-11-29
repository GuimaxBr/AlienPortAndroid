"""Source-only template for the separate Godot personal preview."""

PROJECT = """config_version=5

[application]
config/name="AlienPort Godot"
run/main_scene="res://main.tscn"
config/features=PackedStringArray("4.3", "GL Compatibility")

[display]
window/size/viewport_width=1280
window/size/viewport_height=720
window/stretch/mode="canvas_items"
window/handheld/orientation=6

[rendering]
renderer/rendering_method="gl_compatibility"
renderer/rendering_method.mobile="gl_compatibility"
textures/vram_compression/import_etc2_astc=true
"""

SCENE = """[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://main.gd" id="1"]

[node name="AlienPort" type="Node3D"]
script = ExtResource("1")
"""

SCRIPT = """extends Node3D
# First visual benchmark; no Source gameplay or collision parity claimed.
var camera: Camera3D
var center := Vector3.ZERO
var zoom := 18.0

func _ready() -> void:
    var scene := load("res://map.glb") as PackedScene
    if scene == null:
        push_error("Missing imported map.glb")
        return
    add_child(scene.instantiate())
    var config := FileAccess.get_file_as_string("res://map_info.json")
    var info: Variant = JSON.parse_string(config)
    if info is Dictionary:
        var p: Array = info.get("camera_center", [0, 0, 0])
        center = Vector3(float(p[0]), float(p[1]), float(p[2]))
    camera = Camera3D.new()
    camera.projection = Camera3D.PROJECTION_ORTHOGONAL
    camera.size = zoom
    camera.far = 1500.0
    add_child(camera)
    camera.current = true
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

func _update_camera() -> void:
    camera.position = center + Vector3(0, 18, 13)
    camera.look_at(center)
    camera.size = zoom

func _process(delta: float) -> void:
    if camera == null:
        return
    var direction := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
    if direction.length_squared() > 0.0:
        center += Vector3(direction.x, 0, direction.y) * 8.0 * delta
        _update_camera()

func _unhandled_input(event: InputEvent) -> void:
    if camera == null:
        return
    if event is InputEventScreenDrag:
        center += Vector3(-event.relative.x, 0, -event.relative.y) * zoom / 720.0
        _update_camera()
    elif event is InputEventMouseButton and event.pressed:
        if event.button_index == MOUSE_BUTTON_WHEEL_UP:
            zoom = maxf(4.0, zoom * 0.9)
        elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
            zoom = minf(80.0, zoom * 1.1)
        _update_camera()
"""

def write_template(destination):
    from pathlib import Path
    runtime = Path(__file__).resolve().parents[1] / "godot-port" / "main.gd"
    script = runtime.read_text(encoding="utf-8") if runtime.is_file() else SCRIPT
    for filename, content in (("project.godot", PROJECT), ("main.tscn", SCENE), ("main.gd", script)):
        (destination / filename).write_text(content, encoding="utf-8")

    if runtime.is_file():
        for source in sorted([*runtime.parent.glob('*.gd'),*runtime.parent.glob('*.gdshader')]):
            if source.name != 'main.gd':
                (destination / source.name).write_text(source.read_text(encoding='utf-8'), encoding='utf-8')
