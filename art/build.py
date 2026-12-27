"""Blender 5.2, run with blender -b -t 4 --factory-startup -P art/build.py
Mesh coordinates are art-space landmarks. This creates display meshes only.
"""
import bpy, bmesh, math
from math import sin, cos, pi, tau
from mathutils import Vector, Matrix
from pathlib import Path
OUT=Path(__file__).resolve().parent
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.context.preferences.filepaths.save_version=0
palette={}
def color(s):
    def linear(v):
        v=int(v,16)/255
        return v/12.92 if v<0.04045 else ((v+0.055)/1.055)**2.4
    return [linear(s[k:k+2]) for k in (0,2,4)]+[1.]
def mat(name,hex,rough=.7,metal=0):
    m=bpy.data.materials.new(name)
    m.use_nodes=True
    m.diffuse_color=color(hex)
    m.metallic=metal
    m.roughness=rough
    b=m.node_tree.nodes.get("Principled BSDF")
    b.inputs["Base Color"].default_value=m.diffuse_color
    b.inputs["Roughness"].default_value=rough
    b.inputs["Metallic"].default_value=metal
    palette[name]=m
def start(label):
    global group
    group=bpy.data.collections.new(label)
    bpy.context.scene.collection.children.link(group)
def save():
    bpy.ops.object.select_all(action='DESELECT')
    for ob in group.objects: ob.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(OUT/(group.name+'.glb')), export_format='GLB',
        use_selection=True,export_yup=True,export_apply=True,export_animations=False,export_cameras=False)
def obj(name,verts,faces,mats,origin=(0,0,0),smooth=True):
    mesh=bpy.data.meshes.new(name)
    o=Vector(origin)
    mesh.from_pydata([Vector(v)-o for v in verts],[],faces)
    if isinstance(mats,str):mats=[mats]*len(faces)
    keys=list(dict.fromkeys(mats))
    for k in keys:mesh.materials.append(palette[k])
    for p,k in zip(mesh.polygons,mats):
        p.material_index=keys.index(k)
        p.use_smooth=smooth
    bm=bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(bm,faces=bm.faces[:])
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()
    ob=bpy.data.objects.new(name,mesh)
    ob.location=o
    group.objects.link(ob)
    return ob
def smoothcurve(seq,n):
    for i in range(len(seq)-1):
        a,b,c,d=seq[max(i-1,0)],seq[i],seq[i+1],seq[min(i+2,len(seq)-1)]
        for j in range(n):
            t=j/n
            yield i,[v+t*0.5*((w-u)+t*((2*u-5*v+4*w-x)+t*(-u+3*v-3*w+x))) for u,v,w,x in zip(a,b,c,d)]
    yield len(seq)-1,seq[-1]
def loft(name,profile,equation,material,origin=(0,0,0),n=24,steps=2):
    vs=[];fs=[];ms=[]
    for i,r in smoothcurve(profile,steps):
        a=len(vs)
        vs.extend(equation(r,tau*j/n) for j in range(n))
        m=material(i) if callable(material) else material
        if a:
            for j in range(n):
                p=a+j;q=a+(j+1)%n
                fs.append([p-n,q-n,q,p]);ms.append(last)
        else:
            fs.append(list(range(n)));ms.append(m)
        last=m
    fs.append(list(range(a,a+n)));ms.append(last)
    return obj(name,vs,fs,ms,origin)
def ball(name,loc,size,material,n=16):
    return loft(name, [[pi*(i/10-.5)*.985] for i in range(11)],
        lambda r,t: Vector(loc)+Vector((cos(t)*cos(r[0])*size[0],sin(t)*cos(r[0])*size[1],sin(r[0])*size[2])),
        material,loc,n,1)
def sweep(name,path,material,n=10):
    vs=[];fs=[];ms=[]
    samples=list(smoothcurve(path,2))
    for i,(k,f) in enumerate(samples):
        prev=Vector(samples[max(0,i-1)][1][:3]);nxt=Vector(samples[min(i+1,len(samples)-1)][1][:3])
        axis=(nxt-prev).normalized()
        a=axis.cross(Vector((1,0,0)) if abs(axis.x)<.8 else Vector((0,1,0))).normalized()
        b=axis.cross(a)
        for j in range(n):
            t=tau*j/n
            vs.append(Vector(f[:3])+f[3]*(a*cos(t)+b*sin(t)))
            if i:
                p=i*n+j;q=i*n+(j+1)%n
                fs.append((p-n,q-n,q,p))
                ms.append(material if type(material)==str else material(samples[i-1][0]))
    fs.extend([list(range(n)),list(range(len(vs)-n,len(vs)))])
    ms.extend([ms[0],ms[-1]])
    return obj(name,vs,fs,ms)
def combine(objects,main):
    bpy.ops.object.select_all(action='DESELECT')
    for o in objects:o.select_set(True)
    bpy.context.view_layer.objects.active=main
    bpy.ops.object.join()
    return main
for k,h in [('Breast','a5a8b5'),('Coverts','c1c5d0'),('Bars','343d4e'),('Primaries','525c70'),('Tail','373e50'),('Slate','536378'),('Feet','c56175'),('Cere','e3dfe5'),('Horn','343c4b')]:
    mat(k,h,.76)
mat('Green','3b7772',.44,.22)
mat('Violet','775285',.52,.18)
mat('Iris','db8048',.33)
mat('Pupil','131623',.14)
mat('Glint','f8fdff',.13)
start('Pigeon')
S=.00586
def pt(x,u,v):return Vector((x*S,(335-u)*S,(245-v)*S-.42))
def oval(name,x,u,v,a,b,c,m):
    return ball(name,pt(x,u,v),(a*S,b*S,c*S),m)
# Four landmarks per horizontal section: front u/v, back u/v and half width.
sections=[
(281,46.6,286,46.6,2.5),(274,48,293,48,8.5),(266,53,301,53,14),
(262,61,306,61,17.7),(261.5,70,310,70,18.4),(266,78,313,77,18.9),
(271,88,317,82,20.8),(271,98,322,88,23.9),(269,112,328,96,29.7),
(268,125,335,103,35),(268,139,346,110,39.4),(270,153,355,117,43.4),
(276,168,378,132,46.3),(287,182,399,148,46.6),(303,194,416,169,42.9),
(319,202,423,185,35.4),(333,206,409,196,27.1),(343,208,393,203,20.2),
(353,208.5,375,207,11),(361,208.6,365,208.5,2)]
def trunk(r,t):
    f,y,b,h,w=r
    a=(1-cos(t))*.5
    return pt(sin(t)*w,f+(b-f)*a,y+(h-y)*a)
torso=loft('Head',sections,trunk,lambda i:'Slate' if i<6 else 'Green' if i<9 else 'Violet' if i<11 else 'Breast',n=36,steps=3)
parts=[torso]
beak=[(268,72,7.7,5.4),(262,72.2,7.9,5.2),(256,73.6,5.1,4.2),(252,76.6,2.85,3.1),(249.6,81,0.26,0.35)]
parts.append(loft('Bill',beak,lambda r,t:pt(r[2]*sin(t),r[0],r[1]+r[3]*cos(t)),'Horn',n=16))
for side in [-1,1]:
    parts.extend([oval('Wax',side*3,261.4,68.8,4.9,5.1,3.8,'Cere'),
        oval('Eye',side*15.8,274.6,63.8,2.24,5,5.1,'Iris'),
        oval('Pupil',side*16.91,274,63.6,1.63,3.35,3.42,'Pupil'),
        oval('Spark',side*18.16,272.85,62.4,.44,.94,.94,'Glint')])
combine(parts,torso)
# Folded wing: ventral/dorsal seam, outward distance, thickness, curvature of the bars.
wings=[
(298,132,303,125,31.4,1,0,0),(298,148,319,114,31,9,1,0),
(303,162,338,112.3,33.5,17.8,2,2),(310,171,356,124,36,21.5,5,6),
(316,176,379,143,36.7,20.1,8,11),(328,185,388,150,35.2,18.8,7,11),
(344,192,399,157,32.4,16.8,5,9),(366,195,409,164,28,14,3,8),
(389,199,417,169,24,11,2,7),(412,204,435,181,20,8,1,6),
(437,209,454,194,17,6,0,4),(459,212,468,203,10.4,5.2,0,2),
(470,212,472,208,8,1,0,0)]
def folded(r,t):
    f,y,b,h,x,w,du,dv=r
    a=(1-cos(t))*.5
    return pt(s*(x+w*sin(t)), f+(b-f)*a+du*sin(t)**2, y+(h-y)*a+dv*sin(t)**2)
tail=[(383,187,20,7),(410,196,24,9),(440,208,23,8.2),(470,218,21.4,8.4),(479,221,16.5,6.2),(482,223,8,2.4),(482.2,223,1.7,.4)]
loft('Tail',tail,lambda r,t:pt(sin(t)*r[2],r[0]-sin(t)**4*3,r[1]+cos(t)*r[3]),'Tail',pt(0,386,186),n=22)
for s,side in [(-1,'Left'),(1,'Right')]:
    loft(side+'Wing',wings,folded,lambda i:'Bars' if i in (4,6) else 'Coverts' if i<8 else 'Primaries',pt(32*s,314,133),n=22,steps=3)
    x=s*21.6
    shift=s*5.2
    hip=loft(side+'Leg',[(178,334,6,7),(188,334,13,16),(198,335,11.6,16),(210,338,8.3,10),(217,340,5.9,6),(219,340,3,3)],
        lambda r,t:pt(x+sin(t)*r[2],r[1]+shift+cos(t)*r[3],r[0]),'Breast',pt(x,332+shift,191),n=14)
    def path(items):return [(*pt(x+s*dx,u+shift,v),radius*S) for dx,u,v,radius in items]
    leg=[hip,sweep('Ankle',path([(0,340,214,3.3),(0,338,222,2.7),(.6,334,231.7,3.3)]),'Feet'),
        oval('Foot',x,334+shift,233,5,5.8,3.4,'Feet')]
    for dx,du in [(1,-30),(19,-20),(-14,-18),(9,16)]:
        leg.append(sweep('Toe',path([(0,334,233,3.1),(.34*dx,334+.34*du,234.5,2.8),(.8*dx,334+.8*du,235.2,2.2),
            (.91*dx,334+.91*du,236,1.83),(dx,334+du,239,1.25),(dx*1.03,334+1.03*du,240.6,.24)]),lambda i:'Feet' if i<3 else 'Horn',8))
    combine(leg,hip)
for o in group.objects:
    for vertex in o.data.vertices: vertex.co.z-=.017
# Additive poses for the animated upper body. The rig keeps the hips stationary.
torso.shape_key_add(name='Basis')
peck=torso.shape_key_add(name='Forage')
bob=torso.shape_key_add(name='Nod')
tuck=torso.shape_key_add(name='Tuck')
left=torso.shape_key_add(name='CheckLeft')
right=torso.shape_key_add(name='CheckRight')
low=torso.shape_key_add(name='Low')
sight=torso.shape_key_add(name='LookAhead')
pivot=Vector((0,.14,.14))
for i,v in enumerate(torso.data.vertices):
    t=min(1,max(0,(v.co.z-.072)/.4))
    weight=t*t*(3-2*t)
    peck.data[i].co=pivot+Matrix.Rotation(-.607*weight,3,'X')@(v.co-pivot)
    bob.data[i].co=v.co+Vector((0,.085,-.017))*weight
    neck=Vector((0,.248,.42))
    glance=min(1,max(0,(v.co.z-.255)/.235))
    glance=glance*glance*(3-2*glance)
    for key,sign in ((left,1),(right,-1)):
        turn=Matrix.Rotation(sign*.79*glance,3,'Z')
        key.data[i].co=neck+turn@(v.co-neck)+Vector((-sign*.046,0,-.012))*glance
    # Counter the body pitch during flight without rotating the whole neck.
    skull=Vector((0,.33,.50))
    sight.data[i].co=skull+Matrix.Rotation(.58*glance,3,'X')@(v.co-skull)
    low.data[i].co=v.co+Vector((0,.081,-.135))*weight
    pivot_tuck=Vector((0,.19,.24))
    tuck.data[i].co=pivot_tuck+Matrix.Rotation(-1.19*weight,3,'X')@(v.co-pivot_tuck)
    tuck.data[i].co+=Vector((0,-.22,-.044))*weight
# Keep the leg roots attached. Only the ankle and toes follow the stride.
for side in ('Left','Right'):
    leg=group.objects[side+'Leg']
    leg.shape_key_add(name='Basis')
    for name,offset in [('Stride',(0,.24,0)),('Cross',(.24,0,0)),('Lift',(0,0,.18))]:
        shape=leg.shape_key_add(name=name)
        for i,v in enumerate(leg.data.vertices):
            f=min(1,max(0,(-v.co.z-.01)/.243))
            shape.data[i].co=v.co+Vector(offset)*(f*f*(3-2*f))
# Wrap the long feather tips around the back during a shoulder roll.
for name in ('Tail','LeftWing','RightWing'):
    part=group.objects[name]
    part.shape_key_add(name='Basis')
    fold=part.shape_key_add(name='Fold')
    for i,v in enumerate(part.data.vertices):
        p=v.co+part.location
        d=max(0,-p.y-.11)
        a=min(2.58,d*3.4)
        p.y=max(p.y,-.11)-.298*sin(a)
        p.z+=.285*(1-cos(a))
        fold.data[i].co=p-part.location
# Alternate right wing for the aiming pose. The longest primaries curl over the grip.
grasp=[
(.207,.245,-.108,.012,.015),(.244,.217,-.096,.049,.057),
(.298,.171,-.093,.064,.106),(.321,.115,-.104,.077,.132),
(.335,.070,-.138,.078,.139),(.355,.024,-.182,.076,.130),
(.383,-.010,-.228,.065,.111),(.419,-.033,-.261,.057,.093),
(.461,-.038,-.309,.044,.079),(.477,-.034,-.36,.039,.069),
(.471,-.029,-.405,.036,.056),(.446,-.033,-.449,.033,.045),
(.404,-.040,-.476,.025,.03),(.365,-.044,-.472,.005,.008)]
def curve_wing(r,t):
    x,y,z,w,radius=r
    # Local normal swings from a shoulder cross section to a vertical fan of primaries.
    angle=min(1,max(0,(-z-.09)*4.7))*pi/2
    return (x+w*sin(t), -(z+radius*cos(t)*cos(angle)),y-radius*cos(t)*sin(angle))
# Match the hand-off to WingGrip with the folded wing's topology.
# Map the outermost feathers onto the longer end of the grip profile.
part=group.objects['RightWing']
reach=part.shape_key_add(name='Reach')
shoulder=Vector((.213,.185,-.104))
sweep=Matrix.Rotation(-1.16,3,'Y')@Matrix.Rotation(-.29,3,'Z')
rings=list(smoothcurve(grasp,3))
for i,v in enumerate(part.data.vertices):
    k,j=divmod(i,22)
    f=k+max(0,k-21)/5
    a=int(f)
    r=[x+(y-x)*(f-a) for x,y in zip(rings[a][1],rings[min(39,a+1)][1])]
    x,y,z=curve_wing(r,tau*j/22)
    p=shoulder+sweep@(Vector((x,z,-y))-shoulder)
    reach.data[i].co=Vector((p.x,-p.z,p.y-.055))-part.location
# Flight surfaces share topology with the folded wings. The runtime pivots
# the long axis out of the back and drives the outer wrist independently.
for side,sgn in (('Left',-1),('Right',1)):
    part=group.objects[side+'Wing']
    opened=part.shape_key_add(name='Open')
    bend=part.shape_key_add(name='Wrist')
    for i,v in enumerate(part.data.vertices):
        ring,j=divmod(i,22)
        u=ring/36
        t=tau*j/22
        width=(.175+.18*sin(pi*u))*(1-u**4.7)+.008
        center=-.108+.102*sin(pi*u)-.14*u**3
        edge=sin(t)
        span=1.24*u-.051*cos(t)**2*u**3
        camber=.067*sin(pi*u)+.033*cos(t)**2
        thick=.082*(1-u)**1.9+.008
        opened.data[i].co=Vector((sgn*(center+width*edge),-span,camber-thick*cos(t)))
        tip=max(0,(u-.42)/.58)**1.65
        bend.data[i].co=v.co+Vector((-.09*sgn*tip,.095*tip,.36*tip))
part=group.objects['Tail']
fan=part.shape_key_add(name='Fan')
for i,v in enumerate(part.data.vertices):
    u=min(1,max(0,-v.co.y/.53))
    fan.data[i].co=v.co+Vector((v.co.x*1.85*u,0,.075*u*u))
save()
start('Fold')
loft('WingGrip',grasp,curve_wing,lambda i:'Bars' if i in (4,6) else 'Coverts' if i<8 else 'Primaries',n=18,steps=3)
save()

# Two non-functional, solid exterior props. Local origin is the aim socket.
for name,hex,r,m in [('Graphite','30363b',.34,.79),('Edge','525b65',.31,.76),('Rail','20262d',.48,.58),
    ('Grip','24292b',.72,.08),('GripUSP','313737',.62,.1),('Recess','10151a',.69,.27),
    ('Alloy','77808c',.27,.85),('Insert','868e79',.32,.4),('Dot','eaf9cf',.4,.18),('Safety','d44a35',.34,.27)]:
    mat(name,hex,r,m)
def solid(name,profile,w,m,b=.003,x=0):
    verts=[(x+i*w/2,-u,h) for i in [-1,1] for u,h in profile]
    L=len(profile)
    faces=[list(range(L)),list(range(L,2*L))]
    for i in range(L):
        j=(i+1)%L
        faces.append((i,j,j+L,i+L))
    ob=obj(name,verts,faces,m,smooth=False)
    if b:
        mod=ob.modifiers.new('Edge highlights','BEVEL')
        mod.width=b
        mod.segments=3
        mod.harden_normals=True
        bpy.context.view_layer.objects.active=ob
        bpy.ops.object.modifier_apply(modifier=mod.name)
    return ob
def block(name,u0,u1,z0,z1,w,m,b=.002,x=0):
    return solid(name,[(u0,z0),(u1,z0),(u1,z1),(u0,z1)],w,m,b,x)
def drum(name,u0,u1,r,m,z=0,d=.002):
    return loft(name,[(u0,r-d),(u0+d,r),(u1-d,r),(u1,r-d)],lambda a,t:(a[1]*cos(t),-a[0],z+a[1]*sin(t)),m,n=32,steps=1)
def gun(usp):
    key='USP' if usp else 'Glock18'
    start(key)
    back=.098 if usp else .095
    grip='GripUSP' if usp else 'Grip'
    h=.047 if usp else .039
    front=-.499 if usp else -.51
    # The silhouette of the grip, rail, dust cover and rounded trigger guard.
    frame=solid('Frame',[(front+.012,-.038),(.083,-.038),(.113,-.059),(.112,-.074),(.064,-.087),
        (.054,-.12),(.075,-.177),(.118,-.31),(.119,-.349),(-.044,-.349),(-.071,-.269),
        (-.087,-.204),(-.103,-.172),(-.114,-.127),(-.155,-.102),(-.334,-.102),
        (front+.028,-.094),(front+.012,-.074)],.094,grip,.009)
    solid('Heel',[(-.056,-.34),(.124,-.34),(.133,-.369 if usp else -.398),(-.043,-.374 if usp else -.397),(-.062,-.36)],.103,'Rail',.006)
    if not usp:block('Floor plate',-.047,.14,-.405,-.39,.109,'Grip',.003)
    solid('Guard',[(-.3,-.089),(-.272,-.094),(-.274,-.156),(-.257,-.178),(-.122,-.172),(-.099,-.151),
        (-.085,-.19),(-.107,-.197),(-.268,-.199),(-.297,-.183)],.043,grip,.005)
    solid('Trigger',[(-.174,-.087),(-.202,-.1),(-.207,-.132),(-.229,-.164),(-.212,-.166),(-.188,-.149),(-.166,-.111)],.028,'Rail',.003)
    block('Rail valley',front+.024,.044,-.052,-.039,.096,'Recess')
    for i in range(3 if usp else 1):
        u=front+.049+.043*i
        block('Rail slot',u,u+.014,-.098,-.076,.095,'Rail',.001)
    if usp:
        drum('Collar',-.56,-.484,.028,'Rail')
        drum('Can',-.949,-.555,.055,'Graphite',0,.005)
        for u in [-.952,-.929,-.622,-.601,-.565]:drum('Seam',u,u+.008,.056,'Rail')
        drum('End cap',-.96,-.946,.042,'Rail')
        drum('Bore',-.961,-.958,.018,'Recess',0,.0003)
        for i in range(24):
            t=tau*i/24
            solid('Grip flute',[(-.692,.053),(-.636,.053),(-.632,.055),(-.696,.055)],.006,'Edge',0).rotation_euler.y=t
        solid('Hammer',[(.065,0),(.107,.034),(.128,.027),(.114,-.017),(.081,-.026)],.037,'Rail',.004)
    else:
        drum('End cap',front-.009,front+.004,.027,'Graphite')
        drum('Bore',front-.01,front-.005,.019,'Recess',0,.0003)
        drum('Underlug',front-.001,front+.006,.013,'Recess',-.029)
    for s in [-1,1]:
        solid('Palm panel',[(-.053,-.163),(.038,-.147),(.099,-.318),(-.016,-.322)],.008,'Rail',.002,s*.047)
        for j in range(12):
            u=-.046+j*.0031;z=-.174-j*.012
            block('Stipple',u,u+.089,z-.004,z,.002,'Grip',0,s*.0514)
        for u,z in [(-.119,-.075),(-.071,-.09),(.018,-.092)]:
            ball('Pin',(s*.047,-u,z),(.002,.006,.006),'Recess',10)
        block('Slide catch',-.151,-.06,-.086,-.069,.009,'Graphite',.002,s*.049)
        block('Release',-.104,-.074,-.157,-.129,.012,'Rail',.002,s*.047)
        if usp:
            solid('Safety lever',[(.055,-.054),(.038,-.078),(-.037,-.078),(-.045,-.065),(.014,-.048)],.017,'Rail',.003,s*.053)
            ball('Mark',(s*.062,-.038,-.065),(.0018,.006,.006),'Safety',10)
    combine(list(group.objects),frame)
    slide=solid('Slide',[(front,-.036),(back,-.036),(back,h-.006),(back-.011,h),(front+.016,h),(front,h-.015)],
        .092,'Graphite' if usp else 'Edge',.006)
    block('Lower seam',front+.006,back,-.041,-.036,.091,'Recess',.001)
    block('Chamber',-.22,-.113,h-.008,h+.001,.081,'Recess')
    block('Hood',-.214,-.115,h-.007,h+.0017,.066,'Alloy',.001)
    block('Front post',front+.03,front+.06,h,h+.019,.016,'Rail')
    block('Rear sight',.004,.066,h-.002,h+.01,.09,'Rail')
    for s in [-1,1]:
        block('Notch',.012,.068,h,h+.025,.027,'Rail',.002,s*.031)
        ball('Rear dot',(s*.031,-.068,h+.016),(.005,.0015,.005),'Dot',8)
        if usp:block('Bead',front+.024,.084,.025,.029,.003,'Edge',.001,s*.046)
        for i in range(9 if usp else 7):
            u=.079-i*.011
            lean=-.014 if usp else 0
            solid('Rear serration',[(u,-.031),(u+.005,-.031),(u+.005+lean,h-.012),(u+lean,h-.012)],.003,'Rail',.0006,s*.046)
        if not usp and s<0:
            ball('Selector',(s*.05,-.025,.013),(.007,.025,.024),'Rail',14)
            solid('Selector tab',[(.02,.021),(.034,.008),(-.004,-.026),(-.013,-.012)],.008,'Graphite',.002,s*.057)
    combine([o for o in group.objects if o!=frame],slide)
    save()
gun(False)
gun(True)
# Arrange the assets for editing after their individual exports.
for col in bpy.data.collections:
    offset={'Pigeon':(0,0,0),'Glock18':(-1,0,0),'USP':(1,0,0),'Fold':(0,0,0)}[col.name]
    for o in col.objects:o.location+=Vector(offset)
    if col.name=='Fold':col.hide_viewport=True
bpy.ops.wm.save_as_mainfile(filepath=str(OUT/'FieldKit.blend'),compress=True)
