shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, blend_add;
uniform sampler2D sprite_texture : source_color, filter_linear, repeat_disable;
uniform bool original_texture = false;
uniform float frames = 1.0;
uniform int kind = 0;
varying vec4 tint;
varying float progress;
void vertex() {
    tint = COLOR;
    progress = INSTANCE_CUSTOM.x;
}
void fragment() {
    vec2 q = UV * 2.0 - 1.0;
    float mask;
    if (kind == 0) {
        mask = pow(max(0.0, 1.0 - abs(q.x)), 2.0) * smoothstep(0.0, 0.2, UV.y) * (1.0 - smoothstep(0.8, 1.0, UV.y));
    } else if (kind == 1) {
        mask = (1.0 - smoothstep(0.04, 0.14, abs(length(q) - 0.82))) * 0.85;
    } else {
        mask = max(0.0, 1.0 - length(q * vec2(1.0, 1.7))) * (0.65 + 0.35 * cos(q.x * 25.0));
    }
    vec4 sample_color = vec4(1.0, 1.0, 1.0, mask);
    if (original_texture) {
        float frame = min(frames - 1.0, floor(clamp(progress, 0.0, 0.9999) * frames));
        sample_color = texture(sprite_texture, vec2(UV.x, (UV.y + frame) / frames));
    }
    ALBEDO = sample_color.rgb * tint.rgb;
    ALPHA = sample_color.a * tint.a;
}
