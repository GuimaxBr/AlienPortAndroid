extends Node3D
# Authored timing/quantity, bounded for solo play; infinite waves have a finite quota.
const MAX_ACTIVE := 8
const MAX_TOTAL := 48
const MAX_QUEUE := 64
var positions := {}
var profiles := {}
var pending: Array[Dictionary] = []
var spawned := 0
var skipped := 0
var clock := 0.0
var cooldown := 0.0
var received := 0
var attempts := 0
var peak_active := 0
var retired := 0
var repeated := 0
var served := {}

func configure(layout: Dictionary) -> void:
    positions.clear()
    profiles.clear()
    for entry in layout.get("spawners",[]):
        var p: Array = entry.get("position",[])
        if p.size() != 3:
            continue
        var point := Vector3(float(p[0]),float(p[1]),float(p[2]))
        if not point.is_finite():
            continue
        var id := int(entry.id)
        positions[id] = point
        var keys: Dictionary = entry.get("spawn_keys",{})
        profiles[id] = {
            "count":clampi(int(keys.get("NumAliens",1)),1,4),
            "interval":clampf(float(keys.get("SpawnInterval",4)),1.0,8.0),
            "live":clampi(int(keys.get("MaxLiveAliens",1)),1,3),
            "speed":clampf(float(keys.get("SpeedScale",1)),.5,1.5),
            "class":String(entry.get("alien_class",""))
        }
    reset()

func reset() -> void:
    pending.clear()
    served.clear()
    spawned = 0
    skipped = 0
    clock = 0.0
    cooldown = 0.0
    received = 0
    attempts = 0
    peak_active = 0
    retired = 0
    repeated = 0

func enqueue(request: Variant) -> void:
    received += 1
    var id := int(request.id) if request is Dictionary else int(request)
    var wave := bool(request.get("wave",false)) if request is Dictionary else false
    if not positions.has(id) or spawned>=MAX_TOTAL or pending.size()>=MAX_QUEUE:
        skipped += 1
        return
    var profile: Dictionary = profiles[id]
    for item in pending:
        if int(item.id) == id:
            if wave:
                item.left = maxi(int(item.left),int(profile.count))
            return
    pending.append({"id":id,"until":clock+120.0,"retry":clock,"left":int(profile.count) if wave else 1})

func step(delta: float,events: Node3D,combat: Node3D) -> void:
    clock += delta
    var removed: int = combat.retire_distant(delta)
    if removed>0:
        retired += removed
        print("ALIENPORT_ENEMY_RETIRED count=",removed," total=",retired)
    peak_active = maxi(peak_active,combat.enemies.size())
    for request in events.spawn_requests:
        enqueue(request)
    events.spawn_requests.clear()
    for i in range(pending.size()-1,-1,-1):
        if float(pending[i].until)<clock:
            pending.remove_at(i)
            skipped += 1
    cooldown = maxf(0,cooldown-delta)
    if cooldown>0 or combat.enemies.size()>=MAX_ACTIVE or spawned>=MAX_TOTAL:
        return
    var best := INF
    var chosen := -1
    for i in range(pending.size()):
        var entry: Dictionary = pending[i]
        if float(entry.retry)>clock:
            continue
        var id := int(entry.id)
        var profile: Dictionary = profiles[id]
        var live := 0
        for enemy in combat.enemies:
            if int(enemy.get_meta("spawner_id",-1))==id:
                live += 1
        if live>=int(profile.live):
            continue
        var point: Vector3 = positions[id]
        var distance: float = point.distance_to(combat.player.global_position)
        if distance<2.0 or distance>28.0:
            continue
        # Favor unserved points; remaining waves cannot monopolize nearby slots.
        var cost := distance+float(served.get(id,0))*12.0
        if cost<best:
            best=cost
            chosen=i
    if chosen<0:
        return
    var id := int(pending[chosen].id)
    var profile: Dictionary = profiles[id]
    attempts += 1
    if combat.spawn_at(positions[id],id,float(profile.speed),String(profile["class"])):
        spawned += 1
        peak_active = maxi(peak_active,combat.enemies.size())
        if int(served.get(id,0))>0:
            repeated+=1
        served[id]=int(served.get(id,0))+1
        pending[chosen].left=int(pending[chosen].left)-1
        if int(pending[chosen].left)<=0:
            pending.remove_at(chosen)
        else:
            pending[chosen].retry=clock+float(profile.interval)
        cooldown=.7
        print("ALIENPORT_AUTHORED_SPAWN id=",id," total=",spawned," active=",combat.enemies.size()," wave_count=",served[id])
    else:
        pending[chosen].retry=clock+3.0
        cooldown=.25

func self_test() -> bool:
    configure({"spawners":[{"id":2,"position":[1,2,3],"spawn_keys":{"NumAliens":"15","SpawnInterval":"4","MaxLiveAliens":"3"}},{"id":3,"position":[3,2,1]}]})
    enqueue(99)
    enqueue(2)
    enqueue(2)
    if pending.size()!=1 or skipped!=1 or int(pending[0].left)!=1:
        return false
    enqueue({"id":2,"wave":true})
    enqueue(3)
    if pending.size()!=2 or int(pending[0].left)!=4 or int(pending[1].left)!=1 or float(profiles[2].interval)!=4.0:
        return false
    reset()
    if not pending.is_empty() or spawned!=0 or repeated!=0:
        return false
    print("ALIENPORT_SPAWN_QUEUE_PASS wave_cap=4 single=1")
    return true
