shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
uniform sampler2D beam_tex : source_color, filter_linear, repeat_disable;
uniform vec4 beam_color : source_color = vec4(1.0);
uniform float strength = 0.23;
void fragment(){
    vec4 tex = texture(beam_tex, UV);
    float across = max(0.0, 1.0 - abs(UV.x*2.0-1.0));
    float fade = smoothstep(0.0, 0.18, UV.y);
    ALBEDO = beam_color.rgb * tex.rgb;
    ALPHA = strength * beam_color.a * tex.a * across * fade;
}
