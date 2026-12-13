"""Additional set dressing visible in the reverse, tilt-up and macro shots."""
import sys
from pathlib import Path
from math import sin, cos, pi, tau
import numpy as np

sys.dont_write_bytecode = True
sys.path.insert(0,str(Path(__file__).resolve().parent))
from mesh import occlude_props,X,Y,Z,V,WHITE,Batch,batches,box,panel,revolution,rod,oval,torus,cable
import street
from street import ink,red,steel,cream,wood,sign,rand
from volume import png, scatter
from mathutils.bvhtree import BVHTree


def delivery():
    # The original still only saw the rider's right mirror. Complete the other controls,
    # fork, leg shield and inset headlamp now that the camera crosses the bike.
    x=-1.265
    chrome=0xc1bca8
    yellow=0xeab833
    for s in (-1,1):
        def at(a,y,z):
            return V((x+s*a,y,z))
        if s==-1:
            cable([at(.01,2.328,1.11),at(.151,2.34,1.091),at(.268,2.276,1.112),at(.466,2.352,1.116)],.024,steel,'metal',12)
            rod(at(.272,2.277,1.114),at(.452,2.348,1.116),.039,ink,'enamel',18,True)
            rod(at(.423,2.33,1.116),at(.467,2.355,1.117),.041,chrome,'metal',16,True)
            cable([at(.206,2.278,1.123),at(.319,2.203,1.071),at(.478,2.238,1.084)],.011,chrome,'metal',10)
            cable([at(.191,2.302,1.154),at(.231,2.29,1.308),at(.361,2.315,1.487),at(.361,2.32,1.528)],.014,chrome,'metal',14)
            mirror=at(.361,2.312,1.517)
            oval(mirror,.14,.052,ink,'enamel',V((-.107,-1,.16)),28,.61)
            oval(mirror+V((.008,.021,.006)),.127,.038,steel,'metal',Y,24,.61)
        rod(at(.28,2.289,1.11),at(.345,2.295,1.11),.052,ink,'enamel',16,True)
        box(at(.315,2.251,1.103),(.047,.02,.038),red,'enamel',.005)
        cable([at(.303,2.285,1.088),at(.304,2.274,1.027),at(.186,2.297,.884),
               at(.058,2.237,.755)],.012)
        rod(at(.135,2.173,.33),at(.135,2.293,.826),.034,chrome,'metal',12)
        rod(at(.233,2.229,1.057),at(.244,2.152,1.057),.061,steel,'metal',16,True)
        oval(at(.244,2.148,1.057),.052,.023,0xe48a20,'enamel',Y,20)
    box((x,2.147,.578),(.781,.192,.645),yellow,'enamel',.086)
    box((x,2.197,.989),(.543,.256,.243),yellow,'enamel',.073)
    for s in [-1,1]:
        rod(at(.106,2.245,.747),at(.106,2.233,1.113),.041,chrome,'metal',14)
    # Chrome bezel and fluted glass in front of the original round reflector.
    lamp=V((x,1.986,.896))
    rod(lamp,lamp+Y*.102,.166,chrome,'metal',48,True)
    torus(lamp,.162,.016,chrome,'metal',Y,48)
    torus(lamp-Y*.009,.144,.005,ink,'matte',Y,48)
    oval(lamp-Y*.005,.141,.039,0xf5efd9,'enamel',Y,48)
    for i in range(-10,11):
        u=i*.013
        r=(.140**2-u*u)**.5
        cable([lamp+V((u,-.006-.039*(1-(u*u+(r*j)**2)/.141**2)**.5,r*j))
               for j in (-1,-.85,-.6,-.3,0,.3,.6,.85,1)],.0026,0xe4eceb,'metal',6)
    for s in (-1,1):
        rod((x+s*.236,2.103,1.046),(x+s*.31,2.103,1.046),.021,chrome,'metal')
        oval((x+s*.31,2.095,1.046),.057,.046,0xff9621,'enamel',Y,24,.82)
        torus((x+s*.31,2.095,1.046),.057,.006,chrome,'metal',Y,24)
        for i in range(4):
            box((x+s*.26,2.044,.744-.032*i),(.113,.015,.014),0x3e321b,'matte',.005)


def counter():
    # Nested bamboo rims, pins, lids, woven slats, and handles.
    for y,count,z0 in ((7.61,6,.984),(7.98,4,.984)):
        x=1.536
        for j in range(count):
            z=z0+j*.092
            if count==4:
                revolution((x,y,z),[(.161,0),(.17,.01),(.17,.081),(.163,.091)],0xd7aa6e,'matte',32)
            for h in (.01,.016,.074,.083):
                torus((x,y,z+h),.171,.0027,0x68432a,'matte',n=42,sides=6)
            for k in range(7):
                a=tau*k/7+j*.17
                box((x+.172*cos(a),y+.172*sin(a),z+.045),(.009,.04,.049),0xa76b36,'matte',.002,a)
                for h in (.033,.059):
                    oval((x+.177*cos(a),y+.177*sin(a),z+h),.0036,.0036,0x493321,'metal',n=8)
        z=z0+count*.092
        for j in range(-10,11):
            length=2*(.162**2-(.015*j)**2)**.5
            box((x+j*.015,y,z),(.014,length,.01),rand.choice([0xc7914c,0x95642e,0xd4a767]))
        torus((x,y,z+.005),.161,.012,0xae783e,'matte',n=40)
        cable([(x,y+.069*cos(j*pi/20),z+.07*sin(j*pi/20)) for j in range(21)],.009,0x895529,'matte',8)
    # A hinged menu behind the steamers and a shelf of condiment jars.
    for y in (7.542,8.263):
        box((2.037,y,1.502),(.059,.713,.633),wood,'matte',.008)
        panel((2.005,y,1.502),-Y*.68,Z*.595,6,0xffe2ba)
    for i in range(4):
        street.bottle(2.043,8.723+.129*i,.987,rand.uniform(.165,.264),0x764925)
    # Stoneware chopstick cup, lacquered sticks and lidded chilli pot.
    cup=V((1.56,7.303,.985))
    revolution(cup,[(.04,0),(.046,.012),(.05,.121),(.049,.125),(.044,.124),(.042,.01)],0xe3dcc4,'enamel',32)
    for z in (.013,.105,.112):
        torus(cup+Z*z,.046+z*.029,.0019,0x284362,'enamel')
    for i in range(28):
        a=i*2.4
        tilt=(X*cos(a)+Y*sin(a))*(.021+.038*(i%5)/4)
        end=cup+tilt+Z*(.236+.014*sin(i*1.3))
        rod(cup+Z*.042,end,.0035,0x73341d if i%3 else 0xa36934,'matte',6,True)
        rod(end-Z*.027,end-Z*.021,.0038,cream,'enamel',6)
    jar=V((1.473,7.234,.985))
    revolution(jar,[(.032,0),(.042,.025),(.038,.063),(.031,.072)],0x943019,'enamel',28)
    oval(jar+Z*.074,.04,.01,0x37241b,'enamel')
    oval(jar+Z*.087,.011,.009,red,'enamel')
    # A lighter seat and some wear on the stool rims for the low reverse angle.
    revolution((1.242,9.364,.004),[(.155,.338),(.164,.343),(.165,.393),(.151,.408)],cream,'enamel',32)
    for x,y in ((1.023,8.094),(1.242,9.364)):
        torus((x,y,.39),.16,.004,0xe09959,'enamel',n=32)
        oval((x,y,.409),.013,.004,0x884526,'enamel')
        for j in range(16):
            a=tau*j/16
            oval((x+.161*cos(a),y+.161*sin(a),.373),.004,.004,0xb8884d,'metal',n=6)
    sign((1.401,8.458,.525),-Y*2.071,.552,12)
    for i in range(-2,3):
        panel((i*2.8,-1.46,2.81),-X*2.8,Z*5.7,8,0xb1b6c9)
        panel((i*2.8,-1.45,1.41),-X*2.46,Z*2.59,5 if not i else 2,WHITE,'rooms')
    for i in range(4):
        street.pot(.925-i*.085,6.57-.68*i,.197)


def vapour():
    # A volume aligned with the close-up camera, sampled through the width of the lid.
    field=np.zeros((768,768,4),dtype=np.uint8)
    z,y=np.mgrid[.81:0:192j,-.35:.35:192j]
    plume=Batch()
    for i in reversed(range(16)):
        r,c=divmod(i,4)
        x=.024*(i-7.5)
        radius=.052+z*.158
        dist=(y+.058*np.sin(11*z+x*12)+.044*np.sin(22*z+11*y))**2+(x+.035*np.sin(17*z+y*7))**2
        smoke=np.exp(-dist/radius**2)*(1-z/.81)*(.69+.31*np.sin(54*z+22*y+9*x)**2)
        dst=field[r*192:(r+1)*192,c*192:(c+1)*192]
        dst[:,:,:3]=(239,232,218)
        dst[:,:,3]=np.rint(21*smoke)
        uv=((c+.005)/4,(r+.005)/4,(c+.995)/4,(r+.995)/4)
        plume.quad([(x,.35,0),(x,-.35,0),(x,-.35,.81),(x,.35,.81)],WHITE,uv)
    png('assets/noon-steam.png',field)
    plume.save('steam')


def arrow(x,y,z):
    box((x,y,z),(.606,.141,.57),0x11171f,'enamel',.018)
    for h in (-1,1):
        for i in range(-10,11):
            oval((x+.026*i,y-.073,z+h*.249),.006,.006,0xff6b51,'lamps',n=6)
            oval((x+h*.276,y-.073,z+.024*i),.006,.006,0xff6b51,'lamps',n=6)
    cable([(x+u,y-.084,z+v) for u,v in ((-.173,.047),(.041,.047),(.041,.125),(.181,0),
           (.041,-.125),(.041,-.047),(-.173,-.047),(-.173,.047))],.008,0xffe785,'lamps')
    for h in [-.117,.117]:
        box((x-.62,y,z+h),(.722,.06,.042),ink,'metal')
    cable([(x-.694+u*.54,y,z-.16-.281*sin(pi*u)) for u in (i/16 for i in range(17))],.009)


def skyline():
    # Close the top of the street for the camera's continuous upward tilt.
    for s in (-1,1):
        for i,y in enumerate([-3.14,.94,5.02,9.10,13.18,17.26,21.34]):
            x=2.71+.14*(i%3)
            h=13.04+rand.uniform(.32,3.62)
            for level in range(2,6):
                z=level*2.91+1.406
                panel((s*x,y,z),-Y*s*4.085,Z*2.923,1 if s<0 else 8,0xadb3ab)
                box((s*(x-.044),y,z-1.41),(.35,4.116,.141),0x848683)
                if level>=4:
                    box((s*(x-.06),y,z),(.154,2.92,1.823),0x566971,'metal')
                    for j in (-1,1):
                        box((s*(x-.31),y,z+j*.914),(.71,3.3,.091),0xb7b4a9)
                    for j in range(-5,6):
                        box((s*(x-.161),y+j*.296,z),(.07,.061,1.831),0x817f73,'metal')
            box((s*(x+.12),y,h+2.73),(.724,4.085,3.2),0x88837b)
            if i<4:
                for level in range(3):
                    z=4.61+2.69*level
                    box((s*2.13,y,z),(.181,2.16,1.593),0x455c67,'metal')
                    for j in [-1,1]:
                        box((s*1.998,y,z+j*.783),(.368,2.337,.087),0xd1c9a7)
                    for j in range(-4,5):
                        box((s*2.023,y+j*.257,z),(.049,.046,1.54),0xa9a495,'metal')
                    box((s*1.787,y,z-.756),(.596,2.466,.132),0x75736c)
                    rod((s*1.506,y-1.14,z+.204),(s*1.506,y+1.14,z+.204),.028,0x979388)
                    for j in range(13):
                        rod((s*1.51,y-1.134+j*.189,z-.75),(s*1.51,y-1.134+j*.189,z+.21),.015,0x777c7c)
            if i==0:
                panel((s*2.18,y,5.92),-Y*s*4.2,Z*11.98,8,0x888480)
            rod((s*1.938,y-1.604,2.14),(s*1.938,y-1.604,12.57),.055,0xa1a198,'metal',12)
    for j in range(4):
        z=6.221+j*1.53
        panel((.152,21.41,z),X*4.741,Z*1.547,8,0x9aa09d)
    for j in range(8):
        a=j*.093
        cable([(p,3.92+a+p*.22,7.486+a+.221*p*p+.104*sin(p+j)) for p in (i*.256 for i in range(-9,10))],
              .018 if j%3 else .032)
    for y in (2.453,7.193,8.842):
        for j in range(4):
            cable([(p,y+.094*j,5.071+y*.197+.084*j+.178*p*p)
                  for p in (i*.25 for i in range(-9,10))],.018)


def bathhouse():
    # Recessed timber lattice and frosted panes under a short split curtain.
    y=12.54
    box((1.758,y,.093),(.56,2.14,.125),0xaca494,'matte',.012)
    box((1.815,y,1.279),(.117,2.05,2.31),wood)
    box((1.746,y,1.398),(.024,1.913,1.717),0xf6c181,'lamps')
    for k in range(-9,10):
        box((1.722,y+k*.104,1.264),(.038,.022,2.18),0x683f2a)
    for h in (.51,.595,1.056,1.48,1.904,2.317):
        box((1.712,y,h),(.063,1.981,.047),0x62381e)
    for k in (-1,0,1):
        box((1.689,y+k*.985,1.261),(.079,.073,2.28),0xa16c39)
    box((1.594,y,2.441),(.61,2.38,.12),0x554631,'metal')
    rod((1.418,y-1.095,2.302),(1.418,y+1.095,2.302),.025,wood,'matte',12,True)
    for k in range(5):
        def fold(u,v):
            wave=sin(u*12+k*4+.41*v)
            return (1.409+.023*wave-.045*v*v,y+.974-.392*(k+u)+.009*v*k,2.304-v*(.858+.025*wave))
        for j in range(20):
            a,b=j/20,(j+1)/20
            for t,h,c in ((0,.87,0x145679),(.87,.9,cream),(.9,.93,0x145679),(.93,.94,cream),(.94,1,0x145679)):
                batches['matte'].quad((fold(a,h),fold(b,h),fold(b,t),fold(a,t)),c)
    for d in (-1,1):
        box((1.587,y+d*1.023,2.294),(.416,.046,.064),steel,'metal')
        rod((1.37,y+d*.913,2.421),(1.37,y+d*.913,2.143),.016,ink)
        oval((1.37,y+d*.913,2.132),.093,.127,0xffdb9d,'lamps')
    # A bicycle and a stack of returnable crates against the opposite wall.
    street.bike(-1.42,12.12,-.19,0x57858c)
    for k in range(3):
        x,z=-1.47,.06+.298*k
        for h in (0,.134,.256):
            box((x,14.01,z+h),(.52,.679,.051),0xcd8134,'enamel',.01)
        for i in (-1,1):
            for j in range(6):
                box((x+i*.244,13.707+j*.12,z+.124),(.028,.042,.264),0xd69546)

def passage():
    street.buildings()
    street.power()
    street.upper_storeys()
    skyline()
    for s in [-1,1]:
        for j in range(7):
            y=1.556+3.12*j
            panel((s*2.017,y,1.516),-Y*s*3.125,Z*3.04,8,0x798288)
            if s<0 and j<2 or s>0 and 1<=j<=4:
                panel((s*1.915,y,1.297),-Y*s*3.119,Z*2.587,2,0x95aaed if s<0 else 0x79b2a1)
                box((s*1.925,y,2.672),(.283,3.126,.206),0x585b52,'metal')
                for k in range(27):
                    box((s*1.907,y,.085+.095*k),(.017,3.114,.009),0x2a3739,'metal')
                panel((s*1.889,y+.188,1.469),-Y*s*.463,Z*.597,7 if j%2 else 6)
            else:
                for k in range(6):
                    box((s*1.972,y,.063+k*.119),(.102,3.118,.102),0x714634)
                for d in [-.98,.956]:
                    rod((s*1.922,y+d,0),(s*1.922,y+d,3.78),.042,0x655d4b,'metal',12)
            box((s*1.95,y+1.55,1.412),(.221,.148,2.827),0x554d44,'metal')
    for s,y,i in ((-1,3.841,10),(1,7.634,13),(1,10.467,11),(-1,13.47,9)):
        box((s*1.783,y,2.743),(.127,3.84,.512),ink,'metal')
        sign((s*1.716,y,2.743),-Y*s*3.79,.471,i)
    arrow(-.774,10.461,2.682)
    box((-1.792,10.461,2.682),(.423,.076,.482),0x322821,'metal')
    # The side street turns before the market. The far wall catches the skylight.
    panel((0,17.23,2.51),X*4.061,Z*5.04,8,0x969b9c)
    box((.827,16.984,2.035),(.26,.219,4.07),0x695955)
    panel((-.713,17.008,1.34),X*2.328,Z*2.66,2,0x759aa3)
    sign((-.84,16.843,2.866),X*2.145,.342,10)
    for x in (-1.723,-1.539,.472,1.525):
        rod((x,16.654,.04),(x,16.654,6.361),.039,steel,'metal',12)
    street.pot(-.873,16.384,.374)
    street.trash(1.229,15.011,0x164735)
    for s,y,z,w,h,i in ((1,12.388,2.528,.49,1.461,7),(1,8.627,3.54,.693,1.761,5),
                       (-1,8.981,5.774,.676,1.813,1),(-1,6.411,8.825,.833,2.175,5),
                       (1,5.141,9.149,.622,1.813,6),(-1,17.403,2.283,.657,.774,2)):
        mark={k:len(batch.vertices) for k,batch in batches.items()}
        street.blade(s,y,z,w,h,i)
        if i==7:
            for k,batch in batches.items():
                for j in range(mark[k],len(batch.vertices)):
                    v=batch.vertices[j]
                    batch.vertices[j]=(v[0]-.414,*v[1:])
            box((1.766,y,z),(.547,.037,.091),ink,'metal')
    for i in range(3):
        street.trash(-1.537,5.16+i*.64,0x818887)
    for i in range(2):
        x,y=-1.4+i*.151,8.43+i*.583
        revolution((x,y,.01),[(.276,0),(.314,.169),(.291,.907),(.267,1.044),(.199,1.098)],0x223855,'enamel',24)
        torus((x,y,.83),.298,.014,ink,'matte',n=24)
    for x,y in ((1.521,6.049),(1.527,11.197),(-1.69,14.61)):
        street.pot(x,y,.215)
    street.courier()
    delivery()
    bathhouse()


def write_set(name):
    points,faces=[],[]
    for batch in batches.values():
        start=len(points)
        faces.extend(tuple(j+start for j in f) for f in batch.faces)
        points.extend(v[:3] for v in batch.vertices)
    bvh=BVHTree.FromPolygons(points,faces)
    scatter(bvh,V((.19,.45,1)).normalized(),passage=name=='passage',film=True)
    for key,batch in batches.items():
        if key!='shell' and batch.vertices:
            if key in ('matte','enamel','metal'):
                occlude_props(batch,bvh)
            batch.save(name+'-'+key)
        batches[key]=Batch()


if __name__=='__main__':
    # Recreate the baked street with the same random seed, then batch by material.
    state=rand.getstate()
    delivery()
    counter()
    side_state=rand.getstate()
    rand.setstate(state)
    street.model()
    write_set('market')
    vapour()
    rand.setstate(side_state)
    passage()
    write_set('passage')
