mod ElementalSurfaces {
    use fge::{Color, Mat4, Mesh3d, Num, Scene3d, ShaderDoc, ShaderJson, Vec2, Vec3}

    type alias Shot = { age = Float64, open = Float64, front = Float64, lift = Float64, fade = Float64 }
    type alias Crystal = { mesh = Mesh3d.Mesh3d, delay = Float64, retreat = Float64, x = Float64, z = Float64 }

    def ease(lo: Float64, hi: Float64, t: Float64): Float64 =
        let x = Num.clamp(0.0,1.0,(t-lo)/(hi-lo)); x*x*(3.0-2.0*x)

    def shot(tag: String, seconds: Float64): Shot =
        let age = seconds/3.6;
        let onset = if (tag == "water") 0.154 else if (tag == "ice") 0.144 else 0.164;
        let end = onset + (if (tag == "ice") 0.10 else 0.31);
        let bell = (center,width) -> {let k = (age-center)/width; Float64.exp(0.0-k*k)};
        {age = age, open = 0.07+0.93*ease(onset,end,age)+0.13*bell(end,if (tag == "ice") 0.061 else 0.14)+0.075*bell(end+0.19,0.071),
         front = ease(onset-0.035,0.82,age), lift = ease(onset+0.015,end+0.115,age),
         fade = ease(onset-0.07,onset+0.055,age)*(1.0-ease(if (tag=="water") 0.56 else if (tag=="ice") 0.73 else 0.64,0.975,age))}

    def noise(x: Float64,y: Float64,z: Float64): Float64 =
        let a=Num.fract(x*0.1031); let b=Num.fract(y*0.1030); let c=Num.fract(z*0.0973);
        let d=a*(b+33.33)+b*(c+33.33)+c*(a+33.33);
        Num.fract((a+b+2.0*d)*(c+d))

    def material(doc: String): Scene3d.Material3d =
        match Util.Json.parse(doc) |> Result.flatMap(ShaderJson.parse) {
            case Err(e) => bug!("ElementalSurfaces shader: ${e}")
            case Ok(spec) =>
                let ShaderDoc.Out.Fill(out) = spec#out;
                Scene3d.material({out = ShaderDoc.Out.Fill({shade = ShaderDoc.Shade.Solid(Color.rgb(0.0,0.0,0.0)),alpha = out#alpha}) | spec})
                |> Scene3d.withEmission(out#shade) |> Scene3d.withDoubleSided(true)
        }

    def wavePoint(x: Float64,u: Float64,t: Float64,c: Shot): Vec3.Vec3 =
        let end=1.0-ease(0.83,1.45,Float64.abs(x+0.08*Num.sin(t)));
        let crest=0.79+0.21*Num.cos(3.8*x-t*1.6)+0.09*Num.sin(x*12.0+t*1.9);
        let angle=0.0-1.54+u*(4.57+0.53*Num.sin(x*6.7-t)+0.25*Num.cos(x*15.0+2.1*t));
        let tear=u*u*u*(0.088*Num.sin(x*18.0-t*2.2)+0.045*Num.sin(x*35.0+t*4.2));
        let front=0.0-0.68+1.22*c#front+0.23*Num.sin(x*2.8+t*0.9);
        let z=front+end*((0.0-0.46)*Num.cos(angle)+0.12*x+0.14*u*u)+0.073*Num.sin(x*7.4+t+2.0*u)*u;
        let y=0.016+end*c#lift*(0.68*crest*(1.0+Num.sin(angle))+tear);
        Vec3.v3(x*1.1544,0.012+Float64.max(0.0,y)*0.75*c#fade,(0.0-z)*1.1544)

    def wave(meshIndices: Vector[Int32],white: Vector[Float64],t: Float64,c: Shot): Mesh3d.Mesh3d =
        let nx=64; let nu=18;
        let points=List.range(0,(nx+1)*(nu+1)) |> List.map(i -> {
            let x=(2.0*Int32.toFloat64(i-(i/(nx+1))*(nx+1))/Int32.toFloat64(nx)-1.0)*1.46*c#open;
            wavePoint(x,Int32.toFloat64(i/(nx+1))/Int32.toFloat64(nu),t,c)
        }) |> List.toVector;
        let at=(i,j) -> Vector.get(Num.clampInt(0,nx,i)+Num.clampInt(0,nu,j)*(nx+1),points);
        let normals=List.range(0,Vector.length(points)) |> List.map(k -> {
            let j=k/(nx+1); let i=k-j*(nx+1);
            let n=Vec3.cross(Vec3.sub(at(i,j+1),at(i,j-1)),Vec3.sub(at(i+1,j),at(i-1,j)));
            Vec3.mul(n,1.0/Float64.max(0.0000001,Num.sqrt(Vec3.dot(n,n))))
        });
        let flatten=vs -> vs |> List.flatMap(v -> v#x :: v#y :: v#z :: Nil) |> List.toVector;
        match Mesh3d.fromArrays({positions=flatten(Vector.toList(points)),normals=flatten(normals),colors=white,indices=meshIndices,skin=None}) {
            case Ok(m) => m
            case Err(e) => bug!("ElementalSurfaces.wave: ${e}")
        }

    def crystalShape(width: Float64,height: Float64,leanX: Float64,leanZ: Float64,angle: Float64): Mesh3d.Mesh3d =
        let at=(i: Int32,h: Float64,r: Float64) -> {
            let a=angle+Int32.toFloat64(i)*1.0471975512;
            Vec3.v3(width*r*Num.cos(a)+leanX*h*height,h*height,0.0-width*r*Num.sin(a)-leanZ*h*height)
        };
        let color = Color.rgb(1.0,1.0,1.0);
        List.range(0,6) |> List.flatMap(i -> {
            let j=i+1;
            {color=color,points=at(i,0.0,1.0)::at(j,0.0,1.0)::at(j,0.60,1.0)::at(i,0.60,1.0)::Nil} ::
            {color=color,points=at(i,0.60,1.0)::at(j,0.60,1.0)::at(j,1.0,0.06)::at(i,1.0,0.06)::Nil} :: Nil
        }) |> Mesh3d.fromPolygons

    def crystalSet(): List[Crystal] =
        let main={mesh=crystalShape(0.21,1.68,0.145,0.0-0.04,0.0),delay=0.162,retreat=0.77,x=0.0,z=0.0};
        main :: (List.range(0,8) |> List.flatMap(i -> {
            let id=Int32.toFloat64(i); let a=id*0.7853981634-0.45;
            let h1=noise(id,36.0,4.0); let h2=noise(id,7.0,36.0);
            let r=0.34+0.38*h1; let w=0.112+0.095*h1; let h=0.56+0.76*h2;
            let lx=Num.cos(a)*(0.24+0.30*h2); let lz=Num.sin(a)*(0.24+0.30*h2);
            let shard={mesh=crystalShape(w,h,lx,lz,a+2.0*h1),delay=0.14+0.04*h2,retreat=0.73+0.06*h2,x=Num.cos(a)*r,z=0.0-Num.sin(a)*r};
            shard :: {mesh=crystalShape(w*0.59,h*0.55,lx+0.22,lz,a+2.0*h1),x=shard#x+1.28*w*Num.cos(a),z=shard#z-1.28*w*Num.sin(a) | shard} :: Nil
        }))

    def stoneMesh(): Mesh3d.Mesh3d =
        let pairs=(1.0,0.54)::(0.54,1.0)::(-0.54,1.0)::(-1.0,0.54)::(-1.0,-0.54)::(-0.54,-1.0)::(0.54,-1.0)::(1.0,-0.54)::Nil;
        let color=Color.rgb(1.0,1.0,1.0);
        let signs=1.0 :: -1.0 :: Nil;
        let faces=List.range(0,3) |> List.flatMap(axis -> signs |> List.map(sign -> {
            let points=pairs |> List.map(match (x,y) -> if(axis==0) Vec3.v3(sign,x,y) else if(axis==1) Vec3.v3(x,sign,y) else Vec3.v3(x,y,sign));
            {points=points,color=color}
        }));
        let corners=signs |> List.flatMap(x -> signs |> List.flatMap(y -> signs |> List.map(z ->
            {color=color,points=Vec3.v3(x*0.54,y,z)::Vec3.v3(x,y*0.54,z)::Vec3.v3(x,y,z*0.54)::Nil})));
        Mesh3d.fromPolygons(List.append(faces,corners))

    def crystalItems(shards: List[Crystal],mat: Scene3d.Material3d,c: Shot): List[Scene3d.Instance3d] =
        shards |> List.filterMap(s -> {
            let grow=ease(s#delay,s#delay+0.13,c#age)*(1.0-ease(s#retreat,0.99,c#age));
            if (grow<0.01) None else {
                let w=0.98*(0.28+0.72*grow);
                let radius=0.98*(0.62+0.38*c#open);
                let world=Mat4.mul(Mat4.translate(Vec3.v3(radius*s#x,0.005,radius*s#z)),Mat4.scale(Vec3.v3(w,1.12*grow,w)));
                Some(Scene3d.meshInstance(s#mesh,world) |> Scene3d.withMaterial(mat))
            }
        })

    def stoneItems(mesh: Mesh3d.Mesh3d,mat: Scene3d.Material3d,c: Shot): List[Scene3d.Instance3d] =
        List.range(0,9) |> List.filterMap(i -> {
            let id=Int32.toFloat64(i); let phase=id/8.0; let a=phase*6.283185307-0.45;
            let h1=noise(id,119.0,4.0); let h2=noise(id,7.0,119.0);
            let delay=0.12+phase*0.34;
            let grow=ease(delay,delay+0.13,c#age)*(1.0-ease(0.73+0.06*h2,0.99,c#age));
            if (grow<0.01) None else {
                let arc=Num.sin(3.14159265*Num.clamp(0.0,1.0,(c#age-delay)/0.72));
                let w=(0.112+0.095*h1)*(0.28+0.72*grow);
                let h=(0.56+0.76*h2)*grow;
                let center=Vec3.v3((phase-0.5)*2.37, (0.12+(0.27+0.33*h2)*arc)*grow,0.0-0.29*Num.sin(a*1.4)-0.48*(c#front-0.5));
                let local=Mat4.mul(Mat4.rotateZ((h1-0.5)*1.5+arc*0.64), Mat4.mul(Mat4.rotateY(a+arc*0.55),Mat4.scale(Vec3.v3(w*1.48,h*(0.25+0.07*h1),w*1.20))));
                let world=Mat4.mul(Mat4.scale(Vec3.v3(1.1544,0.7725,1.1544)),Mat4.mul(Mat4.translate(center),local));
                Some(Scene3d.meshInstance(mesh,world) |> Scene3d.withMaterial(mat))
            }
        })
    def waterMaterial(): Scene3d.Material3d =
        material(
            "{\"version\":2,\"name\":\"water-surface\",\"shared\":[" +
            "[\"face\",\"saturate(0.48 - 0.31 * normal.x + 0.435 * normal.y - 0.195 * normal.z)\"]" +
            ",[\"rim\",\"pow(saturate(1.0 - abs(normal.x * 0.325 + normal.y * 0.289 - normal.z * 0.900)), 2.4)\"]" +
            ",[\"spark\",\"pow(abs(0.15 * normal.x - 0.64 * normal.y + 0.75 * normal.z), 12.0)\"]" +
            ",[\"grain\",\"fbm(world.xy * 8.0 + world.zy * 3.0, octaves: 3, scale: 1.0, seed: 4)\"]" +
            ",[\"swell\",\"0.6 * face + 0.41 * rim + (grain - 0.5) * 0.33\"]" +
            ",[\"foam\",\"smoothstep(0.37, 0.65, world.y) * smoothstep(0.40, 0.71, grain)\"]" +
            ",[\"flash\",\"saturate(foam + spark * (0.2 + 0.8 * grain) + rim * 0.74 + smoothstep(0.49, 0.68, grain) * 0.48)\"]" +
            "],\"out\":{\"kind\":\"fill\",\"shade\":\"rgb(mix(mix(sceneColor(refraction: 0.0, dx: normal.x * 0.019, dy: normal.y * 0.011).r,0.035 + 0.56 * swell,0.80), 0.86, flash), mix(mix(sceneColor(refraction: 0.0, dx: normal.x * 0.019, dy: normal.y * 0.011).g,0.32 + 0.67 * swell,0.80), 0.98, flash), mix(mix(sceneColor(refraction: 0.0, dx: normal.x * 0.019, dy: normal.y * 0.011).b,0.37 + 0.64 * swell,0.80), 1.0, flash))\",\"alpha\":1}}")

    def iceMaterial(): Scene3d.Material3d =
        material(
            "{\"version\":2,\"name\":\"ice-surface\",\"shared\":[" +
            "[\"face\",\"saturate(0.48 - 0.31 * normal.x + 0.435 * normal.y - 0.195 * normal.z)\"]" +
            ",[\"rim\",\"pow(saturate(1.0 - abs(normal.x * 0.325 + normal.y * 0.289 - normal.z * 0.900)), 2.4)\"]" +
            ",[\"spark\",\"pow(abs(0.15 * normal.x - 0.64 * normal.y + 0.75 * normal.z), 12.0)\"]" +
            ",[\"grain\",\"fbm(world.xy * 8.0 + world.zy * 3.0, octaves: 3, scale: 1.0, seed: 4)\"]" +
            ",[\"crack\",\"(1.0 - smoothstep(0.025, 0.135, abs(sin(world.y * 17.0 + world.x * 21.0 + 2.4 * grain)))) * smoothstep(0.39, 0.69, grain)\"]" +
            ",[\"value\",\"saturate(0.20 + face * 0.51 + rim * 0.36 + 0.09 * grain)\"]" +
            ",[\"gleam\",\"saturate(0.63 * crack + 0.65 * spark + rim * 0.42 + 0.25 * (1.0 - smoothstep(0.05, 0.25, world.y)))\"]" +
            "],\"out\":{\"kind\":\"fill\",\"shade\":\"rgb(mix(0.018 + 0.62 * value, 0.92, gleam), mix(0.19 + 0.77 * value, 1.0, gleam), mix(0.42 + 0.58 * value, 1.0, gleam))\",\"alpha\":1}}")

    def earthMaterial(): Scene3d.Material3d =
        material(
            "{\"version\":2,\"name\":\"earth-surface\",\"shared\":[" +
            "[\"face\",\"saturate(0.48 - 0.31 * normal.x + 0.435 * normal.y - 0.195 * normal.z)\"]" +
            ",[\"rim\",\"pow(saturate(1.0 - abs(normal.x * 0.325 + normal.y * 0.289 - normal.z * 0.900)), 2.4)\"]" +
            ",[\"spark\",\"pow(abs(0.15 * normal.x - 0.64 * normal.y + 0.75 * normal.z), 12.0)\"]" +
            ",[\"grain\",\"fbm(world.xy * 8.0 + world.zy * 3.0, octaves: 3, scale: 1.0, seed: 4)\"]" +
            ",[\"layers\",\"fbm(vec2(world.x * 10.0 - world.z * 7.0, world.y * 45.0), octaves: 3, scale: 1.0, seed: 11)\"]" +
            ",[\"seam\",\"(1.0 - smoothstep(0.009, 0.047, abs(fract(world.y * 3.6 + world.x * 0.48 - world.z * 0.29 + 0.115 * grain) - 0.52))) * (0.20 + 0.80 * grain)\"]" +
            "],\"out\":{\"kind\":\"fill\",\"shade\":\"rgb(mix(0.09 + face * 0.37 + layers * 0.19, 1.0, seam), mix(0.075 + face * 0.27 + layers * 0.17, 0.77, seam), mix(0.065 + face * 0.13 + layers * 0.10, 0.47, seam))\",\"alpha\":1}}")

    def chips(tag: String,mat: Scene3d.Material3d,t: Float64,c: Shot): List[Scene3d.Instance3d] =
        let intensity=ease(0.14,0.23,c#age)*(1.0-ease(0.57,0.98,c#age));
        if(intensity<0.005) Nil else {
            let count=if(tag=="water") 165 else 88;
            let uvs=Vec2.v2(0.0,0.0)::Vec2.v2(1.0,0.0)::Vec2.v2(1.0,1.0)::Vec2.v2(0.0,1.0)::Nil;
            let faces=List.range(0,count) |> List.filterMap(i -> {
                let id=Int32.toFloat64(i); let v=noise(id,7.3,41.0); let w=noise(id,4.22,8.0);
                let age=Num.fract(t*(0.58+0.43*w)+noise(id,9.1,3.0));
                let p=if(tag=="water") {
                    let x=(v-0.5)*2.63;
                    let crest=(1.0-ease(0.83,1.45,Float64.abs(x)))*(0.79+0.21*Num.cos(3.8*x-t*1.6)+0.09*Num.sin(x*12.0+t*1.9));
                    Vec3.v3((x+0.16*age*Num.sin(v*6.28))*1.1544,0.03+0.75*Float64.max(0.0,0.10+c#lift*crest*(0.89+0.68*Num.sin(age*3.14159))-0.28*age),
                        (0.68-1.22*c#front-0.23*Num.sin(x*2.8+t*0.9)-age*0.51)*1.1544)
                } else if(tag=="ice") {
                    let r=(0.17+(0.46+0.83*w)*age)*c#open;
                    let a=v*6.2831853+age*0.57;
                    Vec3.v3(r*Num.cos(a),0.04+1.09*age*(0.4+0.93*v),0.0-r*Num.sin(a))
                } else Vec3.v3((v-0.5)*2.70,0.05+Num.sin(3.14159*age)*(0.13+0.48*w),0.63-1.22*c#front-0.16*Num.cos(7.0*v)-age*(0.19+0.48*w));
                let pulse=Num.sin(3.14159*age);
                let size=(if(tag=="water") 0.0065+0.013*w*w else 0.005+0.010*w)*intensity*pulse;
                if(size<0.002) None else {
                    let a=v*6.2831853+t*(w-0.5)*3.1;
                    let right=Vec3.v3(Num.cos(a)*size,Num.sin(a)*size,0.0);
                    let up=Vec3.v3(0.0-Num.sin(a)*size*1.65,Num.cos(a)*size*1.65,0.0);
                    let points=Vec3.sub(Vec3.sub(p,right),up)::Vec3.sub(Vec3.add(p,right),up)::Vec3.add(Vec3.add(p,right),up)::Vec3.add(Vec3.sub(p,right),up)::Nil;
                    Some({points=points,uvs=uvs,color=Color.rgb(1.0,1.0,1.0)})
                }
            });
            if(List.isEmpty(faces)) Nil else match Mesh3d.fromTexturedPolygons(faces) {
                case Err(e) => bug!("ElementalSurfaces.chips: ${e}")
                case Ok(mesh) => (Scene3d.meshInstance(mesh,Mat4.identity()) |> Scene3d.withMaterial(mat) |> Scene3d.withInstanceCastShadows(false))::Nil
            }
        }

    def groundDoc(tag: String): String =
        match tag {
            case "water" => "{\"version\":2,\"name\":\"wave-ripples\",\"shared\":[[\"dist\",\"sqrt((uv.x - 0.5) * (uv.x - 0.5) + (uv.y - 0.5) * (uv.y - 0.5)) * 3.8\"],[\"grain\",\"fbm(uv * 7.0, octaves: 3, scale: 1.0, seed: 17)\"],[\"angleU\",\"angle(uv, cx: 0.5, cy: 0.5) * 6.283\"],[\"rad\",\"dist + 0.09 * grain\"],[\"front\",\"0.10 + 1.45 * param.front\"],[\"rip\",\"dist - front\"],[\"band\",\"pow(0.5 + 0.5 * cos(rip * 47.0 + 0.8 * sin(angleU * 5.0) + 0.8 * grain),6.0) * (1.0 - smoothstep(0.03,0.38, abs(rip)))\"]],\"out\":{\"kind\":\"fill\",\"shade\":\"mix(#206579,#91dbe2,band)\",\"alpha\":\"param.fade * ((1.0 - smoothstep(0.0,1.40,dist)) * 0.52 + (0.20 + 0.65 * grain) * band)\"}}"
            case "ice" => "{\"version\":2,\"name\":\"fracture-ground-ice\",\"shared\":[[\"dist\",\"sqrt((uv.x - 0.5) * (uv.x - 0.5) + (uv.y - 0.5) * (uv.y - 0.5)) * 3.8\"],[\"grain\",\"fbm(uv * 7.0, octaves: 3, scale: 1.0, seed: 17)\"],[\"angleU\",\"angle(uv, cx: 0.5, cy: 0.5) * 6.283\"],[\"rad\",\"dist + 0.09 * grain\"],[\"front\",\"0.10 + 1.45 * param.front\"],[\"vein\",\"abs(sin(angleU * 6.0 + 0.38 * sin(rad * 11.0 + angleU) + 0.9 * grain)) * max(0.20,rad)\"],[\"fissure\",\"(1.0 - smoothstep(0.004,0.04,vein)) * smoothstep(0.05,0.25,rad) * (1.0 - smoothstep(0.8, 1.15, rad / front))\"]],\"out\":{\"kind\":\"fill\",\"shade\":\"mix(#437790,#99d4ef,fissure)\",\"alpha\":\"param.fade * ((1.0 - smoothstep(0.12,1.35,dist)) * (0.12 + 0.33 * grain) + fissure * 0.9)\"}}"
            case _ => "{\"version\":2,\"name\":\"fracture-ground-earth\",\"shared\":[[\"dist\",\"sqrt((uv.x - 0.5) * (uv.x - 0.5) + (uv.y - 0.5) * (uv.y - 0.5)) * 3.8\"],[\"grain\",\"fbm(uv * 7.0, octaves: 3, scale: 1.0, seed: 17)\"],[\"angleU\",\"angle(uv, cx: 0.5, cy: 0.5) * 6.283\"],[\"rad\",\"dist + 0.09 * grain\"],[\"front\",\"0.10 + 1.45 * param.front\"],[\"vein\",\"abs(sin(angleU * 6.0 + 0.38 * sin(rad * 11.0 + angleU) + 0.9 * grain)) * max(0.20,rad)\"],[\"fissure\",\"(1.0 - smoothstep(0.004,0.04,vein)) * smoothstep(0.05,0.25,rad) * (1.0 - smoothstep(0.8, 1.15, rad / front))\"]],\"out\":{\"kind\":\"fill\",\"shade\":\"mix(#856546,#f1be80,fissure)\",\"alpha\":\"param.fade * ((1.0 - smoothstep(0.12,1.35,dist)) * (0.12 + 0.33 * grain) + fissure * 0.9)\"}}"
        }

    def chipsDoc(tag: String): String =
        match tag {
            case "water" => "{\"version\":2,\"name\":\"flying-chip-water\",\"shared\":[[\"r\",\"radial(uv) * 2.0\"]],\"out\":{\"kind\":\"fill\",\"shade\":\"mix(#447c9e,#e7ffff,smoothstep(0.2,0.8,uv.y))\",\"alpha\":\"1.0 - smoothstep(0.55,1.0,r)\"}}"
            case "ice" => "{\"version\":2,\"name\":\"flying-chip-ice\",\"shared\":[[\"r\",\"radial(uv) * 2.0\"]],\"out\":{\"kind\":\"fill\",\"shade\":\"mix(#6fabbf,#e0faff,smoothstep(0.2,0.8,uv.y))\",\"alpha\":\"1.0 - smoothstep(0.55,1.0,r)\"}}"
            case _ => "{\"version\":2,\"name\":\"flying-chip-earth\",\"shared\":[[\"r\",\"radial(uv) * 2.0\"]],\"out\":{\"kind\":\"fill\",\"shade\":\"mix(#65402d,#ffcf82,smoothstep(0.2,0.8,uv.y))\",\"alpha\":\"1.0 - smoothstep(0.55,1.0,r)\"}}"
        }
    def groundQuad(): Mesh3d.Mesh3d =
        let p = Vec3.v3(-2.14,0.007,-2.14)::Vec3.v3(-2.14,0.007,2.14)::Vec3.v3(2.14,0.007,2.14)::Vec3.v3(2.14,0.007,-2.14)::Nil;
        let uv = Vec2.v2(0.0,0.0)::Vec2.v2(0.0,1.0)::Vec2.v2(1.0,1.0)::Vec2.v2(1.0,0.0)::Nil;
        match Mesh3d.fromTexturedPolygons({points=p,uvs=uv,color=Color.rgb(1.0,1.0,1.0)}::Nil) {
            case Ok(mesh) => mesh
            case Err(e) => bug!("ElementalSurfaces.groundQuad: ${e}")
        }

    pub def prepare(tag: String): Float64 -> List[Scene3d.Instance3d] =
        let body = prepareBody(tag);
        let chipMat=material(chipsDoc(tag)) |> Scene3d.withAlphaBlend(true);
        let groundMat=material(groundDoc(tag)) |> Scene3d.withAlphaBlend(true);
        let ground=groundQuad();
        t -> {
            let c=shot(tag,t);
            let ring = if(c#fade<0.001) Nil else {
                let mat=Scene3d.withParams(Map#{"fade" => c#fade,"front" => c#front},groundMat);
                (Scene3d.meshInstance(ground,Mat4.identity()) |> Scene3d.withMaterial(mat) |> Scene3d.withInstanceCastShadows(false))::Nil
            };
            List.append(ring,List.append(body(t),chips(tag,chipMat,t,c)))
        }

    def prepareBody(tag: String): Float64 -> List[Scene3d.Instance3d] =
        match tag {
            case "water" =>
                let nx=64; let nu=18;
                let white=List.range(0,(nx+1)*(nu+1)*3) |> List.map(_ -> 1.0) |> List.toVector;
                let indices=List.range(0,nx*nu) |> List.flatMap(k -> {
                    let a=k+(k/nx); let b=a+1; let c=a+nx+1; let d=c+1;
                    a::c::b::b::c::d::Nil
                }) |> List.toVector;
                let mat=waterMaterial();
                t -> {let c=shot("water",t);
                      if(c#fade<0.005) Nil else (Scene3d.meshInstance(wave(indices,white,t,c),Mat4.identity()) |> Scene3d.withMaterial(mat))::Nil}
            case "ice" =>
                let shapes=crystalSet(); let mat=iceMaterial();
                t -> crystalItems(shapes,mat,shot("ice",t))
            case "earth" =>
                let mesh=stoneMesh(); let mat=earthMaterial();
                t -> stoneItems(mesh,mat,shot("earth",t))
            case _ => _ -> Nil
        }

    pub def instances(tag: String,t: Float64): List[Scene3d.Instance3d] = prepare(tag)(t)
}
