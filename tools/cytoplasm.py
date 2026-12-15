"""Tileable volume slices for the living materials. Run with Python, Pillow and NumPy.
R: smooth optical gradient. G: ridged fibrous protein. B: suspended vacuoles.
The three physical scales share one texture to keep WebGL bandwidth reasonable.
"""
import numpy as np
from PIL import Image
from pathlib import Path

n = 1024
rng = np.random.default_rng(28072)
Y,X = np.mgrid[:n,:n].astype(np.float32)

def normalize(a):
    return np.clip(.5 + .186 * (a - a.mean()) / a.std(),0.,1.)

def tile(cells):
    a=rng.standard_normal((cells,cells))
    ix=X*cells/n
    iy=Y*cells/n
    j=iy.astype(np.int32)
    i=ix.astype(np.int32)
    f,g=ix-i,iy-j
    f=f*f*(3-2*f)
    g=g*g*(3-2*g)
    return (1-g)*((1-f)*a[j,i]+f*a[j,(i+1)%cells])+g*((1-f)*a[(j+1)%cells,i]+f*a[(j+1)%cells,(i+1)%cells])

def fBm(cells,roughness=.59):
    return normalize(sum(tile(2**i*cells)*roughness**i for i in range(7)))

def transport(a,dx,dy):
    x,y=X+dx,Y+dy
    i,j=np.floor(x).astype(int),np.floor(y).astype(int)
    f,g=x-i,y-j
    return ((1-f)*(1-g)*a[j%n,i%n]+f*(1-g)*a[j%n,(i+1)%n]+
            g*(1-f)*a[(j+1)%n,i%n]+f*g*a[(j+1)%n,(i+1)%n])

smooth=fBm(7,.49)
coarse=fBm(4,.54)
fine=fBm(18,.71)
dx,dy=fBm(5,.48)-.5,fBm(6,.46)-.5
striations=transport(fBm(12,.42),dx*300,dy*320)
strand=np.exp(-np.abs(np.sin(striations*17.2+fine*1.7))*5.2)
strand+=.57*np.exp(-np.abs(np.sin(striations*48+fine*2.4))*3.7)
strand*=.36+coarse*1.3
vesicles=np.zeros_like(X)
for i in range(5200):
    cx,cy=rng.integers(0,n,size=2)
    rad=1+rng.random()**6*16
    h=int(rad*1.3+1)
    y,x=np.mgrid[-h:h+1,-h:h+1]/rad
    rr=np.sqrt(x*x+y*y)
    d=np.sqrt(np.maximum(1-rr**2,0.))
    micro=np.exp(-np.abs(rr-.87)*13)*.6+.5*d
    micro+=np.exp(-((x+.31)**2+(y+.55)**2)*18)*.83
    micro*=rng.uniform(.22,1.05)
    sl=np.ix_(np.arange(cy-h,cy+h+1)%n,np.arange(cx-h,cx+h+1)%n)
    vesicles[sl]=np.maximum(vesicles[sl],micro)
v=transport(vesicles,dx*36,dy*36)*.95+fine*.08
optics=transport(smooth,dx*43,dy*45)
data=np.stack((optics,strand*.74+fine*.16,v),axis=-1)
Image.fromarray(np.uint8(np.clip(data,0,1)*255)).save(Path(__file__).resolve().parents[1]/"art"/"tissue.png")
