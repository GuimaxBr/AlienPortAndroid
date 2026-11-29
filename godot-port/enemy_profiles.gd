extends RefCounted
# Provisional class hints from this map's named spawners; not a verified full Source enum.
# Stats/capsules are scaled solo approximations, not original game balance.
const CLASS_HINTS := {"2":"parasite","3":"shieldbug","asw_drone":"drone","asw_parasite":"parasite","asw_shieldbug":"shieldbug","asw_boomer":"boomer","asw_harvester":"harvester","asw_mortarbug":"mortar","asw_buzzer":"buzzer"}
const PROFILES := {
    "drone":{"hp":60,"radius":.35,"height":.9,"speed":2.0,"damage":8,"interval":.85,"reach":1.0},
    "parasite":{"hp":20,"radius":.2,"height":.4,"speed":3.0,"damage":12,"interval":1.1,"reach":.85},
    "boomer":{"hp":140,"radius":.55,"height":1.4,"speed":1.4,"damage":16,"interval":1.4,"reach":1.3},
    "shieldbug":{"hp":180,"radius":.65,"height":1.3,"speed":1.2,"damage":18,"interval":1.6,"reach":1.4},
    "harvester":{"hp":120,"radius":.45,"height":1.1,"speed":1.5,"damage":6,"interval":1.2,"reach":1.2},
    "mortar":{"hp":100,"radius":.45,"height":1.1,"speed":1.5,"damage":10,"interval":1.3,"reach":1.2},
    "buzzer":{"hp":40,"radius":.25,"height":.5,"speed":2.5,"damage":6,"interval":.9,"reach":.9}
}

static func hint(source_class: String) -> String:
    return String(CLASS_HINTS.get(source_class.to_lower(),"drone"))

static func available_species(source_class: String) -> String:
    var name := hint(source_class)
    if name != "drone" and not ResourceLoader.exists("res://"+name+"_skeletal.glb","PackedScene"):
        return "drone"
    return name

static func profile(name: String) -> Dictionary:
    return PROFILES.get(name,PROFILES["drone"])

# Shieldbug armor is an independent gameplay approximation, using facing +X.
static func hit_damage(species: String, incoming: Vector3, facing: Vector3, base: int) -> int:
    var flat := Vector3(incoming.x,0,incoming.z).normalized()
    var forward := Vector3(facing.x,0,facing.z).normalized()
    if species == "shieldbug" and flat.dot(forward) < -.55:
        return maxi(1,roundi(base*.2))
    return base

static func windup(species: String) -> float:
    return float({"parasite":.22,"boomer":.65,"shieldbug":.45,"mortar":.4}.get(species,0.0))

static func self_test() -> bool:
    if hint("2")!="parasite" or hint("9")!="drone" or hint("asw_boomer")!="boomer" or hint("unknown")!="drone":
        return false
    for name in PROFILES:
        var p: Dictionary = PROFILES[name]
        if p.hp<=0 or p.height<p.radius*2 or p.speed<=0 or p.interval<=0:
            return false
    if profile("parasite").speed<=profile("boomer").speed:
        return false
    if profile("boomer").hp<=profile("drone").hp:
        return false
    if hit_damage("shieldbug",Vector3.LEFT,Vector3.RIGHT,20)!=4 or hit_damage("shieldbug",Vector3.RIGHT,Vector3.RIGHT,20)!=20:
        return false
    if hit_damage("drone",Vector3.LEFT,Vector3.RIGHT,20)!=20 or windup("drone")!=0.0 or windup("boomer")<=windup("parasite"):
        return false
    print("ALIENPORT_ENEMY_PROFILE_PASS armor=true windup=true")
    return true
