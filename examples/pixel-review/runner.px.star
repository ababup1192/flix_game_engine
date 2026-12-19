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
    bar(c,0,72,W,"a",18)
    for i in range(12):
        x = (i*16-f*4)%192-16
        k = noise(i*13)
        bar(c,x,72,15,"c",5)
        bar(c,x+1,72,14,"d")
        bar(c,x,73,14,"b")
        bar(c,x,76,16,"0")
        bar(c,x+2,77,12,"U",2)
        bar(c,x+2,77,10,"c")
        bar(c,x+7,80,15,"U",5)
        bar(c,x+8,80,12,"b")
        bar(c,x+4,85,15,"1",4)
        for j in range(8):
            u = x+noise(k+j)%16
            y = 72+noise(j+k)%13
            bar(c,u,y,2,"cbaU"[j%4])
        for j in range(7):
            u = x+j*2
            v = 71-noise(k+j)%5
            line(c,u,72,u-2,v,"u")
            line(c,u,72,u+1,v+1,"w")
            dot(c,u-1,v+1,"y")
        bar(c,x,71,16,"x")
        bar(c,x+3,71,k%9,"z")
        bar(c,x+k%6,72,4,"w")
        if i%3==2:
            for j in range(3):
                u = x+noise(k+j)%13
                v = 66-noise(k+3*j)%4
                line(c,u,70,u-2,v,"v")
                bar(c,u-3,v,3,"O")
                dot(c,u-2,v-1,"I")
    for i in range(50):
        x = (noise(i+3)-6*f)%288-5
        y = 90-noise(3*i+5)%6
        line(c,x,90,x-3,y,"a",1)
        line(c,x,90,x+2,y-1,"u")
        dot(c,x+2,y-1,"w")

# Feet stay on the same cobblestone during the four contact frames.
knees = [(7,5),(5,6),(3,6),(0,7),(-4,6),(-6,4),(-5,4),(-3,5),(1,5),(5,4),(7,2),(8,2)]
ankles = [(7,71),(3,71),(-1,71),(-5,71),(-9,69),(-12,65),(-12,62),(-10,62),(-6,65),(0,66),(6,66),(10,68)]

def leg(c,p,hip,front):
    x,y = knees[p]
    u,v = ankles[p]
    knee = (75+x,hip+y)
    end = (75+u,v-3)
    for start,finish in [((75,hip),knee),(knee,end)]:
        line(c,start[0],start[1],finish[0],finish[1],"0",2)
        line(c,start[0],start[1],finish[0],finish[1],"V" if front else "1",1)
    line(c,76+x,hip+y,76+u,v-3,"K" if front else "3")
    bar(c,74+x,hip+y,3,"o" if front else "m")
    return ("runner.lift" if p>=4 and p<=8 else "runner.boot",72+u,v-5)

def courier(f):
    f = f%N
    c = [r[:] for r in sky]
    terrain(c,f)
    p = f%12
    back = (p+6)%12
    hip = [58,60,60,59,57,56][p%6]
    oval(c,75,73,12 if p%6<4 else 9,1,"0")
    for i in range(2):
        age = (f+i*3)%6
        x = 69-4*age-i*3
        y = 71-[0,2,3,4,4,3][age]
        bar(c,x,y,3-age//2,"HF"[i])
        dot(c,x-1,y-1,"I")
    # The scarf and the satchel settle a beat after the shoulders.
    for j in range(30):
        v = hip-10-int(2.8*wave(f/6.0-j/23.0))+j//9
        bar(c,75-j,v,1,"A",4)
        bar(c,75-j,v,1,"D",3)
        dot(c,75-j,v,"F")
        if j%8<5:
            dot(c,75-j,v+1,"E")
        if j>18:
            dot(c,75-j,v+5,"C")
    legs = [leg(c,back,hip,False),leg(c,p,hip,True)]
    arc = [6,5,3,0,-4,-6,-6,-5,-3,0,4,6]
    a = arc[p]
    u,v = 78+a,hip-3-abs(a)//3
    line(c,78,hip-6,u,v,"0",2)
    line(c,u,v,u+4,v-3,"0",2)
    line(c,78,hip-6,u,v,"c",1)
    line(c,u,v,u+4,v-3,"n",1)
    x,y = 70,hip-23
    if a>2:
        sleeve = [("runner.arm.back",67+(6-a)//2,hip-9),("runner.glove",68+(6-a),hip-4)]
    elif a< -2:
        sleeve = [("runner.arm.front",74,hip-9),("runner.glove",77-a,hip-7+a//2)]
    else:
        sleeve = [("runner.arm.mid",73,hip-9),("runner.glove",77,hip-6)]
    return book.frame(W,H,legs+[
        ("runner.glove",80+arc[p],hip-9-abs(arc[p])//3),
        ("runner.jacket",69,hip-9),
        ("runner.mail",65,hip-8+[0,0,1,1,0,0][p%6]),
    ]+sleeve+[
        ("runner.feather",64,y+int(1.5*wave(f/6.0))),
        ("runner.hair",x,y),
        ("runner.blink" if f==19 else "runner.eye",x+15,y+7),
        ("runner.collar",69,hip-11)
    ],base=["".join(r) for r in c])

frames = {"f"+str(i):courier(i) for i in range(N)}
px.write_json("runner.sprite.json",{"version":1,"title":"暁の配達人","entityId":"courier.sprites","legend":book.legend,
    "sprites":{"runner":{"kind":"background","anchor":{"x":0,"y":0},"frames":frames,
        "clips":{"idle":{"frames":frames.keys(),"fps":16}}}}})
