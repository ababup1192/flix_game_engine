"""Model in metres, Z up. Blender and FGE share geometry and linear vertex tints."""
from functools import lru_cache
from math import pi, sin, cos, tau
from mathutils import Vector as V
import numpy as np

X, Y, Z = V((1,0,0)), V((0,1,0)), V((0,0,1))
WHITE = 0xffffff

@lru_cache(None)
def linear(rgb):
    return tuple((((rgb >> k) & 255) / 255)**2.2 for k in (16,8,0))


class Batch:
    def __init__(self):
        self.vertices, self.faces, self.sizes = [], [], []

    def vert(self, p, n, c, uv=(0,0)):
        self.vertices.append((*p, *n, *linear(c), *uv))
        return len(self.vertices)-1

    def quad(self, p, c, bounds=(0,0,1,1), weight=1):
        a,b,d,e = map(V,p)
        n = (b-a).cross(e-a).normalized()
        u,v,s,t = bounds
        self.faces.append([self.vert(pos,n,c,uv) for pos,uv in zip(p,((u,t),(s,t),(s,v),(u,v)))])
        self.sizes.append(((b-a).length*weight,(e-a).length*weight))

    def save(self, name, uv2=None):
        verts = np.asarray(self.vertices, dtype='<f4')
        faces = np.asarray(self.faces, dtype='<u4')
        assert np.isfinite(verts).all() and faces.max() < len(verts)
        # FGE is Y up, +Z forward. Reverse winding when swapping axes.
        indices = faces[:,[0,2,1,0,3,2]]
        with open(f'assets/noon-{name}.bin','wb') as f:
            np.array([len(verts),indices.size],dtype='<u4').tofile(f)
            verts[:,[0,2,1,3,5,4,6,7,8,9,10]].tofile(f)
            indices.tofile(f)
        if uv2 is not None:
            assert len(uv2)==len(verts)
            np.asarray(uv2,dtype='<f4').tofile(f'assets/noon-{name}.uv2')
        print(name,len(verts),'vertices',len(faces)*2,'triangles')


batches = {name: Batch() for name in ('shell','tile','matte','enamel','metal','lamps','signs','rooms')}
def cell(i):
    # Intrinsic padding keeps neighbouring cells out of bilinear lookups.
    x,y = i%3, i//3
    return ((x+.013)/3,(y+.013)/3,(x+.987)/3,(y+.987)/3)


def panel(center, right, up, tex, c=WHITE, m='tile', weight=1):
    a,b,p = V(right)/2, V(up)/2, V(center)
    batches[m].quad((p-a-b,p+a-b,p+a+b,p-a+b),c,cell(tex) if isinstance(tex,int) else tex,weight)


def box(center, size, color, m='matte', r=0, yaw=0):
    """Planar face, tangent fillets and rounded corners on a shared 4x4 cage."""
    h = V(size)/2
    axes = V((cos(yaw),sin(yaw),0)),V((-sin(yaw),cos(yaw),0)),Z
    p = V(center)
    r = min(min(h)*.95,r)
    batch = batches[m]
    for k in range(3):
        i,j = (k+1)%3,(k+2)%3
        for side in (-1,1):
            w, u, v = axes[k]*side, axes[i]*side, axes[j]
            if not r:
                a,b,q = u*h[i],v*h[j],p+w*h[k]
                batch.quad((q-a-b,q+a-b,q+a+b,q-a+b),color)
                continue
            begin = len(batch.vertices)
            for y,ny in ((-1,-1),(-1,0),(1,0),(1,1)):
                for x,nx in ((-1,-1),(-1,0),(1,0),(1,1)):
                    n = (w+u*nx+v*ny).normalized()
                    q = p+w*(h[k]-r)+u*x*(h[i]-r)+v*y*(h[j]-r)+n*r
                    a = batch.vert(q,n,color)
                    if a-begin>3 and (a-begin)%4:
                        batch.faces.append((a-5,a-4,a,a-1))


def revolution(p, profile, c, m='matte', n=16, axis=Z, scale=1.0, cap=True):
    """Radius/height profile swept about a local axis. scale squashes one radius."""
    w = V(axis).normalized()
    u = w.cross(Y if abs(w.y)<.9 else Z).normalized()
    v = w.cross(u)
    p, batch = V(p),batches[m]
    circles = [(u*cos(tau*i/n),v*sin(tau*i/n)) for i in range(n)]
    for row,(r,h) in enumerate(profile):
        r0,h0 = profile[max(0,row-1)]
        r1,h1 = profile[min(row+1,len(profile)-1)]
        start = len(batch.vertices)
        for a,b in circles:
            normal = ((a+b/scale)*(h1-h0)-w*(r1-r0)).normalized()
            j = batch.vert(p+(a+b*scale)*r+w*h,normal,c)
            if row:
                k = start+(j+1-start)%n
                batch.faces.append((j-n,k-n,k,j))
    if cap:
        for (r,h),s in ((profile[0],-1),(profile[-1],1)):
            if r<.0001:
                continue
            center = p+w*h
            # Share a centre between pairs of cap triangles.
            tip = batch.vert(center,w*s,c)
            ring = [batch.vert(center+(a+b*scale)*r,w*s,c) for a,b in circles]
            for i in range(0,n,2):
                batch.faces.append((tip,ring[i],ring[(i+s)%n],ring[(i+2*s)%n]))


def rod(p,q,r,c,m='metal',n=8,cap=False):
    d=V(q)-V(p)
    revolution(p,[(r,0),(r,d.length)],c,m,n,d,cap=cap)


def cable(points,r,c=0x272528,m='matte',n=6):
    for a,b in zip(points,points[1:]):
        rod(a,b,r,c,m,n)


def torus(p,R,r,c,m='metal',axis=Z,n=32,sides=8):
    path = [(R+r*cos(tau*i/sides),r*sin(tau*i/sides)) for i in range(sides+1)]
    revolution(p,path,c,m,n,axis,cap=False)


def oval(p,r,h,c,m='enamel',axis=Z,n=16,scale=1):
    profile = [(r*cos(t*pi/8),h*sin(t*pi/8)) for t in range(-4,5)]
    revolution(p,profile,c,m,n,axis,scale,False)


def occlude_props(batch, bvh):
    # Short-range visibility at prop vertices darkens recesses inaccessible to screen AO.
    samples3d=np.random.default_rng(74).normal(size=(20,3))
    rays=[V(v).normalized() for v in samples3d]
    cache={}
    for i,vertex in enumerate(batch.vertices):
        x,y,z,nx,ny,nz,r,g,b,_,_=vertex
        n=V((nx,ny,nz))
        key=vertex[:6]
        if key not in cache:
            origin=V((x,y,z))+n*.003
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
