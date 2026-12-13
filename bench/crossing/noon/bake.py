"""Offline light transport. The runtime consumes geometry, irradiance and a reflection probe."""
from pathlib import Path
import sys
sys.dont_write_bytecode = True
sys.path.insert(0,str(Path(__file__).resolve().parent))
import os
from math import pi
import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from mesh import batches
import street
from volume import scatter

sun = Vector((.19,.45,1)).normalized()
size = int(os.getenv('ATLAS_SIZE','2048'))
samples = int(os.getenv('SAMPLES','96'))
assert size >= 512 and samples > 0
root = Path.cwd()
scene = bpy.context.scene
bpy.ops.object.select_all(action='SELECT')
bpy.ops.object.delete(use_global=False)
scene.render.engine = 'CYCLES'
scene.cycles.device = 'CPU'
scene.cycles.samples = samples
scene.cycles.max_bounces = 4
scene.cycles.diffuse_bounces = 3
scene.cycles.sample_clamp_indirect = 3
scene.cycles.use_adaptive_sampling = False
if bpy.app.version < (5,0,0):
    scene.world.use_nodes = True
scene.world.node_tree.nodes['Background'].inputs[0].default_value = (.22,.45,1.00,1)
scene.world.node_tree.nodes['Background'].inputs[1].default_value = .68
bpy.ops.object.light_add(type='SUN')
lamp = bpy.context.object
lamp.rotation_euler = (-sun).to_track_quat('-Z','Y').to_euler()
lamp.data.energy, lamp.data.angle = 16.0, .019
lamp.data.color = (1,.86,.68)


def pack(sizes):
    """Shelf packing by decreasing height. Padding is in texels, independent of density."""
    order = sorted(range(len(sizes)),key=lambda i: -sizes[i][1])
    gap = max(4,size//128)
    density = size / np.sqrt(sum(w*h for w,h in sizes))
    while density > 1:
        x=y=gap
        row=0
        atlas={}
        for i in order:
            w,h = (int(a*density+1) for a in sizes[i])
            if x+w+gap>size:
                x,y,row = gap,y+row+2*gap,0
            if y+h+gap>size or x+w+gap>size:
                break
            atlas[i] = [(x,y+h),(x+w,y+h),(x+w,y),(x,y)]
            x += w+2*gap
            row = max(h,row)
        else:
            return np.asarray([p for i in range(len(sizes)) for p in atlas[i]],dtype='f')/size
        density *= .95
    raise ValueError('Insufficient atlas size')


def material(name):
    m = bpy.data.materials.new(name)
    if bpy.app.version < (5,0,0):
        m.use_nodes=True
    nodes, link = m.node_tree.nodes, m.node_tree.links.new
    p = nodes['Principled BSDF']
    p.inputs['Metallic'].default_value,p.inputs['Roughness'].default_value = {
        'metal':(.81,.26),'enamel':(.12,.28),'tile':(.02,.44)
    }.get(name,(0,.76))
    a = nodes.new('ShaderNodeVertexColor')
    a.layer_name='Tint'
    color = a.outputs[0]
    if name in ('tile','shell','signs','rooms'):
        t = nodes.new('ShaderNodeTexImage')
        path = 'noon-type.png' if name=='signs' else 'noon.png'
        t.image = bpy.data.images.load(str(root/'assets'/path),check_existing=True)
        uv=nodes.new('ShaderNodeUVMap')
        uv.uv_map='Main'
        link(uv.outputs[0],t.inputs[0])
        mix = nodes.new('ShaderNodeMixRGB')
        mix.blend_type='MULTIPLY'
        mix.inputs[0].default_value=1
        link(color,mix.inputs[1])
        link(t.outputs[0],mix.inputs[2])
        color=mix.outputs[0]
    link(color,p.inputs[0])
    if name in ('signs','rooms','lamps'):
        link(color,p.inputs['Emission Color'])
        p.inputs['Emission Strength'].default_value = {'signs':.86,'rooms':.59,'lamps':3}[name]
    return m


def build(name,batch,uv2):
    vertices = np.asarray(batch.vertices,dtype='f')
    data = bpy.data.meshes.new(name)
    data.from_pydata(vertices[:,:3].tolist(),[],batch.faces)
    data.update()
    data.polygons.foreach_set('use_smooth',np.ones(len(data.polygons),dtype=bool))
    data.normals_split_custom_set_from_vertices(vertices[:,3:6].tolist())
    col = data.color_attributes.new(name='Tint',type='FLOAT_COLOR',domain='POINT')
    rgba = np.column_stack((vertices[:,6:9],np.ones(len(vertices),dtype='f')))
    col.data.foreach_set('color',rgba.ravel())
    for kind,uv in [('Main',vertices[:,9:11]),('Lightmap',uv2)]:
        if uv is None:
            continue
        layer = data.uv_layers.new(name=kind)
        uv = uv[np.asarray(batch.faces)].reshape((-1,2))
        uv[:,1] = 1-uv[:,1]
        layer.uv.foreach_set('vector',uv.ravel())
    obj = bpy.data.objects.new(name,data)
    scene.collection.objects.link(obj)
    data.materials.append(material(name))
    return obj


def bake(shell):
    buf = bpy.data.images.new('Sun and sky',size,size,alpha=False,float_buffer=True)
    buf.colorspace_settings.name = 'Non-Color'
    nodes = shell.data.materials[0].node_tree.nodes
    active = nodes.new('ShaderNodeTexImage')
    active.image = buf
    nodes.active = active
    shell.data.uv_layers.active_index=1
    bpy.ops.object.select_all(action='DESELECT')
    bpy.context.view_layer.objects.active = shell
    shell.select_set(True)
    bpy.ops.object.bake(type='DIFFUSE',pass_filter={'DIRECT','INDIRECT'},uv_layer='Lightmap',
                        margin=max(4,size//128),margin_type='EXTEND')
    buf.file_format='HDR'
    buf.filepath_raw=str(root/'assets/noon-light.hdr')
    buf.save()


def probe():
    bpy.ops.object.camera_add(location=(0,7,1.65),rotation=(pi/2,0,pi))
    scene.camera = bpy.context.object
    cam=scene.camera.data
    cam.type='PANO'
    cam.panorama_type='EQUIRECTANGULAR'
    # FGE +X at 3/4 and -Z at 1/2. The usual Blender panorama faces the other way.
    cam.longitude_min,cam.longitude_max=pi,-pi
    scene.render.resolution_x = min(size,1024)
    scene.render.resolution_y = scene.render.resolution_x//2
    scene.render.resolution_percentage=100
    scene.cycles.samples=max(3,samples//2)
    scene.render.image_settings.file_format='HDR'
    scene.render.filepath=str(root/'assets/noon-probe.hdr')
    bpy.ops.render.render(write_still=True)


def occlude_props(batch, bvh):
    # Short-range visibility at prop vertices darkens recesses inaccessible to screen AO.
    samples3d=np.random.default_rng(74).normal(size=(20,3))
    rays=[Vector(v).normalized() for v in samples3d]
    cache={}
    for i,vertex in enumerate(batch.vertices):
        x,y,z,nx,ny,nz,r,g,b,_,_=vertex
        n=Vector((nx,ny,nz))
        key=vertex[:6]
        if key not in cache:
            origin=Vector((x,y,z))+n*.003
            cover=weight=0.
            for ray in rays:
                dot=n.dot(ray)
                if dot<.06:
                    continue
                dist=bvh.ray_cast(origin,ray,.48)[3]
                weight+=dot
                if dist is not None:
                    cover+=dot*(1-dist/.48)
            cache[key]=1-.73*cover/max(.01,weight)
        a=cache[key]
        batch.vertices[i]=(*vertex[:6],r*a,g*a,b*a,(x+y*.71)*.85,(z-y*.28+x*.18)*.85)


def export():
    street.model()
    faces,points = [],[]
    for name,batch in batches.items():
        uv2=pack(batch.sizes) if name=='shell' else None
        obj=build(name,batch,uv2)
        if name=='shell':
            batch.save(name,uv2)
            shell=obj
        off=len(points)
        faces.extend(tuple(i+off for i in f) for f in batch.faces)
        points.extend(p[:3] for p in batch.vertices)
    bvh=BVHTree.FromPolygons(points,faces)
    for name,batch in batches.items():
        if name=='shell':
            continue
        if name in ('enamel','matte','metal'):
            occlude_props(batch,bvh)
        batch.save(name)
    scatter(bvh,sun)
    bake(shell)
    probe()
    bpy.ops.file.pack_all()
    bpy.ops.wm.save_as_mainfile(filepath=str(root/'debug/noon.blend'))


export()
