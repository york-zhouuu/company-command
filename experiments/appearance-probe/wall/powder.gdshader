shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
instance uniform float age = 0.;
instance uniform float phase = 0.;
void vertex(){
    MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0],INV_VIEW_MATRIX[1],INV_VIEW_MATRIX[2],MODEL_MATRIX[3]);
    VERTEX.xy *= 0.28 + 1.06*sqrt(age) + .18*sin(phase);
}
float hash(vec2 q){
    vec3 p = fract(q.xyx * .1031);
    p += dot(p, p.yzx + 33.33);
    return fract((p.x + p.y)*p.z);
}
float noise(vec2 p){
    vec2 i=floor(p), f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1.,0.)),f.x),mix(hash(i+vec2(0.,1.)),hash(i+vec2(1.)),f.x),f.y);
}
void fragment(){
    vec2 p=(UV-.5)*2.;
    vec2 q=p*2.8+vec2(phase,age*1.2);
    float n=noise(q)*.55+noise(q*2.4)*.25+noise(q*5.1)*.13+noise(q*11.)*.07;
    float d=length(p)+.44*(n-.48);
    float fall=(1.-smoothstep(.20,.91,d))*(1.-smoothstep(.28,1.,age));
    ALBEDO=mix(vec3(.078,.057,.044),vec3(.46,.36,.265),clamp(n+.26*p.x-.15*p.y,0.,1.));
    ALPHA=fall*(.18+.40*n);
}
