"""An original lunch-hour shot down an old shopping lane."""
from math import pi, sin, cos, tau
from random import Random
from mesh import X,Y,Z,V,WHITE,box,cable,rod,revolution,oval,torus,panel,batches

rand = Random(29)
rust,ink,steel,cream,wood = 0x563d30,0x1a1e21,0x959c94,0xf4e7c4,0x805234
red,green = 0xce2817,0x145645


def sign(p,right,h,i):
    if i<8:
        u,v,w,t = (i+.018)/8,.004,.1205,.492
    else:
        u,v,w,t = (i%2)*.5+.004,.5+((i-8)//2)*.125+.003,.492,.119
    panel(p,right,Z*h,(u,v,u+w,v+t),WHITE,'signs')


def wall(s,a,b,x,h,kind=1,tint=0xa9b3ae,z=0):
    count = max(1,round((b-a)/2.9))
    step = (b-a)/count
    for i in range(count):
        panel((s*x,a+(i+.5)*step,z+h/2),-Y*s*step,Z*h,kind,tint,'shell',.81 if z<3 else .44)


def road():
    # Stagger the concrete pours and vary their cast, tilt and joint width.
    for i in range(10):
        y = 2.6+i*2.0
        for j in (-1,1):
            c = rand.choice([0xdceafb,0xdde6f9,0xd7ebfe,0xd8e7f7])
            panel((j*.845+sin(i*.75)*.093,y,0),X*(1.6895-j*sin(i*.75)*.186)*j,Y*1.998*j,0,c,'shell',1.55 if y<13 else .98)
    box((0,11,-.044),(4.8,22,.071),0x302927)
    for s in (-1,1):
        for i in range(24):
            box((s*1.81,i+.5,.014),(.225,.994,.05),0x787672)
            box((s*1.67,i+.5,.006),(.038,.99,.019),0x393738,'metal')
            if i%4==2:
                box((s*1.57,i+.5,.005),(.16,.5,.012),ink)
                for j in range(18):
                    box((s*1.57,i+.26+j*.028,.012),(.158,.014,.011),0x69604e,'metal')
    x,y=-.18,6.93
    revolution((x,y,0),[(.397,0),(.39,.014),(.377,.019)],0x42372d,'metal',64)
    for r,c in ((.37,steel),(.35,ink),(.31,0x88674e),(.127,rust),(.08,0xad8358)):
        torus((x,y,.02),r,.007,c,'metal',n=56,sides=6)
    for n,r in ((16,.17),(22,.22),(26,.272),(30,.331)):
        for i in range(n):
            a=(i+.5)*tau/n
            box((x+r*cos(a),y+r*sin(a),.022),(.026,.044,.009),0x8c735d,'metal',yaw=a+.61)
    for i in range(5):
        a = tau*i/5
        oval((x+.072*cos(a),y+.072*sin(a),.021),.034,.009,0xbb9476,'metal',n=8)


def buildings():
    road()
    for s in (-1,1):
        # The high eaves leave a short gap for the sun.
        for a,b,h in ((0,9.6,11.8),(9.6,16.3,7.2),(16.3,22,12)):
            wall(s,a,b,2.18,h-3.15,8,0xb1bac5,3.15)
            box((s*2.11,(a+b)/2,3.15),(.4,b-a,.192),0x554e48,'metal')
            for z in (3.45,6.28):
                box((s*2.06,(a+b)/2,z),(.34,b-a,.14),0x89837d)
        for a,b in ((0,4.63),(4.63,7.12),(7.12,11.63),(11.63,15.8),(15.8,19.1),(19.1,22)):
            box((s*2.3,(a+b)/2,3.02),(1.27,b-a,.156),0x5e5350)
            box((s*2.08,b,1.54),(.28,.19,3.08),0x515750,'matte',.017)
            if s==1 and b==11.63 or s==-1 and b==7.12:
                wall(s,a,b,2.84,3.07,1,0xe7d7bc)
            else:
                wall(s,a,b,2.072,3.07,2 if b in (11.63,15.8,19.1) else 1,
                     0xd9d2be if b>8 else 0x9cb5b8)
            box((s*1.978,(a+b)/2,.14),(.16,b-a,.27),0x3c3b39)
    # Cross street and recessed produce shop.
    for i in range(5):
        for j in range(4):
            panel(((i-2)*3.32,22,1.92+3.84*j),X*3.32,Z*3.84,8,0xc6c6b8,'shell',.54)
    panel((0,21.87,1.45),X*4.52,Z*2.9,5,WHITE,'rooms')
    box((0,20.9,3.16),(5.3,2.1,.28),0x3a342c,'metal')
    sign((0,19.83,3.33),X*3.48,.961,8)
    for s in (-1,1):
        box((s*2.06,20.4,1.39),(.16,.16,2.8),0x174945,'enamel')
        box((s*2.29,20.4,1.22),(.28,.27,2.44),wood)
    panel((-2.054,8.45,1.713),Y*.478,Z*.644,6,0x929186)




def awning():
    # The storefront sits behind the striped scalloped canvas and a fruit stand.
    count=17
    for i in range(count):
        c=0x235087 if i%2==0 else 0xeee6cb
        w=4.45/count
        x=(i-8)*w
        batches['matte'].quad([(x-w/2,18.74,2.53),(x+w/2,18.74,2.53),
                               (x+w/2,19.98,2.82),(x-w/2,19.98,2.82)],c)
        for j in range(5):
            a,b = j/5,(j+1)/5
            batches['matte'].quad([(x+(a-.5)*w,18.74,2.38-.067*sin(pi*a)),
                                   (x+(b-.5)*w,18.74,2.38-.067*sin(pi*b)),
                                   (x+(b-.5)*w,18.74,2.53),(x+(a-.5)*w,18.74,2.53)],c)
    for x in (-1.92,0,1.92):
        rod((x,18.79,2.49),(x,20.6,2.02),.018,steel)
    box((0,20.18,.38),(3.75,1.06,.76),0x57503a)
    sign((0,19.64,.39),X*2.1,.55,14)
    for j in range(2):
        for i in range(6):
            x,y,z= (i-2.5)*.606,19.61+j*.54,.82+j*.22
            box((x,y,z-.09),(.59,.49,.24),0x86613c)
            box((x,y-.247,z+.035),(.59,.021,.062),0xbb9460)
            col = [0xe25711,0xe49411,0xb7280e,0xbfc458,0x658230,0x82963a][(i+2*j)%6]
            for k in range(12):
                px=x+(k%4-1.5)*.13+rand.uniform(-.012,.012)
                py=y+(k//4-1)*.126
                oval((px,py,z+.084+rand.uniform(-.017,.017)),.069,.07+.014*(k%3),col,n=8)
            box((x+.09,y-.246,z+.157),(.178,.014,.108),0xffe4aa,yaw=-.08)
    for x in (-1.5,-.56,.68,1.53):
        shade(x,19.58,2.17,0x315442)


def shade(x,y,z,c):
    rod((x,y,z),(x,y,3.03),.009,ink)
    revolution((x,y,z),[(.165,0),(.17,.01),(.065,.125),(.047,.166),(.039,.214)],c,'enamel',24)
    oval((x,y,z-.006),.068,.063,0xffecce,'lamps')


def window(x,y,z,w,h):
    box((x,y,z),(w,.14,h),0x252b2b,'metal')
    for i in (-1,1):
        box((x+i*w*.23,y-.078,z),(w*.425,.025,h-.17),0x314449,'metal')
        box((x+i*w*.5,y-.106,z),(.046,.14,h+.12),0x938975)
        for j in range(5):
            box((x+i*(.083+j*w*.096),y-.155,z),(.024,.08,h+.06),0x665e50,'metal')
        box((x,y-.107,z+i*h/2),(w+.16,.19,.057),0xa1967e)
    box((x,y-.18,z-.22),(w+.06,.042,.028),steel,'metal')


def power():
    # Insulators, street drops and several distinct cable sags.
    for y,z in ((6,3.39),(10.8,3.76),(14.02,3.95),(17.7,4.92),(20.3,5.27)):
        for i in range(4):
            height=z+i*.131
            sag=rand.uniform(.20,.68)
            dz=rand.uniform(-.18,.32)
            cable([((u-.5)*4.44,y+.18*cos(pi*u)+.12*i,height-4*u*(1-u)*sag+u*dz)
                   for u in (j/16 for j in range(17))],rand.uniform(.008,.019))
        for s in (-1,1):
            box((s*1.98,y,z+.07),(.33,.078,.8),0x383535,'metal')
    for s in (-1,1):
        for i in range(7):
            x=s*(1.74+i*.037)
            cable([(x,.42*j,3.48+.126*i-.2*sin(j*.34)**2) for j in range(51)],.013)
        for j,y in enumerate((4.43,6.83,7.07,11.62,14,16.4,19.24)):
            x=s*(1.85 if j!=2 else 1.76)
            col = (0x514437,0xa9a899,0x3b433f)[j%3]
            r=.059 if j!=2 else .033
            rod((x,y,.04),(x,y,5.81),r,col,'metal',16,True)
            for h in (.19,.75,1.24,2.65,2.77,3.45,4.35):
                rod((x,y,h),(x,y,h+.048),r+.014,0x777167,'metal',16,True)
                box((x+s*.092,y,h),(.16,.033,.022),0x594434,'metal')
            box((s*1.93,y+.205,1.97),(.18,.25,.38),0x5d615d,'enamel',.014)
            for i in range(5):
                box((s*1.837,y+.205,1.88+.022*i),(.015,.161,.009),ink)
    for j in range(3):
        window((j-1)*2.49,21.86,5.11+.18*(j%2),1.5,1.29)
    for j in range(2):
        box((-.86+j*2.77,21.57,4.27),(.89,.47,.55),0xa09983,'enamel',.034)
        p=V((-.97+j*2.77,21.315,4.27))
        rod(p,p-Y*.014,.212,ink,'matte',24,True)
        for k in range(1,6):
            torus(p-Y*.02,k*.039,.009,steel,axis=Y,n=20,sides=4)
        for k in range(4):
            a=tau*k/4
            rod(p-Y*.032,p-Y*.032+X*.21*cos(a)+Z*.21*sin(a),.012,steel)
    awning()


def blade(s,y,z,w,h,i):
    x = s*({4:1.52,5:1.61,2:1.595,6:1.57,3:1.32,1:1.247}.get(i,1.21))
    d = .18 if i!=4 else .33
    box((x,y,z),(w+.075,d,h+.096),0x2e2924,'metal',.024)
    sign((x,y-d/2-.003,z),X*w,h,i)
    for t in (-1,1):
        box((s*1.55,y,z+t*h*.37),(.98,.085,.048),0x322920,'metal')
        for k in (-1,1):
            box((x+k*(w+.027)/2,y-d/2-.008,z),(.016,.027,h+.062),0x765c36,'metal')
    cable([(s*2.12,y,z+.1),(s*1.65,y-.16,z-.068),(x,y,z+.248)],.014)


def lantern(y,z,r):
    x=.966
    p=V((x,y,z))
    box((1.56,y,z+r+.11),(1.21,.051,.047),ink,'metal')
    rod(p,p+Z*(r+.11),.016,steel)
    path=[(.73*r*cos(j*pi/22),r*sin(j*pi/22)) for j in range(-8,9)]
    revolution(p,path,0xc0170a,'enamel',28)
    for i in range(-8,9):
        h=i/9*.93
        torus(p+Z*r*h,.73*r*(1-h*h)**.5,.0065,0x84120b,'matte',n=24,sides=4)
    for i in (-1,1):
        rod(p+Z*r*i*.898,p+Z*r*i*1.056,r*.32,ink,'enamel',20,True)
        torus(p+Z*r*i*.926,r*.326,.009,0xc59458,'metal',n=20,sides=4)


def lettering():
    blade(-1,6.46,4.23,.53,1.46,7)
    blade(-1,12.89,4.06,.512,1.52,1)
    blade(-1,15.72,2.81,.54,1.34,4)
    blade(-1,17.97,2.21,.48,.71,5)
    blade(1,6.66,2.908,.437,.82,3)
    blade(1,10.01,3.82,.537,1.59,0)
    blade(1,14.8,3.09,.458,1.26,2)
    blade(1,17.7,2.61,.54,.834,6)
    lantern(8.17,2.53,.324)
    lantern(11.28,2.374,.278)
    lantern(15.82,2.243,.194)
    for s,a,b,i in ((1,6.91,11.58,9),(-1,10.84,13.15,13)):
        box((1.72*s,(a+b)/2,3.02),(.21,b-a,.63),0x49362a,'metal')
        sign((1.61*s,(a+b)/2,3.02),-Y*s*(b-a-.074),.547,i)


def stool(x,y,z,c):
    for a in [-1,1]:
        for b in [-1,1]:
            p = (x+a*.137,y+b*.137,z+.006)
            q = (x+a*.085,y+b*.085,z+.376)
            rod(p,q,.027,c,'enamel',8,True)
        box((x+a*.103,y,z+.31),(.035,.237,.054),c,'enamel',.008)
        box((x,y+a*.103,z+.31),(.239,.035,.054),c,'enamel',.008)
    revolution((x,y,z),[(.149,.345),(.161,.352),(.161,.384),(.151,.401),(.131,.403)],c,'enamel',24)
    torus((x,y,z+.182),.162,.012,c,'enamel',n=20,sides=6)


def bottle(x,y,z,h,c):
    r=.146*h
    profile = [(r*.84,0),(r,.018),(r,h*.58),(.51*r,h*.7),(.43*r,h)]
    revolution((x,y,z),profile,c,'enamel',10)
    rod((x,y,z+h*.14),(x,y,z+h*.56),r*1.016,rand.choice([cream,0x952111,0xe7bc63,0x294539]),'matte',10)
    if y < 7:
        # Printed label on the face of the bottle, set off the glass by 1 mm.
        u=rand.randrange(5)
        panel((x+r*1.02+.001,y,z+.34*h),Y*r*1.35,Z*h*.345,
              (.347+.061*u,.448,.384+.061*u,.484),0xeab886)
    rod((x,y,z+h*.95),(x,y,z+h*1.024),r*.51,0xdca645,'metal',10,True)


def shops():
    # Two different shops built into the recesses. The rear walls sit behind all props.
    for s,y,d in ((-1,5.875,2.49),(1,9.375,4.51)):
        box((2.21*s,y,.083),(1.52,d,.158),0x645649)
        for j in (-1,1):
            box((2.43*s,y+j*d/2,1.55),(1.01,.07,3.04),0x605a4e)
            panel((2.433*s,y+j*d/2-j*.037,1.5),X*j*1.002,Z*2.93,1,0xddd5c0)
        for k in range(round(d/.207)):
            box((1.57*s,y-d/2+.104+k*.207,.172),(.22,.202,.024),0xa99779)
        box((s*2.028,y,2.68),(.185,d,.121),0x8a7c6a,'enamel',.009)
    # Liquor store, two rows of individual sake bottles in front of a recessed display.
    panel((-2.739,5.88,1.46),Y*2.373,Z*2.22,4,WHITE,'rooms')
    for k in range(4):
        z=.92+.389*k
        box((-2.508,5.88,z),(.517,2.36,.052),wood)
        for i in range(15):
            bottle(-2.35+rand.uniform(-.077,.05),4.799+i*.152,z+.03,rand.uniform(.203,.338),
                   rand.choice([0x312312,0x725326,0x345036]))
    box((-1.849,5.86,.507),(.411,2.31,.759),0x952b1d,'enamel',.027)
    box((-1.849,5.86,.9),(.451,2.368,.046),0xb6a37d,'metal',.011)
    for i in range(5):
        box((-1.78,5.24+.086*i,1.03),(.137,.08,.22),rand.choice([red,green,cream]),'enamel',.007)
    box((-1.9,6.31,1.04),(.346,.338,.237),0x4a4232,'enamel',.023)
    panel((-1.962,6.728,1.938),Y*.57,Z*.84,7)
    panel((-1.934,4.926,1.817),Y*.469,Z*.685,6)
    box((-1.8,5.89,2.39),(.179,2.49,.32),ink)
    sign((-1.706,5.89,2.39),Y*2.474,.301,10)
    # Noodle counter: brushed front, rolled edge, wood trim, sneeze guard and its supports.
    panel((2.787,8.573,1.435),-Y*2.62,Z*2.4,3,WHITE,'rooms')
    panel((2.79,10.736,1.461),-Y*1.61,Z*2.065,4,WHITE,'rooms')
    box((1.812,8.81,.537),(.754,3.22,.77),0x6c3722,'enamel',.017)
    for i in range(29):
        box((1.427,7.281+i*.109,.53),(.023,.102,.718),rand.choice([0x573626,0x51331e,0x643622]))
    box((1.803,8.81,.942),(.881,3.3,.083),0xc3b8a1,'metal',.018)
    for z in (.207,.865):
        box((1.399,8.81,z),(.036,3.243,.057),0x452a1e)
    sign((1.399,8.24,.549),-Y*1.868,.491,11)
    box((1.74,7.187,.55),(.553,.04,.562),0x531e12)
    panel((1.74,7.161,.55),X*.49,Z*.531,6,0xe1c083)
    for i in range(3):
        y=7.324+i*1.468
        box((1.851,y,1.443),(.035,.04,.923),0xb49a66,'metal')
        box((1.818,y,1.904),(.292,.056,.071),steel,'metal')
        shade(1.727,y+.204,2.162,red)
        for j in range(6):
            box((2.07,y+.096+j*.139,2.035),(.014,.132,.469),cream)
        panel((2.059,y+.444,2.035),-Y*.816,Z*.457,(.406,.341,.655,.415),WHITE,'rooms')
    box((1.801,8.853,1.882),(.249,3.08,.046),0x704927)
    box((1.645,8.849,1.85),(.061,3.095,.071),0xd2b591,'metal',.006)
    box((1.78,8.814,2.502),(.215,3.34,.081),0x635b4f,'metal')
    rod((1.746,7.283,2.45),(1.746,10.462,2.45),.029,0xfff4da,'lamps',12,True)
    for j in range(6):
        z=.984+j*.092
        p=V((1.536,7.61,z))
        revolution(p,[(.167,.001),(.172,.012),(.17,.086),(.167,.092)],0xe4b571,'matte',28)
        for h in (.017,.08):
            torus(p+Z*h,.171,.004,0x64422a,'matte',n=28,sides=4)
        box(p+V((-.168,-.04,.041)),(.012,.059,.046),0xbe793f)
    for i in range(6):
        bottle(1.61,7.962+.43*i,.99,.219-i*.006,0x602512)
        for j in range(3):
            revolution((1.551,8.148+.414*i,.977+.036*j),
                       [(.051,0),(.064,.015),(.091,.067),(.09,.071)],0xdccdb3,'enamel',16)
        box((2.017,10.56+i*.147,1.977),(.035,.145,.632+rand.uniform(-.039,.039)),0x1c383a)
    stool(1.023,8.094,.004,red)
    stool(1.242,9.364,.004,0xad2015)
    stool(1.568,10.931,.19,red)
    stool(1.52,7.032,0,0x97190e)
    for j in (0,2,3):
        for s in (-1,1):
            x,y = 1.938*s,12.12+j*2.127
            box((x,y,2.469),(.548,.4,.09),0x435657,'metal',.021)
            box((x,y,2.411),(.509,.367,.035),0xf2fff7,'lamps')
            box((s*2.015,y,.47),(.096,.12,.957),0x342420)
            if s<0 and j<=1:
                panel((s*2.039,y+.786,1.469),Y*.651,Z*.939,7-j)


def trash(x,y,c):
    box((x,y,.468),(.538,.509,.807),c,'enamel',.034,yaw=-.041)
    box((x,y,.858),(.577,.562,.099),0x172621,'enamel',.019,yaw=-.041)
    box((x,y,.924),(.568,.553,.085),c,'enamel',.038,yaw=-.041)
    for s in (-1,1):
        torus((x+s*.218,y+.206,.093),.062,.03,ink,'matte',X,n=20)
        box((x+s*.193,y,.969),(.039,.425,.03),c,'enamel',.012)
        box((x+s*.281,y,.794),(.023,.107,.092),ink,'matte',.009)
    box((x,y-.26,.533),(.18,.009,.14),0xc5bea0)


def pot(x,y,r):
    p=V((x,y,.024))
    revolution(p,[(.67*r,0),(.71*r,.026),(.89*r,r*1.12),(r,r*1.17),
                   (r,r*1.34),(.85*r,r*1.355)],0x8b4028,'matte',18)
    for i in range(22):
        a=i*2.4
        up=rand.uniform(.66,2.51)
        reach=rand.uniform(.66,1.79)
        width=Y*cos(a)-X*sin(a)
        out=X*cos(a)+Y*sin(a)
        def leaf(t,j):
            return p+r*(out*(t**1.4*reach)+Z*(1.25+up*(1.61*t-.8*t*t)+.045*(1-abs(j)))+
                        width*j*.214*sin(.014+t*3.10))
        c=rand.choice((0x294021,0x315336,0x4b6d39,0x28422a,0x3a5922))
        for k in range(4):
            a0,a1=k/4,(k+1)/4
            for j in [-1,0]:
                batches['enamel'].quad([leaf(a0,j),leaf(a1,j),leaf(a1,j+1),leaf(a0,j+1)],c)


def clutter():
    trash(-1.311,5.12,0x207956)
    trash(-1.393,5.735,0x315d43)
    trash(-1.49,6.358,0x2b434b)
    for i in range(3):
        p=V((1.21+i*.033,5.558+i*.094,.116+i*.227))
        a=(-.116,.047,-.011)[i]
        box(p,(.461,.372,.224),0xc89d67,'matte',.006,a)
        box(p,(.075,.379,.228),0x986a3e,'matte',yaw=a)
        label=p+V((.122,-.191+.122*a,.028))
        box(label,(.128,.007,.075),0xdecda9,yaw=a)
        for k in range(4):
            box(label+V((-.012,-.005,.021-k*.012)),(.069-.007*k,.003,.005),ink,yaw=a)
        for j in range(4):
            box(p+V((-.187+j*.024,-.193,-.078)),(.012,.008,.026),0x311d12,yaw=a)
    for item in [(1.642,5.16,.226),(1.49,4.71,.17),(1.54,6.032,.19),(-1.52,9.043,.207),
                 (-1.562,11.83,.142),(1.648,13.918,.252),(-1.606,7.628,.169)]:
        pot(*item)
    for i in (0,2,3):
        y=13.5+i*1.35
        for j in range([2,0,1,3][i]):
            z=.174+j*.333
            box((1.559,y,z),(.601,.501,.316),0x813622,'matte',.008)
            for k in range(4):
                box((1.555,y-.254,z-.121+k*.073),(.617,.028,.048),0xb38259)
            for s in [-1,1]:
                box((1.557+s*.274,y-.275,z),(.054,.027,.317),wood)


def courier():
    gold = 0xc79832
    # Rear rack, moulded top box and the pair of retaining bands.
    box((-1.15,3.417,.696),(.82,.838,.073),ink,'metal',.023,-.1)
    box((-1.15,3.417,1.0),(.802,.756,.57),gold,'enamel',.074,-.1)
    for z,c,d in ((.749,ink,.05),(1.239,ink,.032),(1.285,gold,.092)):
        box((-1.15,3.417,z),(.824,.783,d),c,'enamel',d*.351,-.1)
    for i in (-1,1):
        x=-1.15+i*.318
        box((x-.04,3.03-i*.031,1.01),(.053,.038,.547),0x45392a,'matte',.009,-.105)
        box((x,3.408-i*.031,1.343),(.054,.791,.022),0x38352e,'matte',.009,-.105)
        box((x-.04,3.008-i*.031,.82),(.086,.035,.08),0x94806c,'metal',.01)
    box((-1.145,3.026,.849),(.417,.028,.048),0xece9d4,'metal',.012,-.105)
    for x in (-1.42,-.86):
        rod((x,3.62,.682),(x,3.64,.312),.036,steel)
    box((-1.225,2.845,.695),(.542,.705,.19),0x271d18,'enamel',.093)
    box((-1.231,2.811,.53),(.486,.847,.268),gold,'enamel',.106)
    rod((-1.235,2.85,.207),(-1.241,2.228,.207),.089,ink)
    for y in (2.14,3.34):
        torus((-1.209,y,.293),.234,.066,0x161719,'matte',X,40)
        rod((-1.298,y,.293),(-1.12,y,.293),.176,steel,'metal',32,True)
    rod((-1.207,2.109,.294),(-1.22,2.312,1.023),.088,gold,'enamel',28)
    oval((-1.191,2.168,.562),.274,.089,gold,'enamel',n=32,scale=1.25)
    oval((-1.283,2.302,.791),.367,.313,gold,n=32,scale=.41)
    rod((-1.181,2.263,.896),(-1.181,2.071,.896),.172,steel,'metal',28,True)
    oval((-1.181,2.069,.896),.162,.064,0xcab88b,'metal',Y,32)
    torus((-1.181,2.062,.896),.163,.022,steel,'metal',Y)
    cable([(-1.17,2.328,1.11),(-1.03,2.34,1.091),(-.913,2.276,1.112),(-.715,2.352,1.116)],.024,steel,'metal',12)
    rod((-.909,2.277,1.114),(-.729,2.348,1.116),.039,ink,'enamel',18,True)
    rod((-.758,2.33,1.116),(-.714,2.355,1.117),.041,steel,'metal',16,True)
    cable([(-.975,2.278,1.123),(-.862,2.203,1.071),(-.703,2.238,1.084)],.011,0xd6d5c4,'metal',10)
    oval((-.703,2.238,1.084),.019,.019,steel,'metal')
    cable([(-.99,2.302,1.154),(-.95,2.29,1.308),(-.82,2.315,1.504),(-.82,2.32,1.542)],.014,0xd1c8b8,'metal',14)
    mirror=V((-.809,2.312,1.531))
    oval(mirror,.14,.052,ink,'enamel',V((.107,-1,.16)),28,.61)
    oval(mirror+V((-.008,.021,.006)),.127,.038,0x928f87,'metal',Y,24,.61)


def bike(x,y,a,c):
    f=V((sin(a),cos(a),0))
    side=V((cos(a),-sin(a),0))
    p=V((x,y,.335))
    back,front=p+f*.546,p-f*.546
    saddle=back-f*.251+Z*.535
    neck=front+f*.142+Z*.433
    chain=p+f*.13-Z*.056
    for hub in (front,back):
        torus(hub,.311,.023,ink,'matte',side,40,8)
        torus(hub,.282,.011,steel,'metal',side,40,6)
        for i in range(26):
            t = tau*i/26
            rod(hub+side*.034*(-1)**i,hub+f*.286*cos(t)+Z*.286*sin(t),.0029,steel,'metal',4)
        rod(hub-side*.078,hub+side*.078,.029,0x7b7661,'metal',12,True)
    for v,q in ((front,neck),(back,saddle),(back,chain),(chain,saddle),(chain,neck),(neck,saddle-Z*.094)):
        rod(v,q,.021,c,'enamel',10)
    torus(chain,.098,.013,steel,'metal',side,20,6)
    rod(chain,chain+side*.14,.015,ink)
    rod(p+Z*.084,p+side*.176-Z*.317,.012,steel)
    bar=neck-f*.054+Z*.238
    rod(neck,bar,.019,steel)
    rod(bar-side*.251,bar+side*.251,.017,steel)
    for s in (-1,1):
        q=bar+side*s*.251
        rod(q,q+f*.146,.022,ink,'matte',10,True)
    oval(saddle+Z*.038,.103,.046,0x37261b,scale=1.47)
    # Open wire basket: upper and lower rims with individual uprights.
    center=front-f*.061+Z*.457
    for h in range(7):
        r=.142+.011*h
        b=center+Z*h*.038
        cable([b+f*r*i+side*r*j for i,j in ((1,1),(-1,1),(-1,-1),(1,-1),(1,1))],.009 if h==6 else .004,ink,n=4)
    for u,v in ((f,side),(side,f)):
        for s in (-1,1):
            for k in range(-5,6):
                d=u*s+v*k/5
                rod(center+d*.142,center+d*.208+Z*.228,.004,ink,'metal',4)
    rod(front+Z*.382-f*.164,front+Z*.382-f*.24,.06,steel,'metal',12,True)


    # Sheet-metal rails and an enamel badge stand proud of the box.
    for z in (.778,1.179):
        rod((-1.48,3.032,z),(-.831,2.956,z),.016,0xdacc95,'metal',14,True)
    for x in (-1.413,-.98):
        box((x,2.993-(x+1.12)*.113,.99),(.182,.02,.093),0xf7d877,'enamel',.008,-.11)
        box((x,2.977-(x+1.12)*.113,.99),(.142,.02,.025),red,'enamel',yaw=-.11)


def finishing():
    # Electrical conduit by the kitchen, a gas meter, strain reliefs and clips.
    for i in range(4):
        x,y=1.949-.024*i,5.54+.081*i
        c= (0x5a686a,0xb9bdb5,0x48423b,0x7e786a)[i]
        cable([(x,y,.19),(x,y,2.136+.05*i),(x,y+.067,2.23+.05*i),
               (x,y+.786,2.23+.05*i),(x,y+.887,2.323+.05*i),(x,y+.887,3.3)],.025,c,'metal',10)
        for z in (.372,1.105,2.032):
            rod((x,y,z),(x,y,z+.026),.035,0xb5aba5,'metal',12,True)
    box((1.848,5.72,1.539),(.215,.37,.544),0x4b514e,'enamel',.012)
    box((1.731,5.72,1.552),(.031,.347,.513),0x798381,'metal',.01)
    for z in (1.395,1.668):
        rod((1.752,5.721,z),(1.68,5.721,z),.098,0x292929,'metal',18,True)
        rod((1.68,5.721,z),(1.672,5.721,z),.073,0xb4b09b,'enamel',18,True)
        for j in range(21):
            a = tau*(j*.04+.1)
            d = Y*cos(a)+Z*sin(a)
            p = V((1.67,5.721,z))
            rod(p+.065*d,p+(.052 if j%5==0 else .059)*d,.0024,ink,n=4)
        box((1.669,5.721,z-.031),(.006,.061,.012),ink)
        for j in range(5):
            box((1.665,5.745-j*.011,z-.031),(.003,.006,.007),cream)
        rod((1.666,5.721,z),(1.666,5.668 if z<1.5 else 5.767,z+.041),.0046,ink)
        rod((1.673,5.721,z),(1.663,5.721,z),.009,ink,n=10,cap=True)
    for i in range(4):
        cable([(1.799,5.67+.052*i,1.341),(1.77,5.647+.052*i,1.22),
               (1.81,5.75+.067*i,.94),(1.852,5.711+.067*i,.6)],.011)
    for i in range(2):
        y=6.092+i*.173
        box((2.039,y,1.406),(.047,.147,.57),0x2c2620)
        panel((2.013,y,1.406),-Y*.135,Z*.56,(.349+.047*i,.342,.387+.047*i,.414),0xffe4bc)
    # Recessed door at the end of the take-away counter.
    box((2.069,11.084,1.324),(.144,.924,2.38),0x241e19)
    for j in range(11):
        box((1.983,10.654+j*.084,1.32),(.041,.023,2.342),0x765132)
    for j in range(3):
        box((1.952,11.084,.27+j*.83),(.04,.954,.073),wood)
    # A worn edge and a padlock on the rolling shutter.
    for j in range(2):
        y=7.235+j*2.112
        box((-2.039,y,1.44),(.061,.072,2.841),0x443936,'metal')
        for i in range(6):
            rod((-2.003,y,.24+i*.418),(-1.991,y,.24+i*.418),.017,0xbaa07e,'metal',8,True)
    for i in range(6):
        box((-2.03,9.347,.281+.068*i),(.048,4.239,.034),0x294543,'metal')
    box((-1.997,9.12,.463),(.059,.122,.17),0x655039,'metal',.014)
    # Cable bundles overhead cast an irregular diagonal on the sunlit strip.
    for i in range(4):
        cable([(x,9.23-x*.618+i*.089,.58*x*x+5.46+i*.112)
               for x in (j/5 for j in range(-11,12))],.024 if i==0 else .012)
    # Glints on particles suspended where shafts cross the lane.
    for j in range(89):
        x,y,z=rand.uniform(-1.64,.28),rand.uniform(5.5,11),rand.uniform(.18,3.48)
        r=rand.uniform(.00078,.0042)
        batches['lamps'].quad([(x-r,y,z-r),(x+r,y,z-r),(x+r,y,z+r),(x-r,y,z+r)],
                              rand.choice((0xceb68c,0xede4cf,0xe2d7b8)))


def upper_storeys():
    for x in (-2.46,.062,2.59):
        window(x,21.86,7.95,1.664,1.848)
        window(x,21.86,10.91,1.218,1.728)
        for z in (6.095,8.979):
            box((x,21.79,z),(2.53,.357,.114),0xb7a48d)
    for x in (-1.307,.968,1.112):
        rod((x,21.498,3.446),(x,21.498,12.437),.043,0x565045)
        for j in range(8):
            box((x,21.724,4.652+.764*j),(.102,.494,.044),steel,'metal')
    for s in (-1,1):
        for y in (11.84,14.694,17.973,20.424):
            box((s*2.07,y,5.047),(.134,1.875,1.473),0x202e2d,'metal')
            for z in (4.251,5.813):
                box((s*2,y,z),(.213,2.107,.097),0xafa08f)
            for j in range(7):
                box((s*1.97,y-.91+.303*j,5.037),(.068,.03,1.512),steel,'metal')
        for y in (10.25,14.02,16.77,19.316):
            box((s*1.814,y,4.74),(.525,.881,.663),0x9f9d8c,'enamel',.022)
            for j in range(9):
                box((s*1.538,y,4.51+j*.057),(.025,.762,.023),0x302c26)
            cable([(s*1.603,y,4.415),(s*1.603,y+.07,4.066),(s*1.842,y+.221,3.911),
                   (s*2.198,y+.668,3.886)],.024,0xb7aea0)
        # Fascia and drip cap give both roofs a solid return.
        box((s*2.341,12.899,7.197),(.963,6.824,.191),0x786f61)
        box((s*2.212,12.901,7.024),(.218,6.815,.34),0x7f6952)
    # A projecting service gallery. Its railing casts the broken edge of the sun patch.
    box((1.61,11.528,6.167),(1.072,4.608,.133),0x49453e)
    for i in range(20):
        box((1.131,9.293+.232*i,6.63),(.046,.047,.967),0x434e52,'metal')
    rod((1.136,9.239,7.107),(1.136,13.817,7.107),.031,0x42483f)
    # Windblown leaves collect near the gutter rather than in the traffic line.
    for i in range(83):
        x=rand.choice([-1,1])*rand.uniform(.82,1.594)
        y=rand.uniform(4.18,14.87)
        a=rand.uniform(0,tau)
        p=V((x,y,.0038))
        w=V((cos(a),sin(a),0))*rand.uniform(.006,.017)
        d=V((-sin(a),cos(a),.061))*rand.uniform(.014,.041)
        c=rand.choice([0x605b43,0x765734,0xaa7034,0x928258])
        batches['matte'].quad([p-w,p-d,p+w,p+d],c)


def model():
    buildings()
    power()
    lettering()
    shops()
    clutter()
    # Move the scooter as a unit to preserve clearance around the bins.
    start={k:len(b.vertices) for k,b in batches.items()}
    courier()
    for k,b in batches.items():
        for i in range(start[k],len(b.vertices)):
            v=b.vertices[i]
            b.vertices[i]=(v[0]-.084,*v[1:])
    finishing()
    upper_storeys()
    bike(-1.33,10.72,-.267,0x387268)
    bike(-1.28,12.23,.29,0x9cacbe)
    bike(-1.59,15.38,-.11,0xa22d20)
