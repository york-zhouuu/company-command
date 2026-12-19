shader_type spatial;
render_mode cull_disabled;
uniform int mode;
uniform vec3 axis;
uniform vec3 base;
uniform vec3 ids[7];
varying vec3 P;
varying flat int kind;
void vertex(){
    P=VERTEX;
    kind=int(round(UV2.x));
}
void fragment(){
    vec3 al=mode==0?vec3(.622):pow(COLOR.rgb,vec3(2.2));
    if(mode>=2){
        float d=clamp(.5+dot(P-base,axis)/17.,.09,.94);
        EMISSION=pow(mode==2?vec3(d):ids[kind],vec3(2.2));
        ALBEDO=vec3(0.);
    }else{
        ALBEDO=al;
    }
    SPECULAR=0.;
    ROUGHNESS=.95;
}
