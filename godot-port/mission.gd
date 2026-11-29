extends Node3D
# Single offline prototype objective, not the original campaign script.
enum State { ACTIVE, EXTRACTION, SUCCESS, FAILED }
var state := State.ACTIVE
var required := 4
var extraction := Vector3.ZERO
var marker: MeshInstance3D

func configure(home: Vector3, count: int) -> void:
    required = maxi(1,count)
    extraction = home
    if marker == null:
        marker = MeshInstance3D.new()
        var ring := TorusMesh.new()
        ring.inner_radius = 0.85
        ring.outer_radius = 1.0
        marker.mesh = ring
        var mat := StandardMaterial3D.new()
        mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
        mat.albedo_color = Color(0.2,0.85,0.65)
        marker.material_override = mat
        add_child(marker)
    marker.global_position = extraction - Vector3.UP * 0.55
    state = State.ACTIVE
    marker.hide()

func advance(health: int, kills: int, position: Vector3) -> void:
    if state == State.SUCCESS or state == State.FAILED:
        return
    if health <= 0:
        state = State.FAILED
    elif state == State.ACTIVE and kills >= required:
        state = State.EXTRACTION
    elif state == State.EXTRACTION and position.distance_to(extraction) <= 1.0:
        state = State.SUCCESS
    marker.visible = state == State.EXTRACTION

func terminal() -> bool:
    return state == State.SUCCESS or state == State.FAILED

func status(kills: int) -> String:
    match state:
        State.ACTIVE: return "Elimine os Drones: %d/%d" % [mini(kills,required),required]
        State.EXTRACTION: return "Retorne ao ponto de extracao"
        State.SUCCESS: return "MISSAO CONCLUIDA | F5: jogar novamente"
        State.FAILED: return "MISSAO FALHOU | F5: tentar novamente"
    return ""

func self_test() -> bool:
    configure(Vector3.ZERO,4)
    advance(100,3,Vector3.ZERO)
    if state != State.ACTIVE:return false
    advance(100,4,Vector3(3,0,0))
    if state != State.EXTRACTION:return false
    advance(100,4,Vector3.ZERO)
    if state != State.SUCCESS:return false
    advance(0,4,Vector3.ZERO)
    if state != State.SUCCESS:return false
    configure(Vector3.ZERO,4)
    advance(0,0,Vector3.ZERO)
    if state != State.FAILED:return false
    configure(Vector3.ZERO,4)
    if state != State.ACTIVE:return false
    print("ALIENPORT_MISSION_FIXTURE_PASS")
    return true
