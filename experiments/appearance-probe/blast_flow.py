"""Periodic 3D fractal noise for both real-time volume shaders. No learned inputs."""
from pathlib import Path
import numpy as np
def volume(n=96):
    rng=np.random.default_rng(733)
    k=np.fft.fftfreq(n)*n
    freq=np.sqrt(k[None,None,:]**2+k[None,:,None]**2+k[:,None,None]**2)
    data=[]
    for axis in range(4):
        f=np.fft.fftn(rng.standard_normal((n,n,n)))
        f*=np.where(freq<1.4,0.,np.maximum(freq,1.4)**(-2.05 if axis!=3 else -1.88))
        a=np.fft.ifftn(f).real
        data.append(np.clip(127.5+a*(45./a.std()),0,255).astype('uint8'))
    return np.stack(data,axis=-1)
if __name__=='__main__':
    out=Path(__file__).resolve().parent/'wall/data/blast'
    out.mkdir(parents=True,exist_ok=True)
    volume().tofile(out/'flow.bin')
