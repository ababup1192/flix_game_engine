load("draw.star","canvas","bar","dot","line","oval","wave","path","stamp")

def wood(c,x,y,w,h,r):
    for j,k in enumerate("KLMMNNMLMK".elems()):
        bar(c,x+w*j//10,y,w//10+1,k,h)
    for i in range(h//2):
        u,v = r.randint(x,x+w-2),r.randint(y,y+h-5)
        bar(c,u,v,1,"NKOL"[i%4],r.randint(2,14))
    bar(c,x+w,y,1,"P",h)

def lantern(c,x,y):
    bar(c,x-1,y,2,"K",32)
    for w,d,k in [(10,14,"K"),(9,12,"D"),(8,12,"F"),(6,11,"G"),(5,10,"H"),(3,9,"I")]:
        oval(c,x,y,w,d,k)
    for j in range(-9,10,4):
        bar(c,x-7,y+j,15,"F")
        bar(c,x-4,y+j,9,"H")
    for j in [-13,11]:
        bar(c,x-6,y+j,13,"A",3)
        bar(c,x-4,y+j+1,9,"P")
    bar(c,x-2,y+17,5,"D",8)
    bar(c,x-1,y+17,2,"G",6)
    stamp(c,x-3,y-5,["...B...","..BCB..",".BCJCB.","BCJJJCB",".BCJCB.","..BCB..",".B.B.B.","B..B..B","..BBB..","..BBB.."])

def twig(c,x,y,r):
    for i in range(7):
        u,v = r.randint(x-14,x+14),r.randint(y-7,y+7)
        k = r.randint(0,2)
        oval(c,u,v,7,4,"kll"[k])
        for n in range(10):
            a,b=u+r.randint(-7,7),v+r.randint(-4,4)
            f = r.randint(0,3)+k
            bar(c,a,b,3,"lmnoqp"[f],2)
            bar(c,a+1,b-1,2,"mnoprs"[f])
            if f>3:
                dot(c,a,b+2,"t")

def pier():
    c = canvas(480,300)
    r = px.rng(67)
    # Mortised timber, capstones and reflected moonlight on the lip.
    for x in [29,115,222]:
        wood(c,x,240,18,61,r)
        for j in range(4):
            bar(c,x-1,265+3*j,22,"v",2)
            bar(c,x+11,265+3*j,8,"w")
        line(c,x+17,287,x+50,249,"0",5)
        line(c,x+17,282,x+49,248,"3")
    bar(c,0,238,268,"0",21)
    for y in [240,251]:
        bar(c,0,y,265,"L",7)
        for n in range(57):
            bar(c,r.randint(0,258),y+r.randint(0,5),r.randint(3,10),"KMN"[n%3])
    for x in range(-14,268,26):
        for j in range(9):
            u=x+j//2
            bar(c,u,230+j,25,"wvMLMNOPw"[j])
            bar(c,u+2,230+j,20,"xwONONPPx"[j])
            bar(c,u+r.randint(2,16),230+j,6,"wMMNLNQQx"[j])
        bar(c,x+5,239,25,"K",8)
        bar(c,x+6,239,23,"M",6)
        bar(c,x+6,239,21,"O")
        bar(c,x+16,241,3,"K",3)
        dot(c,x+16,241,"Q")
    for x in [12,82,152,242]:
        wood(c,x,211,10,29,r)
        for j,k in enumerate(["1","v","w","2","3","w"]):
            bar(c,x-1,209+j,14,k)
    for j in [217,226]:
        bar(c,0,j,162,"K",6)
        bar(c,0,j,162,"N",3)
        bar(c,0,j,162,"Q")
    # Left gate frames the open view.
    wood(c,26,-5,26,240,r)
    for u in [22,25,45]:
        bar(c,u,0,2,"A",234)
    bar(c,52,28,2,"E",200)
    for y in [40,49,179,207,224]:
        bar(c,21,y,37,"0",9)
        bar(c,22,y+1,35,"v",5)
        bar(c,23,y+1,33,"w")
        for u in range(24,56,7):
            bar(c,u,y+3,3,"1",2)
            dot(c,u,y+3,"R")
    bar(c,0,35,134,"K",10)
    bar(c,0,36,134,"N",5)
    bar(c,0,41,134,"E")
    path(c,[(52,73),(85,42)],"K",5)
    path(c,[(53,77),(90,44)],"P")
    for x in range(175):
        b = 18-max(0,x-115)*max(0,x-115)//175
        bar(c,x,b-25,1,"0",32)
        bar(c,x,b,1,"v",2)
        bar(c,x,b+5,1,"N",4)
        bar(c,x,b+9,1,"Q")
        if x%6<3:
            bar(c,x,b,1,"2",5)
    for x,y in [(76,112),(114,92)]:
        bar(c,x,42,1,"0",y-44)
        lantern(c,x,y)
    for x in range(55,192):
        y = 55+int(21*wave((x-55)/187.0))
        bar(c,x,y,1,"K",3)
        dot(c,x,y,"P")
        if x%21==4:
            stamp(c,x-2,y+2,["RRR","xyy","xyy",".xyy",".xyy","..xyy",".xyy",".xyy","..xyy"])
    # Foreground boughs with individual blossom clusters.
    for points,w in [([(486,1),(439,36),(381,46),(338,37)],6), ([(455,28),(404,11),(364,14),(328,26)],4), ([(477,17),(469,76),(444,98),(426,101)],4), ([(485,61),(438,72),(418,60),(386,63)],2), ([(132,-5),(175,29),(225,41)],3), ([(10,140),(51,152),(99,148)],3)]:
        path(c,points,"0",w)
        path(c,[(u,v+w) for u,v in points],"m")
    for x,y in [(454,4),(419,8),(377,5),(348,14),(312,20),(392,34),(371,47),(345,40),(460,43),(439,58),(409,61),(479,85),(445,98),(473,118),(128,3),(170,20),(198,34),(222,43),(190,55),(145,64),(15,154),(48,156),(86,150)]:
        twig(c,x,y,r)
    for i in range(42):
        x,y = r.randint(0,265),r.randint(230,237)
        bar(c,x,y,2,"prst"[i%4])
    for x in list(range(0,88,4))+list(range(387,480,4)):
        y = 304-r.randint(4,54)
        line(c,x,300,x-8,y,"0",1)
        for j in range(7):
            u,v=x-8+r.randint(-9,8),y+r.randint(0,22)
            line(c,x,300,u,v,"1",2)
            line(c,u,v,u+2,v+8,"4" if j%3==0 else "2")
        if x%5==0:
            twig(c,x,y+16,r)
    return c
