mod VortexStudy {
    use fge::{Camera3d, Color, HeadlessRender, Mat4, Mesh3d, Num, Render, Scene3d, ShaderDoc, Vec2, Vec3}

    def n(i: Int32): Float64 = Int32.toFloat64(i)
    def rgb(r: Int32,g: Int32,b: Int32): Color = Color.rgb8(r,g,b)
    def polar(a: Float64,r: Float64,h: Float64): Vec3.Vec3 = Vec3.v3(r*Num.cos(a),h,r*Num.sin(a))
    def frac(x: Float64): Float64 = x-Float64.floor(x)
    def ramp(x: Float64): Float64 = {let k=Num.clamp01(x); k*k*(3.0-2.0*k)}

    /// Both edges are sampled along the path; UVs remain continuous across segments.
    def ribbon(edge: (Float64,Float64) -> Vec3.Vec3): Mesh3d.Mesh3d =
        let uv = (u,w) -> {x=u,y=w};
        let polygons = List.map(i -> {
            let a=n(i)/36.0;
            let b=n(i+1)/36.0;
            {points=edge(a,0.0) :: edge(b,0.0) :: edge(b,1.0) :: edge(a,1.0) :: Nil,
             uvs=uv(a,0.0) :: uv(b,0.0) :: uv(b,1.0) :: uv(a,1.0) :: Nil,color=rgb(255,255,255)}
        },List.range(0,36));
        match Mesh3d.fromTexturedPolygons(polygons) {
            case Ok(mesh) => mesh
            case Err(msg) => bug!(msg)
        }

    def material(t: Float64, seed: Int32, opacity: Float64, hot: Float64, card: Bool): Scene3d.Material3d =
        let f=ShaderDoc.Field.Fbm({scale=5.2,octaves=3,seed=seed});
        let noise=ShaderDoc.Field.Shift({dx=ShaderDoc.Field.Const(0.0-t*0.42),dy=ShaderDoc.Field.Const(0.13*t),of=f});
        let mask=if (card) ShaderDoc.Field.Disk({cx=0.5,cy=0.5,radius=0.12,feather=0.37})
                 else ShaderDoc.Field.Disk({cx=0.5,cy=0.5,radius=0.27,feather=0.24});
        let density=ShaderDoc.Field.Bin({op=ShaderDoc.BinOp.Mul,a=mask,b=noise});
        let opacityField=ShaderDoc.Field.Bin({op=ShaderDoc.BinOp.Mul,a=ShaderDoc.Field.Const(opacity),
            b=ShaderDoc.Field.Smoothstep({lo=0.09,hi=0.55,of=density})});
        let lo=Color.mix(rgb(64,56,55),rgb(182,42,6),hot);
        let mid=Color.mix(rgb(111,99,93),rgb(255,128,8),hot);
        let hi=Color.mix(rgb(182,171,156),rgb(255,243,148),hot);
        let shade=ShaderDoc.Shade.Gradient({field=density,stops=(0.0,lo) :: (0.42,mid) :: (0.68,hi) :: Nil});
        Scene3d.material({name="ribbon-plume",bindings=Nil,cycleRate=0.0,out=ShaderDoc.Out.Fill({shade=shade,alpha=opacityField})})
            |> Scene3d.withDoubleSided(true) |> Scene3d.withAlphaBlend(true)

    def strip(t: Float64, floorLayer: Bool, i: Int32): Scene3d.Instance3d =
        let life=ramp((6.15-t)/1.65);
        let hot=ramp((t-0.29)*2.3)*ramp((5.67-t)/1.2);
        let height=0.24+4.65*Num.clamp01((t-0.18)*0.78);
        let a0=n(i)*2.39996+2.8*t;
        let edge=(u,w) -> {
            let h=height*u;
            let wav=Num.sin(14.0*u+0.8*t+n(i));
            let a=a0-2.25*h+0.16*wav;
            if (floorLayer) {
                let r=(0.16+u*2.6)*ramp(t*3.0);
                polar(a0*0.68-3.3*u,r+(w-0.5)*0.46,0.045+w*(0.17+0.24*wav*wav))
            } else {
                let r=0.32+0.25*u+0.24*u*u+0.12*Num.cos(n(i))+0.08*wav;
                Vec3.add(polar(a+(w-0.5)*1.38,r,h+(w-0.5)*(0.30+0.31*u)),
                    Vec3.v3(0.17*u*Num.sin(h+t),0.23,0.17*u*Num.cos(h-t)))
            }
        };
        Scene3d.meshInstance(ribbon(edge),Mat4.identity())
            |> Scene3d.withMaterial(material(t,i+13,life*(if (floorLayer) 0.88 else 0.97),hot,false))

    def puff(mesh: Mesh3d.Mesh3d,t: Float64,i: Int32): Scene3d.Instance3d =
        let crown=i<12;
        let u=frac(n(i)*0.618+t*(if (crown) 0.27 else 0.13));
        let a=n(i)*2.4+t*(if (crown) 0.8 else 1.4);
        let rise=ramp((t-0.2)*0.78);
        let pos=if (crown) polar(a,0.27+0.68*u,(2.7+1.9*u)*rise+0.32)
                else polar(a,(0.72+u*1.38)*ramp(t*3.0),0.14+0.19*u);
        let size=if (crown) 0.64+0.61*u else 0.44+0.32*u;
        let hot=if (crown) 0.0 else ramp((t-0.4)*1.8)*ramp((5.8-t)*1.2);
        let opacity=(if (crown) 0.60*ramp((t-0.7)*0.8) else 0.85)*ramp(t*4.0)*ramp((6.55-t)/1.4);
        Scene3d.meshInstance(mesh,Mat4.trs(pos,Vec3.zero(),Vec3.v3(size,size*(if (crown) 0.92 else 0.57),1.0)))
            |> Scene3d.withMaterial(material(t,i+29,opacity,hot,true))

    def ember(t: Float64,i: Int32): List[Mesh3d.Polygon] =
        let speed=0.31+0.29*frac(n(i)*0.732);
        let u=frac(t*speed+n(i)*0.618);
        let point=k -> polar(n(i)*2.39996+k*8.6+t*0.35,(0.46+frac(n(i)*0.829))*(0.7+0.44*k),0.14+k*(2.8+2.3*frac(n(i)*0.353)));
        if(u>t*speed or t>6.2) Nil else VfxRoom.streak(rgb(240,113,16),point(Float64.max(0.0,u-0.027)),point(u),0.013*(1.0-u)*ramp((6.2-t)*1.1))

    pub def write(): Unit \ IO =
        let cfg={fontTtf="assets/Xolonium-Regular.ttf",scale=1,outDir="debug/vortex",frameW=640,frameH=360 | HeadlessRender.defaults()};
        let instanceOf=polys -> Scene3d.meshInstance(Mesh3d.fromPolygons(polys),Mat4.identity());
        let shell=instanceOf(VfxRoom.room());
        let card=VfxRoom.quad();
        foreach(frame <- List.range(0,222)){
            let time=n(frame)/30.0;
            let t=time-0.76;
            let rise=ramp(t/1.65);
            let az= -0.16+time*0.058;
            let radius=7.45+1.9*rise;
            let eye=polar(4.712389+az,radius,2.58+0.56*rise);
            let camera=Camera3d.camera(eye,0.0-az,Num.atan2(eye#y-(1.22+1.13*rise),radius),0.6806784);
            let base=Scene3d.scene(camera,cfg#design);
            let mark=Scene3d.meshInstance(card,Mat4.trs(Vec3.v3(0.0,0.015,0.0),Vec3.v3(1.5708,0.0,0.0),Vec3.v3(1.6,1.36,1.0)))
                  |> Scene3d.withMaterial(material(0.0,42,ramp(t-0.8)*0.56,0.0,true));
            let pieces=if(t<0.0){
                let path=u -> Vec3.v3(-4.4*(1.0-u),3.7-3.54*u,1.4*(1.0-u));
                instanceOf(VfxRoom.streak(rgb(242,133,12),path(Float64.max(0.0,time/0.76-0.35)),path(time/0.76),0.028)) :: Nil
            } else {
                let sparks=if(t<1.2) List.flatMap(VfxRoom.spark(t),List.range(0,90)) else Nil;
                let particles=instanceOf(List.append(sparks,List.flatMap(ember(t),List.range(0,120))));
                let sheets=if(t>6.15) Nil else List.append(List.map(strip(t,false),List.range(0,6)),List.map(strip(t,true),List.range(0,7)));
                particles :: mark :: List.append(sheets,List.map(puff(card,t),List.range(0,32)))
            };
            let env={ambient=rgb(255,255,255),hemisphere=0.0,background=Some(rgb(236,240,245)) | base#environment};
            let scene={instances=shell :: pieces,environment=env | base};
            HeadlessRender.renderPngSoft(cfg,Render.softSceneOf(_ -> None,Render.scene3d(Vec2.zero(),scene) :: Nil),Int32.toString(frame))
        }
}
