"""Puts names on the part pictures of render_kit.py and stacks them: contact_sheet.png and street_scene.png"""
import sys,glob,json,os
from PIL import Image,ImageDraw,ImageFont
T=sys.argv[1];D=os.path.dirname(os.path.abspath(__file__));F=lambda s:ImageFont.truetype('C:/Windows/Fonts/arial.ttf',s);R=[]
for f in sorted(glob.glob(T+'/[a-i]_*.png')):
    j=json.load(open(f[:-3]+'json'));im=Image.open(f).convert('RGB');o=Image.new('RGB',(im.width,im.height+34),(34,36,38));o.paste(im,(0,34));d=ImageDraw.Draw(o);d.text((10,6),j['title'],font=F(20),fill='white')
    for x,y,t in j['marks']:d.multiline_text((x,min(y+44,o.height-36)),t,font=F(13),fill='black',anchor='ma',align='center',stroke_width=2,stroke_fill=(235,235,235))
    R.append(o)
if R:
    s=Image.new('RGB',(1800,sum(r.height for r in R)));y=0
    for r in R:s.paste(r,(0,y));y+=r.height
    s.save(D+'/contact_sheet.png');print(s.size,[r.height for r in R])
S=[Image.open(f).convert('RGB') for f in sorted(glob.glob(T+'/scene_*.png'))]
if S:
    s=Image.new('RGB',(1600,900*len(S)));[s.paste(i,(0,900*k)) for k,i in enumerate(S)];s.save(D+'/street_scene.png')
