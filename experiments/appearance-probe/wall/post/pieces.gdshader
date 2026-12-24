shader_type spatial;
render_mode cull_disabled, diffuse_burley;
uniform bool white=false;
uniform bool matte=false;
varying flat int kind;
varying vec3 loc;
void vertex(){
    kind=int(round(UV2.x));
    loc=VERTEX;
}
float rand(vec2 p){return fract(sin(dot(p,vec2(125.72,43.51)))*17651.289);}
float grain(vec2 p){
    vec2 a=floor(p), f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(rand(a),rand(a+vec2(1,0)),f.x),mix(rand(a+vec2(0,1)),rand(a+vec2(1,1)),f.x),f.y);
}
void fragment(){
    vec3 c=pow(COLOR.rgb,vec3(2.2));
    float r=rand(floor(loc.xy*165.+loc.z*117.));
    if(kind==1){
        float wood=grain(UV*vec2(5.,43.)+grain(UV*3.)*1.6);
        c*=.62+.57*wood+.20*r;
    }else if(kind==2){
        c*=.78+.19*grain(loc.xy*14.+loc.z)+.22*r;
    }else if(kind==3){
        vec2 p=UV*vec2(25.,23.);
        float leaf=grain(p*.52);
        if(rand(floor(p))<.19 && min(fract(p.x),fract(p.y))>.13)discard;
        c*=.38+leaf*1.2+.18*r;
    }
    ALBEDO=white?vec3(.62):c;
    ROUGHNESS=.93;
    SPECULAR=.07;
    if(!FRONT_FACING)NORMAL=-NORMAL;
    if(matte){ALBEDO=vec3(0.);EMISSION=vec3(1.);}
}
