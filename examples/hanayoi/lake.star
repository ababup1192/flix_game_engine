load("brush.star","bar","dot","line","oval","poly","wave")

def noise(n):
    return ((n*317+827)%9973 * ((n*139+893)%8719))%65521

def stars(c,t):
    for n in range(103):
        x = noise(7*n)%352
        y = 2+noise(9*n+5)%76
        if (x-113)*(x-113)+(y-56)*(y-56)<1180:
            continue
        if c[y][x] not in "abcdefhi":
            continue
        a = wave(t*(1+n%2)+n/7.7)
        if n%16==3:
            bar(c,x-1,y,3,"e")
            bar(c,x,y-1,1,"e",3)
            dot(c,x,y,"j" if a>0.3 else "g")
        else:
            dot(c,x,y,"cefhi"[int(2.2+2*a)])

def sky(c):
    for y in range(130):
        base = min(4,y//22)
        bar(c,0,y,352,"abcde"[base])
        # Rising, slightly flattened aureole. Dither only the band boundaries.
        for x in range(242):
            d = int(math.pow((x-113)*(x-113)+(y-56)*(y-56)*2,0.5))
            k = 7-(d+(x+y)%2*3+(x%2)*2)//16
            if k>base:
                c[y][x] = "abcdefgh"[k]
    oval(c,113,56,25,25,"g")
    oval(c,113,56,23,23,"h")
    oval(c,113,56,22,22,"i")
    oval(c,114,55,21,21,"j")
    for x,y,w,h in [(98,47,4,4),(103,44,4,3),(99,53,5,6),(94,52,2,3),(106,55,3,2),(108,58,2,3),(121,69,5,2),(124,65,4,3),(130,59,3,5),(119,39,3,2),(114,67,2,1),(103,62,1,1)]:
        oval(c,x,y,w,h,"i")
    for x,y,w,shade,edge in [(3,48,63,"c","e"),(41,54,43,"d","f"),(75,64,27,"f","g"),(118,46,18,"h","i"),(134,42,47,"f","g"),(154,33,42,"d","f"),(146,69,73,"e","g"),(58,80,62,"f","h"),(218,61,72,"d","e"),(260,36,65,"b","c")]:
        bar(c,x-8,y+1,w+11,shade)
        bar(c,x+w//3,y+3,w//2,edge)
        for j in range(7):
            u = x+noise(x+j)%w
            v = 1+noise(y+j)%4
            bar(c,u,y-v,3+noise(x+j+71)%10,shade,v+2)
            bar(c,u+1,y-v,2+noise(x+j)%5,edge)
    for x,y in [(80,47),(86,43),(75,45),(149,61),(156,57)]:
        dot(c,x-1,y,"b")
        dot(c,x,y+1,"b")
        bar(c,x+1,y-1,2,"b")
        dot(c,x+1,y,"b")

def hills(c,points,shade,light,r):
    for a,b in zip(points,points[1:]):
        for x in range(a[0],b[0]):
            y = a[1]+(b[1]-a[1])*(x-a[0])//(b[0]-a[0])
            y += int(1.6*wave(x/9.0+r))+noise(r+x)%3-1
            bar(c,x,y,1,shade,130-y)
            if (b[1]-a[1])*(113-x)>0:
                bar(c,x,y,1,light,1+int(2+2*wave(x/16.0))+noise(x+2*r)%2)

def roof(c,x,y,w,h):
    # A tile ridge with swept corners and brackets underneath.
    for i in range(-w,w+1):
        a = abs(i)
        k = h-(h*(w-a)*(w-a))//(w*w)-max(0,a-w+3)
        bar(c,x+i,y+k,1,"u",h+2-k)
        dot(c,x+i,y+k,"x" if i>0 else "3")
        if i>0 and i%3==0:
            dot(c,x+i,y+k+1,"w")
    for i in [-1,1]:
        line(c,x+i*(w-4),y+h+1,x+i*w,y+h-2,"K")
        dot(c,x+i*w,y+h-3,"6" if i>0 else "4")
    bar(c,x-w+3,y+h+1,2*w-5,"L")
    bar(c,x+1,y+h+1,w-4,"O")
    for i in range(-w+4,w-2,3):
        dot(c,x+i,y+h+2,"M" if i<0 else "P")

def tower(c):
    x = 55
    bar(c,x-7,83,15,"K",39)
    bar(c,x,65,1,"u",15)
    for i in range(5):
        bar(c,x-1,68+i*2,3,"v")
        dot(c,x+1,68+i*2,"R")
    dot(c,x,65,"H")
    for j in range(5):
        y = 77+8*j
        w = 10+j
        bar(c,x-5,y,11,"M",8)
        for i in [-5,-2,1,4]:
            bar(c,x+i,y,2,"N" if i<0 else "Q",4)
            bar(c,x+i,y+1,1,"P" if i<0 else "H",2)
            dot(c,x+i,y+3,"0")
        bar(c,x-8,y+3,17,"L")
        bar(c,x,y+3,9,"S")
        roof(c,x,y-3,w,6)
    bar(c,x-10,112,21,"K",13)
    for i in range(5):
        bar(c,x-8+4*i,118,2,"P" if i<2 else "H",4)

def town(c):
    for row in range(2):
        for i in range(31):
            n = noise(i+row*57)
            x = 12*i-6+row*5
            if row==0 and abs(x-55)<12:
                continue
            y = 117+row*8-n%6
            w = 6+n%4
            bar(c,x-w+2,y-1,2*w-3,"v" if row==0 else "K",10)
            for j in range(-w+3,w-2,3):
                a = noise(n+j)
                if a%4!=0:
                    bar(c,x+j,y,2,"POGRH"[a%5],2+a%2)
                    dot(c,x+j,y,"J" if a%5==4 else "S")
            roof(c,x,y-5,w,3)
    bar(c,0,128,352,"0",2)
    for j in range(95):
        x = noise(j)%352
        bar(c,x,129,noise(j+58)%5,"wMP"[j%3])

def water(c):
    for y in range(130,198):
        v = y-130
        bar(c,0,y,352,"dcba"[v//17])
        for x in range(352):
            u = x+int(wave(v/9.0)*4+wave((x+v)/17.0)*2)
            if u>=0 and u<352 and noise((x//6)+y*97)%5!=1:
                k = c[129-v//2][u]
                dot(c,x,y,"v" if k in "uvKLM0" else ("N" if k in "POGRHSJ" else "b"))
    for n in range(830):
        x = noise(n*37)%352
        y = 130+noise(n+70)%68
        bar(c,x,y,1+n%7,"abccddwx"[n%8])
    for i in range(264):
        v = noise(i+14)%67
        x = 113+noise(i*11)%(24+v)-12-v//2
        bar(c,x,131+v,1+noise(i*5)%9,"cdef"[i%4])

def lake():
    c = [["a"]*352 for _ in range(198)]
    sky(c)
    hills(c,[(0,73),(36,93),(67,97),(89,74),(112,95),(137,78),(165,98),(202,64),(258,96),(307,82),(352,97)],"e","f",3)
    hills(c,[(0,92),(28,75),(64,104),(79,92),(104,105),(129,93),(157,99),(178,76),(223,106),(280,90),(352,102)],"x","y",5)
    hills(c,[(0,83),(46,111),(70,103),(104,117),(138,106),(149,109),(181,91),(239,112),(280,105),(352,84)],"w","4",7)
    tower(c)
    town(c)
    water(c)
    return c

def ripple(c,t):
    stars(c,t)
    for j in range(70):
        v = j%67
        drift = int(4*wave(t+v/8.0)+2*wave(v/13.0-t*2))
        x = 113+drift+noise(j)%(14+v//3)-7-v//6
        a = wave(j/9.0+t*2)
        bar(c,x,131+v,2+int(4+3*a),"fgij"[int(2+1.8*wave(v/5.0+t))])
    for i in range(42):
        x = noise(i)%352
        for j in range(6):
            y = 131+noise(i*8+j)%(12+i%24)
            a = wave(t*2+y/7.0+i)
            bar(c,x+int(a*3),y,1+j%4,"MPOG"[int(1.8+1.7*a)])
