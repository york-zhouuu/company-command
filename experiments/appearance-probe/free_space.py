"""Geometry and construction for the unmarked lot. Metres, world Y up, +Z faces the street."""
from pathlib import Path
from math import sin,cos,radians
import json
import numpy as np
ROOT=Path(__file__).resolve().parent
OUT=ROOT/'views/free'
CFG=ROOT/'wall/free/site.json'
SITE=json.loads(CFG.read_text())
X,Y,Z=np.eye(3)
lo,hi,back,front=SITE['bounds']
# Local coordinates on actual surfaces. Ground U runs east, V toward the street.
FACES={
    "地":([lo,0,back],X,Z,hi-lo,front-back),
    "前":([-3.2,0,.18],X,Y,10.8,6.4),
    "右":([7.6,0,.18],-Z,Y,7.36,6.4),
    "左":([-3.2,0,-7.18],Z,Y,7.36,6.4),
    "后":([7.6,0,-7.18],-X,Y,10.8,6.4)}
FIXED=[
    ("门口", [3.55,1.34,2.54],[1.54,2.68,4.87]),
    ("后院左界",[-3.15,.71,-9.15],[.49,1.46,3.99]),
    ("后院右界",[7.55,.71,-9.15],[.49,1.46,3.99]),
    ("左树",[-6.,1.45,-6.],[.75,3.1,.75]),
    ("右树",[9.3,1.45,-9.],[.75,3.1,.75])]
EPS=.012
def box(pos,dim,axes=None):
    return (np.array(pos,dtype=float),np.array(dim,dtype=float)*.5,np.eye(3) if axes is None else np.array(axes))
def previous(p):return box(p['pos'],p['dim'],p['axes'])
def obstacles(face,built,skip=-1):
    if face=='地':
        yield '房体',box([2.2,3.,-3.5],[11.56,6.5,8.12])
    for title,p,d in FIXED:yield title,box(p,d)
    for i,item in enumerate(built):
        if i!=skip:yield str(i+1),previous(item)
def projection(a,b,margin=EPS):
    pa,ha,ra=a
    pb,hb,rb=b
    # Separating axes of two arbitrary oriented boxes.
    axes=np.concatenate([ra,rb,np.cross(ra[:,None,:],rb[None,:,:]).reshape(-1,3)])
    length=np.linalg.norm(axes,axis=1)
    axes=axes[length>1e-7]/length[length>1e-7,None]
    radii=np.abs(axes@ra.T)@ha+np.abs(axes@rb.T)@hb+margin
    return axes,axes@(pa-pb),radii
def overlaps(a,b):
    axes,d,r=projection(a,b)
    return bool(np.all(np.abs(d)<r-1e-8))
def plane_limits(face,shape):
    origin,u,v,w,h=FACES[face]
    p,half,R=shape
    pad=np.abs(np.array([u,v])@R.T)@half
    gap=.06 if face!='地' else .015
    return np.array(origin),u,v,np.array([w,h]),pad+gap
def valid(face,shape,built,skip=-1):
    origin,u,v,limit,pad=plane_limits(face,shape)
    uv=np.array([u,v])@(shape[0]-origin)
    if np.any(uv<pad-1e-7) or np.any(uv>limit-pad+1e-7):return '超出场地'
    for title,b in obstacles(face,built,skip):
        if overlaps(shape,b):return '重叠'+title
    return ''
def shape_at(kind,face,span,angle):
    origin,u,v,w,h=FACES[face]
    a=radians(angle)
    axis=u*cos(a)+v*sin(a)
    along=v*cos(a)-u*sin(a)
    if face=='地':
        depth={'箱':1.03,'袋':.72,'板':.78,'网':1.12}[kind]
        height={'箱':1.46,'袋':1.14,'板':1.32,'网':1.92}[kind]*np.clip(2.16/span,.74,1.25)
        return box(np.array(origin)+Y*(height*.5+.08),[span,height,depth],[axis,Y,along])
    n=np.cross(u,v)
    depth={'袋':.67,'板':.29,'网':.54}[kind]
    height={'袋':1.06,'板':1.68,'网':2.2}[kind]*np.clip(2.0/span,.72,1.24)
    return box(np.array(origin)+n*(.176+depth*.5),[span,height,depth],[axis,along,n])
def field(face,shape,built):
    """Clip each line of constant U to actual forbidden SAT intervals. No target points."""
    origin,u,v,(w,h),pad=plane_limits(face,shape)
    xs=np.arange(1000)*w/999
    ys=np.arange(1000)*h/999
    mask=((xs>=pad[0])&(xs<=w-pad[0]))[:,None]&((ys>=pad[1])&(ys<=h-pad[1]))[None,:]
    for _,b in obstacles(face,built):
        axes,d,r=projection(shape,b)
        aa=axes@u
        bb=axes@v
        # Forbidden when all axes intersect, i.e. |d + aa*x + bb*y| < r
        const=np.abs(bb)<1e-8
        eligible=np.where(np.all(np.abs(d[const,None]+aa[const,None]*xs)<r[const,None]-1e-8,axis=0))[0]
        if not len(eligible):continue
        q=~const
        intercept=-(d[q,None]+aa[q,None]*xs[eligible])/bb[q,None]
        half=(r[q]/np.abs(bb[q]))[:,None]
        bottom=(intercept-half).max(0)
        top=(intercept+half).min(0)
        mask[eligible]&=(ys<=bottom[:,None])|(ys>=top[:,None])
    return mask
def position(shape,face,x,y):
    _,u,v,w,h=FACES[face]
    return shape[0]+u*(w*x/999)+v*(h*y/999),shape[1],shape[2]
def ground_y(p,h,R):
    dz=np.abs(R[:,2])@h
    return .08 if p[2]-dz<3.35 and p[2]+dz>.04 else (0. if p[2]>0 else -.07)
def settle(shape):
    p,h,R=shape
    return np.array([p[0],ground_y(p,h,R)+h[1],p[2]]),h,R
def linked(item,kind,span,angle,how):
    p,h,R=previous(item)
    face=item['face']
    _,s,S=shape_at(kind,face,span,angle)
    if how=='叠':
        if face!='地' or item['kind'] not in ('箱','袋') or item['how']=='叠':return None
        if kind=='网':
            # A drape supported by the top surface.
            s=np.array([h[0],.31,h[2]])
        elif kind in ('袋','箱'):
            s=np.array([h[0]*.95,min(s[1],.54),h[2]*.95])
        else:return None
        return p+Y*(h[1]+s[1]),s,R
    # Extend either end. Tangency is to the parent's end plane, no world-space slot.
    axis=R[0]*(1 if how=='尾' else -1)
    normal=Y if face=='地' else R[2]
    tangent=2 if face=='地' else 1
    edge=p+axis*(h[0]+.02)
    for k in [0,tangent]:
        d=S[k]@axis
        if abs(d)>1e-7:edge=edge+np.sign(d)*s[k]*S[k]
    if face=='地':return settle((edge,s,S))
    return edge+normal*(s[2]-h[2]),s,S
def create(cmd,built):
    kind,face,span,angle=cmd['kind'],cmd['face'],cmd['span']/10,cmd['angle']
    how=cmd['how']
    if not (kind in SITE['stock'] and face in FACES and 1.5<=span<=3 and 0<=angle<360):raise ValueError(cmd)
    if kind=='箱' and face!='地':raise ValueError('箱体需支撑')
    if kind=='袋' and face!='地' and angle!=0:raise ValueError('搁板需水平')
    skip=-1
    if how=='新':
        if not all(0<=cmd[x]<=999 for x in ('u','v')):raise ValueError('坐标越界')
        shape=position(shape_at(kind,face,span,angle),face,cmd['u'],cmd['v'])
        if face=='地':shape=settle(shape)
    else:
        index=cmd['parent']-1
        if not 0<=index<len(built) or face!=built[index]['face'] or how not in ('头','尾','叠'):raise ValueError('连接无效')
        if how=='叠':
            if angle!=built[index]['angle'] or cmd['span']!=built[index]['span']:raise ValueError('底座尺寸或方向不符')
            skip=index
        shape=linked(built[index],kind,span,angle,how)
        if shape is None:raise ValueError('支撑无效')
    reason=valid(face,shape,built,skip)
    if reason:raise ValueError(reason)
    p,h,R=shape
    x=p[0]
    zone=int(x>=SITE['zone_edges'][0])+int(x>=SITE['zone_edges'][1])
    return dict(**cmd,pos=p.tolist(),dim=(2*h).tolist(),axes=R.tolist(),zone=zone)
def evaluate(commands):
    left=SITE['stock'].copy()
    zones=[[0,0] for _ in range(3)]
    built=[]
    for cmd in commands:
        k=cmd['kind']
        if left[k]<=0 or (len(built)+1)*SITE['cost']>SITE['minutes']:raise ValueError('超预算')
        p=create(cmd,built)
        left[k]-=1
        built.append(p)
        for j in (0,1):zones[p['zone']][j]+=SITE['parts'][k][j+1]
    return dict(actions=built,left=left,zones=zones,minutes=SITE['cost']*len(built),refused=[])

# Test an entire range of lengths and bearings in a single batch. This prunes
# impossible continuations before the decoder chooses a parent or a length.
from functools import lru_cache
@lru_cache(maxsize=16)
def link_templates(k,face):
    angles=range(1) if face!='地' and k=='袋' else range(360)
    templates=[shape_at(k,face,l/10,a) for l in range(15,31) for a in angles]
    return np.stack([t[1] for t in templates]),np.stack([t[2] for t in templates])
def connection_mask(item,k,how,built):
    face=item['face']
    p,h,R=previous(item)
    s,S=link_templates(k,face)
    direction=R[0]*(1 if how=='尾' else -1)
    tangent=2 if face=='地' else 1
    loc=np.tile(p+direction*(h[0]+.02),(len(s),1))
    for j in [0,tangent]:
        d=np.einsum('ni,i->n',S[:,j],direction)
        loc+=(np.where(np.abs(d)>1e-7,np.sign(d),0)*s[:,j])[:,None]*S[:,j]
    if face=='地':
        dz=(np.abs(S[:,:,2])*s).sum(axis=1)
        z=loc[:,2]
        loc[:,1]=s[:,1]+np.where((z-dz<3.35)&(z+dz>.04),.08,np.where(z>0,0.,-.07))
    else:loc+=(s[:,2:3]-h[2])*R[2]
    o,u,v,w,f=FACES[face]
    uv=np.einsum('ni,ki->nk',loc-o,np.stack([u,v]))
    pad=np.einsum('nki,nk->ni',np.abs(S@np.stack([u,v]).T),s)+(.015 if face=='地' else .06)
    ok=np.all((uv>=pad-1e-7)&(uv<=[w,f]-pad+1e-7),axis=1)
    for _,(q,b,T) in obstacles(face,built):
        ids=np.flatnonzero(ok)
        if not len(ids):break
        A=S[ids]
        d=loc[ids]-q
        def separated(axes):
            dist=np.abs(np.einsum('nki,ni->nk',axes,d))
            r=np.einsum('nkj,nj->nk',np.abs(axes@A.transpose(0,2,1)),s[ids])+np.abs(axes@T.T)@b
            length=np.linalg.norm(axes,axis=2)
            return np.any((length>1e-7)&(dist>=r+(EPS-1e-8)*length),axis=1)
        easy=separated(A)|separated(np.broadcast_to(T,A.shape))
        remain=ids[~easy]
        if len(remain):
            ids=remain
            A=S[ids]
            d=loc[ids]-q
            ok[ids]=separated(np.cross(A[:,:,None,:],T[None,None,:,:]).reshape(-1,9,3))
    return ok.reshape(16,-1)

