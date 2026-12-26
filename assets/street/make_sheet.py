"""Draws the one texture sheet of the street kit: street_sheet.png (RGBA, alpha is a cutout) and cells.json (where each cell is).
No photos: everything is drawn here. Run with ordinary Python (numpy, Pillow), before build_kit.py.
Street names are placeholders. To use others, change NAMES (same order, same count) and run this again: no mesh changes."""
import json,os,math,numpy as np
from PIL import Image,ImageDraw,ImageFont,ImageFilter
os.chdir(os.path.dirname(os.path.abspath(__file__)))
NAMES=['ALPHA ST','BRAVO AVE','CHARLIE RD','DELTA DR']
SIZE=1024;PAD=8;SS=4;rng=np.random.default_rng(5)
FT=lambda s,f='arialbd.ttf':ImageFont.truetype('C:/Windows/Fonts/'+f,int(s*SS))
C={}
def cell(name,im,wrap=False,m=None):C[name]=(im.convert('RGBA'),wrap,m)
def canvas(w,h,col=(0,0,0,0)):
    im=Image.new('RGBA',(w*SS,h*SS),col);return im,ImageDraw.Draw(im)
def done(im,k=.8):return im.resize((round(im.width/SS*k),round(im.height/SS*k)),Image.LANCZOS)
def text(d,w,y,s,size,fill,x=None,maxw=None):
    f=FT(size)
    while maxw and d.textlength(s,font=f)>maxw*SS:size-=1;f=FT(size)
    d.text(((w/2 if x is None else x)*SS,y*SS),s,font=f,fill=fill,anchor='mm')
def solid(im,col):   # what lies under a cut-out edge keeps the right colour, so edges do not go dark
    a=np.asarray(im.convert('RGBA')).copy();h=a[...,3]<128;a[h,:3]=col;return Image.fromarray(a)
def swatch(name,col,noise=5,size=40,streak=0):
    n=rng.normal(0,noise,(size,size,1))
    if streak:n=n+np.repeat(rng.normal(0,streak,(1,size,1)),size,0)
    a=np.clip(np.array(col)[None,None]+n,0,255).astype('uint8');cell(name,Image.fromarray(np.dstack([a,np.full((size,size),255,'uint8')]),'RGBA'))
RED=(176,28,36);WHITE=(236,236,232);BLACK=(22,22,24);GREEN=(16,98,62)
octo=lambda r,cx,cy:[(cx+r*math.cos(math.radians(22.5+45*k)),cy+r*math.sin(math.radians(22.5+45*k))) for k in range(8)]
w=240;im,d=canvas(w,w,WHITE);R=w*SS/2/math.cos(math.radians(22.5));d.polygon(octo(R*.93,w*SS/2,w*SS/2),fill=RED);text(d,w,w/2+2,'STOP',84,WHITE,maxw=196);cell('stop',done(im))
w,h=240,208;im,d=canvas(w,h,RED);d.polygon([(58*SS,38*SS),(182*SS,38*SS),(120*SS,144*SS)],fill=WHITE);text(d,w,64,'YIELD',27,RED,maxw=92);cell('yield',done(im))
for n in(25,35):
    w,h=160,200;im,d=canvas(w,h,WHITE);d.rounded_rectangle([5*SS,5*SS,(w-5)*SS,(h-5)*SS],10*SS,outline=BLACK,width=4*SS)
    text(d,w,34,'SPEED',34,BLACK);text(d,w,68,'LIMIT',34,BLACK);text(d,w,134,str(n),94,BLACK);cell('speed_%d'%n,done(im))
w,h=136,204;im,d=canvas(w,h,WHITE);d.rounded_rectangle([5*SS,5*SS,(w-5)*SS,(h-5)*SS],8*SS,outline=RED,width=4*SS)
text(d,w,34,'NO',38,RED);text(d,w,72,'PARKING',28,RED,maxw=112);text(d,w,108,'ANY',28,RED);text(d,w,138,'TIME',28,RED)
y=174*SS;d.line([(34*SS,y),(102*SS,y)],fill=RED,width=6*SS);d.polygon([(18*SS,y),(38*SS,y-12*SS),(38*SS,y+12*SS)],fill=RED);d.polygon([(118*SS,y),(98*SS,y-12*SS),(98*SS,y+12*SS)],fill=RED);cell('no_parking',done(im))
w,h=136,204;BL=(24,66,132);im,d=canvas(w,h,BL);d.rectangle([5*SS,5*SS,(w-5)*SS,(h-5)*SS],outline=WHITE,width=3*SS)
d.rounded_rectangle([34*SS,26*SS,102*SS,104*SS],10*SS,fill=WHITE);d.rectangle([42*SS,44*SS,94*SS,72*SS],fill=BL);d.rectangle([50*SS,32*SS,86*SS,38*SS],fill=BL)
for x in(42,84):d.ellipse([x*SS,82*SS,(x+10)*SS,92*SS],fill=BL);d.rectangle([x*SS,102*SS,(x+10)*SS,112*SS],fill=WHITE)
text(d,w,142,'BUS',44,WHITE);text(d,w,180,'STOP',34,WHITE);cell('bus',done(im))
for k,n in enumerate(NAMES):
    w,h=400,88;im,d=canvas(w,h,GREEN);d.rounded_rectangle([4*SS,4*SS,(w-4)*SS,(h-4)*SS],8*SS,outline=WHITE,width=3*SS);text(d,w,h/2+1,n,58,WHITE,maxw=360);cell('name_'+'abcd'[k],done(im))
# pedestrian signal, dark: a hand that is off
w=96;im,d=canvas(w,w,(26,26,28));d.rounded_rectangle([8*SS,8*SS,88*SS,88*SS],6*SS,fill=(38,38,40));g=(74,62,54)
d.rounded_rectangle([34*SS,46*SS,64*SS,78*SS],8*SS,fill=g)
for x,t in((34,24),(42,19),(50,19),(58,25)):d.rounded_rectangle([x*SS,t*SS,(x+6)*SS,56*SS],3*SS,fill=g)
d.line([(35*SS,66*SS),(25*SS,50*SS)],fill=g,width=6*SS);cell('ped',done(im))
w=48;im,d=canvas(w,w,(196,168,44));d.ellipse([14*SS,10*SS,34*SS,30*SS],fill=(40,40,42));d.ellipse([18*SS,14*SS,30*SS,26*SS],fill=(168,168,170));cell('button',done(im))
# signal lenses: dark, and lit for whoever wants working signals
for n,off,on in(('red',(74,24,24),(255,60,44)),('amber',(84,62,20),(255,186,40)),('green',(22,66,46),(70,255,160))):
    for s,c in(('off',off),('on',on)):
        w=56;im,d=canvas(w,w,(24,24,26));d.ellipse([4*SS,4*SS,52*SS,52*SS],fill=(12,12,13));d.ellipse([7*SS,7*SS,49*SS,49*SS],fill=c);d.ellipse([14*SS,11*SS,30*SS,22*SS],fill=tuple(min(255,int(v*1.35+14)) for v in c));cell('lens_%s_%s'%(n,s),done(im))
# chain link: a cell is 1.2 m square and repeats; the far one is coarser, so it does not vanish when small
def link(n,px,wire,name):
    k=SS;yy,xx=np.mgrid[0:px*k,0:px*k]/(px*k)*n;a=np.minimum(np.abs((xx+yy+.5)%1-.5),np.abs((xx-yy+.5)%1-.5))<wire/2
    s=np.where(np.abs((xx+yy+.5)%1-.5)<wire/2,150,172);im=np.dstack([s,s+3,s+4,np.where(a,255,0)]).astype('uint8');A=Image.fromarray(im[...,3]).resize((px,px),Image.BOX)
    o=np.full((px,px,4),(160,163,164,255),'uint8');o[...,3]=np.asarray(A);cell(name,Image.fromarray(o,'RGBA'),True,[1.2,1.2])
link(8,256,.19,'link');link(4,128,.30,'link_far')
# black rail seen from far off: 1.2 x 1.2 m
px=128;a=np.zeros((px,px),'uint8');X=(np.arange(px)+.5)/px*1.2;a[:,np.abs((X%.12)-.06)<.019]=255;Y=1.2-X;a[(np.abs(Y-1.12)<.03)|(np.abs(Y-.17)<.03)]=255;a[Y>1.16]=0;a[Y<.08]=0
o=np.full((px,px,4),(30,31,33,255),'uint8');o[...,3]=a;cell('bars',Image.fromarray(o,'RGBA'),True,[1.2,1.2])
def masonry(name,w,h,mw,mh,bw,bh,cols,mortar,j,noise):   # w x h pixels for mw x mh metres
    o=np.empty((h,w,3),'float32');o[:]=mortar;rows=round(mh/bh);nb=round(mw/bw)
    for r in range(rows):
        for b in range(nb+1):
            c=np.array(cols[rng.integers(len(cols))])+rng.normal(0,4) if b<nb else first
            if b==0:first=c
            x0=(b*bw-(bw/2 if r%2 else 0))/mw*w;x1=x0+bw/mw*w;y0,y1=r*bh/mh*h,(r+1)*bh/mh*h
            o[round(y0+j/2):round(y1-j/2),max(0,round(x0+j/2)):max(0,round(x1-j/2))]=c
    o+=rng.normal(0,noise,(h,w,1));cell(name,Image.fromarray(np.dstack([o.clip(0,255),np.full((h,w),255)]).astype('uint8'),'RGBA'),True,[mw,mh])
masonry('brick',256,204,1.2,.96,.2,.08,[(138,68,52),(126,58,46),(150,80,60),(118,56,48)],(168,160,148),2,5)
masonry('block',192,192,1.2,1.2,.4,.2,[(150,146,136),(140,136,128),(158,153,142)],(92,89,84),3,5)
# privacy fence boards: 16 boards to 2.4 m, 1.8 m high
w,h=256,192;o=np.empty((h,w,3),'float32');bw=w//16
for b in range(16):
    c=np.array([142,112,82])+rng.normal(0,9)*np.array([1,.95,.85]);o[:,b*bw:(b+1)*bw]=c+rng.normal(0,5,(1,bw,1));o[:,b*bw]=c*.45
o+=np.cumsum(rng.normal(0,1,(h,w,1)),0)*.25;cell('boards',Image.fromarray(np.dstack([o.clip(0,255),np.full((h,w),255)]).astype('uint8'),'RGBA'),True,[2.4,1.8])
for n,c,k,s in(('steel',(146,150,152),4,3),('bronze',(66,60,54),3,2),('black',(30,31,33),2,1),('concrete',(172,168,158),6,0),('wood',(142,112,82),4,9),('oldwood',(124,114,100),4,10),('alum',(168,171,172),3,2),('housing',(34,34,34),2,0),('yellow',(196,160,40),4,0),('lamp',(232,228,206),2,0),('white',(226,226,222),2,0),('rubble',(140,96,78),14,0),('cap',(186,180,168),5,0),('signgreen',GREEN,2,0)):swatch(n,c,k,streak=s)
# --- shelves
S=np.zeros((SIZE,SIZE,4),'uint8');x=y=sh=0;out={}
for n,(im,wrap,m) in sorted(C.items(),key=lambda c:(-c[1][0].height,-c[1][0].width,c[0])):
    w,h=im.size
    if x+w+2*PAD>SIZE:x=0;y+=sh;sh=0
    assert y+h+2*PAD<=SIZE,'sheet is full at '+n
    S[y:y+h+2*PAD,x:x+w+2*PAD]=np.pad(np.asarray(im),((PAD,PAD),(PAD,PAD),(0,0)),mode='wrap' if wrap else 'edge')
    out[n]=dict(px=[x+PAD,y+PAD,w,h]);out[n].update(metres=m) if m else None;sh=max(sh,h+2*PAD);x+=w+2*PAD
S[S.sum(2)==0]=(128,128,128,255)
Image.fromarray(S,'RGBA').save('street_sheet.png',optimize=True)
json.dump(dict(size=SIZE,pad=PAD,names=NAMES,note='px = left, top, width, height in pixels from the top left; metres = what the cell covers',cells=out),open('cells.json','w'),indent=1);print(len(out),'cells, used to row',y+sh)
