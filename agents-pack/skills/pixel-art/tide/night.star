load("draw.star","canvas","bar","dot","line","oval","wave","path","stamp")

def shrine(c,x,y,size,levels,r):
    # Roof corners turn up in the last quarter. The under-eaves stay cool.
    h = size//2+2
    for i in range(levels):
        w = size-i*2
        b = y-i*h
        bar(c,x-w//2,b-h,w+1,"2",h)
        for j in range(x-w//2+2,x+w//2-1,4):
            bar(c,j,b-h+2,2,"F" if r.random()<0.4 else "m",h-4)
            dot(c,j,b-h+3,"I")
        for u in range(-w,w+1):
            a = abs(u)
            bend = max(0,a*4//w-2)
            t = b-h+(a*7//w)-bend*bend
            bar(c,x+u,t,1,"1",4)
            dot(c,x+u,t,"6" if u>0 else "4")
            dot(c,x+u,t+3,"n" if a%4==1 else "3")
    bar(c,x-1,y-levels*h-13,2,"2",14)
    for i in range(4):
        bar(c,x-2,y-levels*h-3*i-2,5,"3")
    dot(c,x,y-levels*h-14,"H")

def sky():
    c = canvas(480,300)
    r = px.rng(211)
    for y in range(182):
        for x in range(480):
            d = math.hypot(x-307,y-83)
            light = max(0,1-d/159.0)
            value = min(17,int(y/13.0+light*light*(24-y/8.5)+0.36*((x+y)%2)))
            dot(c,x,y,"12b3c4dd%&ef*+gh89"[value])
    oval(c,307,83,44,44,"9")
    oval(c,307,83,42,42,"j")
    for x,y,w,h in [(283,69,10,8),(288,76,10,5),(290,60,5,6),(298,62,9,4),(280,82,4,5),(335,89,7,5),(327,93,5,5),(334,83,3,3),(316,54,4,3),(301,113,5,3)]:
        oval(c,x,y,w,h,"9")
    for i in range(210):
        x,y = r.randint(0,479),r.randint(0,110)
        if (x-307)*(x-307)+(y-83)*(y-83)>2400:
            dot(c,x,y,"68f9"[i%4])
            if i%15==0:
                line(c,x-1,y,x+1,y,"7")
                line(c,x,y-2,x,y+2,"7")
                dot(c,x,y,"j")
    for i in range(24):
        x,y = r.randint(-30,480),r.randint(40,145)
        if abs(x-307)<55 or (x>235 and x<370):
            continue
        size = r.randint(16,57)
        for u in range(-size,size):
            a = 1+int((size-abs(u))*(0.12+0.06*wave(u/23.0)+0.04*wave(u/13.0)))
            bar(c,x+u,y-a,1,"3456"[y//40],a)
            if u%5!=0:
                dot(c,x+u,y-a,"67fg"[y//40])
        bar(c,x-size-12,y-1,size*2+17,"67fg"[y//40])
        bar(c,x-13,y+2,size,"78gh"[y//40])
    for x,y,n in [(264,103,52),(312,110,84),(239,67,41),(285,118,33)]:
        bar(c,x,y,n,"8")
        bar(c,x+8,y-2,n-18,"9")
    for x,y in [(222,85),(236,79),(231,91),(257,73),(209,90)]:
        stamp(c,x,y,["33....3","..3..3.","...33.."])
    for layer in range(3):
        for x in range(480):
            a = x+layer*165+32
            ridge = int(150+layer*12+wave(a/183.0)*15+wave(a/55.0)*6+wave(a/27.0)*3+wave(a/13.0)*2+r.randint(0,2))
            for y in range(ridge,182):
                dot(c,x,y,["566778","445678","334567"][layer][min(5,(y-ridge)//7)])
    shrine(c,112,174,24,4,r)
    shrine(c,408,178,19,3,r)
    for x in range(480):
        b = int(184-25*max(0,1-abs(x-94)/95.0)-15*max(0,1-abs(x-413)/60.0)+3*wave(x/47.0))
        if b<182:
            bar(c,x,b,1,"2",182-b)
            if x%3==0:
                h = r.randint(2,10)
                for j in range(h):
                    w = j//3
                    bar(c,x-w,b-h+j,w*2+1,"3")
        if x%13==0 and b<178:
            bar(c,x,b+2,9,"1",5)
            bar(c,x-2,b+1,13,"2",2)
            bar(c,x+2,b+3,2,"G",2)
            bar(c,x+5,b+3,1,"I",2)
    for y in range(182,300):
        bar(c,0,y,480,"dcbbbaaa11201"[(y-182)//10])
    for i in range(1300):
        x,y=r.randint(0,479),r.randint(182,299)
        bar(c,x,y,r.randint(2,17),"cdeedcbbabab1"[(y-182)//10])
    return c

def lake(t):
    # Restrict the changing surface to a strip. Phase varies with distance.
    c = canvas(480,85)
    r = px.rng(177)
    for i in range(720):
        y = r.randint(0,84)
        p = t+r.random()
        x = r.randint(0,479)+int(4*wave(p))
        a = abs(x-307)
        k = "cdef"[int(1.6+1.5*wave(p))]
        if a < 9+y//2+r.randint(0,26):
            k = "efgh89j"[int(3+2.99*wave(p))]
        elif min(abs(x-112),abs(x-408))<10 and y<28:
            k = "nGmH"[i%4]
        elif y>40:
            k="bbcdd"[i%5]
        w = 2+int(6*(1+wave(p+0.18)))
        bar(c,max(0,min(480-w,x)),y,w,k)
    return c
