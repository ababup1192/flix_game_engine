"""Bake sun visibility in world space. FGE depth-tests back-to-front slices."""
import numpy as np
from mathutils import Vector
from mesh import Batch, WHITE
import struct
import zlib


def png(path, pixels):
    # Store the voxel field as unassociated RGBA, including the low optical depths.
    def chunk(tag,data):
        return struct.pack('>I',len(data))+tag+data+struct.pack('>I',zlib.crc32(tag+data))
    h,w,_=pixels.shape
    data=b''.join(b'\0'+row.tobytes() for row in pixels)
    with open(path,'wb') as f:
        f.write(b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>2I5B',w,h,8,6,0,0,0)))
        f.write(chunk(b'IDAT',zlib.compress(data))+chunk(b'IEND',b''))


def scatter(bvh, sun, passage=False):
    w,h,grid = 128,144,8
    volume = np.empty((h*grid,w*grid,4),dtype=np.uint8)
    rng = np.random.default_rng(324)
    step = 18/(grid*grid)
    x,z = np.meshgrid(np.linspace(-2.45,2.45,w),np.linspace(6.1,0,h))
    xz = list(zip(x.flat,z.flat))
    mesh = Batch()
    for index in reversed(range(grid*grid)):
        y = 2.4+(index+.5)*step
        lit = np.fromiter((bvh.ray_cast(Vector((a,y,b)),sun,30)[0] is None
                           for a,b in xz),dtype=float).reshape((h,w))
        # Dust hangs in the sheltered section. Steam rises and drifts from the counter.
        dust = .096*np.exp(-((x+1.06)/.78)**2-((y-8.1)/4.4)**2)
        steam = np.zeros_like(lit)
        for i in range(0 if passage else 7):
            d = (z-1.44-.16*i)
            r = .062+.031*i
            steam += (2.03-.277*i)*np.exp(-((x-1.45+.049*i+.071*np.sin(15*z))**2+
                       (y-7.605+.09*np.sin(6*z))**2+d*d*.38)/(r*r))
        # Stochastic rounding preserves sub-1/255 extinction over many slices.
        extinction = (dust+.011)*lit+steam*(.95+rng.uniform(-.19,.19,(h,w)))
        opacity = 255*(1-np.exp(-step*extinction))
        row,col = divmod(index,grid)
        dst=volume[row*h:row*h+h,col*w:col*w+w]
        dst[:,:,:3]=(231,211,172)
        dst[:,:,3]=np.floor(opacity+rng.random((h,w)))
        uv=((col+.5/w)/grid,(row+.5/h)/grid,(col+1-.5/w)/grid,(row+1-.5/h)/grid)
        mesh.quad([(-2.45,y,0),(2.45,y,0),(2.45,y,6.1),(-2.45,y,6.1)],WHITE,uv)
    if not passage:
        mesh.save('fog')
    png('assets/noon-passage-fog.png' if passage else 'assets/noon-fog.png',volume)
