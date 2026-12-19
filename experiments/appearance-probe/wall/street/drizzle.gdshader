shader_type canvas_item;
uniform float clock=0.;
float hash(vec2 xy){return fract(sin(dot(xy,vec2(37.5,52.2)))*4356.31);}
void fragment(){
    vec2 p=UV;
    p.x+=p.y*.17;
    float a=0.;
    for(int i=0;i<3;i++){
        vec2 q=p*vec2(100.,13.)*(1.+.53*float(i));
        q.y-=clock*(16.+float(i)*2.);
        vec2 id=floor(q);
        float h=hash(id);
        vec2 d=fract(q)-vec2(.13+.74*h,.5);
        a+=smoothstep(.036,0.,abs(d.x))*smoothstep(.34,.0,abs(d.y))*smoothstep(.77,.98,h);
    }
    COLOR=vec4(.74,.83,.87,.34*a);
}
