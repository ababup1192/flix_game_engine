load("brush.star", "bar", "dot", "line", "oval", "path", "poly", "stamp", "wave")

book = px.parts("runner.parts.json")
W,H = 160,90
N = 48

def noise(i):
    return (i*353+741)%971 * ((i+953)*3923%1177)

def dawn():
    c = [["K"]*W for _ in range(H)]
    for y in range(56):
        bar(c,0,y,W,"KLMNOPQRS"[min(8,y//6)])
    for j in range(85):
        x = noise(j*5)%W
        y = noise(j+1)%35
        bar(c,x,y,noise(j*3)%12,"LMNOPQ"[y//6])
    for r,k in [(24,"P"),(20,"Q"),(17,"R"),(15,"T"),(14,"9")]:
        oval(c,110,32,r,r,k)
    for x,y,length in [(8,13,38),(58,28,18),(91,35,16),(122,22,40),(132,8,30),(32,33,24),(-3,26,23),(110,39,60)]:
        for i in range(12):
            u = noise(i+7*x)%length
            r = 1+noise(i+3)%7
            oval(c,u+x,y-r//2,r+1,r//2,"L" if y<20 else "O")
            bar(c,u+x-r,y-1,2*r,"N" if y<20 else "Q")
        bar(c,x-8,y,length+8,"S")
        bar(c,x+5,y+2,length//3,"R")
    for i in range(26):
        x,y = noise(i+32)%160,noise(i*3)%22
        dot(c,x,y,"SI"[i%2])
    for n in range(2):
        for x in range(W):
            h = int(48+6*n+wave(x/92.0+n*0.4)*5+wave(x/42.0+n*0.12)*4+wave(x/18.0)*2)-noise(x)%3
            bar(c,x,h,1,"XM"[1-n],64-h)
            if noise(x+1)%4==1:
                bar(c,x,h,1,"O" if n==0 else "Y",4)
    # A distant citadel sits outside the runner's silhouette.
    for x,y,r in [(6,32,5),(15,26,3),(21,18,4),(27,29,6),(32,22,3),(40,34,3),(134,39,4),(143,32,4),(152,28,3)]:
        bar(c,x-r,y+5,r*2,"W",60-y)
        bar(c,x+1,y+5,r,"X",49-y)
        poly(c,[(x-r-1,y+6),(x,y-4),(x+r+1,y+6)],"W")
        line(c,x,y-4,x+r,y+5,"Z")
        line(c,x,y-6,x,y-4,"V")
        bar(c,x-r-1,y+6,r*2+3,"V")
        for v in range(y+9,55,5):
            bar(c,x-r+1,v,1,"R",2)
            bar(c,x+1,v,1,"Q",2)
    bar(c,0,56,W,"Y",13)
    for i in range(94):
        u,v = noise(i)%W,56+noise(i+5)%13
        bar(c,u,v,i%8,"ROSP"[i%4] if abs(u-110)<12 else "LNM"[i%3])
    return c

sky = dawn()

def terrain(c,f):
    # The three periods close exactly after 48 frames.
    for i in range(3):
        x = (i*19+int(7*wave(f/48.0))+45)%160
        y = 22+int(3*wave(f/48.0+i*0.3))+3*i
        d = [0,1,2,1,0,-1,-2,-1][(f+i*2)%8]
        line(c,x-3,y-d,x,y,"4")
        line(c,x+1,y,x+3,y-d-1,"4")
    for i in range(4):
        x = (i*48-f*2)%192-17
        bar(c,x,60,48,"M",3)
        bar(c,x,60,48,"6")
        bar(c,x,59,48,"Y")
        for j in range(0,48,6):
            bar(c,x+j,56,2,"X",5)
            dot(c,x+j+1,56,"Z")
        bar(c,x,56,48,"X")
        bar(c,x,63,8,"W",10)
        for h in range(6):
            bar(c,x+8,63+h,6-h,"W")
            bar(c,x+42+h,63+h,6-h,"W")
    for x in [-96-f*2,0-f*2,96-f*2,192-f*2,288-f*2]:
        bar(c,x+5,55,7,"W",16)
        bar(c,x+10,58,2,"Y",13)
        stamp(c,x,37,book.parts["gate"])
    for i in range(32):
        x,y = (noise(i)-f*4)%192,32+noise(i+13)%37
        dot(c,x,y,"9" if i%4 else "H")
    px.stage(c,"skyline")
    bridge(c,f)
    px.stage(c,"bridge")
    for i in range(50):
        x = (noise(i+3)-6*f)%288-5
        y = 90-noise(3*i+5)%6
        line(c,x,90,x-3,y,"a",1)
        line(c,x,90,x+2,y-1,"u")
        dot(c,x+2,y-1,"w")

def bridge(c,f):
    # Carry chipped paving, the arch and the plants together across the seam.
    bar(c,0,72,W,"U",18)
    for i in range(-1,4):
        x = i*64 - f*4%64
        for j in range(15):
            inset = [15,11,8,6,5,4,3,2,2,1,1,0,0,0,0][j]
            bar(c,x+6+inset,78+j,52-inset*2,"0")
            bar(c,x+10+inset,81+j,44-inset*2,"K")
            bar(c,x+12+inset,82+j,40-inset*2,"W")
            for u in [x+6+inset,x+57-inset]:
                bar(c,u-2,77+j,4,"V")
                dot(c,u,77+j,"3")
        for j in range(8):
            u = x+8*j
            line(c,u,76,u+(32-8*j)//5,81 if j in [0,1,7] else 78,"1")
        for u,w in [(0,11),(11,18),(29,15),(44,9),(53,11)]:
            v = x+u
            bar(c,v,72,w,"b",5)
            bar(c,v+1,72,w-2,"K",2)
            bar(c,v+2,72,w-3,"7" if u in [11,44] else "M")
            bar(c,v+w//3,73,w//3,"L")
            bar(c,v+1,74,w//2,"V")
            dot(c,v+w-2,75,"W")
            bar(c,v,76,w,"a")
            dot(c,v+1,76,"U")
            line(c,v,72,v-2,75,"1")
        for j in range(14):
            u = x+noise(j*17)%64
            for v in range(71,71+noise(j)%11):
                dot(c,u,v,"u")
                if (j+v)%3==0:
                    bar(c,u-1,v,3,"w" if v<75 else "v")
                    dot(c,u-1,v-1,"x" if v<76 else "w")
        for j in range(22):
            u = x+(noise(37*j)%39)-5
            v = 71-noise(j)%4
            line(c,u,72,u-2,v,"v")
            line(c,u,72,u+2,v,"w")
            dot(c,u+2,v,"y" if j%3 else "z")
            bar(c,u-2,71,4,"x")
            if j%6==0:
                line(c,u,70,u-1,v-2,"w")
                bar(c,u-2,v-2,3,"O")
                dot(c,u,v-3,"I")

# One stride, in side view. Feet travel at the bridge speed during stance.
knees = [(7,5),(6,6),(4,7),(1,8),(-3,7),(-4,7),(-4,7),(-2,8),(2,8),(6,5),(8,2),(8,3)]
ankles = [(7,71),(3,71),(-1,71),(-5,71),(-9,69),(-12,65),(-12,61),(-10,61),(-6,64),(-1,67),(6,67),(10,69)]
# Elbow and fist offsets from the near shoulder. The other arm leads by half a cycle.
arms = [(-7,0,-13,2),(-7,2,-13,5),(-5,5,-6,10),(0,7,5,10),(3,6,9,6),(5,5,10,2),
        (6,4,10,-1),(6,5,11,1),(4,6,10,4),(1,7,7,8),(-3,6,0,11),(-6,3,-10,8)]

def leg(c,p,hip,near):
    x,y = knees[p]
    u,v = ankles[p]
    knee = (75+x,hip+y)
    end = (75+u,v-3)
    for radius in [2,1]:
        path(c,[(75,hip),knee,end],"0" if radius==2 else ("V" if near else "1"),radius)
    line(c,76,hip,76+x,hip+y-1,"K" if near else "3")
    line(c,76+x,hip+y,76+u,v-3,"W" if near else "3")
    bar(c,74+x,hip+y,3,"o" if near else "m")
    stamp(c,72+u,v-(7 if 4<=p and p<=8 else 6),book.parts["runner.lift" if 4<=p and p<=8 else "runner.boot"])

def arm(c,p,hip,near):
    x,y = (77 if near else 80),hip-10
    ex,ey,wx,wy = arms[p]
    elbow = (x+ex,y+ey)
    wrist = (x+wx,y+wy)
    path(c,[(x,y),elbow,wrist],"0",2)
    line(c,x,y,elbow[0],elbow[1],"q" if near else "n",1)
    line(c,x,y+1,elbow[0],elbow[1]+1,"n" if near else "l")
    line(c,x,y-1,elbow[0],elbow[1]-1,"t" if near else "p")
    line(c,elbow[0],elbow[1],wrist[0],wrist[1],"m" if near else "l",1)
    line(c,elbow[0],elbow[1]-1,wrist[0],wrist[1]-1,"p" if near else "n")
    bar(c,elbow[0]-1,elbow[1],3,"G" if near else "m")
    if near:
        bar(c,x-1,y-2,3,"i")
        bar(c,x-2,y-1,4,"f")
        bar(c,x-1,y,3,"d")
    stamp(c,wrist[0]-2,wrist[1]-2,book.parts["runner.glove"])

def scarf(c,f,hip):
    for strand in [1,0]:
        for j in range(36-9*strand):
            t = f/12.0-j/33.0+strand*0.29
            pull = j/35.0
            x = 76-j
            y = hip-14+strand*2+int(pull*(4*wave(t)+2*wave(f/8.0-j/21.0)+5*strand)-2*wave(f/6.0)*pull)
            width = max(1,2+int(1.5+1.5*wave(t+0.17))-strand-j//25)
            bar(c,x,y,1,"A",width+1)
            bar(c,x,y,1,"B" if strand else "D",width)
            if j<31 or j%3:
                dot(c,x,y,"C" if strand else "F")
            if width>3:
                dot(c,x,y+1,"D" if strand else "E")
            if j>31 and j%2:
                dot(c,x-1,y+width,"C")
            if j in [28,29,32]:
                bar(c,x,y,1,"G" if j!=29 else "F",width)

def courier(f):
    f = f%N
    c = [r[:] for r in sky]
    px.stage(c,"sky")
    terrain(c,f)
    px.stage(c,"terrain")
    p = f%12
    back = (p+6)%12
    hip = [56,58,58,57,55,54][p%6]
    oval(c,75,73,12 if p%6<4 else 9,1,"0")
    for i in range(2):
        age = (f+i*3)%6
        x = 69-4*age-i*3
        y = 71-[0,2,3,4,4,3][age]
        bar(c,x,y,3-age//2,"HF"[i])
        dot(c,x-1,y-1,"I")
    px.stage(c,"footfall")
    scarf(c,f,hip)
    px.stage(c,"scarf")
    leg(c,back,hip,False)
    px.stage(c,"leg.far")
    leg(c,p,hip,True)
    px.stage(c,"leg.near")
    arm(c,back,hip,False)
    px.stage(c,"arm.far")
    stamp(c,70,hip-12,book.parts["runner.jacket"])
    px.stage(c,"runner.jacket")
    stamp(c,63,hip-3+[0,0,1,1,0,0][p%6],book.parts["runner.mail"])
    px.stage(c,"runner.mail")
    arm(c,p,hip,True)
    px.stage(c,"arm.near")
    y = hip-27
    return book.frame(W,H,[
        ("runner.feather",63,y+2+int(1.5*wave(f/6.0))),
        ("runner.hair",73,y),
        ("runner.blink" if f==19 else "runner.eye",83,y+8),
        ("runner.collar",71,hip-14)
    ],base=c)

frames = {"f"+str(i):courier(i) for i in range(N)}
px.write_json("runner.sprite.json",{"version":1,"title":"暁の配達人","entityId":"courier.sprites","legend":book.legend,
    "sprites":{"runner":{"kind":"background","anchor":{"x":0,"y":0},"frames":frames,
        "clips":{"idle":{"frames":frames.keys(),"fps":16}}}}})
