// Analytic, texture-free approximation of the wind, flame and ground veil.
// sampleVolume returns unpremultiplied radiance and extinction per unit.
vec4 sampleVolume(vec3 p, float t, float emission, float ds) {
    float h = p.y;
    if (h < 0.0 || t <= 0.0 || t >= 7.75) return vec4(0.0);
    float top = 6.18 - 6.13 * exp(-4.25*t*t - 1.49*t);
    if (h > max(top + 0.25, 0.95)) return vec4(0.0);

    vec2 axis = vec2(0.08*h + 0.10*sin(1.02*h - 3.0*t),
                     0.13*sin(0.83*h - 2.0*t)) * min(0.75*h, 1.0);
    vec2 offset = p.xz - axis;
    float r = length(offset);
    float radius = (0.46 + 0.104*h + 0.228*h*h/(h+2.4)) *
                   mix(0.48, 1.0, smoothstep(0.0, 0.33, t));
    float spread = 1.0 + 0.16*h;
    float envelope = 0.74*spread;
    bool funnel = abs(r-radius) < envelope && t < 6.65;
    bool ground = h < 0.95 && dot(p.xz,p.xz) < 12.25;
    if (!(funnel || ground)) return vec4(0.0);

    float density = 0.0;
    vec3 light = vec3(0.0);
    float birth = smoothstep(0.0, 0.16, t);
    float age = max(0.0, t-2.54);
    if (funnel) {
        float angle = atan(offset.y, abs(offset.x)+abs(offset.y) < 0.0001 ? 0.0001 : offset.x);
        float twist = angle - 5.7*log(1.0 + 0.30*h) - 0.43*(1.0-exp(-1.25*h)) + 1.68*t;
        float warp = 0.21*sin(1.1*h-1.5*t) + 0.14*sin(2.25*h-5.1*t);
        float phase = 3.0*(twist + warp);
        float ridge = 0.5 + 0.5*cos(phase);
        float ripples = sin(2.0*twist+1.55*h-1.1*t) * sin(h*2.8-3.8*t);
        float grooves = 0.5 + 0.5*cos(phase*3.0 + 0.77*ripples);
        float face = (r-radius)/spread - 0.19*ridge - 0.07*grooves - 0.11*ripples;
        // Broaden the outer contour slightly at long sampling intervals.
        float width = 0.23 + 0.07*clamp(ds,0.0,1.0);
        float shell = 1.0-smoothstep(0.025,width,abs(face));
        float inside = 1.0-smoothstep(0.0,0.65,abs(face+0.20));
        float cap = 1.0-smoothstep(0.70*top,top+0.25,h + 0.30*ripples);
        float column = birth * cap * (1.0-smoothstep(4.90,5.48,t+0.075*h));
        float lit = clamp(0.30 + 0.20*ridge + 0.20*grooves - 0.24*offset.x/max(r,0.01),0.0,1.0);
        float dust = column*(shell*(0.27+0.68*ridge+0.40*grooves) + 0.16*inside)/(1.0+0.17*h);
        vec3 tint = mix(vec3(0.095,0.070,0.055),vec3(0.66,0.54,0.435),lit);
        float rise = smoothstep(-0.32,0.35,(age-0.138)*8.8-h+0.32*ripples);
        float tongue = smoothstep(0.08,0.92,0.60*ridge+0.40*grooves+0.15*ripples);
        float fire = column*rise*shell*(0.25+2.8*tongue);
        float hot = clamp(0.09 + 0.72*tongue + 0.21*(1.0-min(h/3.0,1.0)),0.0,1.0);
        vec3 flame = mix(vec3(0.83,0.14,0.025),vec3(2.8,1.72,0.36),hot*hot);
        float soot = smoothstep(2.7,3.7,t)*smoothstep(3.3,5.2,h+0.55*ripples)
                   * (1.0-smoothstep(5.40,6.65,t))*cap*inside*(0.50+0.32*ripples);
        light += dust*tint + fire*emission*flame + soot*vec3(0.14,0.083,0.048);
        density += dust+fire+soot;
    }
    if (ground) {
        float floorR = length(p.xz);
        float angle = atan(p.z, floorR < 0.0001 ? 0.0001 : p.x);
        float outer = (0.40 + 2.0*(1.0-exp(-8.1*t))) * (1.0 + 0.27*smoothstep(1.20,1.96,t));
        float spiral = 5.0*(angle+1.48*t) + 5.1*floorR;
        float fold = 0.5+0.5*cos(spiral+0.62*sin(3.0*angle-2.0*t));
        float ring = abs(floorR - outer*(0.73 + 0.10*fold));
        float height = 0.12+0.32*fold;
        float dust = birth * (1.0-smoothstep(5.3,6.44,t)) *
                     (1.0-smoothstep(0.0,0.33*outer+0.10,ring)) *
                     (1.0-smoothstep(0.0,height,h))*(0.25+0.78*fold);
        float front = 2.8*(1.0-exp(-6.7*age));
        float fire = smoothstep(0.0,0.14,age)*(1.0-smoothstep(5.86,7.75,t+0.26*floorR)) *
                     (1.0-smoothstep(front-0.39,front+0.19,floorR+0.27*(fold-0.5))) *
                     (1.0-smoothstep(0.04,0.20+0.55*fold,h))*(0.37+1.8*fold);
        light += dust*mix(vec3(0.16,0.12,0.09),vec3(0.52,0.41,0.30),fold)
               + fire*emission*mix(vec3(1.0,0.26,0.041),vec3(2.6,1.56,0.38),fold);
        density += dust+fire;
    }
    return vec4(light/max(0.0001,density),density);
}
