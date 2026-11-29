extends CanvasLayer
signal play_requested
signal quit_requested
var overlay: ColorRect
var heading: Label
var play_button: Button
var opened := false

func _ready() -> void:
    layer = 10
    overlay = ColorRect.new()
    overlay.color = Color(0.025,0.045,0.06,0.93)
    overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    add_child(overlay)
    var center := CenterContainer.new()
    overlay.add_child(center)
    center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var column := VBoxContainer.new()
    column.custom_minimum_size = Vector2(360,0)
    column.add_theme_constant_override("separation",16)
    center.add_child(column)
    heading = Label.new()
    heading.text = "ALIENPORT"
    heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    heading.add_theme_font_size_override("font_size",42)
    column.add_child(heading)
    var subtitle := Label.new()
    subtitle.text = "FOREST ENTRANCE  /  SOLO OFFLINE"
    subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    subtitle.modulate = Color(0.55,0.83,0.77)
    column.add_child(subtitle)
    play_button = Button.new()
    play_button.custom_minimum_size.y = 52
    play_button.pressed.connect(func(): play_requested.emit())
    column.add_child(play_button)
    var quit := Button.new()
    quit.text = "Sair"
    quit.custom_minimum_size.y = 44
    quit.pressed.connect(func(): quit_requested.emit())
    column.add_child(quit)
    var controls := Label.new()
    controls.text = "WASD: mover | Mouse: mirar e atirar\nR: recarregar | Esc: pausa | F5: reiniciar"
    controls.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    controls.modulate = Color(0.7,0.75,0.79)
    column.add_child(controls)
    show_menu(false)

func show_menu(resume: bool) -> void:
    heading.text = "PAUSADO" if resume else "ALIENPORT"
    play_button.text = "Continuar" if resume else "Jogar"
    opened = true
    overlay.show()
    play_button.grab_focus()

func close_menu() -> void:
    opened = false
    overlay.hide()
    play_button.release_focus()
