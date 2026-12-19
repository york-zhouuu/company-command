"""Deterministic 07 masonry. The same cell mask supplies both the shell mesh and sight queries."""
import numpy as np
import cv2
from pathlib import Path

NX, NY, SCALE = 384,192,4
W,H = NX*SCALE,NY*SCALE
SIDE=384
PITCH=3.2/NY
cv2.setNumThreads(1)
DATA=Path(__file__).parent/'wall/data/klein'
V=(NX+1)*(NY+1)
J,I=np.indices((NY+1,NX+1),dtype=np.float32)
UV=np.stack([I/NX,J/NY],-1).reshape(-1,2)
PIX=np.arange(NX*NY,dtype=np.int32).reshape(NY,NX)
CORNER=(PIX+PIX//NX).ravel()
TRIS=CORNER[:,None]+np.array([0,1,NX+1,1,NX+2,NX+1,V,V+NX+1,V+1,V+1,V+NX+1,V+NX+2],dtype=np.int32)
JITTER=np.random.default_rng(700).uniform(-.005,.005,(V,2)).astype('f')
JITTER[((I==0)|(I==NX)|(J==0)|(J==NY)).ravel()]=0
Y,X=np.indices((SIDE,SIDE),dtype='f')
def unit(a):return np.clip(a,0.,1.)
def byte(a):return np.rint(unit(a)*255).astype('uint8')
def norm(a):return a/np.maximum(np.sqrt((a*a).sum(axis=-1,keepdims=True)),1e-6)

def fracture(cx,cy,seed):
    rng=np.random.default_rng(seed)
    def noise(k):
        return cv2.resize(rng.standard_normal((k,k),dtype='f'), (SIDE,SIDE),interpolation=cv2.INTER_CUBIC)
    grain=noise(SIDE)
    fleck=noise(32)
    dx,dy=X-cx,Y-cy
    angle=np.arctan2(dy,dx)
    signed=np.hypot(dx,dy*1.1)-rng.uniform(88,104)+noise(7)*9+noise(17)*5+3*fleck+1.5*grain
    signed+=np.sin(angle*11+seed%31)*4
    # Jagged fractures follow the joints in places and fade to thin branches.
    cracks=np.zeros_like(grain,dtype='uint8')
    for a in rng.uniform(0,2*np.pi,24):
        p=np.array([cx+79*np.cos(a),cy+72*np.sin(a)])
        for t in range(rng.integers(5,13)):
            turn=a+rng.normal(0,.56)
            v=p+np.array([np.cos(turn),np.sin(turn)])*rng.uniform(5,11)
            cv2.line(cracks,tuple(np.rint(p).astype(int)),tuple(np.rint(v).astype(int)),int(211-10*t),2 if t<5 else 1,cv2.LINE_AA)
            p=v
    af=cv2.GaussianBlur(cracks,(3,3),.55)/255.
    chip=unit(1.22-signed/30+.14*fleck)
    soot=unit(1.08-signed/77+.08*fleck+.035*grain)
    pit=unit(1.-signed/9.)
    edge=unit((np.minimum.reduce([X,Y,383-X,383-Y]))/13)
    strength=unit((np.maximum(chip,soot)-.13)/.56)*edge
    decay=byte(np.stack([chip,soot*.91,af,pit*.80],-1)*edge[:,:,None])
    depth=unit(1-signed/33)*np.clip(.117+.016*fleck,.07,.15)
    return signed,depth,decay,byte(strength)

class Masonry:
    def __init__(self):
        self.solid=np.ones((NY,NX),dtype='uint8')
        self.depth=np.zeros((NY+1,NX+1),dtype='f')
        self.decay=np.zeros((H,W,4),dtype='uint8')
        self.claimed=np.zeros((H,W),dtype=bool)
        self.version=0
        self.clean=cv2.cvtColor(cv2.imread(str(DATA/'clean_uv.png')),cv2.COLOR_BGR2RGB)

    def forecast(self,shot):
        i,j=shot['cell']
        if not (0<=i<NX and 0<=j<NY and self.solid[j,i]):return None
        x,y=i*SCALE+2,j*SCALE+2
        l=max(0,min(W-SIDE,x-SIDE//2))
        t=max(0,min(H-SIDE,y-SIDE//2))
        roi=np.s_[t:t+SIDE,l:l+SIDE]
        signed,depth,decay,alpha=fracture(x-l,y-t,shot['seed'])
        cells=np.s_[t//4:(t+SIDE)//4,l//4:(l+SIDE)//4]
        before=int(self.solid.sum())
        self.solid[cells][signed[2::4,2::4]<=0]=0
        # Mark components supported from below. A detached floating island falls away.
        sub=np.vstack([self.solid,np.ones((1,NX),dtype='uint8')])
        cv2.floodFill(sub,None,(0,NY),2,flags=4)
        self.solid[:]=sub[:-1]==2
        self.depth[cells]=np.maximum(self.depth[cells],depth[::4,::4])
        if l+SIDE==W:self.depth[:-1,-1]=self.depth[:-1,-2]
        if t+SIDE==H:self.depth[-1]=self.depth[-2]
        exists=cv2.resize(self.solid[cells],(SIDE,SIDE),interpolation=cv2.INTER_NEAREST).astype(bool)
        # Reserve pixels in launch order. A later response cannot paint over an earlier one.
        protected=self.claimed[roi]
        consent=exists & ~protected & (alpha>0)
        area=self.decay[roi]
        np.maximum(area,decay,out=area,where=(~protected)[:,:,None])
        alpha[~consent]=0
        protected |= consent
        self.version+=1
        rgb=self.clean[roi].astype('f')
        a,b,c,d=cv2.split(area.astype('f')/255.)
        rgb+=(np.array([166,128,100],dtype='f')-rgb)*a[...,None]*.81
        rgb*=((1.-.52*b*(1-.62*a))*(1.-.9*c)*(1.-.73*d))[...,None]
        rgb[~exists]=10
        side=shot['resolution']
        ref=cv2.resize(rgb.astype('uint8'),(side,side),interpolation=cv2.INTER_AREA)
        return dict(box=[l,t,SIDE,SIDE],ref=ref,base=rgb.astype('uint8'),scar=decay,alpha=alpha,removed=before-int(self.solid.sum()),
                    overlap=int(np.count_nonzero(exists & ~consent & (decay[:,:,1]>50))),
                    version=self.version)

    def geometry(self):
        dep=self.depth.ravel()
        p=np.empty((2*V,3),dtype='f')
        p[:V,:2]=UV*[6.4,-3.2]+[-3.2,3.2]+JITTER*unit(dep[:,None]*10)
        p[V:,:2]=p[:V,:2]
        p[:V,2]=.18-dep
        p[V:,2]=-.18+.68*dep
        dy,dx=np.gradient(self.depth,PITCH)
        n=np.stack([dx,-dy,np.ones_like(dx)],-1).reshape(-1,3)
        normal=norm(np.vstack([n,n*np.array([.68,.68,-1],dtype='f')]))
        faces=TRIS[self.solid.ravel()!=0].ravel()
        # Exposed edges, including the outer sides and the entire thickness of every hole.
        s=np.pad(self.solid,1)
        edges=[]
        for neighbor,a,b in [(s[:-2,1:-1],0,1),(s[1:-1,2:],1,NX+2),
                             (s[2:,1:-1],NX+2,NX+1),(s[1:-1,:-2],NX+1,0)]:
            k=CORNER[(self.solid>neighbor).ravel()]
            edges.append(np.stack([k+a,k+b,k+b+V,k+a+V],1))
        e=np.vstack(edges)
        q=p[e]
        center=q.mean(1)
        broken=(np.abs(center[:,0])<3.19999)&(center[:,1]>.00001)&(center[:,1]<3.19999)
        center[broken]+=np.sin(e[broken,:3]*[2.22,3.34,4.79])*[.012,.011,.031]
        rim=np.concatenate([q,center[:,None,:]],axis=1)[:,[0,3,4,3,2,4,2,1,4,1,0,4]].reshape(-1,3,3)
        rn=norm(np.cross(rim[:,1]-rim[:,0],rim[:,2]-rim[:,0]))
        return (self.solid,p,normal,np.tile(UV,(2,1)),faces,rim,np.repeat(-rn,3,axis=0),self.decay)

    def export(self,path):
        with path.open('wb') as out:
            for buf in self.geometry():
                out.write(buf.nbytes.to_bytes(4,'little'))
                out.write(buf.tobytes())
