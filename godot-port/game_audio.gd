extends Node3D
# Bounded reusable spatial voices; no original assets required for smoke fixture.
const LIMIT := 12
const COUNTS := {"marine":4,"drone":2,"shot":1,"reload":1,"attack":2,"death":1}
var clips := {}
var indexes := {}
var voices: Array[AudioStreamPlayer3D] = []
var priorities: Array[int] = []
var played := {}
var requests := {}
var muted := false
var loaded := 0
var fixture_ok := false
var pdw_voice: AudioStreamPlayer3D
var pdw_left:=0.0

func configure() -> void:
    for kind in COUNTS:
        clips[kind] = []
        for i in range(COUNTS[kind]):
            var path := "res://preview_audio/%s%d.wav" % [kind,i]
            if ResourceLoader.exists(path,"AudioStream"):
                var stream := load(path) as AudioStream
                if stream != null:
                    clips[kind].append(stream)
                    loaded += 1
    for i in range(LIMIT):
        var voice := AudioStreamPlayer3D.new()
        voice.max_distance = 20.0
        voice.unit_size = 4.0
        voice.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
        add_child(voice)
        voices.append(voice)
        priorities.append(0)
    if ResourceLoader.exists("res://preview_audio/pdw_shot0.wav","AudioStream"):
        var sample:=load("res://preview_audio/pdw_shot0.wav") as AudioStream
        if sample!=null:
            pdw_voice=AudioStreamPlayer3D.new()
            pdw_voice.stream=sample
            pdw_voice.max_distance=20
            pdw_voice.unit_size=4
            pdw_voice.volume_db=-6
            add_child(pdw_voice)
    print("ALIENPORT_AUDIO loaded=",loaded," voices=",voices.size()," pdw_original=",is_instance_valid(pdw_voice))

func trigger(kind: String, point: Vector3) -> bool:
    requests[kind] = int(requests.get(kind,0))+1
    if muted or not clips.has(kind) or clips[kind].is_empty():
        return false
    var priority := 1 if kind == "marine" or kind == "drone" else 2
    var slot := -1
    for i in range(voices.size()):
        if not voices[i].playing:
            slot = i
            break
    if slot < 0:
        for i in range(voices.size()):
            if priorities[i] < priority:
                slot = i
                break
    if slot < 0:
        return false
    var voice := voices[slot]
    voice.stop()
    var index := int(indexes.get(kind,0))
    voice.stream = clips[kind][index % clips[kind].size()]
    indexes[kind] = index+1
    voice.global_position = point
    voice.volume_db = -12.0 if priority == 1 else -6.0
    priorities[slot] = priority
    voice.play()
    if not voice.playing:
        return false
    played[kind] = int(played.get(kind,0))+1
    return true

func pdw_fire(point: Vector3) -> bool:
    if muted:
        return false
    if not is_instance_valid(pdw_voice):
        if pdw_left>0:
            return false
        pdw_left=.12
        return trigger("shot",point)
    pdw_left=.12
    pdw_voice.global_position=point
    if pdw_voice.playing:
        return true
    pdw_voice.play()
    if pdw_voice.playing:
        played["pdw_shot"]=int(played.get("pdw_shot",0))+1
    return pdw_voice.playing

func pdw_step(delta: float) -> void:
    pdw_left=maxf(0,pdw_left-delta)
    if pdw_left<=0 and is_instance_valid(pdw_voice) and pdw_voice.playing:
        pdw_voice.stop()

func stop_all() -> void:
    pdw_left=0
    if is_instance_valid(pdw_voice):
        pdw_voice.stop()
    for voice in voices:
        voice.stop()
    indexes.clear()
    ambient_initialized=false
    for row in ambient.values():
        row.voice.stop()
        row.next=0

func shutdown() -> void:
    stop_all()
    for voice in voices:
        voice.stream = null
    clips.clear()
    if is_instance_valid(pdw_voice):
        pdw_voice.stream=null
    for row in ambient.values():
        row.voice.stream=null
    ambient.clear()

func toggle() -> void:
    muted = not muted
    if muted:
        stop_all()

func self_test() -> bool:
    # Synthetic silence tests resource binding, spatial position, voice pool and stop.
    var sample := AudioStreamWAV.new()
    sample.format = AudioStreamWAV.FORMAT_16_BITS
    sample.mix_rate = 8000
    var data := PackedByteArray()
    data.resize(16000)
    sample.data = data
    clips["fixture"] = [sample]
    var point := Vector3(2,3,4)
    var ok := trigger("fixture",point)
    ok = ok and voices[0].stream == sample and voices[0].global_position.is_equal_approx(point)
    stop_all()
    ok = ok and not voices[0].playing
    clips.erase("fixture")
    requests.erase("fixture")
    played.erase("fixture")
    ok = ok and ambient_fixture(sample)
    fixture_ok = ok
    print("ALIENPORT_AUDIO_FIXTURE ", "PASS" if ok else "FAIL")
    return ok

func footstep(kind: String, actor: CharacterBody3D, before: Vector3) -> void:
    if not actor.is_on_floor():
        return
    var moved := Vector2(actor.global_position.x-before.x,actor.global_position.z-before.z).length()
    if moved > 0.5:
        return
    var accumulated := float(actor.get_meta("step_distance",0.0))+moved
    var interval := 1.22 if kind == "marine" else 0.9
    if accumulated >= interval:
        trigger(kind,actor.global_position)
        accumulated -= interval
    actor.set_meta("step_distance",accumulated)


# Original map emitters use dedicated bounded voices, separate from combat sounds.
var ambient := {}
var ambient_initialized := false

func configure_ambient(data: Dictionary) -> void:
    for row in data.get("emitters",[]):
        if ambient.size()>=8:
            break
        var id:=int(row.id)
        if ambient.has(id):
            continue
        var p: Array=row.get("position",[])
        if p.size()!=3:
            continue
        var point:=Vector3(float(p[0]),float(p[1]),float(p[2]))
        if not point.is_finite():
            continue
        var streams: Array[AudioStream]=[]
        for filename in row.get("files",[]):
            var name:=String(filename)
            if not name.begins_with("ambient_") or not name.ends_with(".wav") or name.contains("/") or name.contains("\\"):
                continue
            var path:="res://ambient_audio/"+name
            if ResourceLoader.exists(path,"AudioStream"):
                var stream:=load(path) as AudioStream
                if stream!=null:
                    streams.append(stream)
        if streams.is_empty():
            continue
        var keys: Dictionary=row.get("keys",{})
        var flags:=int(keys.get("spawnflags",16))
        var voice:=AudioStreamPlayer3D.new()
        voice.max_distance=clampf(float(keys.get("radius",700.0))*.0254,2.0,60.0)
        voice.unit_size=maxf(1.0,voice.max_distance*.25)
        if flags&1:
            voice.attenuation_model=AudioStreamPlayer3D.ATTENUATION_DISABLED
            voice.max_distance=0.0
        voice.volume_db=linear_to_db(clampf(float(keys.get("health",10.0))*.1,.001,1.0))
        voice.pitch_scale=clampf(float(keys.get("pitch",100.0))*.01,.5,2.0)
        add_child(voice)
        voice.global_position=point
        ambient[id]={"voice":voice,"streams":streams,"next":0,"initial":(flags&16)==0}
    print("ALIENPORT_AMBIENT_AUDIO loaded=",ambient.size())

func ambient_command(id: int,input: String) -> bool:
    if not ambient.has(id):
        return false
    var row: Dictionary=ambient[id]
    var voice: AudioStreamPlayer3D=row.voice
    if input in ["stopsound","kill"] or (input=="togglesound" and voice.playing):
        voice.stop()
        return true
    if muted or input not in ["playsound","togglesound"]:
        return false
    var index:=int(row.next)
    voice.stream=row.streams[index % row.streams.size()]
    row.next=index+1
    voice.play()
    return voice.playing

func ambient_step(io: Node3D) -> void:
    if not ambient_initialized and not muted:
        ambient_initialized=true
        for id in ambient:
            if ambient[id].initial:
                ambient_command(id,"playsound")
    for request in io.ambient_requests:
        ambient_command(int(request.id),String(request.input))
    io.ambient_requests.clear()

func ambient_fixture(sample: AudioStream) -> bool:
    var voice:=AudioStreamPlayer3D.new()
    add_child(voice)
    voice.global_position=Vector3(2,3,4)
    ambient[-999]={"voice":voice,"streams":[sample],"next":0,"initial":false}
    var ok:=ambient_command(-999,"playsound")
    ok=ok and voice.playing and voice.stream==sample
    ok=ok and ambient_command(-999,"stopsound") and not voice.playing
    ok=ok and ambient_command(-999,"togglesound") and voice.playing
    ok=ok and ambient_command(-999,"togglesound") and not voice.playing
    voice.stream=null
    voice.queue_free()
    ambient.erase(-999)
    print("ALIENPORT_AMBIENT_AUDIO_FIXTURE ", "PASS" if ok else "FAIL")
    return ok
