"""Builds the street kit in Blender 5.3: street_kit.glb, street_kit.blend, kit.json. Run make_sheet.py first, then
  blender -b --factory-startup -t 4 -P build_kit.py
Blender (x,y,z) becomes game (x,z,-y). Every piece stands at its origin on ground level and its FRONT is Blender -Y = game +Z.
X full, X_lod1 simple, X_broken fallen. Everything uses one material and street_sheet.png; no object colours."""
import bpy,bmesh,json,math,os,random
from mathutils import Matrix,Vector as V
D=os.path.dirname(os.path.abspath(__file__));os.chdir(D);J=json.load(open('cells.json'));CE=J['cells'];SZ=J['size']
HEAD_MIDDLE=.0;PANEL=2.4;EMB=.4   # posts and walls go EMB below the ground, for slopes
def uv(c,u,v):
    x,y,w,h=CE[c]['px'];u=.4/w+u*(1-.8/w);v=.4/h+v*(1-.8/h);return((x+u*w)/SZ,1-(y+(1-v)*h)/SZ)
class B:
    def __init__(s):s.v=[];s.f=[]          # f: (corner numbers, uvs, smooth)
    def poly(s,P,c,U,smooth=False):
        k=len(s.v);s.v+=[V(p) for p in P];s.f.append((list(range(k,k+len(P))),[uv(c,*u) for u in U],smooth));return s
    def quad(s,P,c,r=(0,0,1,1)):return s.poly(P,c,[(r[0],r[1]),(r[2],r[1]),(r[2],r[3]),(r[0],r[3])])
    def box(s,a,b,c,skip='',tile=None,front=None):
        """skip: faces left out, of f(ront -y) k(back) l r t b. tile: the sides take the cell by metres, cut where it repeats"""
        x0,y0,z0=a;x1,y1,z1=b
        F=dict(f=((x0,y0),(x1,y0)),k=((x1,y1),(x0,y1)),l=((x0,y1),(x0,y0)),r=((x1,y0),(x1,y1)))
        for n,(p,q) in F.items():
            if n in skip:continue
            if not tile:s.quad([(*p,z0),(*q,z0),(*q,z1),(*p,z1)],front if front and n=='f' else c);continue
            mw,mh=CE[c]['metres'];L=math.dist(p,q);zs=cuts(z0,z1,mh);us=cuts(0,L,mw)
            for ua,ub in zip(us,us[1:]):
                for za,zb in zip(zs,zs[1:]):
                    w=lambda u:(p[0]+(q[0]-p[0])*u/L,p[1]+(q[1]-p[1])*u/L);fu=math.floor((ua+ub)/2/mw);fz=math.floor((za+zb)/2/mh)
                    s.quad([(*w(ua),za),(*w(ub),za),(*w(ub),zb),(*w(ua),zb)],c,(ua/mw-fu,za/mh-fz,ub/mw-fu,zb/mh-fz))
        tc=tile if isinstance(tile,str) else c
        if 't' not in skip:s.quad([(x0,y0,z1),(x1,y0,z1),(x1,y1,z1),(x0,y1,z1)],tc,(0,0,1,.3) if tile else (0,0,1,1))
        if 'b' not in skip:s.quad([(x0,y1,z0),(x1,y1,z0),(x1,y0,z0),(x0,y0,z0)],tc,(0,0,1,.3) if tile else (0,0,1,1))
        return s
    def tube(s,P,R,n,c,ends='t'):
        P=[V(p) for p in P];ring=[];t0=(P[1]-P[0]).normalized();up=V((0,1,0)) if abs(t0.y)<.9 else V((0,0,1))
        for i,p in enumerate(P):
            t=(P[min(i+1,len(P)-1)]-P[max(i-1,0)]).normalized();a=up.cross(t).normalized();b=t.cross(a);o=math.pi/n
            ring.append([p+(a*math.cos(o+2*math.pi*k/n)+b*math.sin(o+2*math.pi*k/n))*R[i] for k in range(n)])
        k0=len(s.v);s.v+=[q for r in ring for q in r];sm=n>4
        for i in range(len(P)-1):
            for k in range(n):
                a,b=k0+i*n+k,k0+i*n+(k+1)%n;s.f.append(([a,b,b+n,a+n],[uv(c,*u) for u in((k/n,0),((k+1)/n,0),((k+1)/n,1),(k/n,1))],sm))
        if 't' in ends:s.poly(ring[-1],c,[(.5+.5*math.cos(2*math.pi*k/n),.5+.5*math.sin(2*math.pi*k/n)) for k in range(n)])
        if 'b' in ends:s.poly(ring[0][::-1],c,[(.5+.5*math.cos(2*math.pi*k/n),.5+.5*math.sin(2*math.pi*k/n)) for k in range(n)])
        return s
    def add(s,o,M=None):
        k=len(s.v);s.v+=[(M@v if M else v.copy()) for v in o.v];s.f+=[([i+k for i in f],u,m) for f,u,m in o.f];return s
    def cut(s,z,keep):   # keeps what is above or below a height
        bm=bmesh.new();ul=bm.loops.layers.uv.new('u');vs=[bm.verts.new(v) for v in s.v];bm.verts.ensure_lookup_table()
        for f,u,m in s.f:
            q=bm.faces.new([vs[i] for i in f]);q.smooth=m
            for l,w in zip(q.loops,u):l[ul].uv=w
        bmesh.ops.bisect_plane(bm,geom=bm.verts[:]+bm.edges[:]+bm.faces[:],plane_co=(0,0,z),plane_no=(0,0,1),clear_outer=keep=='below',clear_inner=keep=='above')
        o=B();bm.verts.index_update();o.v=[v.co.copy() for v in bm.verts];o.f=[([v.index for v in f.verts],[tuple(l[ul].uv) for l in f.loops],f.smooth) for f in bm.faces];bm.free();return o
def cuts(a,b,m):
    k=[a]+[i*m for i in range(math.floor(a/m)+1,math.ceil(b/m)) if a+1e-6<i*m<b-1e-6]+[b];return k
def fall(b,z,axis,lean=4):
    """snapped at height z: the stub stays, the rest hinges over on it until its far end rests on the ground. axis: '+x' (along the road) or '+y' (away from the front)"""
    lo,hi=b.cut(z,'below'),b.cut(z,'above');ax='Y' if axis=='+x' else 'X';sg=1 if axis=='+x' else -1;H=V((0,0,z))
    M=lambda a:Matrix.Translation(H)@Matrix.Rotation(sg*math.radians(a),4,ax)@Matrix.Translation(-H);a=60
    while a<150 and min((M(a)@v).z for v in hi.v)>.01:a+=.5
    o=B().add(lo,Matrix.Rotation(sg*math.radians(lean),4,ax));return o.add(hi,M(a))
K={};INFO={}
def piece(name,full,lod,broken=None,group='',front='',col=None,**x):
    K[name]=full;K[name+'_lod1']=lod
    if broken:K[name+'_broken']=broken
    INFO[name]=dict(group=group,front=front,collision=col or 'none',**x)
thin=lambda r,h,n='thin post; infantry walk round it, vehicles should knock it down':dict(shape='box',size=[r,h,r],center=[0,h/2,0],note=n)
# ---------------------------------------------------------------- street lights
def cobra(n,seg):
    b=B().tube([(0,0,-EMB),(0,0,4.6),(0,0,9.1)][::1 if n>4 else 2],[.115,.09,.065][::1 if n>4 else 2],n,'steel','')
    arc=[(0,-2.3*(1-math.cos(t))**.9 if t else 0,9.1+.75*math.sin(t)) for t in [math.pi/2*i/seg for i in range(seg+1)]]
    b.tube(arc,[.065-.025*i/seg for i in range(seg+1)],n,'steel','')
    if n>4:b.box((-.14,-.14,0),(.14,.14,.28),'steel','b')
    b.box((-.16,-2.85,9.78),(.16,-2.2,9.92),'steel','b');b.quad([(-.16,-2.2,9.78),(.16,-2.2,9.78),(.16,-2.85,9.78),(-.16,-2.85,9.78)],'lamp');return b
piece('light_cobra',cobra(6,5),cobra(3,2),fall(cobra(6,5),.8,'+x'),'light','arm and head reach 2.85 m over the road',thin(.25,9.0),light_at=[0,9.75,2.5])
def lot(n,heads):
    b=B()
    if n>4:b.tube([(0,0,-EMB),(0,0,.75)],[.28,.28],8,'concrete')
    b.tube([(0,0,.7 if n>4 else -EMB),(0,0,8.0)],[.085,.06],4,'bronze','t')
    for s in(-1,1)[:heads]:
        if n>4:b.box(*[(-.04,-.35,7.8),(.04,0,7.9)] if s<0 else [(-.04,0,7.8),(.04,.35,7.9)],'bronze')
        y0,y1=(-.9,-.3) if s<0 else (.3,.9);b.box((-.22,y0,7.76),(.22,y1,7.94),'bronze','b');b.quad([(-.22,y1,7.76),(.22,y1,7.76),(.22,y0,7.76),(-.22,y0,7.76)],'lamp')
    return b
for h in(1,2):piece('light_lot%d'%h,lot(8,h),lot(4,h),fall(lot(8,h),1.1,'+x'),'light','the head reaches 0.9 m that way'+(', the second one to the back' if h>1 else ''),dict(shape='box',size=[.5,.75,.5],center=[0,.375,0],note='concrete foot; the pole above it needs none'),light_at=[0,7.7,.6])
def post(n):
    b=B()
    if n>4:
        b.tube([(0,0,-EMB),(0,0,.5),(0,0,.62)],[.13,.12,.06],8,'black','').tube([(0,0,.6),(0,0,3.3)],[.055,.045],6,'black','').tube([(0,0,3.28),(0,0,3.42)],[.05,.13],8,'black')
        b.tube([(0,0,3.42),(0,0,3.8)],[.1,.17],8,'lamp','').tube([(0,0,3.8),(0,0,3.9),(0,0,4.0)],[.23,.14,.03],8,'black','tb')
    else:b.tube([(0,0,-EMB),(0,0,3.42)],[.08,.05],4,'black','').tube([(0,0,3.42),(0,0,3.8)],[.1,.17],4,'lamp','').tube([(0,0,3.8),(0,0,4.0)],[.23,.03],4,'black','b')
    return b
piece('light_post',post(8),post(4),fall(post(8),.55,'+x'),'light','round, no front',thin(.25,3.9),light_at=[0,3.6,0])
# ---------------------------------------------------------------- signals
AZ=lambda d,L:6.0+.3*(d/L)**.8     # height of the arm at d metres from the pole
def mast(L,n,seg):
    b=B().tube([(0,0,-EMB),(0,0,6.45)],[.17,.12],n,'steel');q=[L*i/seg for i in range(seg+1)]
    b.tube([(-d,0,AZ(d,L)) for d in q],[.115-.065*d/L for d in q],n,'steel')
    if n>4:b.box((-.28,-.28,-.05),(.28,.28,.08),'concrete','b').box((-.2,-.2,5.8),(.2,.2,6.2),'steel')
    return b
for L in(6,9,12):piece('signal_mast_%d'%L,mast(L,8,4),mast(L,3,1),fall(mast(L,8,4),1.0,'+y'),'signal','toward the traffic it controls; the arm runs to game -X, so the pole stands on the far right corner as the driver sees it',dict(shape='box',size=[.35,6.4,.35],center=[0,3.2,0],note='the pole only, never the arm'),arm_length=L,arm_height='6.0 + 0.3*(d/%d)^0.8 at d metres from the pole'%L)
def head(state,full=True):
    b=B();z=.535;b.box((-.17,-.36,-z),(.17,-.16,z),'housing','')
    for i,c in enumerate(('red','amber','green')):
        m=.35*(1-i);b.quad([(-.15,-.362,m-.15),(.15,-.362,m-.15),(.15,-.362,m+.15),(-.15,-.362,m+.15)],'lens_%s_%s'%(c,'on' if c==state else 'off'))
        if full:
            A=[math.radians(a) for a in(-10,40,90,140,190)]
            for p,q in zip(A,A[1:]):b.quad([(.155*math.cos(p),-.36,m+.155*math.sin(p)),(.155*math.cos(q),-.36,m+.155*math.sin(q)),(.155*math.cos(q),-.56,m+.155*math.sin(q)),(.155*math.cos(p),-.56,m+.155*math.sin(p))],'housing')
    if full:b.box((-.3,-.17,-.68),(.3,-.15,.68),'housing').box((-.05,-.16,-.12),(.05,.12,.12),'steel')
    return b
def headfall():return B().add(head(None),Matrix.Translation((0,0,.21))@Matrix.Rotation(math.radians(24),4,'Z')@Matrix.Rotation(math.radians(-90),4,'X')@Matrix.Translation((0,.17,0)))
for s in(None,'red','amber','green'):piece('signal_head'+('_'+s if s else ''),head(s),head(s,False),None if s else headfall(),'signal','the lenses',None,origin='the middle of the arm or post it hangs on, NOT the ground (the broken one lies on the ground)',**({} if s else {'note':'dark. The red, amber and green versions differ only in one lens cell'}))
def side(n):
    b=B().tube([(0,0,-EMB),(0,0,3.5)],[.06,.05],n,'steel')
    return b.box((-.14,-.14,-.05),(.14,.14,.1),'steel','b') if n>4 else b
piece('signal_side',side(8),side(4),fall(side(8),.5,'+y'),'signal','toward the traffic',thin(.15,3.4),mount=[0,3.0,0])
def ped(full):
    b=B().tube([(0,0,-EMB),(0,0,2.75)],[.055,.05],8 if full else 4,'steel');b.box((-.22,-.3,2.25),(.22,-.08,2.69),'housing',front='ped')
    if full:b.box((-.24,-.42,2.69),(.24,-.08,2.72),'housing').box((-.05,-.1,2.4),(.05,0,2.5),'steel').box((-.055,-.11,1.0),(.055,-.04,1.16),'yellow',front='button').box((-.14,-.14,-.05),(.14,.14,.08),'steel','b')
    return b
piece('signal_ped',ped(True),ped(False),fall(ped(True),.4,'+y'),'signal','the hand, toward people crossing to this post',thin(.15,2.7))
# ---------------------------------------------------------------- signs
def sign(shape,c,w,h,z0,full,top=.05):
    b=B();r=.028;t=z0+h+top
    if full:b.box((-r,-r,-EMB),(r,r,t),'steel','b')
    else:b.tube([(0,0,-EMB),(0,0,t)],[.04,.04],3,'steel','')
    P=[(math.cos(math.radians(a)),math.sin(math.radians(a))) for a in range(-157,180,45)] if shape=='octagon' else [(0,-1),(1,1),(-1,1)] if shape=='tri' else [(-1,-1),(1,-1),(1,1),(-1,1)]
    if shape=='octagon':P=[(x/math.cos(math.radians(22.5)),y/math.cos(math.radians(22.5))) for a in range(8) for x,y in[(math.cos(math.radians(-112.5+45*a)),math.sin(math.radians(-112.5+45*a)))]]
    U=[((x+1)/2,(y+1)/2) for x,y in P];f=[(x*w/2,z0+(y+1)/2*h) for x,y in P];y0,y1=-r-.018,-r-.002
    b.poly([(x,y0,z) for x,z in f],c,U);b.poly([(x,y1 if full else y0+.004,z) for x,z in f][::-1],'alum',U[::-1])
    if full:
        for i in range(len(f)):p,q=f[i],f[(i+1)%len(f)];b.quad([(p[0],y1,p[1]),(q[0],y1,q[1]),(q[0],y0,q[1]),(p[0],y0,p[1])],'alum')
    return b
S=[('stop','octagon','stop',.75,.75,2.1),('speed_25','rect','speed_25',.61,.76,2.1),('speed_35','rect','speed_35',.61,.76,2.1),('yield','tri','yield',.9,.78,2.1),('no_parking','rect','no_parking',.31,.46,2.1),('bus','rect','bus',.46,.69,2.1)]
for n,s,c,w,h,z in S:F=sign(s,c,w,h,z,True);piece('sign_'+n,F,sign(s,c,w,h,z,False),fall(F,.45,'+y'),'sign','the printed side, toward the driver',None,cell=c)
def blade(c,z=2.92,full=True):
    b=B();w,h=.9,.2;y=.006
    b.quad([(-w/2,-y,z),(w/2,-y,z),(w/2,-y,z+h),(-w/2,-y,z+h)],c);b.quad([(w/2,y,z),(-w/2,y,z),(-w/2,y,z+h),(w/2,y,z+h)],c)
    if full:b.quad([(-w/2,-y,z+h),(w/2,-y,z+h),(w/2,y,z+h),(-w/2,y,z+h)],'signgreen');b.box((-.03,-.03,z-.025),(.03,.03,z+.01),'steel')
    return b
for k in 'abcd':
    c='name_'+k;b=B().add(blade(c,.03),Matrix.Translation((0,0,.02))@Matrix.Rotation(math.radians(-88),4,'X')@Matrix.Translation((0,0,-.13)))
    piece('sign_blade_'+k,blade(c),blade(c,full=False),b,'sign','reads from both sides; it runs along X, so X lies along the road it names',None,cell=c,placeholder=J['names']['abcd'.index(k)],note='stands on top of sign_stop: same place, own turn. A second blade goes 0.21 m higher')
def names(full):
    b=B();b.box((-.028,-.028,-EMB),(.028,.028,2.9),'steel','b') if full else b.tube([(0,0,-EMB),(0,0,2.9)],[.04,.04],3,'steel','')
    return b.add(blade('name_a',full=full)).add(blade('name_b',3.13,full),Matrix.Rotation(math.radians(90),4,'Z'))
piece('sign_name',names(True),names(False),fall(names(True),.45,'+y'),'sign','the lower blade runs along X, the upper one across it',None,cell='name_a, name_b')
# ---------------------------------------------------------------- fences: a panel runs from x=0 to x=2.4 and carries the post at x=0; _end closes a run; _post is a loose or corner post
rd=random.Random(3);P=PANEL
def lay(body,z=.05,deg=86,wob=0):
    M=Matrix.Translation((0,.05,z))@Matrix.Rotation(math.radians(-deg),4,'X');o=B().add(body,M)
    if wob:
        for v in o.v:v.z=max(.02,v.z+wob*(math.sin(v.x*2.1+v.y*3)+.6)*.5)
    return o
def leanpost(p,z,a=22):return fall(p,z,'+y') if a is None else B().add(p.cut(z,'below'),Matrix.Rotation(math.radians(-a),4,'X'))
def fence(n,full,lod,brk,post,postl,end,endl,h,th,front,note,**x):
    solid=th>.15;c=dict(shape='box',size=[P,h,th],center=[P/2,h/2,0],note=note)
    piece('fence_%s_panel'%n if not n.startswith('wall') else n+'_panel',full,lod,brk,'fence',front,c,length=P,height=h,**x);r='fence_'+n if not n.startswith('wall') else n
    pf=fall(post,.5 if not solid else .35,'+y') if not solid else rubblepost(n);piece(r+'_post',post,postl,pf,'fence','any',None if not solid else dict(shape='box',size=[.45,h,.45],center=[0,h/2,0],note='pier'),height=h)
    piece(r+'_end',end,endl,fall(end,.5,'+y') if not solid else rubblepost(n),'fence','any; stands at the far end of the last panel',None if not solid else dict(shape='box',size=[.45,h,.45],center=[0,h/2,0],note='pier'),height=h)
sq=lambda r,h,c,y=0,skip='b':B().box((-r,y-r,-EMB),(r,y+r,h),c,skip)
def capd(b,r,h,c,y=0):return b.box((-r,y-r,h),(r,y+r,h+.05),c)
# wood privacy: boards in front, rails and posts behind
def boards(drop=0):
    b=B()
    for z in(.3,.95,1.55):b.box((0,0,z-.045),(P,.04,z+.045),'wood','fb')
    for i in range(16):
        if rd.random()<drop:continue
        x=i*.15;g=.006 if drop else 0;u=i/16;z1=1.8-rd.random()*.012;a,c=x+g,x+.15-g;j=rd.random()*.12*drop
        b.quad([(a+j,-.02,.05),(c+j,-.02,.05),(c+j,-.02,z1),(a+j,-.02,z1)],'boards',(u+.0006,.03,u+.0619,1));b.quad([(c+j,0,.05),(a+j,0,.05),(a+j,0,z1),(c+j,0,z1)],'boards',(u+.0006,.03,u+.0619,1))
        b.quad([(a+j,-.02,z1),(c+j,-.02,z1),(c+j,0,z1),(a+j,0,z1)],'wood')
        if drop:b.quad([(c+j,-.02,.05),(c+j,0,.05),(c+j,0,z1),(c+j,-.02,z1)],'wood',(0,0,.2,1));b.quad([(a+j,0,.05),(a+j,-.02,.05),(a+j,-.02,z1),(a+j,0,z1)],'wood',(0,0,.2,1))
    return b
wp=lambda:sq(.05,1.75,'wood',.09);we=lambda:capd(sq(.06,1.86,'wood',.05),.08,1.86,'wood',.05)
fw=B().add(boards()).add(wp());lw=B().box((0,-.02,.05),(P,0,1.8),'boards','lrb').add(sq(.05,1.75,'wood',.09,'bf'))
bw=lay(boards(.35),.06,84).add(leanpost(wp(),.9))
fence('wood_180',fw,lw,bw,B().add(sq(.05,1.8,'wood')),sq(.05,1.8,'wood'),we(),sq(.06,1.88,'wood',.05),1.8,.1,'the board side; rails and posts show at the back','hides men, stops little; vehicles should flatten it')
# chain link
def mesh(h,far=False):
    b=B();c='link_far' if far else 'link';xs=[0,1.2,2.4];zs=cuts(0,h,1.2)
    for a,d in zip(xs,xs[1:]):
        for e,f in zip(zs,zs[1:]):b.quad([(a,0,max(e,.03)),(d,0,max(e,.03)),(d,0,f),(a,0,f)],c,(0,max(e,.03)/1.2-math.floor(e/1.2+1e-6),1,(f-e)/1.2))
    return b
def rails(h):
    b=B().tube([(0,0,h),(P,0,h)],[.022]*2,6,'steel','')
    if h>2:b.tube([(0,0,1.5),(P,0,1.5)],[.02]*2,6,'steel','')
    return b
for h in(1.2,1.8,3.0):
    r=.03 if h<2 else .042;po=lambda n=6,k=1:B().tube([(0,0,-EMB),(0,0,h+.03)],[r*k]*2,n,'steel');en=lambda:po(8,1.5).tube([(0,0,h+.03),(0,0,h+.1)],[r*1.7,.01],8,'steel','')
    full=mesh(h).add(rails(h)).add(po());lod=mesh(h,True).quad([(0,-.02,h-.03),(P,-.02,h-.03),(P,-.02,h+.03),(0,-.02,h+.03)],'steel').add(B().tube([(0,0,-EMB),(0,0,h)],[r*1.2]*2,3,'steel',''))
    brk=lay(mesh(h).add(rails(h)),.1,86,.16).add(leanpost(po(),min(h,1.3),35))
    fence('link_%d'%round(h*100),full,lod,brk,po(),po(3),en(),po(4,1.5),h,.06,'same on both sides','hides nothing, stops nothing; men cannot walk through'+('; court version with a middle rail' if h>2 else ''),cutout=True)
# black metal rail
def rail():
    b=B()
    for z in(.17,1.12):b.box((0,-.017,z-.02),(P,.017,z+.02),'black','lr')
    for i in range(20):b.tube([(.06+i*.12,0,.08),(.06+i*.12,0,1.16)],[.0125]*2,4,'black','')
    return b
mp=lambda:capd(sq(.03,1.22,'black'),.04,1.22,'black')
lr=B()
for a in(0,1.2):lr.quad([(a,0,0),(a+1.2,0,0),(a+1.2,0,1.2),(a,0,1.2)],'bars')
lr.add(sq(.03,1.22,'black',0,'bt'))
fence('rail_120',rail().add(mp()),lr,lay(rail(),.05,87).add(leanpost(mp(),.7,30)),mp(),sq(.03,1.25,'black'),capd(sq(.045,1.3,'black'),.06,1.3,'black'),sq(.045,1.35,'black'),1.2,.05,'same on both sides','hides nothing; vehicles should flatten it',cutout='simple version only')
# split rail
def srail(z,y=0,n=5,dz=0):return B().tube([(0,y,z),(P/2,y,z-.015),(P,y,z+dz)] if n>3 else [(0,y,z),(P,y,z)],[.05,.062,.05] if n>3 else [.06]*2,n,'oldwood','tb' if n>3 else '')
sp=lambda n=4:B().box((-.065,-.065,-EMB),(.065,.065,1.0),'oldwood','b')
fs=sp();ls=sp()
for z in(.42,.84):fs.add(srail(z));ls.add(srail(z,0,3))
bs=B().add(leanpost(sp(),.8,12)).add(srail(.36,0),Matrix.Translation((0,0,0))@Matrix.Rotation(math.radians(8),4,'Y')).add(srail(.08,.45),Matrix.Rotation(math.radians(9),4,'Z'))
se=lambda:sp().add(B().box((-.075,-.075,.96),(.075,.075,1.04),'oldwood'))
fence('split_100',fs,ls,bs,sp(),sp(),se(),sp(),1.0,.12,'same on both sides','no cover; men step over it, vehicles flatten it')
# walls
def wall(c,h,t,cap,ct,full=True):
    b=B().box((0,-t/2,-EMB),(P,t/2,h-(.06 if full else 0)),c,'lrbt' if full else 'lrb',tile=cap)
    if full:b.box((0,-ct/2,h-.06),(P,ct/2,h),cap,'lr')
    return b
def pier(c,h,t,cap,full=True):
    b=B().box((-t/2,-t/2,-EMB),(t/2,t/2,h),c,'bt' if full else 'b',tile=cap)
    if full:b.box((-t/2-.03,-t/2-.03,h),(t/2+.03,t/2+.03,h+.07),cap)
    return b
SPEC=dict(wall_brick=('brick',.9,.22,'cap',.27,(.2,.08,.1)),wall_block=('block',1.0,.3,'cap',.34,(.38,.2,.28)))
def loose(b,s,n,x0,x1,zmax=0):
    for i in range(n):
        x,y=rd.uniform(x0,x1),rd.choice((-1,1))*rd.uniform(.3,.85);k=B().box((-s[0]/2,-s[2]/2,0),(s[0]/2,s[2]/2,s[1]),'rubble' if s[0]<.3 else 'concrete','b');b.add(k,Matrix.Translation((x,y,0))@Matrix.Rotation(rd.uniform(0,3.1),4,'Z'))
    return b
def rubblepost(n):
    c,h,t,cap,ct,s=SPEC[n];p=.36 if n=='wall_brick' else .4;return loose(B().box((-p/2,-p/2,-EMB),(p/2,p/2,h*.45),c,'b',tile=c if False else 'rubble' if n=='wall_brick' else 'concrete'),s,5,-.5,.5)
def ruin(n):
    c,h,t,cap,ct,s=SPEC[n];b=B();hs=[.92,.72,.4,.24,.32,.62,.92];sw=P/len(hs);sh=s[1]
    for i,k in enumerate(hs):b.box((i*sw,-t/2,-EMB),((i+1)*sw,t/2,round(h*k/sh)*sh),c,'b',tile='rubble' if n=='wall_brick' else 'concrete')
    return loose(b,s,9,.5,1.9)
for n,(c,h,t,cap,ct,s) in SPEC.items():
    p=.36 if n=='wall_brick' else .4
    fence(n,wall(c,h,t,cap,ct),wall(c,h,t,cap,ct,False),ruin(n),pier(c,h,p,cap),pier(c,h,p,cap,False),pier(c,h+.08,p+.05,cap),pier(c,h+.08,p+.05,cap,False),h,t,'the open side; the earth lies behind it' if n=='wall_block' else 'same on both sides','real cover for men lying or kneeling; for a slanted run use short stepped boxes')
# ---------------------------------------------------------------- out
bpy.ops.wm.read_factory_settings(use_empty=True)
img=bpy.data.images.load(D+'/street_sheet.png');mat=bpy.data.materials.new('street');mat.use_nodes=True;nt=mat.node_tree;bs_=next(n for n in nt.nodes if n.type=='BSDF_PRINCIPLED')
tx=nt.nodes.new('ShaderNodeTexImage');tx.image=img;nt.links.new(tx.outputs['Color'],bs_.inputs['Base Color']);mt=nt.nodes.new('ShaderNodeMath');mt.operation='GREATER_THAN';mt.inputs[1].default_value=.5;nt.links.new(tx.outputs['Alpha'],mt.inputs[0]);nt.links.new(mt.outputs[0],bs_.inputs['Alpha'])
bs_.inputs['Roughness'].default_value=.75;bs_.inputs['Metallic'].default_value=0;mat.use_backface_culling=False
kit={}
for n,b in K.items():
    me=bpy.data.meshes.new(n);me.from_pydata([tuple(v) for v in b.v],[],[f for f,_,_ in b.f]);ul=me.uv_layers.new(name='UVMap');i=0
    for p,(f,u,sm) in zip(me.polygons,b.f):
        p.use_smooth=sm
        for w in u:ul.data[i].uv=w;i+=1
    bm=bmesh.new();bm.from_mesh(me);bmesh.ops.triangulate(bm,faces=bm.faces[:]);bm.to_mesh(me);bm.free();me.materials.append(mat);o=bpy.data.objects.new(n,me);bpy.context.collection.objects.link(o)
    lo=[min(v[i] for v in b.v) for i in range(3)];hi=[max(v[i] for v in b.v) for i in range(3)];r=lambda v:round(v+0.,3);kit[n]=dict(tris=len(me.polygons),min=[r(lo[0]),r(lo[2]),r(-hi[1])],max=[r(hi[0]),r(hi[2]),r(-lo[1])])
bpy.ops.export_scene.gltf(filepath=D+'/street_kit.glb',export_format='GLB',export_yup=True,export_apply=True,export_materials='EXPORT',export_image_format='AUTO',export_animations=False)
out={}
for n,i in INFO.items():
    e=dict(i);e['size']=[round(a-max(b,0) if k==1 else a-b,3) for k,(a,b) in enumerate(zip(kit[n]['max'],kit[n]['min']))];e['full']=dict(name=n,**kit[n]);e['simple']=dict(name=n+'_lod1',**kit[n+'_lod1']);e['broken']=dict(name=n+'_broken',**kit[n+'_broken']) if n+'_broken' in kit else None;out[n]=e
json.dump(dict(file='street_kit.glb',sheet='street_sheet.png',material='street',alpha='cutout at 0.5 (chain link, and the simple black rail)',units='1 unit = 1 m, game axes: x, y up, z',origin='ground level; posts and walls go %.1f m below it for slopes'%EMB,
 facing='the front is game +Z. In Godot: Basis(Vector3.UP, deg_to_rad(yaw)); the front then points to x = sin(yaw), z = cos(yaw)',fences='a panel runs from its origin to x = 2.4 and carries the post at x = 0. Put _end at the far end of a run and _post on corners. On a slope shear it: basis.x = (dx, dy, dz) to the next post, basis.y stays up',size='width x, height above ground y, depth z',pieces=out),open('kit.json','w'),indent=1)
x=y=0;row=0
for o in list(bpy.context.collection.objects):   # only the .blend is spread out for looking at
    w=o.dimensions.x+1.5
    if x+w>60:x=0;y-=9
    o.location=(x-min(v.co.x for v in o.data.vertices),y,0);x+=w
img.pack();bpy.ops.wm.save_as_mainfile(filepath=D+'/street_kit.blend',compress=True)
for n in INFO:print('%-24s'%n,*(kit.get(n+s,{}).get('tris','-') for s in('','_lod1','_broken')))
print(len(kit),'meshes')
