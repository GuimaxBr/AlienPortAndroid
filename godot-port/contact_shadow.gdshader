shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, blend_mix;
uniform float opacity = 0.42;
void fragment() {
    float r = length(UV * 2.0 - 1.0);
    ALBEDO = vec3(0.0);
    ALPHA = opacity * (1.0 - smoothstep(0.12, 1.0, r));
}