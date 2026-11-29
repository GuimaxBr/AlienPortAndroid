extends CanvasLayer
var root: Control
var hp: ProgressBar
var health_text: Label
var ammo: Label
var objective: Label
var hint: Label
var crosshair: Label
var result: Label
var diagnostic: Label
var guide: Label
var damage_overlay: ColorRect
var reload_bar: ProgressBar
var status_text: Label
var status_panel: PanelContainer
var status_fill: StyleBoxFlat

func _label(parent: Control, value: String, size: int) -> Label:
    var node := Label.new()
    node.text = value
    node.add_theme_font_size_override("font_size",size)
    node.add_theme_color_override("font_shadow_color",Color.BLACK)
    node.add_theme_constant_override("shadow_offset_x",2)
    node.add_theme_constant_override("shadow_offset_y",2)
    parent.add_child(node)
    return node

func _ready() -> void:
    root = Control.new()
    add_child(root)
    root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    root.mouse_filter = Control.MOUSE_FILTER_IGNORE
    damage_overlay = ColorRect.new()
    damage_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
    root.add_child(damage_overlay)
    damage_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    damage_overlay.color = Color(.7,.04,.02,0)
    var panel := PanelContainer.new()
    status_panel = panel
    root.add_child(panel)
    panel.position = Vector2(20,20)
    panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
    var style := StyleBoxFlat.new()
    style.bg_color = Color(0.025,0.04,0.055,0.88)
    style.border_color = Color(0.25,0.55,0.5,0.8)
    style.set_border_width_all(1)
    style.set_corner_radius_all(6)
    style.content_margin_left = 14
    style.content_margin_right = 14
    style.content_margin_top = 10
    style.content_margin_bottom = 10
    panel.add_theme_stylebox_override("panel",style)
    var column := VBoxContainer.new()
    column.mouse_filter = Control.MOUSE_FILTER_IGNORE
    column.custom_minimum_size.x = 300
    panel.add_child(column)
    _label(column,"FOREST ENTRANCE  /  SOLO",14).modulate = Color(0.6,0.85,0.78)
    health_text = _label(column,"VIDA  100",18)
    hp = ProgressBar.new()
    hp.max_value = 100
    hp.value = 100
    hp.show_percentage = false
    hp.custom_minimum_size.y = 12
    hp.mouse_filter = Control.MOUSE_FILTER_IGNORE
    var fill := StyleBoxFlat.new()
    status_fill = fill
    fill.bg_color = Color(0.2,0.78,0.45)
    hp.add_theme_stylebox_override("fill",fill)
    column.add_child(hp)
    ammo = _label(column,"24 / 96",30)
    reload_bar = ProgressBar.new()
    reload_bar.max_value = 1.0
    reload_bar.show_percentage = false
    reload_bar.custom_minimum_size.y = 6
    reload_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
    column.add_child(reload_bar)
    reload_bar.hide()
    objective = _label(column,"Elimine os Drones",18)
    status_text = _label(column,"",17)
    status_text.modulate=Color(1,.72,.23)
    status_text.hide()
    hint = _label(root,"",18)
    hint.position = Vector2(20,190)
    diagnostic = _label(root,"",14)
    diagnostic.position = Vector2(20,220)
    diagnostic.hide()
    crosshair = _label(root,"+",26)
    crosshair.modulate = Color(0.8,1,0.85)
    crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
    result = _label(root,"",32)
    result.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    result.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
    result.offset_left = -360
    result.offset_right = 360
    result.offset_top = -50
    result.offset_bottom = 50
    result.hide()
    guide = _label(root,"",22)
    guide.modulate = Color(.35,1,.7)
    guide.mouse_filter = Control.MOUSE_FILTER_IGNORE
    guide.hide()
    hide()

func refresh(combat: Node3D, mission_text: String, terminal: bool, door: String, details: String) -> void:
    if combat == null:
        return
    hp.value = combat.health
    status_fill.bg_color = Color(.86,.25,.15) if combat.health<=25 else Color(.2,.78,.45)
    var notices: Array[String]=[]
    if not terminal:
        if combat.infestation_left>0:
            notices.append("INFESTADO  %.1fs" % combat.infestation_left)
        if combat.hazards.hazards.any(func(h): return not bool(h.done)):
            notices.append("ATAQUE EM AREA - DESVIE")
    status_text.text="\n".join(notices)
    status_text.visible=not notices.is_empty()
    hint.position.y=status_panel.position.y+status_panel.size.y+8
    diagnostic.position.y=hint.position.y+30
    damage_overlay.color.a = clampf(combat.damage_feedback/.3,0,1)*.17
    reload_bar.visible = combat.reload_left > 0
    reload_bar.value = clampf(1.0-combat.reload_left/combat.reload_duration(),0,1)
    health_text.text = "VIDA  %d" % combat.health
    ammo.text = "RECARREGANDO" if combat.reload_left > 0 else "%s  %02d / %03d" % ["PDW" if combat.weapon_type=="pdw" else "RIFLE",combat.ammo,combat.reserve]
    objective.text = mission_text
    hint.text = door
    diagnostic.text = details
    crosshair.position = root.get_global_mouse_position() - Vector2(8,18)
    result.visible = terminal
    crosshair.visible = not terminal
    result.text = "MISSAO CONCLUIDA" if combat.health > 0 else "MISSAO FALHOU"
    if result.visible:
        result.text += "\nF5 para reiniciar"

func guide_target(camera: Camera3D, target: Vector3, active: bool) -> void:
    guide.visible = active
    if not active:
        return
    var screen := camera.unproject_position(target)
    var viewport_size := root.size
    var center := viewport_size*.5
    var offset := screen-center
    var safe := Rect2(Vector2(55,55),viewport_size-Vector2(110,110))
    if safe.has_point(screen) and not camera.is_position_behind(target):
        guide.text = "OBJETIVO"
        guide.position = screen-Vector2(45,34)
    else:
        var scale_x := maxf(absf(offset.x),.01)/maxf(center.x-65,1)
        var scale_y := maxf(absf(offset.y),.01)/maxf(center.y-65,1)
        guide.position = center+offset/maxf(maxf(scale_x,scale_y),1.0)-Vector2(16,16)
        guide.text = ">>" if absf(offset.x)>absf(offset.y) and offset.x>0 else "<<" if absf(offset.x)>absf(offset.y) else "v" if offset.y>0 else "^"

func toggle_debug() -> void:
    diagnostic.visible = not diagnostic.visible
