shader_type spatial;
render_mode cull_disabled;
void fragment() {
    vec3 paint = COLOR.rgb;
    ALBEDO = paint;
    METALLIC = 0.48;
    ROUGHNESS = 0.21;
    CLEARCOAT = 0.62;
    CLEARCOAT_ROUGHNESS = 0.12;
    float edge = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)),0.0,1.0), 4.0);
    float glow = smoothstep(0.45,0.93,max(paint.b,paint.g));
    EMISSION = paint*(0.58+glow*1.37) + vec3(0.03,0.12,0.19)*edge;
}
