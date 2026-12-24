shader_type canvas_item;
// Only soften the rectangular cut. RGB is the unmodified local model frame.
void fragment(){
    vec2 edge = min(UV, 1.0-UV);
    COLOR.a *= smoothstep(0.0, 0.125, min(edge.x, edge.y));
}
