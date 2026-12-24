from bench import *
from statistics import mean
a=ane()
g=gpu()
rs=[job(data,120,i,0) for i in range(16)]
u=sample()
an=[a([r]) for r in rs]
print(u,sample(),flush=True)
gs=g(rs)[0]
for i,(j,v) in enumerate(gs):
    k,p=an[i][0][0]
    print(i,j,k,np.round(v,3),np.round(p,3),np.round(an[i][1],4))
