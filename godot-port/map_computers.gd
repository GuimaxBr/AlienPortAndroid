extends Node3D
# Computer services from BSP, original mail text, and remote turret controls.
# Hack timing and camera/bind pose are approximations; no Source VGUI port.
const USE_MARGIN:=1.1
const HACK_TIME:=2.0
const RATE:=.1
var computers: Dictionary={}
var turrets: Dictionary={}
var events: Node3D
var view: Camera3D
var turret_view: Camera3D
var controlled: Node3D
var active_id:=-1
var hack_id:=-1
var hack_left:=0.0
var mode:=""
var yaw:=0.0
var pitch:=0.0
var requested_yaw:=0.0
var requested_pitch:=0.0
var limits:=Vector2(60,60)
var base:=Basis.IDENTITY
var camera_socket:=Vector3.ZERO
var fire_left:=0.0
var mail_index:=0
var mail_panel: PanelContainer
var mail_header: Label
var mail_body: RichTextLabel
var mail_next: Button

func _ready() -> void:
    turret_view=Camera3D.new()
    turret_view.fov=70
    turret_view.near=.05
    add_child(turret_view)
    var canvas:=CanvasLayer.new()
    canvas.layer=12
    add_child(canvas)
    var control:=Control.new()
    canvas.add_child(control)
    control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    control.mouse_filter=Control.MOUSE_FILTER_IGNORE
    mail_panel=PanelContainer.new()
    control.add_child(mail_panel)
    mail_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    mail_panel.offset_left=70
    mail_panel.offset_top=55
    mail_panel.offset_right=-70
    mail_panel.offset_bottom=-55
    var style:=StyleBoxFlat.new()
    style.bg_color=Color(.025,.065,.07,.98)
    style.border_color=Color(.3,.8,.7)
    style.set_border_width_all(2)
    style.set_corner_radius_all(6)
    style.content_margin_left=24
    style.content_margin_right=24
    style.content_margin_top=20
    style.content_margin_bottom=20
    mail_panel.add_theme_stylebox_override("panel",style)
    var col:=VBoxContainer.new()
    col.add_theme_constant_override("separation",12)
    mail_panel.add_child(col)
    mail_header=Label.new()
    mail_header.add_theme_font_size_override("font_size",22)
    mail_header.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    col.add_child(mail_header)
    mail_body=RichTextLabel.new()
    mail_body.bbcode_enabled=false
    mail_body.selection_enabled=true
    mail_body.size_flags_vertical=Control.SIZE_EXPAND_FILL
    col.add_child(mail_body)
    var buttons:=HBoxContainer.new()
    col.add_child(buttons)
    mail_next=Button.new()
    mail_next.text="Proxima mensagem"
    mail_next.pressed.connect(_next_mail)
    buttons.add_child(mail_next)
    var close:=Button.new()
    close.text="Fechar (Esc)"
    close.pressed.connect(func(): leave())
    buttons.add_child(close)
    mail_panel.hide()

func configure(digest: String,models: Node3D,io: Node3D,camera: Camera3D) -> bool:
    events=io
    view=camera
    if not FileAccess.file_exists("res://computer_layout.json"):
        return true
    var data: Variant=JSON.parse_string(FileAccess.get_file_as_string("res://computer_layout.json"))
    if not data is Dictionary or data.get("map_sha256")!=digest:
        return false
    return _load(data,models.entries)

func _vec(a: Array) -> Vector3:
    return Vector3(float(a[0]),float(a[1]),float(a[2])) if a.size()==3 else Vector3.ZERO

func _load(data: Dictionary,model_entries: Dictionary) -> bool:
    computers.clear()
    turrets.clear()
    for row in data.get("turrets",[]):
        var id:=int(row.get("id",-1))
        if not model_entries.has(id):
            continue
        var name:=String(row.get("name","")).to_lower()
        var keys: Dictionary=row.get("keys",{})
        var socket: Array=row.get("sockets",{}).get("camera",[])
        if name.is_empty() or socket.size()!=3:
            continue
        var v:=String(keys.get("viewlimits","60 60 0")).split(" ",false)
        var limit:=Vector2(clampf(float(v[0]),1,89),clampf(float(v[1]),1,180)) if v.size()==3 else Vector2(60,60)
        turrets[name]={"node":model_entries[id].node,"limit":limit,"socket":_vec(socket)}
    for row in data.get("computers",[]):
        var id:=int(row.get("id",-1))
        var low:=_vec(row.get("min",[]))
        var high:=_vec(row.get("max",[]))
        if id<0 or computers.has(id) or AABB(low,high-low).get_volume()<=0:
            return false
        var keys: Dictionary=row.get("keys",{})
        var locked:=int(keys.get("locked",0))!=0
        computers[id]={"bounds":AABB(low,high-low),"keys":keys,"locked":locked,"initial":locked,"mail":row.get("mail",{})}
    print("ALIENPORT_COMPUTERS count=",computers.size()," turrets=",turrets.size())
    return true

func _near(point: Vector3) -> int:
    var best:=INF
    var id:=-1
    for i in computers:
        if events!=null and events.disabled.has(i):
            continue
        var bounds: AABB=computers[i].bounds
        if bounds.grow(USE_MARGIN).has_point(point):
            var d:=point.distance_squared_to(bounds.get_center())
            if d<best:
                best=d
                id=i
    return id

func busy() -> bool:
    return not mode.is_empty() or hack_id>=0

func turret_active() -> bool:
    return mode=="turret"

func hint(point: Vector3) -> String:
    if mode=="turret":
        return "TORRETA | Mouse: mirar e disparar | E/Esc: sair"
    if mode=="mail":
        return "PDA | E/Esc: sair"
    if hack_id>=0:
        return "HACKEANDO COMPUTADOR %.1fs | E: cancelar"%hack_left
    var id:=_near(point)
    if id<0:
        return ""
    if computers[id].locked:
        return "E: HACKEAR COMPUTADOR"
    return "E: ACESSAR COMPUTADOR"

func interact(point: Vector3) -> bool:
    if busy():
        leave()
        return true
    var id:=_near(point)
    if id<0:
        return false
    if computers[id].locked:
        hack_id=id
        hack_left=HACK_TIME
        return true
    return _open(id)

func _open(id: int) -> bool:
    var row: Dictionary=computers[id]
    var name:=String(row.keys.get("turret1name","")).to_lower()
    if not name.is_empty() and turrets.has(name):
        var turret: Dictionary=turrets[name]
        controlled=turret.node
        base=controlled.global_basis.orthonormalized()
        limits=turret.limit
        camera_socket=turret.socket
        yaw=0
        pitch=0
        requested_yaw=0
        requested_pitch=0
        fire_left=0
        active_id=id
        mode="turret"
        _pose(0)
        turret_view.make_current()
        if DisplayServer.get_name()!="headless":
            Input.mouse_mode=Input.MOUSE_MODE_CAPTURED
        return true
    if not row.mail.get("messages",[]).is_empty():
        active_id=id
        mode="mail"
        mail_index=0
        _show_mail()
        mail_panel.show()
        return true
    return false

func _show_mail() -> void:
    var data: Dictionary=computers[active_id].mail
    var messages: Array=data.messages
    var msg: Dictionary=messages[mail_index]
    mail_header.text="%s  |  %d/%d\n%s\n%s  -  %s"%[data.get("account","PDA"),mail_index+1,messages.size(),msg.get("subject",""),msg.get("from",""),msg.get("date","")]
    mail_body.text=String(msg.get("body",""))
    mail_next.visible=messages.size()>1

func _next_mail() -> void:
    if mode=="mail":
        mail_index=(mail_index+1)%computers[active_id].mail.messages.size()
        _show_mail()

func mouse_motion(relative: Vector2) -> void:
    if mode!="turret":
        return
    requested_yaw=clampf(requested_yaw-relative.x*.18,-limits.y,limits.y)
    requested_pitch=clampf(requested_pitch-relative.y*.18,-limits.x,limits.x)

func _direction(y: float,p: float) -> Vector3:
    var direction:=base.x.rotated(Vector3.UP,deg_to_rad(y)).normalized()
    var right:=direction.cross(Vector3.UP).normalized()
    return direction.rotated(right,deg_to_rad(p)).normalized()

func _pose(delta: float) -> Vector3:
    yaw=move_toward(yaw,requested_yaw,50*delta)
    pitch=move_toward(pitch,requested_pitch,40*delta)
    var direction:=_direction(yaw,pitch)
    var pos:=controlled.global_position+base*camera_socket
    turret_view.global_position=pos
    turret_view.look_at(pos+direction,Vector3.UP)
    return direction

func step(delta: float,player: CharacterBody3D,combat: Node3D) -> void:
    if not busy():
        return
    if combat.health<=0:
        leave()
        return
    if hack_id>=0:
        if _near(player.global_position)!=hack_id:
            leave()
            return
        hack_left=maxf(0,hack_left-delta)
        if hack_left==0:
            var id:=hack_id
            hack_id=-1
            computers[id].locked=false
            if events!=null:
                events.emit_output(id,"OnComputerHackCompleted")
            _open(id)
    if mode=="turret":
        var direction:=_pose(delta)
        fire_left=maxf(0,fire_left-delta)
        if fire_left<=0 and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
            # Original muzzle origin offset in Source units, oriented by aim.
            var right:=direction.cross(Vector3.UP).normalized()
            var up:=right.cross(direction).normalized()
            var muzzle:=controlled.global_position+direction*(41.92*.0254)+up*(8*.0254)
            if combat.remote_shoot(muzzle,direction):
                fire_left=RATE

func leave() -> void:
    if mode=="turret":
        if is_instance_valid(view):
            view.make_current()
        if DisplayServer.get_name()!="headless":
            Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
    mail_panel.hide()
    controlled=null
    mode=""
    active_id=-1
    hack_id=-1
    hack_left=0

func reset() -> void:
    leave()
    for row in computers.values():
        row.locked=row.initial

func self_test() -> bool:
    var dummy:=Node3D.new()
    add_child(dummy)
    var sample={"computers":[{"id":879,"min":[0,0,0],"max":[1,2,1],"keys":{"locked":"1","turret1name":"turret1"}}],"turrets":[{"id":177,"name":"turret1","keys":{"viewlimits":"40 60 0"},"sockets":{"camera":[0,1,0]}}]}
    var ok: bool=_load(sample,{177:{"node":dummy}}) and computers[879].locked and _near(Vector3(.5,1,.5))==879 and _near(Vector3(99,0,0))==-1
    ok=ok and interact(Vector3(.5,1,.5)) and hack_id==879 and busy()
    leave()
    ok=ok and computers[879].locked and not busy()
    view=get_viewport().get_camera_3d()
    var actor:=CharacterBody3D.new()
    add_child(actor)
    actor.position=Vector3(.5,1,.5)
    var combat:=preload("res://combat.gd").new()
    add_child(combat)
    ok=ok and interact(actor.position)
    step(2.0,actor,combat)
    ok=ok and turret_active() and not computers[879].locked and turret_view.is_current()
    mouse_motion(Vector2(-10000,-10000))
    ok=ok and requested_yaw==60 and requested_pitch==40 and absf(_direction(60,40).length()-1)<.001
    _pose(2.0)
    ok=ok and yaw==60 and pitch==40
    leave()
    ok=ok and not busy() and (view==null or view.is_current())
    computers[106]={"bounds":AABB(Vector3(3,0,0),Vector3(1,2,1)),"keys":{},"locked":false,"initial":false,"mail":{"account":"Fixture","messages":[{"subject":"First","body":"A"},{"subject":"Second","body":"B"}]}}
    ok=ok and interact(Vector3(3.5,1,.5)) and mode=="mail" and mail_panel.visible and mail_body.text=="A"
    _next_mail()
    ok=ok and mail_body.text=="B"
    reset()
    ok=ok and not mail_panel.visible
    actor.queue_free()
    combat.queue_free()
    ok=ok and computers[879].locked
    computers.clear()
    turrets.clear()
    dummy.queue_free()
    print("ALIENPORT_COMPUTER_FIXTURE ","PASS" if ok else "FAIL")
    return ok
