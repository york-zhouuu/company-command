shader_type spatial;
render_mode cull_disabled;
uniform int mode;
uniform bool matte=false;
uniform vec3 base;
uniform vec3 across;
uniform vec3 up_front;
uniform vec3 up_rear;
uniform sampler2D recto : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D verso : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
varying vec3 local;
varying flat int part;
varying flat int face;
void vertex(){
    vec3 p=VERTEX-base;
    local=p;
    part=int(round(UV2.x));
    // Each facade keeps the same projector while the player's camera moves.
    bool front=NORMAL.x+NORMAL.z>=0.;
    if(part==1){ front=UV2.y>0.; }
    if(part>=2 && part<=4){ front=abs(p.x)>=5.39 ? p.x>0. : p.z>0.; }
    face=front?1:0;

}
void fragment(){
    vec3 surface=mode==0?vec3(.622):pow(COLOR.rgb,vec3(2.2));
    if(mode>=2){
        // Keep only the outer strip of the surface out of the studio backdrop.
        bool front=face==1;
        vec3 p=local;
        float dir=front?1.:-1.;
        if(part==1){
            p.x+=dir*(.28*(1.-smoothstep(-5.64,-4.35,dir*p.x))-.12*smoothstep(4.65,5.64,dir*p.x));
            p.y-=.16*smoothstep(4.15,4.88,p.y);
            p.z+=dir*.157*(1.-smoothstep(-.055,.62,dir*p.z));
        }else if(part==0 || part==6){
            p.x+=dir*.17*(1.-smoothstep(-5.40,-4.77,dir*p.x));
            p.z+=dir*.18*(1.-smoothstep(-3.68,-2.93,dir*p.z));
        }else if(part==5){
            p.x=clamp(p.x,-3.61,-3.10);
            p.y=min(5.59,p.y);
        }
        vec2 uv=vec2(0.5+dot(p,front?across:-across),0.5-dot(p,front?up_front:up_rear));
        surface=front?texture(recto,uv).rgb:texture(verso,uv).rgb;
    }
    ALBEDO=surface;
    ROUGHNESS=.95;
    SPECULAR=0.;
    if(matte){ALBEDO=vec3(0.);EMISSION=vec3(1.);}
}
