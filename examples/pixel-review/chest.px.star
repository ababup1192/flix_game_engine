load("brush.star","bar","line","oval","path","poly","dot","stamp","wave")
book = px.parts("chest.parts.json")

def rnd(n):
    return ((n*317+827)%9973*((n*139+893)%8719))%65521

def temple():
    c = [["1"]*192 for j in range(108)]
    # Distant, staggered courses and a water-worn lancet window.
    for j in range(10):
        for i in range(13):
            x = 17*i-8*(j%2)
            bar(c,x,8*j,16,"22231"[rnd(j*22+i)%5],7)
            bar(c,x,8*j,11,"3")
            bar(c,x+5,8*j+4,4,"1")
    for s in [-1,1]:
        for u in ([66,0] if s<0 else [66]):
            x = 96+s*u
            for y in range(71):
                w = min(37,4+y*3//2,15+y*2//3,28+y//4)
                for r,k in [(10,"1"),(8,"3"),(7,"2"),(3,"4"),(2,"1"),(0,"a"),(-4,"b"),(-8,"c" if u==0 else "b")]:
                    if w+r>0:
                        bar(c,x-w-r,y,2*(w+r)+1,k)
                if y%7==0:
                    for sign in ([-1,1] if u==0 else [s]):
                        line(c,x+sign*(w+1),y,x+sign*(w+8),y-3,"1")
        for d in [11,25]:
            x = 96+s*d
            bar(c,x-1,d+3,3,"b",44)
            line(c,x,d+4,x-7*s,d-4,"b")
            line(c,x,d+6,x+7*s,d-3,"b")
        path(c,[(96,4),(96+s*7,11),(96,20)],"a")
        path(c,[(96,8),(96+s*3,12),(96,16)],"d")
    for x,w in [(7,15),(50,9),(142,9),(185,15)]:
        s = 1 if x<96 else -1
        for j in range(5):
            y = 13*j-1
            bar(c,x-w,y,w*2+1,"0",13)
            for u in range(-w,w+1):
                k = "1122123212334343"[(u+w)*15//(2*w)]
                bar(c,x+s*u,y,1,k,12)
            bar(c,x-w+2,y,w*2-3,"3")
            bar(c,x+s*3,y,w-3,"4")
            path(c,[(x-4,y),(x-1,y+2),(x-2,y+4),(x+2,y+7)],"1")
            for n in range(7):
                bar(c,x+rnd(n+x+j)%w*s,y+rnd(n+x)%10,2,"23"[n%2])
        for y in [9,57,64]:
            for j,k in enumerate("4231210".elems()):
                d = w+abs(4-j)
                bar(c,x-d,y+j,2*d+1,k)
                if j in [0,2]:
                    bar(c,x+s*w-2,y+j,4,"5")
        for j,k in enumerate("13421232".elems()):
            bar(c,x-w-j,70+j,2*(w+j),k)
        for u,k in [(8,"1"),(6,"4"),(5,"2"),(3,"b"),(1,"c")]:
            path(c,[(x,35-u),(x+u*2//3,35),(x,35+u),(x-u*2//3,35),(x,35-u)],k)
        for j in [21,46]:
            bar(c,x-1,j,2,"1",5)
            bar(c,x,j,1,"4",4)
    # Root curtains, trailing tendrils and leaves.
    for x0,y0,l,b in [(0,2,47,42),(18,-9,29,34),(49,-4,22,21),(120,-7,21,30),(143,-5,38,30),(171,1,49,24),(27,58,9,12),(130,57,13,17)]:
        for n in range(11):
            x = x0+rnd(n+x0)%b
            h = l*(3+rnd(n*2+x0)%8)//10
            for j in range(h):
                u = x+int(3*wave(j/27.0+n))
                bar(c,u,y0+j,2,"a" if j<h//2 else "b")
                if j%4==0:
                    s = 1 if j%8 else -1
                    y = y0+j
                    line(c,u,y,u+s*4,y+2,"a",1)
                    line(c,u,y,u+s*4,y+1,"bccd"[rnd(x+j)%4])
                    dot(c,u+s*3,y+2,"b")
    for j in range(9):
        x = j*21+4
        if x<75 or x>115:
            path(c,[(x-7,0),(x,9),(x+7,13),(x+15,14),(x+21,9),(x+23,0)],"a")
    for n in range(74):
        x = rnd(n)%192
        y = 66+rnd(n+2)%12
        oval(c,x,y,4+n%6,2+n%5,"1")
        oval(c,x,y-3,3+n%6,2,"abc"[n%3])
    for j,y in enumerate([76,81,88,98,107]):
        bar(c,0,y,192,"1",12)
        w = 22+6*j
        for i in range(-1,11):
            x = w*i+j%2*14
            bar(c,x,y,w-1,["2","3","2","2","1"][j],4+2*j)
            bar(c,x,y,w-2,"34332"[j])
            line(c,x,y,x+3,y+2+j,"1")
    for n in range(153):
        bar(c,rnd(n)%192,77+rnd(n+32)%31,1+n%8,"1234"[n%4])
    for n in range(34):
        x = rnd(n)%52
        stamp(c,x if n%2 else 184-x,64+rnd(n+1)%10,book.parts["fern"])
    for x in [0,190,14,168,179,27,8]:
        oval(c,x,107,13,9,"0")
        oval(c,x,101,9,3,"a")
        stamp(c,x,92,book.parts["fern"])
    for x,y,w in [(18,85,11),(33,92,13),(128,99,16),(165,81,10),(68,104,14),(93,98,23)]:
        for j in range(4):
            r = w*(2+rnd(x+j)%5)//6
            bar(c,x-r,y+j,r*2,"abbb"[j])
            bar(c,x-r,y+j,r//2,"c")
    for n in range(37):
        x = rnd(n+24)%192
        y = 78+rnd(n+54)%29
        if abs(x-96)>39:
            r = 1+n%4
            bar(c,x-r,y,2*r+3,"0",2)
            bar(c,x-r,y-1,2*r,"2")
            bar(c,x-r+1,y-2,r,"4")
    return c

ruins = temple()

# Keep only surfaces facing the central light. Stone chips, carvings and
# leaf tips catch the light first, grooves and the far wall remain dark.
def surfaces():
    out = []
    for y in range(2,78):
        for x in range(8,184):
            u = abs(x-96)
            if u<28:
                continue
            s = 1 if x<96 else -1
            v = ruins[y][x]
            rim = ruins[y][x+s] in "01ab"
            if v in "45" or (v=="3" and rim):
                out.append((x,y,u,0 if rim else 1))
            elif v in "cd" and rim:
                out.append((x,y,u,2))
            elif v=="b" and ruins[y-1][x]=="a":
                out.append((x,y,u,3))
    return out

facets = surfaces()

def light(c,q,z):
    if q>0:
        # The lid masks the lower part of each pillar as the star rises.
        for x,y,u,m in facets:
            if y>z+u*3//4 and u<63:
                continue
            power = q*(111-u-abs(y-z)*0.83)+rnd(x*19+y)%15
            if power>15:
                c[y][x] = ["4cdef","34cde","cdeef","bbcde"][m][min(4,int((power-15)/16))]
        # Broken reflections follow puddles and the upper edges of flags.
        for j in range(76,108):
            for x in range(16,176):
                u = abs(x-96)
                k = c[j][x]
                if k not in "34bc" or (u<44 and j<92):
                    continue
                spread = abs(u-46) if j<93 else u//2+17
                fall = q*(77-spread-(j-84)*0.65)+rnd(x//5+j*66)%10
                if fall<16:
                    continue
                idx = min(4,int((fall-16)/10))
                if k in "bc":
                    c[j][x] = "bcdef"[idx] if k=="c" else "bcdee"[idx]
                elif j in [76,81,88,98,107] or k=="4":
                    c[j][x] = "3bcde"[idx]
    oval(c,96,88,51,5,"1")
    oval(c,96,87,46,4,"0")

def boards(c,y,h):
    for j in range(h):
        k = "DEEDCDCCBBCBA"[j*13//h]
        bar(c,56,y+j,81,k)
        for i in range(4):
            x = 57+rnd(i+j*6)%69
            bar(c,x,y+j,1+rnd(i+j)%9,"CDBE"[(j+i)%4])

def stud(c,x,y):
    oval(c,x,y,2,2,"k")
    oval(c,x,y-1,1,1,"n")
    dot(c,x-1,y-1,"p")

def band(c,x,y,h):
    for i,k in enumerate("AonmlmnkA".elems()):
        bar(c,x+i,y,1,k,h)
    for j in range(y+4,y+h-1,9):
        stud(c,x+4,j)

def rail(c,y):
    for j,k in enumerate("ponmlA".elems()):
        bar(c,53,y+j,87,k)
    for x in [55,61,69,81,103,119,127,135]:
        bar(c,x,y,3,"o")
        dot(c,x,y+2,"l")

def lid(c,y):
    bar(c,54,y,85,"A",3)
    for j in range(19):
        dx = max(0,6-j*2)
        bar(c,52+dx,y+j+1,89-2*dx,"A")
    boards(c,y+2,8)
    boards(c,y+10,9)
    for j,k in enumerate("lnppo".elems()):
        bar(c,58-j,y+j,77+2*j,k)
    for x in [54,66,118,130]:
        band(c,x,y+4,15)
    for x in [75,111]:
        stud(c,x+3,y+10)
    for s in [-1,1]:
        path(c,[(96,y+4),(96+s*8,y+10),(96+s*13,y+10),(96+s*6,y+12),(96,y+18)],"n",1)
        path(c,[(96,y+4),(96+s*8,y+10),(96+s*13,y+10)],"p")
    oval(c,96,y+11,4,4,"k")
    oval(c,96,y+10,3,3,"e")
    bar(c,95,y+8,2,"g",2)
    rail(c,y+18)

def draw(i):
    i = i%48
    # A weighted hinge, with a short rebound at both stops.
    lift = [0,0,0,0,0,0,0,0,0,0,-1,-2,1,6,12,17,20,19,18][i] if i<19 else (18 if i<37 else [17,16,14,11,7,3,0,1,0,0,0][i-37])
    q = min(1.0,max(0.0,(i-4)/10.0)*min(1.0,(45-i)/6.0))*(0.95+0.05*wave(i/12.0))
    c = [row[:] for row in ruins]
    px.stage(c,"temple")
    z = 57-int(max(0.0,min(1.0,(i-12)/8.0,(43-i)/6.0))*39)+int(2*wave(i/12.0))
    light(c,q*(0.24+max(0,57-z)/54.0),z)
    px.stage(c,"light")
    for x in [55,123]:
        bar(c,x,84,14,"0",7)
        for j,k in enumerate("mnlk".elems()):
            bar(c,x+j,86+j,14-2*j,k)
    bar(c,53,60,87,"0",27)
    boards(c,64,10)
    boards(c,74,10)
    rail(c,81)
    for x in [54,66,118,130]:
        band(c,x,65,21)
    for y in [71,78]:
        for x in [79,113]:
            stud(c,x,y)
    layers = [("wing",55,74),("wing",121,74,True),("lock",89,56)]
    rail(c,61)
    px.stage(c,"chest.base")
    y = 39-lift
    if lift<4:
        lid(c,y)
    else:
        # The lip swings back around a fixed hinge. The interior faces the camera.
        lean = min(8,lift//2)
        for j in range(62-y):
            d = min(lean,max(0,(61-y-j)//4))
            w = 42-d
            edge = "klmnpo"[min(j,5)] if j<6 else "A"
            bar(c,96-w,y+j,w*2+1,edge)
            if j>=5:
                bar(c,98-w,y+j,2*w-3,"m")
                bar(c,101-w,y+j,2*w-9,"k")
                bar(c,103-w,y+j,2*w-13,"B" if j%6!=0 else "A")
        for s in [-1,1]:
            for step in range(3):
                x = 96+s*(39-step)
                line(c,x-s*lean,y+2,x,59,"pnl"[step])
                line(c,x-s*lean,y+2,x-s*(lean+7),y+10,"onm"[step])
            for h in [7,15,22]:
                stud(c,96+s*(38-lean+h//4),y+h)
            path(c,[(96+12*s,y+12),(96+20*s,y+6),(96+24*s,y+9),(96+19*s,y+12),(96+24*s,y+17)],"m")
            line(c,96+s*25,59,96+s*29,48,"o",1)
            stud(c,96+s*28,52)
        bar(c,79,y,35,"p")
        bar(c,90,y+2,13,"m",3)
    px.stage(c,"lid")
    if lift>0:
        for j in range(lift):
            w = 31+9*j//lift
            bar(c,96-w,61-lift+j,2*w+1,"k")
            bar(c,98-w,61-lift+j,2*w-3,"bcdefgh"[j*7//lift])
            for s in [-1,1]:
                line(c,96+s*w,61-lift+j,96+s*41,61-lift+j,"m" if j%3 else "n")
        for j in range(22):
            x = 60+rnd(j)%72
            oval(c,x,60-rnd(j+2)%min(5,lift),3,1,"opg"[j%3])
    if q>0:
        bar(c,96-int(39*q),61,int(78*q)+1,"g" if q>0.7 else "f")
        for s in [-1,1]:
            for j in range(int(16*q)):
                bar(c,96+s*(20+j//2),62+j,1,"edc"[j//6])
    px.stage(c,"interior")
    if lift>=3:
        # Broken shafts and specular glints expand from the hinges.
        for j in range(12):
            w = 1+rnd(j)%3
            x = 96+rnd(j+1)%48-24
            h = (61-z)*(3+rnd(j)%6)//11
            for u in range(h):
                r = x+(x-96)*u//57
                if u<4 or (u+j)%5!=0:
                    bar(c,r,60-u,w if u<h//2 else 1,"hggfed"[min(5,u*6//max(1,h))])
        # Diffraction streaks taper along the jewel's facets.
        for s in [-1,1]:
            a = int(5*wave(i/12.0))
            for j in range(6,26+a):
                u = 96+s*j
                dy = (j-6)//7
                if j<16+a:
                    bar(c,u,z-1,1,"e" if j<10 else "d",3)
                dot(c,u,z,"g" if j<11 else ("f" if j<16+a else "e"))
                if j<18-a:
                    dot(c,96,z+s*j,"g" if j<10 else "e")
                if j<14 and j!=11:
                    dot(c,u,z+s*(j//2+dy),"f" if j<9 else "d")
                if j<10:
                    dot(c,u,z-s*(j-3),"e")
            dot(c,96+11*s,z-s*9,"h")
        for j in range(28):
            t = ((i+j*7)%24)/24.0
            x = 96+int((14+28*t)*wave(t*0.37+j/7.3))
            v = 59-int(60*t)
            if v>=z-9:
                if j%5==0 and t<0.76:
                    stamp(c,x-2,v-2,book.parts["spark"])
                else:
                    bar(c,x,v,1,"fhi"[j%3],1+j%3)
        layers.append(("star",89,z-7))
    px.stage(c,"rays")
    return book.frame(192,108,layers,base=c)

frames = {"f"+str(i):draw(i) for i in range(48)}
px.write_json("chest.sprite.json",{
    "version":1,"title":"星をほどく宝箱","entityId":"chest.sprites",
    "legend":book.legend,
    "sprites":{"chest":{"kind":"background","anchor":{"x":0,"y":0},"frames":frames,
        "clips":{"idle":{"frames":frames.keys(),"fps":12}}}},
})
