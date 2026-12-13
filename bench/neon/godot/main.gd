extends Node3D

var root := ProjectSettings.globalize_path("res://").path_join("..")
var film := OS.get_environment("STREET") == "film"
var shot := OS.get_environment("STREET") not in ["run","film"]
var capture: SubViewport
var stream: FileAccess
var frame := 0
var angle := -0.24
var omega := 0.08
var y_ball := 0.72
var speed := 3.8
var moving := {}
var camera := Camera3D.new()
var train := Node3D.new()
var rain := Node3D.new()

func texture(id: String) -> ImageTexture:
    var img := Image.load_from_file(root.path_join("assets/"+id+".png"))
    img.generate_mipmaps()
    return ImageTexture.create_from_image(img)

func attach(id: String, parent: Node3D):
    var data := FileAccess.get_file_as_bytes(root.path_join("assets/"+id+".bin"))
    var n := data.decode_u32(0)
    var floats := data.slice(8,8+n*44).to_float32_array()
    var pos := PackedVector3Array()
    var normal := PackedVector3Array()
    var uv := PackedVector2Array()
    var cols := PackedColorArray()
    for i in range(0,n*11,11):
        pos.append(Vector3(floats[i],floats[i+1],-floats[i+2]))
        normal.append(Vector3(floats[i+3],floats[i+4],-floats[i+5]))
        cols.append(Color(floats[i+6],floats[i+7],floats[i+8]))
        uv.append(Vector2(floats[i+9],floats[i+10]))
    var v := []
    v.resize(Mesh.ARRAY_MAX)
    v[Mesh.ARRAY_VERTEX]=pos
    v[Mesh.ARRAY_NORMAL]=normal
    v[Mesh.ARRAY_COLOR]=cols
    v[Mesh.ARRAY_TEX_UV]=uv
    v[Mesh.ARRAY_INDEX]=data.slice(8+n*44).to_int32_array()
    var mesh := ArrayMesh.new()
    mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,v)
    var mat := StandardMaterial3D.new()
    mat.vertex_color_use_as_albedo=true
    mat.cull_mode=BaseMaterial3D.CULL_DISABLED
    if id=="ground":
        mat.albedo_texture=texture("wet")
        mat.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
        mat.roughness=0.22
        mat.metallic=0.32
        mat.normal_enabled=true
        var bump := mat.albedo_texture.get_image()
        bump.bump_map_to_normal_map(1.3)
        mat.normal_texture=ImageTexture.create_from_image(bump)
        mat.normal_scale=0.35
        mat.texture_filter=BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
    elif id in ["blocks","ball","alloy","timber"]:
        mat.roughness=0.45
        if id!="ball":
            mat.albedo_texture=texture("stone" if id=="blocks" else id)
            mat.texture_filter=BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
            mat.roughness=0.33 if id=="alloy" else 0.69
            mat.metallic=0.47 if id=="alloy" else 0.02
            var detail := mat.albedo_texture.get_image()
            detail.bump_map_to_normal_map(0.63)
            mat.normal_enabled=true
            mat.normal_texture=ImageTexture.create_from_image(detail)
            mat.normal_scale=0.25
    else:
        mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
        if id=="signs":
            mat.albedo_texture=texture("atlas")
            mat.texture_filter=BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
        mat.albedo_color=Color(1.45,1.45,1.45) if id!="rain" else Color(0.44,0.44,0.44)
    if id=="cab" or id=="shuttle":
        var lacquer := ShaderMaterial.new()
        lacquer.shader=load("res://vehicle.gdshader")
        mesh.surface_set_material(0,lacquer)
    else:
        mesh.surface_set_material(0,mat)
    var instance := MeshInstance3D.new()
    instance.mesh=mesh
    instance.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED if id in ["blocks","alloy","timber"] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    parent.add_child(instance)
    if id!="ground" and id!="rain":
        var mirror := MeshInstance3D.new()
        mirror.mesh=mesh
        mirror.scale.y=-1
        mirror.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        parent.add_child(mirror)

func lamp(x,y,z,r,g,b,p):
    var light := OmniLight3D.new()
    light.position=Vector3(x,y,-z)
    light.omni_range=8
    light.light_color=Color(r,g,b).linear_to_srgb()
    light.light_energy=p*2.15
    light.shadow_enabled=z<17
    light.shadow_bias=0.045
    light.light_size=0.12
    add_child(light)

func _ready():
    Engine.max_fps=120
    if film:
        # Render into a private viewport. Avoid PNG encoding and presenting each capture.
        get_window().mode=Window.MODE_MINIMIZED
        capture=SubViewport.new()
        capture.size=Vector2i(1920,1080)
        capture.msaa_3d=Viewport.MSAA_2X
        capture.render_target_update_mode=SubViewport.UPDATE_ALWAYS
        add_child(capture)
        capture.add_child(camera)
        stream=FileAccess.open(OS.get_environment("STREET_RGBA"), FileAccess.WRITE)
        if stream==null:
            get_tree().quit(1)
            return
    else:
        add_child(camera)
    add_child(train)
    add_child(rain)
    camera.near=0.07
    camera.far=260
    camera.fov=rad_to_deg(1.225)
    camera.rotation.x=0.143
    var env := Environment.new()
    env.background_mode=Environment.BG_COLOR
    env.background_color=Color("12334c")
    env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color=Color("96b9e5")
    env.ambient_light_energy=1.37
    env.ssao_enabled=true
    env.ssao_radius=1.0
    env.ssao_intensity=2.0
    env.glow_enabled=true
    env.glow_blend_mode=Environment.GLOW_BLEND_MODE_ADDITIVE
    env.glow_hdr_threshold=0.41
    env.glow_hdr_scale=1.9
    env.glow_intensity=0.74
    env.glow_bloom=0.045
    env.volumetric_fog_enabled=true
    env.volumetric_fog_density=0.013
    env.volumetric_fog_length=52
    env.volumetric_fog_albedo=Color("92c3ef")
    env.volumetric_fog_emission=Color("18334f")
    env.volumetric_fog_ambient_inject=0.05
    env.tonemap_mode=Environment.TONE_MAPPER_ACES
    env.tonemap_exposure=0.98
    camera.environment=env
    for id in ["blocks","timber","alloy","glow","ground","signs"]:
        attach(id,self)
    for id in ["cab","shuttle","lantern","ball"]:
        var parent := Node3D.new()
        moving[id]=parent
        add_child(parent)
        attach(id,parent)
    attach("rain",rain)
    attach("train",train)
    lamp(-4.4,2.65,6.5,0.05,0.79,1.0,2.5)
    lamp(4.3,2.8,8,1,0.055,0.18,2.8)
    lamp(-4.3,2.8,14,1,0.27,0.04,2.2)
    lamp(4.1,2.5,16,0.04,0.5,1,2.7)
    lamp(-5.4,2.5,0.45,0.05,0.66,1,0.28)
    lamp(5.4,2.18,1.1,1,0.26,0.04,0.74)
    lamp(0,5.1,24,0.13,0.65,1,2.0)

func place(id: String, p: Vector3, rot: Vector3):
    var m := Transform3D(Basis.from_euler(Vector3(-rot.x,-rot.y,rot.z)),Vector3(p.x,p.y,-p.z))
    moving[id].get_child(0).transform=m
    moving[id].get_child(1).transform=m.scaled(Vector3(1,-1,1))

func _process(_delta):
    # Transform notifications have been flushed for the preceding tick.
    if film and frame>0:
        RenderingServer.force_draw(false)
        var img := capture.get_texture().get_image()
        if img == null or img.is_empty():
            get_tree().quit(1)
            return
        img.convert(Image.FORMAT_RGBA8)
        stream.store_buffer(img.get_data())
        if frame==240:
            stream.close()
            get_tree().quit()
    if frame>=240: return
    var t := 0.0 if shot else frame/60.0
    camera.position=Vector3(0,1.76,3.9+2*cos(t*0.8))
    if not shot and frame>0:
        omega+=(2.6*sin((frame-1)*0.061)-8.2*sin(angle)-0.58*omega)/60
        angle+=omega/60
        speed-=9.81/60
        y_ball+=speed/60
        if y_ball<=0.23:
            y_ball=0.23
            speed=-0.76*speed if speed < -0.23 else 0.0
    place("cab",Vector3(-4.7+2.95*t,5.45+0.21*sin(3*t),2.1+0.45*t),Vector3(0.05,-0.39,0.04*cos(3*t)))
    place("shuttle",Vector3(1.44,3.68+0.17*sin(2*t),8.5+7.6*t),Vector3(0.04,-1.57,0))
    place("lantern",Vector3(3.8,3.65,0.38),Vector3(0,0,angle))
    place("ball",Vector3(-2.4+0.89*t,y_ball,-1.28+0.53*t),Vector3(0,0,-3.86*t))
    train.position.x=12*sin(t*0.65)
    rain.position=Vector3(-0.35,-8,0)*fmod(t,1)
    if not shot and not film: print("frame ",frame," ",Time.get_ticks_usec()*1000)
    frame+=1
    if shot and frame==24:
        var img := get_viewport().get_texture().get_image()
        print(img.get_size(), " save=", img.save_png(root.path_join("debug/godot.png")))
        get_tree().quit()
    elif not film and frame>=240:
        get_tree().quit()
