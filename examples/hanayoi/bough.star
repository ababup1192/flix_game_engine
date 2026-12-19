load("brush.star","wave","dot","bar","oval","line","poly","soft","ink","path","curve")
load("lake.star","noise")

def twig(c,pts,r):
    knots = curve(pts)
    n = len(knots)-1
    for i in range(n):
        x,y = knots[i]
        a,b = knots[i+1]
        w = r*(n-i)//n
        line(c,x,y,a,b,"0",w)
        if w>0:
            line(c,x,y-w+1,a,b-w+1,"L")
            line(c,x,y+w-1,a,b+w-1,"M")
        if w>3:
            line(c,x,y+1,a,b,"K",1)

def bloom(c,x,y,r,near,seed=0):
    # Shadow clusters overlap first. The gaps between them show the night sky.
    for i in range(24):
        a = noise(i+(seed if seed else x*9+y))
        u,v = x+a%(2*r)-r,y+(a//31)%r-r//2
        z = 1+(a//11)%4
        if i<12:
            oval(c,u,v+3,z+2,z,"k" if i%2==1 else "l")
        else:
            oval(c,u,v,z+1,z,"lmno"[a%4] if near else "klm"[a%3])
            bar(c,u-z,v-z+1,z+1,"oqp"[i%3] if near else "mn"[i%2])
    for i in range(34):
        a = noise(i+(seed*3 if seed else 10*x+y))
        u,v = x+a%(2*r)-r,y+(a//9)%r-r//2
        bar(c,u,v,1+a%3,"npoqrs"[a%6] if near else "lmno"[a%4])
        if i%4==0:
            bar(c,u+1,v-1,2,"r" if near else "p")
            dot(c,u-1,v+1,"p" if near else "n")
            dot(c,u,v+1,"m")

def tree(c):
    for x,y,r in [(0,60,20),(23,40,18),(39,27,16),(72,6,24),(98,2,16),(141,0,18),(321,26,15),(344,55,17)]:
        bloom(c,x,y,r,False)
    soft(c,[(-22,109),(6,74),(16,57),(9,45),(37,20),(85,9),(166,-6),(157,-21),(64,-12),(10,8),(-9,22)],"0")
    soft(c,[(-5,71),(14,42),(4,46),(36,18),(84,9),(138,-4),(71,0),(29,9),(-7,27)],"L")
    ink(c,[(-1,80),(9,64),(10,51),(22,33),(35,23),(59,13),(85,10)],"N")
    ink(c,[(5,48),(26,24),(56,11),(82,10)],"M")
    ink(c,[(10,38),(26,19),(45,11)],"0")
    for x in [8,12,15]:
        ink(c,[(x-14,79),(x-8,62),(x-3,54)],"M")
    twig(c,[(25,18),(47,35),(60,35),(80,45),(91,48)],4)
    twig(c,[(40,26),(53,26),(69,15),(89,15),(120,6)],4)
    twig(c,[(93,1),(123,12),(151,15),(162,26),(173,31)],5)
    twig(c,[(355,55),(339,33),(328,31),(309,7)],5)
    for x,y,r in [(11,8,28),(43,12,14),(58,4,20),(92,2,21),(125,8,13),(148,9,15),(346,11,24),(330,15,13)]:
        bloom(c,x,y,r,True)

def branches(c,t):
    for i,p in enumerate([(34,32,55,52),(56,35,78,40),(78,16,91,19),(123,12,138,24),(154,14,167,32),(14,53,23,73),(346,29,320,33)]):
        x,y,u,v = p
        dx,dy = int(2.7*wave(t-i/8.0)),int(1.35*wave(t-i/8.0+0.3))
        twig(c,[(x,y),(u-10+dx//2,v-4),(u-4+dx,v+1+dy),(u+7+dx,v-2+dy)],1)
        bloom(c,u+dx,v+dy,9+i%3,True,117+i*73)

def lantern(c,t):
    # The rope hangs from two points, the flame and the heavy shell lag behind it.
    f = wave(t*3)+0.48*wave(t*7+0.1)
    level = 1 if f>0.36 else (-1 if f< -0.6 else 0)
    a = int(3*wave(t-0.03))
    x = 149+int(5*wave(t-0.14))
    y = 105+int(1.6*wave(t*2))
    knots = curve([(149,6),(146+a,36),(x,y-33)])
    path(c,knots,"K",1)
    path(c,knots,"O")
    for i in range(0,len(knots),2):
        u,v = knots[i]
        line(c,u-1,v+1,u+1,v-1,"H")
    oval(c,x,y-34,4,5,"L")
    oval(c,x,y-34,2,3,"H")
    oval(c,x,y-34,1,1,"M")
    for j in range(-29,30):
        w = int(19*math.pow(1-j*j/1156.0,0.5))
        bar(c,x-w-1,y+j,2*w+3,"K")
        for i in range(-w,w+1):
            d = (i-2)*(i-2)+(j+1)*(j+1)//2
            hot = max(0, min(8, 7+level-d//69))
            rib = (j+i*i//108)%5
            shade = hot-(1 if rib==0 else 0)
            dot(c,x+i,y+j,"BCDEFGHIJ"[max(0,shade)])
        dot(c,x+w,y+j,"R")
        if j%4!=0:
            dot(c,x-w+1,y+j,"F")
    for s in [-1,1]:
        v = y+s*29
        bar(c,x-12,v-2,25,"0",5)
        bar(c,x-11,v-1,23,"M",2)
        bar(c,x-8,v,17,"O")
        bar(c,x+3,v,5,"H")
        bar(c,x-12,v-2*s,24,"Q")
    u = x+int(7*wave(t-0.22))
    line(c,x,y+32,u,y+42,"M",1)
    line(c,x,y+32,u,y+42,"I")
    oval(c,u,y+41,3,3,"L")
    oval(c,u,y+41,2,2,"E")
    dot(c,u+1,y+40,"I")
    for j in range(6):
        ink(c,[(u,y+44),(u+j-3,y+51),(u+j-4+int(5*wave(t-0.33)),y+60+j%3)],"BDEFGC"[j])
    bar(c,u-2,y+46,5,"H")
    return (x,y,level)

def petals(t):
    layers = []
    for i in range(44):
        a = (t+i/44.0)%1.0
        seed = noise(i*11+542)
        x = int((seed%368)+136*a+12*wave(a*2+i))%368-8
        y = int(219*a+5*wave(a*3+i))-9
        layers.append(("wind.petal" if wave(3*t+i*0.14)>0.2 else "wind.tip",x,y,wave(a*4)>0))
    return layers

def glow(c,x,t,power):
    # The same emitter illuminates the water, strands of hair and folds of the sleeve.
    for j in range(26):
        u = x+int(3*wave(2*t+j*0.18))+(j*19)%13-6
        k = "MOPQG"[max(0,min(4,int(1.8+1.5*wave(j/11.0+2*t))+power))]
        bar(c,u,132+j*2,1+noise(j)%6,k)
    for i in range(20):
        u,v = i*7%38+x-20,148+(i*19)%48
        bar(c,u+int(wave(i*0.3+t*2)*3),v,3,"M" if power<1 else "P")

def bounce(c,x,y,bright):
    pal = {"1":"L","0":"M","L":"N","M":"P","V":"W","W":"X","Y":"Z","Z":"T","X":"Y","B":"D","C":"D","D":"F"}
    r = 46+bright*3
    for j in range(68,143):
        for i in range(171,204):
            if (i-x)*(i-x)+(j-y)*(j-y)<r*r :
                c[j][i] = pal.get(c[j][i],c[j][i])
    for j in range(173,198):
        for i in range(166,199):
            if c[j][i]=="D" and i<184+bright*2:
                c[j][i]="E" if bright<1 else "F"
