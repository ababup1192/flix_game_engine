load("brush.star","bar","line","oval","path","poly","dot","stamp","wave")
book = px.parts("chest.parts.json")

def rnd(n):
    return ((n*317+827)%9973*((n*139+893)%8719))%65521

def temple():
    c = [["1"]*192 for j in range(108)]
    for r,k in [(85,"2"),(62,"3"),(53,"2"),(48,"b"),(40,"c"),(31,"d")]:
        oval(c,96,44,r,r,k)
    for n in range(70):
        x = rnd(n)%192
        bar(c,x,0,1+n%5,"12ab"[n%4],rnd(n+7)%39)
    for x,w in [(4,16),(50,11),(142,10),(183,17)]:
        for j in range(6):
            y = j*14-6
            bar(c,x-w,y,w*2,"1",13)
            for i,k in enumerate("22343433".elems()):
                bar(c,x+(1 if x<96 else -1)*(i*w//8),y,1+w//8,k,12)
            bar(c,x-w+2,y,w*2-4,"3")
            line(c,x-4,y,x+2,y+4,"1")
        for i in range(5):
            bar(c,x-w-i,65+i*3,2*(w+i),"2",3)
            bar(c,x-w-i,65+i*3,2*(w+i),"4")
        for y in [11,15,61]:
            bar(c,x-w-3,y,2*w+6,"1",4)
            bar(c,x-w-3,y,2*w+6,"4")
    for n in range(92):
        x = rnd(n+42)%192
        if x>69 and x<122:
            continue
        for j in range(rnd(n)%16):
            u = x+int(2*wave(j/13.0+n))
            bar(c,u,j*2,1,"a",3)
            if j%3!=0:
                oval(c,u+(1 if j%2 else -1),j*2,2,1,"abcc"[rnd(n+j)%4])
    for n in range(74):
        x = rnd(n)%192
        y = 63+rnd(n+2)%16
        oval(c,x,y,4+n%7,3+n%6,"1")
        oval(c,x,y-4,3+n%7,2,"abc"[n%3])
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
    for n in range(52):
        x = rnd(n)%52
        stamp(c,x if n%2 else 184-x,64+rnd(n+1)%10,book.parts["fern"])
    for x in [0,190,14,168,179,27,8]:
        oval(c,x,107,13,9,"0")
        oval(c,x,101,9,3,"a")
        stamp(c,x,92,book.parts["fern"])
    return c

ruins = temple()

def light(c,q):
    for s in [-1,1]:
        for y in range(17,77):
            if abs(y-50)<int(35*q):
                bar(c,96+s*(35 if s<0 else 36),y,1,"e" if q>0.7 else "d")
                if y%14==8:
                    bar(c,96+s*39-3,y,7,"d")
        for n in range(96):
            x = 96+s*(rnd(n)%77)
            y = 81+rnd(n+3)%24
            if (x-96)*(x-96)+8*(y-88)*(y-88)<int(q*4100):
                bar(c,x,y,1+n%8,"bcddde"[n%6])
    # Wet masonry picks up more of the light toward the seam.
    for j in range(74,108):
        for u in range(27,166):
            fall = 3*(u-96)*(u-96)+13*(j-74)*(j-74)
            v = c[j][u]
            if fall<13000*q and v in "12345":
                m = int(v)
                c[j][u] = "1abccde"[min(6,m+(1 if fall<8000*q else 0))]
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
    light(c,q)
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
    if lift>=3:
        z = 57-int(min(1.0,(i-12)/8.0,(43-i)/6.0)*39)+int(2*wave(i/12.0))
        # Broken shafts and specular glints expand from the hinges.
        for j in range(12):
            w = 1+rnd(j)%3
            x = 96+rnd(j+1)%48-24
            h = (61-z)*(3+rnd(j)%6)//11
            for u in range(h):
                r = x+(x-96)*u//57
                if u<4 or (u+j)%5!=0:
                    bar(c,r,60-u,w if u<h//2 else 1,"hggfed"[min(5,u*6//max(1,h))])
        for u in range(-17,18):
            for v in range(-17,18):
                dist = u*u+v*v
                if dist<81 or (dist<225 and (u+v)%3==0):
                    dot(c,96+u,z+v,"gfedc"[min(4,dist//32)])
        for s in [-1,1]:
            reach = 9+int(4*wave(i/12.0))
            line(c,96+s*7,z,96+s*(reach+5),z,"f")
            line(c,96,z+s*6,96,z+s*reach,"g")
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
    return book.frame(192,108,layers,base=["".join(row) for row in c])

frames = {"f"+str(i):draw(i) for i in range(48)}
px.write_json("chest.sprite.json",{
    "version":1,"title":"星をほどく宝箱","entityId":"chest.sprites",
    "legend":book.legend,
    "sprites":{"chest":{"kind":"background","anchor":{"x":0,"y":0},"frames":frames,
        "clips":{"idle":{"frames":frames.keys(),"fps":12}}}},
})
