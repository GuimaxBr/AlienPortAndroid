"""Add missing converted resources to the existing private Godot preview.
Run locally with explicit --personal-use. Never replace an existing resource.
"""
import argparse
import json
import os
from pathlib import Path
from godot_actor_export import stage_actors
from godot_map_events import stage_events,stage_mission,stage_environment,stage_fog
from godot_lightmaps import stage_lightmaps
from godot_audio_export import stage_audio
from godot_rifle_export import stage_rifle,stage_hand_rifle
from godot_skeletal_export import stage_skeletal
from godot_enemy_export import stage_enemies
from godot_ambient_audio import stage_ambient
from godot_world_materials import stage_world_materials
from godot_color_correction import stage_color_correction
from godot_particles import stage_particles
from godot_particle_textures import stage_particle_textures
from godot_brush_collision import stage_collision
from godot_brush_visuals import stage_brush_visuals
from godot_missing_models import stage_missing_models,stage_pickups
from godot_computer_layout import stage_computers
from godot_equipment_export import stage_equipment,stage_dual_pdw
from godot_equipment_audio import stage_equipment_audio
from godot_map_lights import stage_map_lights
from godot_light_styles import stage_light_styles
from godot_scenery import stage_scenery
from godot_overlays import stage_overlays
from godot_infodecal import stage_infodecal
from godot_prop_materials import stage_prop_materials
from godot_terrain_materials import stage_terrain
from godot_prop_normals import stage_prop_normals
from godot_detail_props import stage_detail_props
from godot_detail_lighting import stage_detail_lighting
from godot_static_lighting import stage_static_lighting
from godot_directional_lighting import stage_directional_lighting
from godot_reflections import stage_reflections

def stage(apk, destination):
    return {"actors":stage_actors(apk,destination),"events":stage_events(apk,destination),"lightmaps":stage_lightmaps(apk,destination),"audio":stage_audio(apk,destination),"mission":stage_mission(apk,destination),"rifle":stage_rifle(destination),"skeletal":stage_skeletal(apk,destination),"hand_rifle":stage_hand_rifle(destination),"enemies":stage_enemies(destination),"environment":stage_environment(apk,destination),"ambient_audio":stage_ambient(apk,destination),"world_materials":stage_world_materials(apk,destination),"fog":stage_fog(apk,destination),"color":stage_color_correction(apk,destination),"particles":stage_particles(apk,destination),"particle_textures":stage_particle_textures(destination),"brush_collision":stage_collision(apk,destination),"brush_visuals":stage_brush_visuals(apk,destination),"extra_models":stage_missing_models(apk,destination),"original_pickups":stage_pickups(apk,destination),"computers":stage_computers(apk,destination),"equipment":stage_equipment(destination),"pdw_dual":stage_dual_pdw(destination),"equipment_audio":stage_equipment_audio(destination),"map_lights":stage_map_lights(apk,destination),"light_styles":stage_light_styles(apk,destination),"scenery":stage_scenery(apk,destination),"overlays":stage_overlays(apk,destination),"infodecal":stage_infodecal(apk,destination),"prop_materials":stage_prop_materials(apk,destination),"terrain":stage_terrain(apk,destination),"prop_normals":stage_prop_normals(apk,destination),"detail_props":stage_detail_props(apk,destination),"detail_lighting":stage_detail_lighting(apk,destination),"static_lighting":stage_static_lighting(apk,destination),"directional_lighting":stage_directional_lighting(apk,destination),"reflections":stage_reflections(apk,destination)}

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--personal-use",action="store_true",required=True)
    parser.parse_args()
    if os.environ.get("CI") or os.environ.get("GITHUB_ACTIONS"):
        parser.error("private assets not allowed in public CI")
    private=Path(__file__).resolve().parents[1]/".private-assets"
    print(json.dumps(stage(private/"AlienPort-personal.apk",private/"godot-preview"),indent=2))

if __name__=="__main__":main()
