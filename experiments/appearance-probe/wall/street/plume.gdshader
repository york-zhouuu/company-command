shader_type spatial;
render_mode unshaded,cull_disabled,depth_draw_never;
uniform float clock=0.;
uniform bool flame=false;
instance uniform float phase=0.;
void vertex(){
    MODELVIEW_MATRIX=VIEW_MATRIX*mat4(vec4(INV_VIEW_MATRIX[0].xyz*length(MODEL_MATRIX[0].xyz),0.),vec4(INV_VIEW_MATRIX[1].xyz*length(MODEL_MATRIX[1].xyz),0.),INV_VIEW_MATRIX[2],MODEL_MATRIX[3]);
}
float hash(vec2 p){
    vec3 f=fract(vec3(p.xyx)*vec3(.1031,.1030,.0973));
    f+=dot(f,f.yzx+33.33);
    return fract((f.x+f.y)*f.z);
}
float noise(vec2 p){
    vec2 a=floor(p),b=fract(p);
    b=b*b*(3.-2.*b);
    return mix(mix(hash(a),hash(a+vec2(1.,0.)),b.x),mix(hash(a+vec2(0.,1.)),hash(a+vec2(1.,1.)),b.x),b.y);
}
float fbm(vec2 p){
    return .50*noise(p)+.27*noise(p*2.11)+.145*noise(p*4.52)+.085*noise(p*9.6);
}
void fragment(){
    float t=clock+phase;
    vec2 flow=UV*vec2(4.2,3.4)+vec2(phase, t*(flame?2.52:.79));
    float shift=fbm(flow*.62)-.50;
    float a=fbm(flow+vec2(shift*2.6,0.));
    float b=fbm(flow*1.74+vec2(shift*1.6,t*.96));
    float v=1.-UV.y;
    float soft=smoothstep(.0,.13,v)*smoothstep(.0,.12,UV.y)*smoothstep(.0,.12,UV.x)*smoothstep(.0,.12,1.-UV.x);
    if(flame){
        float dx=abs(UV.x-.5+.47*shift*v+.085*sin(7.*v+t*4.));
        float f=(a-.5)*1.2+(b-.5)*.58+(.41-dx)*1.05-.61*v+.07;
        vec3 ink=mix(vec3(.68,.027,.001),vec3(2.34,.37,.013),smoothstep(.04,.25,f));
        ALBEDO=mix(ink,vec3(3.2,1.54,.22),smoothstep(.31,.56,f));
        ALPHA=soft*smoothstep(-.025,.15,f)*.88;
    }else{
        float d=length(UV-.5);
        float fog=1.-smoothstep(.18,.5,d+.32*(b-.53));
        ALBEDO=vec3(.082,.074,.067)*(.38+.51*UV.y+1.34*(a-.35));
        ALPHA=fog*smoothstep(.25,.78,b)*.78*soft;
    }
}
