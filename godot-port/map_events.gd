extends Node3D
# Bounded subset of Source map I/O; door requests are not physical motion.
const MAX_PENDING := 2048
const MAX_STEP := 128
const DOORS := ["asw_door", "func_door", "func_door_rotating", "prop_door_rotating"]
var defs := {}
var names := {}
var outgoing := {}
var outputs: Array = []
var volumes: Array = []
var disabled := {}
var once := {}
var touching := {}
var doors := {}
var locks := {}
var pending: Array = []
var remaining: Array = []
var clock := 0.0
var serial := 0
var delivered := 0
var unresolved := 0
var unsupported := 0
var dropped := 0
var entered := 0
var loaded := false
var completed := {}
var panel_used := {}
var powered := {}
var spawn_requests: Array = []
var spawn_started := {}
var prop_open := {}
var prop_removed := {}
var broken_brushes := {}
var panel_skins := {}
var hack_started := {}
var atmosphere_state := {}
var light_state := {}
var scenery_state := {}
var ambient_requests: Array[Dictionary] = []

func configure(data: Dictionary) -> void:
    defs.clear()
    names.clear()
    outgoing.clear()
    doors.clear()
    outputs = data.get("outputs", [])
    volumes = data.get("volumes", [])
    for d in data.get("entities", []):
        var id := int(d.id)
        defs[id] = d
        var key := String(d.name).to_lower()
        if not key.is_empty():
            if not names.has(key):
                names[key] = []
            names[key].append(id)
        if DOORS.has(d.cls):
            doors[id] = "unknown"
    for i in range(outputs.size()):
        var id := int(outputs[i].id)
        if not outgoing.has(id):
            outgoing[id] = []
        outgoing[id].append(i)
    loaded = true
    reset()

func reset() -> void:
    disabled.clear()
    completed.clear()
    panel_used.clear()
    powered.clear()
    spawn_requests.clear()
    spawn_started.clear()
    prop_open.clear()
    prop_removed.clear()
    broken_brushes.clear()
    panel_skins.clear()
    hack_started.clear()
    atmosphere_state.clear()
    light_state.clear()
    scenery_state.clear()
    ambient_requests.clear()
    once.clear()
    touching.clear()
    locks.clear()
    pending.clear()
    remaining.clear()
    clock = 0.0
    serial = 0
    delivered = 0
    unresolved = 0
    unsupported = 0
    dropped = 0
    entered = 0
    for id in defs:
        if defs[id].disabled:
            disabled[id] = true
    for id in doors:
        doors[id] = "unknown"
    for o in outputs:
        remaining.append(int(o.times))
    for id in defs:
        if defs[id].cls == "logic_auto":
            emit_output(id, "OnMapSpawn")

func emit_output(id: int, event: String) -> void:
    if disabled.has(id):
        return
    for i in outgoing.get(id, []):
        var o: Dictionary = outputs[i]
        if remaining[i] == 0 or String(o.event).nocasecmp_to(event) != 0:
            continue
        if pending.size() >= MAX_PENDING:
            dropped += 1
            continue
        pending.append({"due":clock + float(o.delay), "serial":serial, "output":o})
        serial += 1
        if remaining[i] > 0:
            remaining[i] -= 1

func trigger(id: int) -> void:
    if disabled.has(id) or not defs.has(id):
        return
    var cls := String(defs[id].cls)
    if cls == "trigger_once":
        if once.has(id):
            return
        once[id] = true
    elif cls != "logic_relay" and cls != "trigger_multiple":
        return
    emit_output(id, "OnTrigger")

func touch(center: Vector3, half: Vector3) -> void:
    for v in volumes:
        var id := int(v.id)
        var lo := Vector3(float(v.min[0]), float(v.min[1]), float(v.min[2]))
        var hi := Vector3(float(v.max[0]), float(v.max[1]), float(v.max[2]))
        var active := not disabled.has(id) and not once.has(id) and AABB(lo,hi-lo).intersects(AABB(center-half,half*2.0))
        if active and not touching.has(id):
            touching[id] = true
            entered += 1
            emit_output(id, "OnStartTouch")
            trigger(id)
        elif not active and touching.has(id):
            touching.erase(id)
            if not once.has(id):
                emit_output(id, "OnEndTouch")

func door_input(id: int, input: String) -> bool:
    if not doors.has(id):
        return false
    match input:
        "lock":
            locks[id] = true
        "unlock":
            locks.erase(id)
        "open", "close", "toggle":
            if locks.has(id):
                return true
            if input == "toggle":
                if doors[id] == "unknown":
                    return false
                doors[id] = "close" if doors[id] == "open" else "open"
            else:
                doors[id] = input
        _:
            return false
    return true

func objective_complete(name: String) -> bool:
    var ids: Array = names.get(name.to_lower(),[])
    for id in ids:
        if completed.has(id):
            return true
    return false

func complete_objective(id: int) -> void:
    if not completed.has(id):
        completed[id] = true
        emit_output(id,"OnObjectiveComplete")

func panel_available(id: int) -> bool:
    if not defs.has(id) or disabled.has(id) or panel_used.has(id):
        return false
    return defs[id].cls in ["trigger_asw_button_area","trigger_asw_computer_area"]

func begin_hack(id: int) -> void:
    if panel_available(id) and not hack_started.has(id):
        hack_started[id] = true
        emit_output(id,"OnButtonHackStarted")

func activate_panel(id: int, hacked: bool) -> bool:
    if not panel_available(id):
        return false
    var event := "OnButtonHackCompleted" if hacked else "OnButtonActivated"
    if defs[id].cls == "trigger_asw_computer_area":
        event = "OnComputerHackCompleted"
    var has_event := false
    for i in outgoing.get(id,[]):
        if String(outputs[i].event).nocasecmp_to(event) == 0 and remaining[i] != 0:
            has_event = true
            break
    if not has_event:
        return false
    if hacked and defs[id].cls == "trigger_asw_button_area":
        begin_hack(id)
    emit_output(id,event)
    panel_used[id] = true
    return true

func break_brush(id: int) -> void:
    if not broken_brushes.has(id):
        broken_brushes[id]=true
        emit_output(id,"OnBreak")

func dispatch(o: Dictionary) -> void:
    var target := String(o.target).to_lower()
    var ids: Array = [int(o.id)] if target == "!self" else names.get(target, [])
    if ids.is_empty():
        unresolved += 1
    var input := String(o.input).to_lower()
    for i in range(mini(ids.size(),128)):
        var id := int(ids[i])
        var cls := String(defs[id].cls)
        var relay := cls == "logic_relay"
        var trigger_cls := cls == "trigger_once" or cls == "trigger_multiple" or cls in ["trigger_asw_button_area","trigger_asw_computer_area","asw_marker"]
        if (relay or trigger_cls) and input == "enable":
            disabled.erase(id)
        elif (relay or trigger_cls) and input == "disable":
            disabled[id] = true
        elif relay and input == "trigger":
            trigger(id)
        elif relay and input == "toggle":
            if not disabled.erase(id):
                disabled[id] = true
        elif cls in ["trigger_asw_button_area","trigger_asw_computer_area"] and input == "poweron":
            powered[id] = true
        elif cls in ["prop_dynamic","prop_dynamic_override"] and input == "setanimation" and String(o.parameter).to_lower() in ["open","close"]:
            prop_open[id] = String(o.parameter).to_lower() == "open"
            # Prototype visual transition has no authored animation duration.
            emit_output(id,"OnAnimationDone")
        elif cls in ["prop_dynamic","prop_dynamic_override"] and input == "kill":
            prop_removed[id] = true
        elif cls in ["prop_dynamic","prop_dynamic_override"] and input == "skin":
            panel_skins[id] = String(o.parameter)
        elif cls in ["env_spark","asw_env_spark","env_fire","info_particle_system"] and input in ["startspark","stopspark","startfire","extinguish","start","stop","kill"]:
            atmosphere_state[id] = input in ["startspark","startfire","start"]
        elif cls in ["light","light_spot","point_spotlight","env_projectedtexture"] and input in ["turnon","turnoff","lighton","lightoff"]:
            light_state[id]=input in ["turnon","lighton"]
        elif cls == "env_sprite" and input in ["kill","hide","show","turnoff","turnon"]:
            scenery_state[id]=input in ["show","turnon"]
        elif cls == "func_breakable" and input in ["break","kill"]:
            break_brush(id)
        elif cls == "asw_ambient_generic" and input in ["playsound","stopsound","togglesound","kill"]:
            if ambient_requests.size()<64:
                ambient_requests.append({"id":id,"input":input})
            else:
                dropped+=1
        elif cls == "asw_spawner" and input in ["startspawning","spawnonealien"]:
            if not disabled.has(id) and (input == "spawnonealien" or not spawn_started.has(id)):
                if spawn_requests.size() < 128:
                    spawn_requests.append({"id":id,"wave":input == "startspawning"})
                    if input == "startspawning":
                        spawn_started[id] = true
                else:
                    dropped += 1
        elif cls == "asw_objective_triggered" and input == "setcomplete":
            complete_objective(id)
        elif cls == "asw_objective_escape" and input == "marineinescapearea":
            if touching.has(int(o.id)) and objective_complete("poweron1") and objective_complete("airlock1") and objective_complete("escape2"):
                complete_objective(id)
        elif not door_input(id,input):
            unsupported += 1
            continue
        delivered += 1
    dropped += maxi(0,ids.size()-128)

func step(delta: float) -> void:
    clock += clampf(delta,0.0,0.1)
    var count := 0
    while not pending.is_empty() and count < MAX_STEP:
        pending.sort_custom(func(a,b): return a.due < b.due or (a.due == b.due and a.serial < b.serial))
        if float(pending[0].due) > clock + 0.000001:
            break
        var item: Dictionary = pending.pop_front()
        dispatch(item.output)
        count += 1
    if count == MAX_STEP:
        for i in range(pending.size()-1,-1,-1):
            if float(pending[i].due) <= clock + 0.000001:
                pending.remove_at(i)
                dropped += 1

func summary() -> String:
    return "I/O %d | Gat %d | Pend %d | N/S %d | Alvo? %d" % [delivered,entered,pending.size(),unsupported,unresolved]

func self_test() -> bool:
    var fixture := {"entities":[
        {"id":0,"cls":"logic_auto","name":"","disabled":false},
        {"id":1,"cls":"logic_relay","name":"relay","disabled":false},
        {"id":2,"cls":"asw_door","name":"door","disabled":false},
        {"id":3,"cls":"trigger_once","name":"","disabled":false}],
        "volumes":[{"id":3,"min":[0,0,0],"max":[2,2,2]}],
        "outputs":[
        {"id":0,"event":"OnMapSpawn","target":"relay","input":"Trigger","delay":0.1,"times":1},
        {"id":1,"event":"OnTrigger","target":"door","input":"Open","delay":0.0,"times":-1},
        {"id":1,"event":"OnTrigger","target":"door","input":"Lock","delay":0.0,"times":-1},
        {"id":3,"event":"OnTrigger","target":"door","input":"Close","delay":0.0,"times":1}]}
    configure(fixture)
    step(0.05)
    if doors[2] != "unknown":
        return false
    step(0.05)
    if doors[2] != "open" or not locks.has(2) or delivered != 3:
        return false
    touch(Vector3.ONE,Vector3.ONE*0.2)
    step(0.0)
    if entered != 1 or doors[2] != "open" or delivered != 4:
        return false
    touch(Vector3(9,9,9),Vector3.ONE*0.2)
    touch(Vector3.ONE,Vector3.ONE*0.2)
    step(0.0)
    if entered != 1 or delivered != 4:
        return false
    if not door_input(2,"unlock") or locks.has(2):
        return false
    if not door_input(2,"close") or doors[2] != "close":
        return false
    reset()
    if doors[2] != "unknown" or not locks.is_empty() or entered != 0:
        return false
    defs[4]={"cls":"asw_ambient_generic","disabled":false}
    names["sound"]=[4]
    dispatch({"target":"sound","id":1,"input":"PlaySound"})
    dispatch({"target":"sound","id":1,"input":"StopSound"})
    if ambient_requests.size()!=2 or ambient_requests[0].input!="playsound" or ambient_requests[1].input!="stopsound":
        return false
    reset()
    if not ambient_requests.is_empty():
        return false
    print("ALIENPORT_IO_FIXTURE_PASS delayed_relay=true lock=true unlock=true trigger_once=true reset=true ambient=true")
    return true

func original_objective_test(data: Dictionary) -> bool:
    configure(data)
    # Real Forest Entrance outputs, invoked on an isolated test runtime.
    if not activate_panel(8,true):
        return false
    step(0.0)
    if doors.get(5) != "open" or doors.get(6) != "open":
        return false
    if not activate_panel(11,false):
        return false
    step(0.0)
    if not objective_complete("poweron1") or not powered.has(14) or disabled.has(872) or spawn_requests.is_empty():
        return false
    if not activate_panel(14,false):
        return false
    step(0.0)
    if not objective_complete("airlock1") or disabled.has(873) or not prop_open.get(13,false):
        return false
    if not activate_panel(19,false) or not activate_panel(21,true):
        return false
    step(0.0)
    if not objective_complete("escape2") or disabled.has(874) or doors.get(16) != "open" or doors.get(17) != "open" or not prop_open.get(18,false):
        return false
    for v in volumes:
        if int(v.id) != 25:
            continue
        var center := Vector3((v.min[0]+v.max[0])*.5,(v.min[1]+v.max[1])*.5,(v.min[2]+v.max[2])*.5)
        touch(center,Vector3.ONE*.2)
        for i in range(11):
            step(.1)
        if not objective_complete("Escape"):
            return false
        reset()
        if objective_complete("Escape") or not panel_used.is_empty() or not spawn_requests.is_empty():
            return false
        print("ALIENPORT_AUTHORED_OBJECTIVES_PASS")
        return true
    return false
