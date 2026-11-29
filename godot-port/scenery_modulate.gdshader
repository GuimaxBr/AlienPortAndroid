shader_type spatial;
render_mode unshaded,cull_disabled,blend_mul,depth_draw_never,shadows_disabled;
uniform sampler2D decal_tex : filter_linear_mipmap,repeat_enable;
void fragment(){
    vec4 t=texture(decal_tex,UV);
    ALBEDO=mix(vec3(1.0),clamp(t.rgb*2.0,vec3(0.0),vec3(1.0)),t.a);
    ALPHA=1.0;
}
