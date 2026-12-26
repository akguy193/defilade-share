"""Re-imports street_kit.glb, checks it against kit.json and renders the contact sheet and one street scene.
  blender -b --factory-startup -t 4 -P render_kit.py -- <folder for part pictures> [sheet] [scene]     then: python label_kit.py <same folder>"""
import bpy,json,math,os,sys
from mathutils import Matrix,Vector as V
from bpy_extras.object_utils import world_to_camera_view as wcv
D=os.path.dirname(os.path.abspath(__file__));T,*W=sys.argv[sys.argv.index('--')+1:];os.makedirs(T,exist_ok=True);KIT=json.load(open(D+'/kit.json'))['pieces']
bpy.ops.wm.read_factory_settings(use_empty=True);bpy.ops.import_scene.gltf(filepath=D+'/street_kit.glb')
O={o.name:o for o in bpy.data.objects if o.type=='MESH'};want={v[k]['name']:v[k] for v in KIT.values() for k in('full','simple','broken') if v[k]}
bad=[n for n in want if n not in O]+[n for n in O if n not in want]
for n,w in want.items():
    if n in O:
        me=O[n].data;P=[O[n].matrix_world@v.co for v in me.vertices];lo=[min(p[i] for p in P) for i in range(3)];hi=[max(p[i] for p in P) for i in range(3)]
        if len(me.polygons)!=w['tris'] or max(abs(a-b) for a,b in zip([lo[0],lo[2],-hi[1],hi[0],hi[2],-lo[1]],w['min']+w['max']))>.002 or [m.name for m in me.materials]!=['street'] or not me.uv_layers:bad.append(n+' differs')
gaps=[]
for n,v in KIT.items():   # panels must meet: what reaches x = 2.4 must be met by the same shape at x = 0 of the next one
    if not n.endswith('_panel'):continue
    for k in('full','simple'):
        me=O[v[k]['name']].data;P=[O[v[k]['name']].matrix_world@q.co for q in me.vertices];a=[p for p in P if abs(p.x)<.012];b=[p for p in P if abs(p.x-2.4)<.012]
        if not b or max(p.x for p in P)>2.45 or any(min((p.yz-q.yz).length for q in a)>.012 for p in b):gaps.append(v[k]['name'])
print('PANEL GAPS',gaps)
J=json.load(open(D+'/cells.json'));mir=[];LET=[c for c in J['cells'] if c.startswith(('stop','yield','speed','no_p','bus','name'))]
for n in want:            # lettering: text must run left to right for whoever faces the printed side
    me=O[n].data;M3=O[n].matrix_world
    for p in me.polygons:
        P=[M3@me.vertices[i].co for i in p.vertices];U=[me.uv_layers[0].data[i].uv for i in p.loop_indices];cx=sum(u.x for u in U)/3*J['size'];cy=(1-sum(u.y for u in U)/3)*J['size']
        if any(x<cx<x+w and y<cy<y+h for x,y,w,h in(J['cells'][c]['px'] for c in LET)):
            a=(U[1]-U[0]).cross(U[2]-U[0])
            if a<=0 or (P[1]-P[0]).cross(P[2]-P[0]).dot(M3.to_3x3()@p.normal)<=0:mir.append(n)
print('MIRRORED LETTERING',sorted(set(mir)))
print('REIMPORT',len(O),'meshes of',len(want),'materials',[m.name for m in bpy.data.materials],'pictures',[(i.name,tuple(i.size)) for i in bpy.data.images if i.size[0]],'PROBLEMS',bad)
S=bpy.context.scene;[S.collection.objects.unlink(o) if o.name in S.collection.objects else None for o in O.values()]
def flat(n,c):
    m=bpy.data.materials.new(n);m.use_nodes=True;b=m.node_tree.nodes['Principled BSDF'] if 'Principled BSDF' in m.node_tree.nodes else next(x for x in m.node_tree.nodes if x.type=='BSDF_PRINCIPLED');b.inputs['Base Color'].default_value=(*c,1);b.inputs['Roughness'].default_value=.9;return m
M={k:flat(k,c) for k,c in dict(ground=(.30,.32,.30),man=(.75,.25,.08),asph=(.055,.055,.06),grass=(.10,.17,.05),walk=(.42,.41,.38),yel=(.7,.45,.05),wht=(.75,.75,.72)).items()}
L=[]
def put(n,x,y,yaw=0,z=0,sx=1):
    o=bpy.data.objects.new(n,O[n].data);o.matrix_world=Matrix.Translation((x,y,z))@Matrix.Rotation(math.radians(yaw),4,'Z')@Matrix.Diagonal((sx,1,1,1))
    if O[n].matrix_world!=Matrix():o.matrix_world=o.matrix_world@O[n].matrix_world
    S.collection.objects.link(o);L.append(o);return o
def slab(x0,y0,x1,y1,z,m):
    me=bpy.data.meshes.new('s');me.from_pydata([(x0,y0,z),(x1,y0,z),(x1,y1,z),(x0,y1,z)],[],[(0,1,2,3)]);me.materials.append(M[m]);o=bpy.data.objects.new('s',me);S.collection.objects.link(o);L.append(o)
def man(x,y):   # 1.8 m
    import bmesh;bm=bmesh.new()
    for c,s in(((-.1,0,.42),(.15,.18,.84)),((.1,0,.42),(.15,.18,.84)),((0,0,1.15),(.44,.24,.62)),((0,0,1.66),(.2,.22,.28)),((-.28,0,1.12),(.1,.14,.62)),((.28,0,1.12),(.1,.14,.62))):
        q=bmesh.ops.create_cube(bm,size=1)['verts'];[setattr(v,'co',V([v.co[i]*s[i]+c[i] for i in range(3)])) for v in q]
    me=bpy.data.meshes.new('man');bm.to_mesh(me);bm.free();me.materials.append(M['man']);o=bpy.data.objects.new('man',me);o.location=(x,y,0);S.collection.objects.link(o);L.append(o)
S.render.engine='BLENDER_EEVEE';S.eevee.taa_render_samples=24;S.view_settings.view_transform='Standard'
w=bpy.data.worlds.new('w');S.world=w;w.use_nodes=True;bg=next(n for n in w.node_tree.nodes if n.type=='BACKGROUND');bg.inputs[0].default_value=(.62,.72,.85,1);bg.inputs[1].default_value=.75
s=bpy.data.lights.new('sun','SUN');s.energy=2.6;s.angle=.02;so=bpy.data.objects.new('sun',s);so.rotation_euler=(math.radians(48),0,math.radians(-32));S.collection.objects.link(so)
c=bpy.data.cameras.new('c');co=bpy.data.objects.new('c',c);S.collection.objects.link(co);S.camera=co;c.clip_end=600
def shoot(f,w,h):
    S.render.resolution_x,S.render.resolution_y=w,h;S.render.filepath=os.path.join(T,f);bpy.context.view_layer.update();bpy.ops.render.render(write_still=True)
def clear():
    for o in L:bpy.data.objects.remove(o)
    L.clear()
def row(f,items,width,high,title):
    """items: (x, [(piece, dx, yaw, z)], label); a man stands at the left"""
    slab(-60,-30,60,60,-.001,'ground');man(.6,0);marks=[[.6,'1.8 m']]
    for x,ps,lab in items:
        for n,dx,*r in ps:put(n,x+dx,0,*r)
        marks.append([x+(2.6 if lab.startswith('two') else 0),lab])
    c.type='ORTHO';c.ortho_scale=width;W,H=1800,round(1800*(high+width*.06)/width);el=math.radians(14);az=math.radians(16);ce=V((width/2,0,high*.44));d=V((-math.sin(az)*math.cos(el),-math.cos(az)*math.cos(el),math.sin(el)));co.location=ce+d*80;co.rotation_euler=(-d).to_track_quat('-Z','Y').to_euler();shoot(f+'.png',W,H)
    json.dump(dict(title=title,marks=[[*(lambda p:(p.x*W,(1-p.y)*H))(wcv(S,co,V((x,-.2,0)))),t] for x,t in marks]),open(os.path.join(T,f+'.json'),'w'));clear()
tri=lambda n:'%s\n%d tris'%(n,want[n]['tris'])
if 'sheet' in W:
    x=3;I=[]
    for n in('light_cobra','light_lot1','light_lot2','light_post'):
        for s,d in(('',2.2),('_lod1',2.6),('_broken',10.5 if n!='light_post' else 5)):I.append((x,[(n+s,0)],tri(n+s)));x+=d
    row('a_lights',I[:6],35,11,'Street lights: full, simple, broken');row('b_lights',[(a-I[6][0]+3,p,l) for a,p,l in I[6:]],32,9,'Street lights: full, simple, broken')
    I=[];x=2
    for L_ in(6,9,12):
        n='signal_mast_%d'%L_;x+=L_+1;I.append((x,[(n,0)]+[('signal_head',-L_+.4+3.35*i,0,6.2) for i in range(3 if L_>6 else 2)],tri(n)))
    x+=8;I.append((x,[('signal_mast_6_lod1',0),('signal_head_lod1',-5.6,0,6.2),('signal_head_lod1',-2.3,0,6.1)],tri('signal_mast_6_lod1')));row('c_masts',I,44,8.5,'Signal arms with separate heads hung on them')
    I=[(8,[('signal_mast_6_broken',0)],tri('signal_mast_6_broken')),(10,[('signal_side',0),('signal_head',0,0,3)],tri('signal_side')),(11.4,[('signal_side_lod1',0),('signal_head_lod1',0,0,3)],tri('signal_side_lod1')),(12.9,[('signal_side_broken',0)],tri('signal_side_broken')),(14.4,[('signal_ped',0)],tri('signal_ped')),(15.8,[('signal_ped_lod1',0)],tri('signal_ped_lod1')),(17.3,[('signal_ped_broken',0)],tri('signal_ped_broken')),(18.8,[('signal_head_broken',0)],tri('signal_head_broken'))]
    row('d_signals',I,20,4.4,'Signal posts, and a broken arm');row('e_heads',[(1.6+1.1*i,[('signal_head'+s,0,0,.75)],tri('signal_head'+s)) for i,s in enumerate(('','_lod1','_red','_amber','_green'))],7,2.3,'Signal heads: dark is the default')
    sg=['stop','yield','speed_25','speed_35','no_parking','bus'];row('f_signs',[(1.8+1.35*i,[('sign_'+n,0)],tri('sign_'+n)) for i,n in enumerate(sg)]+[(10.4,[('sign_name',0)],tri('sign_name')),(12,[('sign_stop',0),('sign_blade_c',0),('sign_blade_d',0,90,.21)],'sign_stop with\nblades c and d')],13.4,3.9,'Signs')
    row('g_signs',[(1.8+1.2*i,[('sign_%s_lod1'%n,0)],tri('sign_%s_lod1'%n)) for i,n in enumerate(sg)]+[(9+1.5*i,[('sign_%s_broken'%n,0)],tri('sign_%s_broken'%n)) for i,n in enumerate(sg)],18,3.4,'Signs: simple, then broken')
    row('h_blades',[(1.7+1.15*i,[('sign_blade_'+k,0,0,-2.4)],tri('sign_blade_'+k)) for i,k in enumerate('abcd')]+[(6.5,[('sign_blade_a_broken',0)],tri('sign_blade_a_broken'))],7.4,1.9,'Street name blades (lowered here; they hang at 2.9 m). Placeholder names')
    FN=['fence_wood_180','fence_link_120','fence_link_180','fence_link_300','fence_rail_120','fence_split_100','wall_brick','wall_block']
    for q in range(4):
        I=[]
        for i,n in enumerate(FN[q*2:q*2+2]):
            x=1.8+i*15.4
            for s,k in(('',0),('_lod1',5.6)):I.append((x+k*1.09,[(n+'_panel'+s,0),(n+'_panel'+s,2.4),(n+'_end'+s,4.8)],'two %s + end\n%d tris a panel'%(n+'_panel'+s,want[n+'_panel'+s]['tris'])))
            I.append((x+12.1,[(n+'_panel_broken',0)],tri(n+'_panel_broken')))
        row('i_fence%d'%q,I,31.5,3.9,'Fences and walls: full, simple, broken')
if 'scene' in W:
    R=6.7;X=60;slab(-X,-X,X,X,-.02,'grass');slab(-X,-R,X,R,0,'asph');slab(-4,-X,4,-R,0,'asph')
    for a in(-1,1):slab(-X,a*(R+1.2)-.75,X,a*(R+1.2)+.75,.015,'walk') if a>0 else [slab(p,-R-1.95,q,-R-.45,.015,'walk') for p,q in((-X,-6),(6,X))]
    for y in(-.12,.12):slab(-X,y-.05,-6.5,y+.05,.01,'yel');slab(6.5,y-.05,X,y+.05,.01,'yel')
    for y in(-3.35,3.35):[slab(i*12,y-.06,i*12+3,y+.06,.01,'wht') for i in range(-5,5) if abs(i*12+1.5)>7]
    slab(-3.6,-R-1.2,-.2,-R-.8,.01,'wht')
    # cars drive on the right: east along y<0, west along y>0, north up the side road
    put('signal_mast_9',7.6,-R-.8-1.6,-90);[put('signal_head',7.6,-R-2.4+d,-90,6.0+.3*(d/9)**.8) for d in(4.1,7.4)]
    put('signal_mast_9',-7.6,R+2.4,90);[put('signal_head',-7.6,R+2.4-d,90,6.0+.3*(d/9)**.8) for d in(4.1,7.4)]
    put('signal_side',5.2,R+2.5,0);put('signal_head',5.2,R+2.5,0,3);put('signal_ped',-6.2,-R-2.4,-90);put('signal_ped',6.9,R+2.3,180)
    for i in range(-2,3):
        put('light_cobra',i*24-14,R+2.4,0);put('light_cobra',i*24-2 if i else 13,-R-2.4,180)
    put('sign_stop',4.8,-22,0);put('sign_blade_a',4.8,-22,90);put('sign_blade_b',4.8,-22,0,.21);put('sign_speed_35',18,-R-2.4,-90);put('sign_bus',-13,-R-2.4,-90);put('sign_no_parking',-10.2,-R-2.4,-90)
    for i in range(9):put('fence_wood_180_panel',8+i*2.4,-15,0)
    put('fence_wood_180_end',8+9*2.4,-15)
    for i in range(8):put('fence_rail_120_panel',-26+i*2.4,R+4.2,0)
    put('fence_rail_120_end',-26+8*2.4,R+4.2)
    for i in range(8):put('fence_link_300_panel' if i!=3 else 'fence_link_300_panel_broken',12+i*2.4,R+4.2,0)
    put('fence_link_300_end',12+8*2.4,R+4.2)
    for i in range(6):put('wall_brick_panel',-24+i*2.4,-12,0)
    put('wall_brick_end',-24+6*2.4,-12);put('light_lot2',-17,-20,0);put('light_post',-8,-15,0)
    for i in range(5):put('fence_split_100_panel',-24+i*2.4,-15,0)
    man(-11.5,-R-1.2);man(9.5,-R-1.3);man(5.8,-19)
    c.type='PERSP';c.lens=30
    for f,p,q in(('scene_a',(-19,-34,11),(1,-2,2.5)),('scene_b',(-26,-3.4,2.6),(8,-1.5,3.6)),('scene_c',(3,-40,2.2),(4.4,-10,3.0))):
        co.location=p;co.rotation_euler=(V(q)-V(p)).to_track_quat('-Z','Y').to_euler();shoot(f+'.png',1600,900)
