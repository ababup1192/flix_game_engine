use fge::{App, Camera3d, Color, LoadProgress, Mat4, Mesh3d, PostStack, Render, Scene3d, ShaderDoc, Texture3d, Vec2, Vec3}
import java.nio.ByteBuffer
import java.nio.ByteOrder

// This cut loads its own textures so normal benchmark runs need no Cycles assets.
def noonData(file: String): Vector[Int8] \ Fs.FileRead =
    match Fs.FileRead.readBytes("assets/noon" + file) {
        case Err(_) => bug!("Run ./prepare-noon.sh first. Missing noon${file}")
        case Ok(bytes) => bytes
    }

def noonTexture(file: String): Texture3d.Texture3d \ Fs.FileRead + LoadProgress + IO =
    let bytes = noonData(file);
    let decoded = if (String.endsWith({suffix=".hdr"},file)) Texture3d.decodeHdr(bytes)
        else Texture3d.decodeUsing(LoadProgress.imageDecoder(),bytes);
    match decoded {
        case Ok(tex) => tex
        case Err(reason) => bug!("noon${file}: ${reason}")
    }

def noonShell(atlas: String, irradiance: String): Scene3d.Instance3d \ Fs.FileRead + IO =
    let b = ByteBuffer.wrap(noonData("-shell.uv2")).order(ByteOrder.LITTLE_ENDIAN);
    let uv2 = Vector.range(0,b.capacity()/4) |> Vector.map(i -> Float32.toFloat64(b.getFloat(i*4)));
    let m = match Mesh3d.withUvs2(uv2, mesh("noon-shell")) {
        case Ok(x) => x
        case Err(reason) => bug!("Lightmap: ${reason}")
    };
    let mat = Scene3d.texturedMaterial(atlas, ShaderDoc.FilterMode.Linear)
        |> Scene3d.withMaxMipLevels(4) |> Scene3d.withDoubleSided(true);
    Scene3d.meshInstance(m, Mat4.identity()) |> Scene3d.withMaterial(mat)
        |> Scene3d.withLightmap({intensity=1.36, maxLevels=3 | Scene3d.lightmap(irradiance)})

def noonStack(): PostStack.Stack =
    PostStack.preset(PostStack.Preset.SunnyCity)
        |> PostStack.withQuality(PostStack.Quality.Fixed({bloomScale=0.5,blurTaps=48}))
        |> PostStack.withExposure(0.39)
        |> PostStack.withAmbientOcclusion(Some({gtao=true,radius=0.29,intensity=1.07,taps=16 | PostStack.ambientOcclusion()}))
        |> PostStack.withBloom(Some({threshold=0.88,size=0.029,smoothness=0.22,strength=0.48 | PostStack.bloom()}))
        |> PostStack.withDepthOfField(Some(PostStack.DepthOfField.Physical({focusDistance=9.85,fStop=0.98})))
        |> PostStack.withColorGrade(Some({contrast=21.0,temperature= -6.0,lift=Color.rgb(0.982,0.994,1.003),gamma=Color.rgb(0.975,0.99,1.02),saturation=1.02 | PostStack.colorGrade()}))
        |> PostStack.withFxaa(false)
        |> PostStack.withVignette(Some({strength=0.36 | PostStack.vignette()}))

def noon(wide: Bool): App.App[Int32, IO] \ Fs.FileRead + LoadProgress + IO =
    let atlas = noonTexture(".png");
    let lettering = noonTexture("-type.png");
    let fog = noonTexture("-fog.png");
    let lm = noonTexture("-light.hdr");
    let probe = noonTexture("-probe.hdr");
    let name = Texture3d.name(atlas);
    let id = Mat4.identity();
    let wear = noonTexture("-wear.png");
    let mr = noonTexture("-mr.png");
    let solid = Scene3d.texturedMaterial(Texture3d.name(wear),ShaderDoc.FilterMode.Linear)
        |> Scene3d.withWrap(Scene3d.Wrap.Repeat) |> Scene3d.withMaxMipLevels(6);
    let pbr = (m,r) -> solid |> Scene3d.withMetallicRoughness(m,r)
        |> Scene3d.withMetallicRoughnessTexture(Texture3d.name(mr));
    let shell = noonShell(name,Texture3d.name(lm));
    let objects = shell ::
        build("noon-matte",pbr(0.0,1.0))(id) ::
        build("noon-metal",pbr(0.81,0.31))(id) ::
        build("noon-enamel",pbr(0.09,0.45))(id) ::
        build("noon-tile",Scene3d.texturedMaterial(name,ShaderDoc.FilterMode.Linear)
            |> Scene3d.withMaxMipLevels(4) |> Scene3d.withMetallicRoughness(0.02,0.57))(id) ::
        build("noon-rooms",litPanel(name,0.46))(id) ::
        build("noon-signs",litPanel(Texture3d.name(lettering),0.86))(id) ::
        build("noon-lamps",lamps() |> Scene3d.withEmissionIntensity(2.15))(id) ::
        build("noon-fog",litPanel(Texture3d.name(fog),1.04)
            |> Scene3d.withMaxMipLevels(1) |> Scene3d.withAlphaBlend(true))(id) :: Nil;
    let eye = if (wide) Vec3.v3(0.0,1.26,3.34) else Vec3.v3(0.0,1.34,0.0);
    let pitch = if (wide) -0.057 else -0.026;
    let fov = if (wide) 0.973 else 0.54;
    let camera = {near=0.09, far=52.0 | Camera3d.camera(eye,0.0,pitch,fov)};
    let scene = Scene3d.scene(camera,Vec2.v2(1920.0,1080.0));
    let sun = {intensity=4.4,color=Color.rgb(1.0,0.94,0.82),
        shadow=Some({distance=31.0,casterReach=30.0,bias=0.006,normalBias=0.36,softness=0.008,strength=1.0 | Scene3d.directionalShadow()})
        | Scene3d.directionalLight(Vec3.v3(-0.19,-1.0,-0.45))};
    let sky = {ambient=Color.rgb(0.228,0.294,0.368),hemisphere=0.18,background=Some(Color.rgb(0.81,0.85,0.92)) | scene#environment};
    let spec = Scene3d.environmentMap(probe)
        |> Scene3d.withEnvironmentIntensity(0.47)
        |> Scene3d.withEnvironmentBox({center=Vec3.v3(0.0,1.65,7.0),min=Vec3.v3(-2.3,0.0,0.0),max=Vec3.v3(2.3,9.0,22.0)});
    let lamp = (x,y,z,p) -> {color=Color.rgb(1.0,0.75,0.49),intensity=p | Scene3d.pointLight(Vec3.v3(x,y,z),2.36)};
    let lights = lamp(1.24,2.075,7.12,2.17) :: lamp(1.32,2.17,9.16,1.42) ::
        lamp(-1.99,2.14,5.88,0.92) :: lamp(-0.1,2.33,19.7,2.2) ::
        lamp(0.73,1.39,5.6,0.51) :: lamp(-0.8,1.38,2.95,0.27) :: Nil;
    let cmd = {instances=objects,directionalLight=Some(sun),environment=sky,pointLights=lights,
        environmentMap=Some(spec),textures=wear :: mr :: atlas :: lettering :: fog :: lm :: probe :: Nil | scene};
    let stack = noonStack();
    App.make(-1)
        |> App.addSystem((_,i) -> checked_ecast(i+1))
        |> App.quitWhen((_,i) -> checked_ecast(i>=7))
        |> App.withView((_,_) -> checked_ecast(Render.scene3d(Vec2.zero(),cmd) :: Nil))
        |> App.withPostStack(i -> checked_ecast(stack |> PostStack.withTemporal({
            previous=if (i > 0) Some(camera) else None, frame=Int32.max(0,i),
            pixels=scene#size,historyWeight=0.73,shutter=0.0,protectNear=0.0
        })))
