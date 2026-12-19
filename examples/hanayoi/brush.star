# Integer rasterization keeps highlights attached to their silhouettes.
def wave(t):
    return math.sin(t*6.283185307179586)

def dot(c,x,y,k):
    if 0 <= y and y < len(c) and 0 <= x and x < len(c[0]):
        c[y][x] = k

def bar(c,x,y,w,k,h=1):
    l,r = max(x,0), min(len(c[0]),x+w)
    for j in range(max(0,y),min(y+h,len(c))):
        for i in range(l,r):
            c[j][i] = k

def oval(c,x,y,w,h,k):
    for j in range(-h,h+1):
        a = int(w*math.pow(max(0.0,1.0-j*j/((h+0.3)*(h+0.3))),0.5))
        bar(c,x-a,y+j,2*a+1,k)

def line(c,x,y,u,v,k,r=0):
    n = max(1,abs(u-x),abs(v-y))
    for i in range(n+1):
        bar(c,x+(u-x)*i//n-r,y+(v-y)*i//n-r,2*r+1,k,2*r+1)

def path(c,points,k,r=0):
    for a,b in zip(points,points[1:]):
        line(c,a[0],a[1],b[0],b[1],k,r)

def poly(c,pts,k):
    for y in range(max(0,min([p[1] for p in pts])),min(len(c),max([p[1] for p in pts])+1)):
        xs = []
        for a,b in zip(pts,pts[1:]+pts[:1]):
            if min(a[1],b[1]) <= y and y < max(a[1],b[1]):
                xs.append(a[0]+(y-a[1])*(b[0]-a[0])//(b[1]-a[1]))
        xs = sorted(xs)
        for i in range(0,len(xs),2):
            bar(c,xs[i],y,xs[i+1]-xs[i]+1,k)

def stamp(c,x,y,grid):
    for j,row in enumerate(grid):
        for i in range(len(row)):
            if row[i] != ".":
                dot(c,x+i,y+j,row[i])

def curve(pts,closed=False):
    seq = [pts[-1]]+pts+pts[:2] if closed else [pts[0]]+pts+[pts[-1]]
    out = []
    for i in range(1,len(seq)-2):
        a,b,d,e = seq[i-1:i+3]
        for j in range(6):
            s = j/6.0
            xy = []
            for z in range(2):
                u,v,w,q = a[z],b[z],d[z],e[z]
                xy.append(int(v+0.5+s*0.5*((w-u)+s*((2*u-5*v+4*w-q)+s*(3*(v-w)+q-u)))))
            out.append((xy[0],xy[1]))
    if not closed:
        out.append(pts[-1])
    return out

def soft(c,pts,k):
    poly(c,curve(pts,True),k)

def ink(c,pts,k):
    path(c,curve(pts),k)
