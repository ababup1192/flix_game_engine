# One shared legend keeps layers composable. Dots stay transparent.
colors = {
    "0123456789": "090e27 111433 191c43 242858 313872 435390 5777a8 78a8c5 a2d6dc d9f1e5",
    "abcdefghij": "102140 153258 184675 195a89 16769e 2299b4 41bcc8 68e1d6 a5f8dc eaffdf",
    "ABCDEFGHIJ": "231531 41203d 642744 8c3149 b7434b e8624d ff9063 ffbe75 ffe49b fff6d2",
    "klmnopqrst": "211838 352452 533466 78487a 9e5886 c16b92 e18a9d ffacaa fccabe ffe3c5",
    "KLMNOPQRST": "1a152e 36203a 562c41 7b4247 a85b49 ce7b49 e59a4b f3be63 fcda86 fff3b1",
    "%&*+": "19658e 196f95 34adbd 54cece",
    "uvwxyz": "191834 373563 656290 9696b9 c9cadd fff7e8",
}
def canvas(w,h):
    return [["."] * w for _ in range(h)]

def rows(c):
    return ["".join(row) for row in c]

def dot(c,x,y,k):
    if 0 <= y and y < len(c) and 0 <= x and x < len(c[0]):
        c[y][x] = k

def bar(c,x,y,w,k,h=1):
    l = max(x,0)
    r = min(len(c[0]),x+w)
    for j in range(max(0,y),min(y+h,len(c))):
        for i in range(l,r):
            c[j][i] = k

def oval(c,x,y,w,h,k):
    for j in range(-h,h+1):
        a = int(w * math.pow(max(0.0,1.0-j*j/((h+0.25)*(h+0.25))),0.5))
        bar(c,x-a,y+j,2*a+1,k)

def line(c,x,y,u,v,k,r=0):
    n = max(1,abs(u-x),abs(v-y))
    for i in range(n+1):
        bar(c,x+(u-x)*i//n-r,y+(v-y)*i//n-r,2*r+1,k,2*r+1)

def path(c,points,k,r=0):
    for a,b in zip(points,points[1:]):
        line(c,a[0],a[1],b[0],b[1],k,r)

def stamp(c,x,y,grid):
    for j,row in enumerate(grid):
        for i in range(len(row)):
            if row[i] != ".":
                dot(c,x+i,y+j,row[i])

def wave(t):
    return math.sin(t*6.283185307179586)
