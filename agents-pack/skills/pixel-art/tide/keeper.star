load("draw.star","canvas","oval","bar","line","path","stamp","dot","wave")

# The ear tips and snout break the head silhouette. The amber eye leads to the light.
head = [
    "....00......................00",
    "....0z00..................00z0",
    "....0yzz00..............00zzy0",
    "....0yyzzz00..........00zzyyy0",
    "....0yzEEzzz00....0000zzEEzyy0",
    "....0xyDEEyyzz0000zzzyyEEDzyy0",
    "....0xyDqEyyyyyzzzzzzzyEEDyx0",
    "....0xyCqqyzzzzzzzzzzzzqqyyx0",
    "....0wxyyyzzzzzzzzEzzzzzyyxw0",
    ".....0xxyzzyzzzzzEEzzzzzzzyx0",
    ".....0wxyyzzzzzzEFFzzzzzzzzzy0",
    ".....0wxyzzzzzyzzEEzzzyzzyzzzy0",
    "....0wwxyzzzyzzzzEEzzzzzzzyzzy0",
    "...0wwxxxyyyzyzzzzEzzzzzzzzzzzy0",
    "..0wxxxxxyyzzzzzzzzzzzzzEzzzzEy0",
    "...00wwxyyyyyzzEEEzzzzEEzzzzEzy0",
    "....0wwxxyyyyyzzzzEEEEzzzzzEzzy0",
    "...0wwxxxqxyyzzzzzzzzzzzzzzzzzy0",
    "..0vwwwxqqqxyyzzz00000zzyzzz00y0",
    ".0vvwwwxxqqqxyyzzz0H000zzzz0H00y00",
    "000vvvvwxxyqxyyzzzz0IQ0zzzzz0Q0zzz000",
    "...0vvvvwxyyyqqyzzzz00zzzzzzzzzzzz000",
    "..0vvvwwwxyyyEEyyzzzzzzzzzzzzzzzzz0",
    ".0vvv00wwwxyyyyEEyyzzzzzzzzzzzzzy0",
    "0000..0vvwwxxyyyyyyyyzzzzzzyyxyy0",
    ".....0vvvwwwwxxxyyyyyyyyyyyxyyy0",
    "....0vvv00vvwwwwwxxxxxxxxxxyy00",
    "....0000..000wwwwwwwwwwww0000",
]
coat = [
    "........00000000000000000000",
    "......00DFEEEEEEEEEEFGGFEDDD0",
    ".....0CFGGFFFFFFFFFEDDDDDCDE0",
    ".....0CEEEDDDEEEEEFFFFFFFGGG0",
    ".....0CCCCCCCDDEEEDDDDDDDDE0",
    "......0BCCCCCCCCCCCCCDDDCC0",
    ".......00BBCCCCCCCCCCCCB00",
    "......0wxxxy0BBBBBBBBB0wxy0",
    ".....0wvwxxxxyH0BBBB0HH0xxy0",
    "....0wv222vwxw0Q0BB0Q0v0wxxy00",
    "....0v22233vwv20QQQQ02200wxxyy00",
    "...0v2233233v2202SS02330.00xxxxy00",
    "...0v332222322220Q022330...00xxxxy0",
    "..0v33233Q23222222222330.....00xx0",
    "..0v3222QIQ2222200000000.......00",
    ".0v322233Q222200EEFFEEED0",
    ".0v22233222220GEEQSSQEEE0",
    "0v222332222210DDDQOOQDDC0",
    "0v22332222210BBBBQQQQB00",
    "0QO22222211022222Q2222v0",
    "0MQOO22211022233Q32222vw0",
    ".0xSQOO11002233Q3322222vw0",
    "..0yxxxxx00233Q332122222vw0",
    "...00yyxx0233Q33221122222vw0",
    ".....0000223Q3332111222222vw0",
    "......02223Q333211111222222vw0",
    ".....02223Q33321111112222222w0",
    "....02223QRQ33333333333QQQQRQ0",
    "...0QRRQQ2222222QQQQQQQ222220",
    "...0022222000000222222220000",
    ".....00000xxxxx0000000yyy0",
    "........0xxxx0......0xyyy0",
    "........0xxx0.......0xxyy0",
    ".......0LLM0........0LLMM00",
    "......0KMNO0........0KMMNOP00",
    "......0KKLLM00......0KKLLLLLL0",
    "......00000000......0000000000",
]

def keeper(t):
    c = canvas(125,85)
    oval(c,68,77,29,2,"K")
    b = int(1.6+1.5*wave(t))
    # The feet remain planted. The head lags behind the hand.
    for i in range(44):
        y = 48+int(6*wave(i/45.0-t)*i/44)-i//3
        h = 9+i//4 if i<30 else 39-i*3//4
        for j in range(h):
            k = "vvwxxyyyzz"[min(9,10*j//h)]
            bar(c,49-i,y+j,1,"0" if j==0 or j==h-1 else k)
    for i in range(54):
        y = 36-b-int(3*wave(t-i/47.0)+6*wave(2*t-i/31.0)*i/54)-i//7
        h = 8-i//13
        for j in range(h):
            dot(c,55-i,y+j,"FGFEDCCB"[j])
        if i>40:
            dot(c,55-i,y+1,"R")
    stamp(c,48,41,coat)
    bar(c,53,37,20,"B",7)
    stamp(c,46,14-b,head)
    for j in range(13,27):
        for i in range(39,20,-1):
            if 46+i<len(c[0]) and c[14-b+j][46+i]!=".":
                if j>14 and j!=20 and j!=21:
                    dot(c,46+i,14-b+j,"H")
                    dot(c,45+i,14-b+j,"I")
                break
    if t==0.5:
        stamp(c,63,32-b,["zzzzzzzzzzzzyyy","zzzzzzzzzzzzzzz","..00000zzzz000z","...zzzzzzzzzzzz","...zzzzzzzzzz.."])
    # Ring, grip and lamp share an attachment point at the wrist.
    y = 52-b
    line(c,76,55,92,y,"0",3)
    line(c,76,55,92,y,"3",2)
    line(c,76,53,92,y-2,"w")
    line(c,78,57,92,y+2,"Q")
    bar(c,87,y-3,3,"R",7)
    stamp(c,90,y-4,[".000000.","0yyzzzz0","0xxyzyy0","0xxyyyy0",".0xxxx0.","..0000.."])
    line(c,96,y-1,106,y-6,"K",1)
    line(c,96,y-2,106,y-7,"Q")
    bar(c,105,y-6,2,"L",10)
    for i,k in enumerate("KOGHJ".elems()):
        oval(c,106,y+10,10-i,10-i,k)
    for j in [0,18]:
        bar(c,97,y+j,19,"K",4)
        bar(c,98,y+j,17,"P")
        bar(c,101,y+j+1,10,"R")
    for dx in [-7,7]:
        bar(c,106+dx,y+4,1,"N",14)
    h = int(5+2*wave(2*t))
    for j in range(h):
        u = 106+int(2*wave(t+j/10.0))
        bar(c,u-2+j//3,y+14-j,5-j*2//3,"F")
    oval(c,106,y+14,2,2,"I")
    return c
