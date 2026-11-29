shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never, shadows_disabled;
float hash(vec2 p) {
    return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453);
}
float noise2(vec2 p) {
    vec2 i=floor(p), f=fract(p);
    f=f*f*(3.0-2.0*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+vec2(1,1)),f.x),f.y);
}
void fragment() {
    float h=1.0-UV.y;
    float n=noise2(vec2(UV.x*5.0,h*4.0-TIME*2.2));
    float sway=(n-.5)*.28*h;
    float width=mix(.46,.045,h);
    float edge=1.0-smoothstep(width*.55,width,abs(UV.x-.5+sway));
    float shape=edge*smoothstep(0.0,.09,h)*(1.0-smoothstep(.78,1.0,h));
    ALBEDO=mix(vec3(1.0,.10,.015),vec3(1.0,.72,.13),clamp(1.0-h+n*.25,0.0,1.0));
    ALPHA=shape*(.52+n*.35);
}
