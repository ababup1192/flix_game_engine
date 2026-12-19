load("draw.star","canvas","stamp","wave","bar","line","dot","path","oval")

# Profile facing left. Leave one dark ring around the eye against the pale cheek.
face = [
    ".................SSSSSSSSSTT",
    ".............STTTTTTTTTTTTTTT",
    ".........SSSTTGGGGFFGGHHIIJJJJ",
    "......SSTTTGGFFEEEEFFGGGHIIJJJJ",
    "....STTTTGGFFEEEDEEFFFGGGHIIJJJJ",
    "...STTTGGGFFFFEDEEEFFFGGHHIIJJJJ",
    "..STTIGGGFFGGEEEFFGGGGGHHHIIJJJJ",
    ".STTIIHHGGGGGGFFGGGHHHHHHHIIIJJJ",
    "STTJIHHHHHHHHHHHHHHHHIIIIIHHIJJJ",
    "STJIHHHHIIIIIIHHHHHHIIJJJIHHIJJJ",
    "STTIIIIHIIAAAIHHHHIIJJJJJIHIIJJJ",
    ".STTIIIIIAJAAAIIIHIIJJJJIHHIIJJJ",
    "..STTHHHIAAAAAIIHHIIIIIIHHIIIJJJ",
    "....STTTIIAAAIHHHHHHHHHHHIIIJJJI",
    ".....STTIIIIIHHHIHHGGGGHHIIJJJII",
    "......STTTTIIIHHHHGGGGGHIIJJJIIG",
    "........STTTTIIIIIHHHHIIIJJJIIHG",
    "..........SSTTTIIIIIIIIIJJJIIHHG",
    ".............STTTTTTTTTTTIIHGGE",
    "................SSSSSTTIIHHGFE",
]

def fish(t):
    c = canvas(185,111)
    # Ease into the light, rise, then let the tail overtake the body.
    x = 11+int(16*(1+wave(t+0.25)))
    y = 36+int(16*wave(t+0.08))
    tips = {}
    for i in range(111,18,-1):
        v = y+10+int(i*0.12+wave(t*2-i/94.0)*i*i/1050)
        h = max(3,13-abs(i-32)//4)
        if i>=70:
            d = i-70
            for sign in [-1,1]:
                m = v+sign*d*3//5
                width = max(0,min(d//2,(110-i)//3))
                for j in range(-width,width+1):
                    k = "HGFEFHIJ"[min(7,abs(j)*7//max(1,width))]
                    dot(c,x+i,m+j,k)
                if sign in tips:
                    line(c,x+i,m,x+i+1,tips[sign],"I")
                tips[sign] = m
                dot(c,x+i,m,"I")
                dot(c,x+i,m+sign*width,"T")
            if i>77:
                continue
        if i<58 and i>26:
            n = min(i-26,(58-i)//2)
            bar(c,x+i,v-h-n,1,"G" if i%4 else "I",n+1)
            dot(c,x+i,v-h-n,"T")
        for j in range(-h,h+1):
            a,b = i+j//2,j-i//4
            k = "TTJJIIHH"[min(7,(j+h)*8//(2*h+1))]
            if wave(a/25.0)+wave(b/23.0)>0.26:
                k = "GHGFFEED"[min(7,(j+h)*8//(2*h+1))]
            if (i+(j//4%2)*3)%6 == [2,1,1,2][j%4]:
                k = "I" if k in "DEFG" else "T"
            dot(c,x+i,v+j,"T" if abs(j)==h else k)
    stamp(c,x,y,face)
    for i in range(27):
        h = min(i//2,26-i)
        v = y+14+int(i*(0.54+0.24*wave(t*2)))
        bar(c,x+i+24,v,1,"G" if i%4 else "I",h)
        dot(c,x+i+24,v+h,"T")
        dot(c,x+i+24,v,"J")
    for q in range(2):
        p = [(x+3,y+12)]
        for i in range(1,30):
            p.append((x+3+i//2+int(6*wave(i/34.0+0.5)),y+12+int(i*(0.55+q*0.32)+wave(i/30.0+t)*2)))
        path(c,p,"I" if q else "G")
    for i in range(22):
        a = (i/22.0+2*t)%1
        u = x+48+int(a*78)
        v = y+11+int(24*wave(i/7.0+t)+11*wave(2*t-i/14.0))
        bar(c,u,v,2 if a>0.6 else 3,"QTI"[i%3])
    return c

def reflection(t):
    c = canvas(150,82)
    r = px.rng(130)
    for i in range(148):
        p = r.random()
        u = int(59+16*wave(t+0.25)+wave(p+t*2)*12)+r.randint(-37,37)
        v = r.randint(0,81)
        if wave(t*3+p)>v/59.0-0.85:
            bar(c,max(0,u),v,r.randint(3,11),"nGFHI"[max(0,4-v//10-i%3)])
    return c
