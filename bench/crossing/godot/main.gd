extends Node3D

var root := ProjectSettings.globalize_path("res://").path_join("..")
var mode := OS.get_environment("STREET")
var alley := mode in ["alley","walk","stroll"]
var film := mode in ["film","walk"]
var shot := not film and mode not in ["run","stroll"]
var elapsed := 0.0
var capture: SubViewport
var stream: FileAccess
var frame := 0
var camera := Camera3D.new()
var tracks := PackedFloat32Array()
var people := 0
var batches := []
var signals := []
var beams := []

func texture(id: String) -> ImageTexture:
    var img := Image.load_from_file(root.path_join("assets/"+id+".png"))
    img.generate_mipmaps()
    return ImageTexture.create_from_image(img)

func load_mesh(id: String, actor := false) -> ArrayMesh:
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
    if alley:
        mat.texture_filter=BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
        mat.roughness=0.76
        if id=="lane":
            mat.albedo_texture=texture("lane")
            var height := mat.albedo_texture.get_image()
            height.bump_map_to_normal_map(0.82)
            mat.normal_enabled=true
            mat.normal_texture=ImageTexture.create_from_image(height)
            mat.normal_scale=0.38
        elif id=="metal":
            mat.albedo_texture=texture("alloy")
            mat.metallic=0.22
            mat.roughness=0.42
        elif id=="bulbs":
            mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
            mat.albedo_color=Color(1.8,1.8,1.8)
        elif id=="mist":
            mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
            mat.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
            mat.albedo_texture=texture("mist")
            mat.albedo_color=Color(1.12,1.12,1.12,0.33)
        else:
            mat.albedo_texture=texture("shops" if id=="shops" else "lane")
            mat.emission_enabled=true
            mat.emission_texture=mat.albedo_texture
            mat.emission_energy_multiplier=0.46
            mat.metallic_specular=0.12
            mat.roughness=0.48
    elif id=="ground":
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
    elif id in ["blocks","alloy"]:
        mat.albedo_texture=texture("stone" if id=="blocks" else id)
        mat.texture_filter=BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
        mat.roughness=0.33 if id=="alloy" else 0.69
        mat.metallic=0.47 if id=="alloy" else 0.02
        var detail := mat.albedo_texture.get_image()
        detail.bump_map_to_normal_map(0.63)
        mat.normal_enabled=true
        mat.normal_texture=ImageTexture.create_from_image(detail)
        mat.normal_scale=0.25
    elif actor:
        mat.roughness=0.31 if id.begins_with("car") else 0.67
    else:
        mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
        if id in ["signs","fascia","facade"]:
            mat.albedo_texture=texture("atlas" if id=="signs" else id)
            mat.texture_filter=BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
        mat.albedo_color=Color(1.14,1.14,1.14)
    mesh.surface_set_material(0,mat)
    return mesh

func attach(id:String,parent:Node3D):
    var mesh := load_mesh(id)
    var instance := MeshInstance3D.new()
    instance.mesh=mesh
    instance.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED if id in ["blocks","alloy"] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    parent.add_child(instance)
    if alley:
        if id!="mist":
            instance.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
    elif id!="ground":
        var mirror := MeshInstance3D.new()
        mirror.mesh=mesh
        mirror.scale.y=-1
        mirror.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        parent.add_child(mirror)

func lamp(x,y,z,r,g,b,p,radius) -> OmniLight3D:
    var light := OmniLight3D.new()
    light.position=Vector3(x,y,-z)
    light.omni_range=radius
    light.light_color=Color(r,g,b).linear_to_srgb()
    light.light_energy=p*4.5
    light.light_size=0.12
    add_child(light)
    return light

func group(id:String,part:int):
    var file := "walk" if part in [1,2,3,4] else id
    var data := FileAccess.get_file_as_bytes(root.path_join("assets/"+file+".route"))
    var mesh := MultiMesh.new()
    mesh.transform_format=MultiMesh.TRANSFORM_3D
    mesh.mesh=load_mesh(id,true)
    mesh.instance_count=data.decode_u32(0)
    var item := MultiMeshInstance3D.new()
    item.multimesh=mesh
    item.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
    add_child(item)
    var buf := PackedFloat32Array()
    buf.resize(mesh.instance_count*12)
    batches.append([mesh,part,data.slice(4).to_float32_array(),buf])

func distance(u:float) -> float:
    return 0.0 if u<0 else (2.5*u*u if u<2 else 10*(u-1))

const SWING := [0.0,0.49,-0.49,-0.36,0.36,0.0]
func pose(mesh:MultiMesh,part:int,a:PackedFloat32Array,buf:PackedFloat32Array,t:float):
    var offset := 4*people*roundi(t*30)
    var pivot := 0.0 if part in [0,5] else (0.83 if part<=2 else 1.385)
    for j in mesh.instance_count:
        var i := 9*j
        var u := t-a[i+7]
        var scale_factor := a[i+5]
        var track := offset+4*int(a[i+6])
        var step := 0.0 if part==5 else tracks[track+3]
        var yaw := a[i+4] if part==5 else tracks[track+2]
        var cy := cos(yaw)*scale_factor
        var sy := -sin(yaw)*scale_factor
        var cx := cos(-SWING[part]*step)
        var sx := sin(-SWING[part]*step)
        # Convert +Z forward to -Z and write a row-major 3x4 matrix.
        var k := j*12
        buf[k]=cy
        buf[k+1]=sy*sx
        buf[k+2]=sy*cx
        buf[k+3]=a[i]+a[i+2]*distance(u) if part==5 else tracks[track]
        buf[k+4]=0
        buf[k+5]=scale_factor*cx
        buf[k+6]=-scale_factor*sx
        buf[k+7]=(pivot+0.042*step*step)*scale_factor
        buf[k+8]=-sy
        buf[k+9]=cy*sx
        buf[k+10]=cy*cx
        buf[k+11]=-a[i+1]-a[i+3]*distance(u) if part==5 else -tracks[track+1]
    mesh.buffer=buf

func _ready():
    Engine.max_fps=120
    if film or shot:
        # Render into a private viewport. Avoid PNG encoding and presenting each capture.
        get_window().mode=Window.MODE_MINIMIZED
        capture=SubViewport.new()
        capture.size=Vector2i(1920,1080)
        capture.msaa_3d=Viewport.MSAA_2X
        capture.render_target_update_mode=SubViewport.UPDATE_ALWAYS
        add_child(capture)
        capture.add_child(camera)
        if film: stream=FileAccess.open(OS.get_environment("STREET_RGBA"), FileAccess.WRITE)
        if film and stream==null:
            get_tree().quit(1)
            return
    else:
        add_child(camera)
    if alley:
        setup_alley()
        return
    camera.near=0.16
    camera.far=320
    camera.fov=rad_to_deg(1.09)
    camera.position=Vector3(-4,16.8,35)
    camera.rotation=Vector3(-0.317,-0.105,0)
    var env := Environment.new()
    env.background_mode=Environment.BG_COLOR
    env.background_color=Color("0a1827")
    env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color=Color("d6e2ed")
    env.ambient_light_energy=0.78
    env.ssao_enabled=true
    env.ssao_radius=1.0
    env.ssao_intensity=2.0
    env.glow_enabled=true
    env.glow_blend_mode=Environment.GLOW_BLEND_MODE_ADDITIVE
    env.glow_hdr_threshold=0.41
    env.glow_hdr_scale=1.9
    env.glow_intensity=0.43
    env.glow_bloom=0.045
    env.fog_enabled=true
    env.fog_density=0.0025
    env.fog_light_color=Color("223852")
    env.tonemap_mode=Environment.TONE_MAPPER_ACES
    camera.environment=env
    for id in ["blocks","alloy","glow","ground","signs","fascia","facade"]:
        attach(id,self)
    for i in 4:
        var node := Node3D.new()
        add_child(node)
        attach("signal"+str(i),node)
        signals.append(node)
    tracks=FileAccess.get_file_as_bytes(root.path_join("assets/walk.track")).to_float32_array()
    people=FileAccess.get_file_as_bytes(root.path_join("assets/walk.route")).decode_u32(0)
    assert(tracks.size()==people*4*1800)
    for i in 8: group("p"+str(i),0)
    for i in range(1,5): group("limb"+str(i),i)
    for i in 5: group("car"+str(i),5)
    lamp(-16,4.5,15,0.62,0.82,1,1.12,15)
    lamp(16,4.5,15,1,0.77,0.58,1.12,15)
    lamp(-16,4.5,-15,1,0.76,0.49,1.12,15)
    lamp(16,4.5,-15,0.56,0.74,1,1.12,15)
    lamp(-4,4.5,5,0.44,0.64,1,1.12,15).shadow_enabled=true
    lamp(4,4.5,-5,1,0.77,0.63,1.12,15).shadow_enabled=true
    for i in 2: beams.append(lamp(0,0.82,0,0.62,0.83,1,1.48,8))
    var sun := DirectionalLight3D.new()
    sun.light_color=Color(0.74,0.78,0.91).linear_to_srgb()
    sun.light_energy=0.47
    sun.shadow_enabled=true
    sun.directional_shadow_max_distance=75
    add_child(sun)
    sun.look_at(Vector3(0.48,-1,0.48))
    print("render ",camera.get_viewport().size)

func setup_alley():
    camera.near=0.055
    camera.far=90
    camera.fov=rad_to_deg(0.965)
    camera.rotation=Vector3(0.101,0.037,0)
    var focus := CameraAttributesPractical.new()
    focus.dof_blur_near_enabled=true
    focus.dof_blur_near_distance=2.82
    focus.dof_blur_near_transition=6.24
    focus.dof_blur_far_enabled=true
    focus.dof_blur_far_distance=9.78
    focus.dof_blur_far_transition=6.24
    focus.dof_blur_amount=0.085
    camera.attributes=focus
    var env := Environment.new()
    env.background_mode=Environment.BG_COLOR
    env.background_color=Color(0.68,0.82,0.98)
    env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color=Color(0.36,0.40,0.49)
    env.ambient_light_energy=1.1
    env.ssao_enabled=true
    env.ssao_radius=0.32
    env.ssao_intensity=1.25
    env.glow_enabled=true
    env.glow_blend_mode=Environment.GLOW_BLEND_MODE_ADDITIVE
    env.glow_hdr_threshold=0.72
    env.glow_intensity=0.32
    env.fog_enabled=true
    env.fog_light_color=Color(0.86,0.82,0.77)
    env.fog_density=0.009
    env.fog_height_density=0.0
    env.fog_sun_scatter=0.24
    env.tonemap_mode=Environment.TONE_MAPPER_ACES
    camera.environment=env
    for id in ["lane","metal","shops","shopglass","bulbs","mist"]:
        attach(id,self)
    var sun := DirectionalLight3D.new()
    sun.light_color=Color(1,0.935,0.82)
    sun.light_energy=3.55
    sun.shadow_enabled=true
    sun.directional_shadow_max_distance=32
    sun.shadow_normal_bias=0.54
    add_child(sun)
    sun.look_at(Vector3(-0.112,-1,0.47))
    for p in [[1.48,2.16,6.6,2.85],[1.64,2.02,9.1,2.33],[-1.88,2.73,11.62,1.55],[-0.23,2.27,18.98,3.0]]:
        var light := lamp(p[0],p[1],p[2],1,0.71,0.39,p[3],3.6)
        light.light_energy=p[3]*0.46
        light.shadow_enabled=p[0]>0
    var cold := lamp(-1.24,1.54,4.23,0.72,0.91,1,1.42,2.44)
    cold.light_energy=0.35

func _process(delta):
    if (film or shot) and frame>0:
        RenderingServer.force_draw(false)
        var img := capture.get_texture().get_image()
        if img == null or img.is_empty():
            get_tree().quit(1)
            return
        if shot:
            get_tree().quit(img.save_png(root.path_join("debug/godot-alley.png" if alley else "debug/godot.png")))
            return
        img.convert(Image.FORMAT_RGBA8)
        stream.store_buffer(img.get_data())
        if frame==(120 if alley else 240):
            stream.close()
            get_tree().quit()
            return
    if alley:
        var sec := 1.5 if shot else (frame/30.0 if film else elapsed)
        camera.position=Vector3(0.38-0.07*sec,1.27,0.43-0.77*sec)
        elapsed+=delta
        frame+=1
        if mode=="stroll" and elapsed>=4.0: get_tree().quit()
        return
    var t := 14.0 if shot else frame/30.0
    if film: t=12+t if frame<120 else 30+t
    var phase := 0 if t<31 else (1 if t>=32 and t<45 else (2 if t>=46 and t<59 else 3))
    for i in 4: signals[i].visible=i==phase
    var d := -16+distance(t-(46 if t>=46 else 32))
    beams[0].position=Vector3(-1.7,0.82,-d) if t>=46 else Vector3(d,0.82,-1.7)
    beams[1].position=beams[0].position*Vector3(-1,1,-1)
    for b in batches: pose(b[0],b[1],b[2],b[3],t)
    if not shot and not film: print("frame ",frame," ",Time.get_ticks_usec()*1000)
    frame+=1
    if frame>=1800: get_tree().quit()
