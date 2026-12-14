// Local positions are in metres above the centre of the footprint.
// The Unity study and the Scene3d field share the same noise, dust, and shadow samples.
#define saturate(v) clamp(v,0.0,1.0)
#define pow(x,y) pow(max(0.,(x)),(y))
#define sqrt(x) sqrt(max(0.,(x)))
// All eight lattice corners use two possible values per coordinate.
float latticeHash(vec3 cell) {
    cell += dot(cell, cell.yzx + 33.33);
    return fract((cell.x + cell.y) * cell.z);
}
float dustNoise(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    vec3 lo = fract(i * .1031), hi = fract((i + 1.0) * .1031);
    float lower = mix(mix(latticeHash(lo), latticeHash(vec3(hi.x, lo.yz)), f.x),
                      mix(latticeHash(vec3(lo.x, hi.y, lo.z)), latticeHash(vec3(hi.xy, lo.z)), f.x), f.y);
    float upper = mix(mix(latticeHash(vec3(lo.xy, hi.z)), latticeHash(vec3(hi.x, lo.y, hi.z)), f.x),
                      mix(latticeHash(vec3(lo.x, hi.yz)), latticeHash(hi), f.x), f.y);
    return mix(lower, upper, f.z);
}
// Diagnostics replace only the selected layer's lattice evaluations.
#define FGE_CHEAP_NOISE(p) fract(dot((p),vec3(.13,.37,.19)))
#ifdef FGE_PROFILE_CHEAP_COLUMN
#define columnNoise(p) FGE_CHEAP_NOISE(p)
#else
#define columnNoise(p) dustNoise(p)
#endif
#ifdef FGE_PROFILE_CHEAP_FLOOR
#define floorNoise(p) FGE_CHEAP_NOISE(p)
#else
#define floorNoise(p) dustNoise(p)
#endif
 vec4 dust(vec3 p,float t,float emissionGain){
 float h=p.y;
 // Gusts travel up from the footprint. Their leading edge compresses
 // a band; the following trough uncovers darker dust beneath it.
 float lag=t-h*.145;
 float g1=exp(-95*(lag-.19)*(lag-.19));
 float g2=exp(-66*(lag-.58)*(lag-.58));
 // Smaller travelling pulses sustain the established funnel after spin-up.
 float established=smoothstep(1.0,1.21,t);
 float follow=established*(.54*exp(-49*(lag-1.11)*(lag-1.11))+
                           .68*exp(-58*(lag-1.63)*(lag-1.63)));
 float gust=g1+.77*g2+follow;
 float wide=smoothstep(0,.33,t);
 float top=mix(.05,6.18,1-exp(-4.25*t*t-1.49*t));
 vec2 axis=vec2(.10*sin(h*1.02-t*3)+.08*h,.13*sin(h*.83-t*2))*saturate(h*.75);
 // Keep the dense trunk anchored. The detached outer sheets take most of the gust.
 axis+=vec2(.095*g1-.09*g2,-.07*g1+.10*g2)*smoothstep(.28,3.0,h);
 vec2 q=p.xz-axis;
 float r=length(q),a=atan(q.y,q.x);
 // Opening angle increases continuously above the narrow foot.
 float flare=h*h/(h+2.4);
 float radius=(.46+.104*h+.228*flare)*(.48+.52*wide);
 float spread=1+.16*h;
 // Follow helical streamlines. Parallel ridges share one moving phase;
 // the low-frequency warp only changes their pitch and separation.
 float backbone=a-5.7*log(1+.30*h)-.43*(1-exp(-1.25*h))+1.68*t;
 float winding=backbone+.22*sin(1.1*h-1.5*t);
 float flank=.5+.5*cos(a+1.8*t-.68*h+.6);
 float shear=gust*(.22+.78*flank);
 winding+=.57*shear+.13*sin(2.25*h-5.1*t);
 float trunkRadius=radius;
 radius+=radius*.14*shear;
 vec2 loop=vec2(cos(winding),sin(winding));
 float wander=columnNoise(vec3(loop*2.2,h*.72-t*1.5));
 float helix=3.0*winding+1.55*(wander-.5);
 float ridge=.5+.5*cos(helix);
 float grooves=.5+.5*cos(helix*3+.69*sin(h*.85-t)+1.3*(wander-.5));
 float hair=.5+.5*cos(helix*8+2.1*wander+sin(2.4*h-t*3));
 float grit=columnNoise(vec3(loop*15,h*2.8-t*4));
 float ripple=columnNoise(vec3(loop*6,h*2-t*2.6))-.5;
 float packet=smoothstep(.14,.79,wander+.27*grit);
 float face=radius+(.23+.16*shear)*ripple+(.13*ridge+.075*grooves*packet+.034*hair*packet)*(.76+.14*h)-r;
 float edge=1-smoothstep(.065,.155,abs(face)/spread);
 float dustPatch=columnNoise(vec3(loop*2.9,h*.43-t*1.42));
 float skin=edge*(.40+1.06*ridge+.73*grooves+.21*hair)*(.54+.80*dustPatch);
 float interior=smoothstep(.055,.25,face)*.58;
 float birth=smoothstep(.02,.30,t)*smoothstep(-.01,.1,h);
 // Let the strand tails evaporate along the moving helix.
 float wisps=columnNoise(vec3(loop*23.0,h*3.8-t*4.8));
 float flecks=columnNoise(vec3(q*28.0,h*15.0-t*12.0));
 skin*=mix(.24,1.40,smoothstep(.21,.74,wisps+.27*(flecks-.5)));
 float tear=smoothstep(.29,.74,columnNoise(vec3(loop*4.4,h*1.22-t*3.8))+.22*(grit-.5));
 skin*=mix(.22,1.48,tear);
 float cap=1-smoothstep(.70*top-.21,1.13*top+.23,h-.36*ridge-.28*wander);
 float tail=columnNoise(vec3(loop*3.5,h*.98-t*1.8));
 float gauze=exp(-abs(face+.12+.30*ripple)*10)*packet*(.14+1.08*grooves)*
             smoothstep(.21,.79,tail+.19*grit);
 // Normalize travel against the current column so newborn strands also have a fading tip.
 float travel=saturate(h/max(top,.28));
 float reach=.85+.38*columnNoise(vec3(loop*4.3,t*.62));
 float strandStrength=exp(-1.45*travel/reach)*(1-smoothstep(0,1.12*reach,travel))/sqrt(spread);
 float coreStrength=exp(-2.55*travel)*(1-smoothstep(0,1.12,travel));
 // Diffuse dust between strands softens the far side where the wall becomes translucent.
 // Sparse outer strands scatter light around a denser, softer inner column.
 float inner=exp(-1.72*r*r/max(radius*radius,.025));
 float suspended=inner*(.32+.52*wander)*exp(-1.04*travel)*(1-smoothstep(.71,1.14,travel));
 // A faster outer sheet peels away from one flank before breaking into grit.
 float outerPhase=helix*1.67+.73*h-2.18*t+1.65*(wander-.5);
 float sheetMask=smoothstep(.20,.88,cos(outerPhase))*smoothstep(.22,.73,tail+.18*grit);
 float sheetOffset=(.08+.22*shear+.039*h)*sheetMask;
 float detached=exp(-abs(face+sheetOffset)*21/spread)*sheetMask*
                smoothstep(.12,.69,wisps+.29*(flecks-.5))*(.45+1.65*shear);
 // Roll the sheet over its own tangent. The lip stays dense while a
 // hollow opens underneath; the rotating cross-section breaks the silhouette.
 float along=helix+(wander-.5)*1.23;
 float crossR=(r-radius-.11)/(.20+.045*h);
 float crossH=sin(along)*2.45;
 float curlRadius=length(vec2(crossR,crossH));
 float curlAngle=atan(crossH,crossR)+1.3*h-4.8*t;
 float lip=exp(-5.8*abs(curlRadius-.93-.25*sin(curlAngle*2+.67*h)))*
           smoothstep(-.22,.87,cos(curlAngle+2.4*tail))*tear*shear;
 float notch=smoothstep(.27,.78,tail+.18*(grit-.5))*shear;
 // Short, steep leading faces cast a shadow across the long trailing slope.
 // Unlike the shredded skin, dense folds keep their rotational phase through a gust.
 float run=backbone*3+.62*(wander-.5)+.19*sin(h*1.7-2.8*t);
 float saw=fract(run/6.2831853);
 float bank=smoothstep(.035,.17,saw)*(1-smoothstep(.17,.95,saw));
 float compressed=smoothstep(.04,.17,saw)*(1-smoothstep(.17,.33,saw));
 float lamina=smoothstep(.22,.78,dustPatch+.20*grit);
 float spineRadius=trunkRadius*(.83+.14*bank)+.067*ripple+.055*compressed*lamina;
 float spineDepth=spineRadius-r;
 float packedDust=smoothstep(-.035,.095,spineDepth);
 float packedStrength=exp(-1.52*travel)*(1-smoothstep(.54,1.06*reach,travel));
 float spine=packedDust*(1.48+.70*bank+.43*compressed*lamina)*packedStrength;
 float spineRim=1-smoothstep(.025,.14,abs(spineDepth));
 float bulk=(lip*2.5+1.21*detached+skin*(1-.65*notch)*(.42+.86*packet))*strandStrength;
 // A shallow, broad windward face intermittently covers the narrow grooves.
 float mantleMask=smoothstep(.08,.67,bank+.32*(dustPatch-.5)) * smoothstep(.18,.70,tail+.20*grit);
 float mantleEdge=.05*established*bank+spineRadius+(.10+.18*bank)*spread+.12*ripple-r;
 float mantle=smoothstep(-.055,.09,mantleEdge)*mantleMask*packedStrength*1.55*smoothstep(.10,.39,t);
 // Advect strips of looser sand slightly faster than the dense wall.
 // Each strip opens a gap at the crest and disperses along its trailing edge.
 float slip=backbone+.28*h-.91*t;
 vec2 slipUV=vec2(cos(slip),sin(slip));
 float patchDust=columnNoise(vec3(3.6*slipUV,h*.86-1.7*t));
 float thread=columnNoise(vec3(19*slipUV+2*ripple,h*2.5-3.9*t));
 float peel=established*smoothstep(.10,1.40,h)*smoothstep(.12,.73,patchDust+.19*(thread-.5));
 float strandMask=smoothstep(.22,.77,thread+.36*patchDust-.16);
 float lift=.08+.27*peel+.055*h;
 float looseEdge=exp(-abs(face+lift+.11*(thread-.5))*12/spread);
 float loose=looseEdge*peel*strandMask*strandStrength*1.14;
 mantle*=1-.56*peel*(1-strandMask);
 bulk*=1-.34*peel;
 float density=(loose+mantle+spine+bulk+interior*.32*coreStrength+suspended*.31+
                gauze*.64*sqrt(strandStrength))*birth*cap;
 float facing=.5+.5*dot(q/max(r,.01),vec2(-.58,-.81));
 float light=saturate(.12+.26*facing+.21*ridge+.25*grooves*packet+.12*hair*packet+.29*grit+.25*ripple-.027*h);
 light=saturate(light+.37*(wisps-.5)+.22*(flecks-.5));
 float slope=sin(helix)*.48+sin(helix*3+.69*sin(h*.85-t)+1.3*(wander-.5))*.28;
 float foldLight=saturate(.40+.32*slope+.31*facing);
 light=mix(light,foldLight,.38);
 float filamentLight=smoothstep(.30,.88,grooves+.26*ripple)*packet*edge;
 light=saturate(light+.29*filamentLight+.21*detached+.30*lip-.26*inner-.12*(1-tear));
 vec3 tint=mix(vec3(.095,.070,.055),vec3(.66,.54,.435),smoothstep(.08,.90,light));
 float packedLight=saturate(.12+.43*facing+.25*bank+.14*grit+.24*spineRim*compressed*lamina);
 vec3 packedTint=mix(vec3(.11,.082,.064),vec3(.59,.485,.394),packedLight);
 tint=mix(tint,packedTint,spine/max(.001,spine+bulk+gauze*.64*sqrt(strandStrength)));
 float mantleLight=saturate(.28+.34*facing+.22*bank+.20*(grit-.5));
 tint=mix(tint,mix(vec3(.16,.125,.095),vec3(.65,.535,.43),mantleLight),
           mantle/max(.001,mantle+spine+bulk));
 tint=mix(tint,vec3(.54,.435,.33),loose/max(.001,loose+mantle+spine+bulk)*.62);
 float shoulder=established*smoothstep(.12,.76,bank+.30*dustPatch)*
                smoothstep(.08,.59,travel)*(1-.58*travel);
 tint+=vec3(.092,.075,.055)*shoulder*smoothstep(-.10,.30,mantleEdge);
 float rootTone=exp(-2.36*travel);
 tint*=1-.32*rootTone;
 tint=mix(tint,vec3(.60,.525,.46),.15*(1-strandStrength));
 float collapse=smoothstep(4.90,5.48,t+.075*h+.071*(grit-.5));
 float chimney=(1-collapse)*(1-smoothstep(5.12,5.60,t));
 float age=t-2.54;
 float surge=smoothstep(3.0,3.27,t);
 float rekindle=smoothstep(3.24,3.48,t);
 float ground = 0.0;
 vec3 groundColor = vec3(0.0);
#ifdef FGE_VORTEX_LOCAL_SHADING
 // Above the ground layer only the column and upper plume contribute visibly.
 if (h < 1.65)
#endif
 {
 // A travelling spiral on a flattened torus. Its crest rolls inward at the
 // top of the cross-section and travels around the same axis as the column.
 float floorR=length(p.xz), az=atan(p.z,p.x);
 // The low front continues to spread after the funnel reaches full height.
 float rollout=smoothstep(1.20,1.96,t);
 // Sectors roll out at different times, retaining a compact inner lip.
 float sectorRoll=smoothstep(1.14+.19*floorNoise(vec3(cos(az),sin(az),2)),1.98,t);
 float outer=(.40+2.00*(1-exp(-8.1*t)))*(1+.27*sectorRoll);
 float floorGust=.78*exp(-90*(t-.20)*(t-.20))+.75*exp(-72*(t-.63)*(t-.63));
 floorGust+=established*(.45*exp(-47*(t-1.16)*(t-1.16))+.64*exp(-56*(t-1.72)*(t-1.72)));
 float adv=az+1.48*t+.29*sin(3*az+3.3*t)*floorGust;
 float shove=floorGust*smoothstep(-.35,.88,cos(az*2+3.5*t-.5));
 float ringRadius=outer*(.74+.035*sin(4*adv)+.027*sin(7*adv+.4));
 ringRadius+=.28*shove;
 float radial=(floorR-ringRadius)/(.28*outer+.035);
 float vertical=(h-.105)/(.22+.032*sin(5*adv));
 float tube=length(vec2(radial,vertical));
 float roll=atan(vertical,radial)-5.1*t;
 float curl=5*adv+roll*2+.48*sin(3*adv);
 float crest=.5+.5*cos(curl);
 float fold=.5+.5*cos(2*curl+.68*sin(roll));
 float sand=floorNoise(vec3(cos(adv)*9,sin(adv)*9,tube*3+cos(roll)));
 float sandDetail=floorNoise(vec3(cos(adv)*29,sin(adv)*29,tube*7+2*sin(roll)));
 float curls=pow(crest,2.6)*(.55+.70*sand);
 float clod=floorNoise(vec3(5*cos(adv),5*sin(adv),.74*cos(roll)+.55*tube));
 float clodRough=floorNoise(vec3(19*cos(adv),19*sin(adv),radial*2+sin(roll)));
 tube+=(.52-clod)*.84+.24*(.52-clodRough);
 ground=(1-smoothstep(.58,1.13,tube-.34*curls-.10*fold-.38*(sand-.5)))*
              (.21+1.52*curls+.47*fold)*(.58+.94*sandDetail)*smoothstep(-.012,.035,h)*smoothstep(.0,.18,t);
 // Loose crests peel over the ring and roll back towards its inner edge.
 float fillet=abs(tube-1.06-.20*(sand-.5));
 float broken=smoothstep(.24,.69,sand+.26*(sandDetail-.5));
 ground+=exp(-fillet*5.8)*pow(.5+.5*cos(curl*2+.67*sin(3*adv)),3.6)*
         broken*smoothstep(.015,.13,h)*smoothstep(.04,.30,t)*1.82;
 float spiral=.5+.5*cos(5*adv+floorR*5.1);
 ground+=.49*exp(-h*10)*(1-smoothstep(.65*outer,outer,floorR))*(.35+.65*spiral)*birth;
 float inflow=az+1.38*t+1.24*(floorR-ringRadius);
 float swept=.5+.5*cos(inflow*9+sin(adv*3)+2.3*(sand-.5));
 float apron=exp(-abs(h-.068)*15)*smoothstep(.29*outer,.76*outer,floorR)*
             (1-smoothstep(.71*outer,1.40*outer,floorR));
 ground+=apron*pow(swept,3.8)*(.48+1.8*broken)*smoothstep(.05,.36,t);
 // Sector-local coordinates carry granular lobes round the footprint. Rotate
 // their cross-section so the outside edge lifts and folds over towards the core.
 float sector=adv*1.7507044; // eleven lobes around the circle
 float arc=(fract(sector+.5)-.5)*.94*outer;
 float lobePhase=floor(sector+.5)*.5711987;
 float variant=.5+.5*sin(lobePhase*3+.7);
 float dx=floorR-outer*(.71+.095*variant);
 float dy=h*(1+.19*rollout)-.095-.035*variant-.12*shove;
 float turn=3.6*t+lobePhase*2+.52*rollout;
 vec2 rotated=vec2(cos(turn)*dx+sin(turn)*dy,-sin(turn)*dx+cos(turn)*dy);
 float gritRoll=floorNoise(vec3(rotated*9.5,arc*5+4*cos(lobePhase)));
 float shape=length(vec3(arc/(.27*outer+.03),dx/(.28+.13*variant),dy/(.19+.17*variant)));
 float rollingGrain=floorNoise(vec3(rotated*22,arc*10+5*sin(lobePhase)));
 float lobe=(1-smoothstep(.47,1.17,shape-.48*(gritRoll-.5)))*
            (.84+1.25*gritRoll+.42*rollingGrain)*smoothstep(-.015,.045,h);
 float lobeBirth=smoothstep(.055,.30,t);
 ground*=.63;
 float groundLight=saturate(.13+.32*curls+.22*fold+.36*sand+.28*(sandDetail-.5)+.53*h);
 groundLight=saturate(groundLight+.55*(gritRoll-.50)+.38*(rollingGrain-.50));
 groundColor=mix(vec3(.105,.080,.06),vec3(.53,.414,.30),groundLight);
 // The inner skirt feeds the curl. Individual crests survive to slightly different radii.
 float runout=floorR/max(outer,.1);
 float reachR=.98+.18*sin(3*adv)+.10*(sand-.5);
 float groundStrength=exp(-.62*runout)*(1-smoothstep(.05,1.25*reachR,runout));
 ground*=groundStrength*(.74+1.4*smoothstep(.33,.70,clod+.18*(clodRough-.5)));
 float skirt=(1-smoothstep(.24,.83,runout))*exp(-h*7.5)*
             (.68+.62*spiral)*smoothstep(.01,.22,t);
 ground+=skirt;
 // Keep the loose outer sand transparent while the compressed face of each
 // roller can still cast a shadow into the hollow immediately behind it.
 ground+=(2.55+1.6*shove)*lobe*lobeBirth*sqrt(groundStrength)*
         (.29+1.12*smoothstep(.26,.66,gritRoll+.26*(rollingGrain-.5)));
 groundColor*=(.75+.25*smoothstep(.12,.64,runout))*(1-.23*saturate(lobe));
 groundColor=mix(groundColor,vec3(.59,.52,.44),.32*(1-groundStrength));
 // At pickup only the scattered leading clumps have enough optical depth
 // to read. The dense floor roll develops after the core has started turning.
 ground*=mix(.28,1.0,smoothstep(.09,.34,t))*(.80+.20*clodRough);
 float innerLip=smoothstep(.12,.44,runout)*(1-smoothstep(.49,.69,runout));
 float crestLight=rollout*saturate(lobe)*smoothstep(.25,.64,gritRoll);
 groundColor=mix(groundColor,groundColor*vec3(.79,.77,.75),crestLight*(1-saturate(3.0*h)));
 float packedFloor=established*innerLip*exp(-h*9)*(.52+.96*curls)*smoothstep(-.01,.04,h);
 ground+=packedFloor;
 groundColor*=1-.20*established*innerLip;
 float emberLife=1-smoothstep(5.86,7.75,t+.26*floorR+.29*(sand-.5));
 float dustLife=1-smoothstep(5.30,6.44,t);
 if(t>2.54){
 // The footprint catches first; heat then follows the existing helical ridges.
 float front=2.80*(1-exp(-6.7*age));
 float boil=floorNoise(vec3(p.xz*5.5,h*8-age*7));
 // Let the advancing fire break into swept patches. Each dustPatch has its own
 // reach and tip height, and only its hottest part is optically thick.
 float breakup=smoothstep(2.64,2.91,t);
 float footprint=saturate(floorR/max(front,.12));
 float sweepAngle=az+.64*floorR-.94*age-.67*h;
 vec2 fuelUV=vec2(cos(sweepAngle),sin(sweepAngle))*(floorR-.34*h);
 float fuel=floorNoise(vec3(fuelUV*2.7+.21*(boil-.5),age*.96));
 float lick=floorNoise(vec3(fuelUV*5.1,h*2.8-age*4.7));
 float reach=front+breakup*(.20*sin(5*sweepAngle)+.15*sin(9*sweepAngle+.7)+.61*(fuel-.53));
 float pockets=smoothstep(.33,.67,fuel+.42*(lick-.5));
 float outerBreak=breakup*smoothstep(.22,.79,footprint);
 float surface=.17+.18*(1-footprint)+.15*boil+.07*clod+.05*sin(5*adv+floorR*6.2);
 surface=mix(surface,.035+.31*pockets+.19*lick*pockets,outerBreak);
 float bed=(1-smoothstep(reach-.17,reach+.09,floorR+.08*(sand-.5)))*
           (1-smoothstep(surface-.06,surface+.055,h))*smoothstep(-.02,.025,h);
 bed*=mix(1,(.012+.988*pockets*pockets)*(1-smoothstep(.11,surface+.12,h)*.76),outerBreak);
 float heat=smoothstep(.20,.81,boil+.32*(rollingGrain-.5)+.13*curls);
 vec3 gold=mix(vec3(1.45,.35,.04),vec3(1.75,1.08,.35),.25+.75*heat);
 gold*=mix(vec3(1,1,1),vec3(.99,.66,.43),outerBreak*(1-.68*lick));
 ground*=1-.86*(1-smoothstep(front-.12,front+.23,floorR))*smoothstep(.015,.07,age);
 ground*=1-.72*smoothstep(.018,.10,age)*exp(-h*2.4);
 // Once the column draws fire upward, the outer bed cools in clumps.
 float charTime=t-3.14+.060*(boil-.5)+.045*(clodRough-.5);
 float charred=smoothstep(-.04,.13,charTime)*smoothstep(.52,.97,floorR+.16*boil);
 vec3 ash=mix(vec3(.047,.039,.034),vec3(.19,.10,.046),boil);
 float coal=smoothstep(.59,.82,boil+.19*(rollingGrain-.5));
 gold=mix(gold,mix(ash,vec3(1.33,.26,.023),coal*(1-smoothstep(3.22,3.43,t))),charred);
 float cinder=smoothstep(.37,.76,boil+.24*(gritRoll-.5));
 float burning=bed*12*(1-charred*(.97-.23*cinder));
 burning*=1-charred*smoothstep(1.70,2.76,floorR+.28*(boil-.5));
 // After the flash, smoke rolls past the cooling perimeter. Low tongues
 // catch again around the foot, leaving open ground between the clusters.
 float earlySmoke=outerBreak*(1-pockets)*(1-smoothstep(reach-.18,reach+.30,floorR));
 ground+=earlySmoke*exp(-h*7.5)*1.1*(1-charred);
 groundColor=mix(groundColor,ash,earlySmoke*.72);
 float cooldown=smoothstep(3.17,3.34,t);
 ground+=cooldown*(1-smoothstep(2.17,2.95,floorR+.18*clod))*
         exp(-h*(4.8+4*boil))*(.74+1.9*lobe)*(.48+.67*cinder);
 groundColor=mix(groundColor,ash,cooldown*.82);
 // Low tongues travel outward along broken arcs while the core stays alight.
 float baseMask=1-smoothstep(.70,1.58,floorR);
 float fuelBed=(1-smoothstep(1.95,2.85,floorR+.45*(fuel-.5)))*
               smoothstep(.26,.68,fuel+.28*(boil-.5)+.30*baseMask);
 // tip + its fade ends at or below .830 m, including the hottest inner lip.
 float tongues=0.0;
 if (rekindle > 0.0 && h < .84 && fuelBed > 0.0)
     tongues=floorNoise(vec3(p.xz*10+h*vec2(2.9,-2.1),h*3.4-age*7));
 float tip=.045+.13*baseMask+(.25+.37*baseMask)*smoothstep(.21,.77,tongues)*fuelBed;
 float fringe=rekindle*mix(.31,1.35,baseMask)*fuelBed*(1-smoothstep(tip*.39,tip+.035,h))*
              smoothstep(.30,.66,tongues+.20*baseMask)*smoothstep(-.01,.026,h);
 vec3 emberTint=mix(vec3(1.28,.32,.03),vec3(1.93,1.18,.38),saturate(baseMask*.52+tongues*.60));
 ground*=1-rekindle*(.73+.23*baseMask);
 groundColor=mix(groundColor,mix(ash,vec3(.30,.22,.16),boil),.72*rekindle);
 gold=(gold*burning+emberTint*fringe*10)/max(.0001,burning+fringe*10);
 burning+=fringe*10;
 ground*=dustLife;
 burning*=emberLife;
 groundColor=(groundColor*ground+gold*emissionGain*burning)/max(.001,ground+burning);
 ground+=burning;
 }
 } // Ground layer
 if (t > 2.54) {
 // A moving leading edge reveals split tongues on the outside of the dust wall.
 float lead=max(0,age-.138)*8.8;
 float wave=helix*2.38+2.85*(dustPatch-.5)+1.27*(wisps-.5)+.87*sin(h*2.4-age*8);
 float stripe=cos(wave)+.33*cos(wave*2.0+.7)+.41*(grit-.5);
 float rise=smoothstep(-.20,.20,lead-h+1.36*(dustPatch-.5)+.38*stripe)*smoothstep(.10,.18,age);
 float width=.72+.23*cos(2*a-h+age*5);
 float tongue=smoothstep(.02-width,.35-width,stripe)*smoothstep(.18,.52,dustPatch+.29*grit);
 float fiber=cos(wave*3.0+1.7*wisps+.68*sin(h*2+backbone));
 float split=smoothstep(-.90,.18,fiber+.72*(grit-.5));
 tongue*=smoothstep(.16,.69,dustPatch+.62*(tail-.5)+.2*grit)*mix(.12,1.0,split)*smoothstep(.22,.68,wisps+.32*thread);
 float skinDepth=face+.10+.06*stripe+.12*(wisps-.5);
 float shell=exp(-abs(skinDepth)*14/spread);
 float burningSkin=rise*tongue*shell*(3.5+2.8*grooves);
 float core=smoothstep(.05,1.14,stripe+.44*(wisps-.5));
 vec3 fireColor=mix(vec3(1.08,.23,.035),vec3(1.55,.74,.17),core);
 // Broader sheets overlap as the funnel flares. Taper the edge of each
 // sheet with the same moving noise as the dust to keep the tips attached.
 float sheetPhase=helix*1.57+.75*sin(1.8*h-age*5)+1.25*(dustPatch-.5);
 float flameBand=cos(sheetPhase)+.34*cos(wave+2*wisps)+.55*(thread-.5);
 float flameEdge=face+.05+.035*h+.13*flameBand+.16*(grit-.5);
 float flameSheet=rise*surge*exp(-abs(flameEdge)*(16.5+.9*h)/sqrt(spread))*smoothstep(-.42,.48,flameBand);
 flameSheet*=smoothstep(.17,.65,dustPatch+.43*wisps)*smoothstep(-.18,.52,lead-h+.7*stripe);
 vec3 flareTint=mix(vec3(1.30,.31,.035),vec3(1.62,.69,.11),
                       smoothstep(-.12,1.02,flameBand+.35*grooves));
 float shredded=smoothstep(.18,.70,thread+.58*(wisps-.5)+.22*sin(wave*3.2));
 float sheetFire=flameSheet*(1.1+4.2*shredded);
 burningSkin*=1-.58*surge*(1-shredded);
 fireColor=(fireColor*burningSkin+flareTint*sheetFire)/max(.0001,burningSkin+sheetFire);
 burningSkin+=sheetFire;
 float gap=smoothstep(.24,.80,cos(sheetPhase+.73)+.60*(grit-.5));
 burningSkin*=1-.77*rekindle*gap;
 fireColor*=mix(vec3(1,1,1),vec3(1.16,1.27,1.07),rekindle*(1-gap));
 float peak=smoothstep(3.52,4.35,t)*(1-collapse);
 fireColor*=mix(vec3(1,1,1),vec3(1.21,1.38,1.06),peak);
 float rootGlow=rise*smoothstep(-.90,.37,stripe+.6*dustPatch)*exp(-.40*h);
 tint=mix(tint,vec3(1.44,.49,.12),saturate(rootGlow+.30*rise*shell)*clamp(emissionGain,0.,1.));
 float footHeat=.61*rekindle*(1-smoothstep(.06,.64,h+.32*(grit-.5)))*
               smoothstep(.12,.69,ridge+.34*thread);
 tint=mix(tint,vec3(2.25,1.31,.32),footHeat*clamp(emissionGain,0.,1.));
 fireColor=mix(fireColor,vec3(2.65,1.65,.39),footHeat);
 tint*=1-.26*smoothstep(.01,.14,age);
 tint=(tint*density+fireColor*emissionGain*burningSkin)/max(.001,density+burningSkin);
 density+=burningSkin;
 // Carbon-rich billows hang over the upper flare; gaps expose the fire
 // passing underneath, particularly on the downwind side of the vortex.
 float brow=3.14+.63*sin(a+.78)+.54*q.x+.38*cos(3*a-1.5*age);
 float sootNoise=columnNoise(vec3(q*2.6,h*2.75-age*2.3));
 float sootHeight=smoothstep(brow,brow+1.05,h+.63*(sootNoise-.5));
 float rim=r-radius-.18*max(0,h-brow);
 float sootSide=exp(-abs(rim-.31-.53*(sootNoise-.5))*3.2);
 float soot=(1-smoothstep(5.40,6.65,t))*surge*sootHeight*sootSide*smoothstep(.26,.69,sootNoise+.25*(tail-.5))*1.48;
 vec3 sootTint=mix(vec3(.085,.057,.045),vec3(.37,.135,.049),dustPatch*sootNoise);
 density*=chimney;
 tint=(tint*density+sootTint*soot)/max(.001,density+soot);
 density+=soot;
 }
#if defined(FGE_PROFILE_COLUMN)
 return vec4(tint,density);
#elif defined(FGE_PROFILE_FLOOR)
 return vec4(groundColor,ground*1.52);
#endif
 float total=density+ground*1.52;
 return vec4((tint*density+groundColor*ground*1.52)/max(total,.001),total);
 }
#undef columnNoise
#undef floorNoise
#undef FGE_CHEAP_NOISE
 // Sample density along the key light to shade overlapping ridges and rolling dust.
 float opticalDepth(vec3 p,float t){
 const vec3 sun=vec3(-.77,.52,-.37);
#if defined(FGE_PROFILE_SHADOW_ONE)
 return .24*dust(p+sun*.14,t,1.).a;
#elif defined(FGE_PROFILE_SHADOW_TWO)
 return .24*dust(p+sun*.14,t,1.).a+.45*dust(p+sun*.48,t,1.).a;
#else
 return .24*dust(p+sun*.14,t,1.).a+.45*dust(p+sun*.48,t,1.).a+.7*dust(p+sun*.98,t,1.).a;
#endif
 }

#undef sqrt
#undef pow
#undef saturate

vec4 sampleVolume(vec3 p, float time, float emission, float ds) {
    // Once the column, soot and dust envelopes have ended, only the fuel bed
    // and its fringe can contribute. Both height masks are zero above 0.84 m
    // (fringe tip <= 0.795 m plus 0.035 m fade). Keep all original ray steps.
    if (time >= 6.65 && p.y >= 0.84) return vec4(0.0);
#ifdef FGE_VORTEX_LOCAL_SHADING
    // Outside the floor plume retain a generous margin around the flaring column.
    float reach = p.y < 1.6 ? 4.8 : 1.9 + 0.47 * p.y;
    if (dot(p.xz, p.xz) > reach * reach || time >= 7.90) return vec4(0.0);
#endif
#ifdef FGE_PROFILE_MARCH
    return vec4(fract(p),0.001);
#endif
    vec4 field = dust(p, time, emission);
#ifdef FGE_VORTEX_LOCAL_SHADING
    field.rgb *= 0.66 + 0.51 * exp(-0.95 * max(field.a, 0.0));
#elif defined(FGE_PROFILE_FIXED_DENSITY)
    // Keep the computed extinction observable in RGB. All variants integrate
    // the full ray with the same low extinction, independent of that value.
    return vec4(vec3(field.a),0.001);
#elif defined(FGE_PROFILE_EXTINCTION)
    return vec4(vec3(1.0),field.a);
#elif !defined(FGE_PROFILE_NO_SHADOW)
    if (1.0 - exp(-field.a * ds) > 0.002) {
        field.rgb *= 0.54 + 0.64 * exp(-1.8 * opticalDepth(p, time));
    }
#endif
    return field;
}
