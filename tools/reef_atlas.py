"""Grow, shade and photograph the benthic garden. Requires NumPy and Pillow.

The atlas stores radiance on black. Each half contains a hand-placed community
of sponges, kelp and corals. Plant surfaces are generated in world space and
splat-rendered to an orthographic depth map before lighting and lens blur.
"""
from pathlib import Path
from math import ceil, pi, sin, cos
import numpy as np
from PIL import Image, ImageFilter


S = 1.5
W, H = round(2048*S), round(1365.33333*S/2)
sinv, cosv, exp = np.sin, np.cos, np.exp
rand = np.random.default_rng(452)
r = rand.uniform
f = np.float32
sea = (28,150,168)
ice = (65,156,209)
aqua = (43,183,164)
rose = (152,84,123)
violet = (103,91,179)
umber = (154,112,75)
indigo = (56,88,148)


def sat(v):
    return np.clip(v,0.,1.)


def ramp(a,b,v):
    z = sat((v-a)/(b-a))
    return z*z*(3-2*z)


def field(h,w,spacing):
    low = rand.standard_normal((max(2,round(h/spacing)),max(2,round(w/spacing))),dtype=f)
    return np.asarray(Image.fromarray(low).resize((w,h),Image.Resampling.BICUBIC))


def clear(direction):
    global side, zbuf, dye
    side = direction
    zbuf = np.full((H,W),-1024,dtype=f)
    dye = np.zeros((H,W,3),dtype=f)


def splat(x,y,z,col,energy):
    # Each sample competes for the texel's frontmost surface. Keep colour
    # in a separate attribute buffer to preserve high-frequency ridges.
    x,y,z,energy = np.broadcast_arrays(x,y,z,energy)
    ix = (S*x).astype(np.int32).ravel()
    iy = (S*y).astype(np.int32).ravel()
    valid = (iy>=0)&(iy<H)&(ix>=0)&(ix<W)
    idx = (iy*W+ix)[valid]
    dz = z.ravel()[valid].astype(f)
    np.maximum.at(zbuf.ravel(),idx,dz)
    front = zbuf.ravel()[idx] <= dz
    s = energy.ravel()[valid][front]
    dye.reshape(-1,3)[idx[front]] = np.asarray(col,dtype=f)*s[:,None]


def path(t,x,y,z,length,lean,bend,wave,lift):
    k = (lean-bend*.5)*t+.5*bend*t*t
    return (x+length*(k+wave*sinv(6.*t)),
            y-length*(t-.115*lean*lean*t),
            z+length*t*lift)


def kelp(x,y,z,length,width,lean,col):
    # Corrugated blade with a convex midrib, curling edges and a slow twist.
    n,m = ceil(length*S*1.9),ceil(2.5*width*S*1.85)
    v = np.linspace(0.,1.,n,dtype=f)[:,None]
    u = np.linspace(-1.,1.,m,dtype=f)[None,:]
    curl,bend,phase = r(-1.,1.),r(-1.,1.),r(0,6.2)
    x0,y0,z0 = path(v,x,y,z,length,lean,bend,r(-.043,.043),r(.06,.24))
    theta = np.arctan2(np.gradient(x0[:,0]),-np.gradient(y0[:,0]))[:,None]
    w = width*(.08+.92*sat(sinv(pi*v))**.64) * (1+.092*sinv(19*v+phase)+.037*sinv(44*v+phase))
    phi = curl*(v-.24)*3.42+sinv(8*v+phase)*.72+u*.65
    folds = sinv(v*34+u*3.2+phase+sinv(19*v)) * abs(u)**2.4
    span = (u*cosv(phi)+.13*folds)*w
    h = w*(.15*folds+u*sinv(phi)+.092*exp(-37*abs(u)))
    vein = .5+.5*cosv((v-.125*abs(u)**1.45 +.019*sinv(v*20+phase))*195)
    light = (.32+.56*v+.24*vein**5+.18*abs(u)+.45*exp(-22*abs(u)))
    splat(x0+span*cosv(theta),y0+span*sinv(theta),z0+h+.27*vein,col,light)


def sponge(x,y,z,length,radius,lean,col):
    # A continuous fluted tube curls over the lip and folds into the cavity.
    n,m = ceil((length+radius*2.5)*S*1.55),ceil(7*radius*S*1.74)
    v = np.linspace(0.,1.33,n,dtype=f)[:,None]
    u = np.linspace(0.,2.*pi,m,dtype=f)[None,:]
    phase = r(0.,6.)
    height = 1.0-np.sqrt((v-1)**2+.00094)+.031
    x0,y0,z0 = path(height,x,y,z,length,lean,r(-.56,.56),.024,r(.03,.18))
    fluting = 1.+.13*sinv(3.*u+phase+height*1.2)+.064*sinv(8.*u+height*1.8)
    stripe = cosv(51.*u+1.73*sinv(5.*u+6.*height)+7.*height)
    outer = 1.-ramp(.97,1.03,v)
    lip = exp(-((v-1.)/.046)**2)
    shape = (.64+.24*height+.12*sinv(5*height)+.26*ramp(.82,1.,height))
    w = radius * shape * fluting * (.76+.24*outer +.012*stripe)
    # Staggered, variably sized bud pores in the wall.
    row = height*length*.112+.24*sinv(u*4+phase)
    col_id = u*round(.66*radius)/(2.*pi)+.5*np.floor(row)+.23*sinv(height*7.+phase)
    seed = sinv(np.floor(row)*20+np.floor(col_id)*31+phase)
    pore = ((row%1-.5)**2+(col_id%1-.5)**2)*(.93+.38*seed)
    dark = exp(-pore*20.)
    edge = exp(-((pore-.11)*15)**2)
    band = (.32*edge-.94*dark)*(1.-lip)*outer
    w += band
    a = np.arctan(lean)
    tilt = r(.29,.64)
    roll = (sinv(u)*tilt+.086*sinv(u*5+phase))*w
    gx = x0+w*cosv(u)*cos(a)+roll*sin(a)
    gy = y0+w*cosv(u)*sin(a)-roll*cos(a)
    gz = z0-w*sinv(u)*(1.-tilt**2)**.5
    e = (.48+.55*height+.28*stripe+.7*lip+band)*(.05+.95*ramp(1.20,.997,v))
    splat(gx,gy,gz,col,e)


def limbs(starts,angles,widths,lengths,rz,col,light,divisions,roughness=.21):
    # Surface rings along each gently curving coral twig.
    samples = max(5,ceil(lengths.max()*2.1*S))
    spokes = max(4,ceil(widths.max()*5.*S))
    u = np.linspace(-1.45,1.45,spokes,dtype=f)[None,None,:]
    t = np.linspace(0.,1.,samples,dtype=f)[None,:,None]
    count = len(starts)
    angle = angles[:,None,None]
    bend = r(-.74,.74,(count,1,1)).astype(f)
    jitter = r(-1.,1.,(count,1,1)).astype(f)
    length = lengths[:,None,None]
    phase = angle+bend*t+roughness*sinv(t*7.)*jitter
    path_angle = angle+.5*bend*t
    ext = .04*length*sinv(6*t)*jitter
    thick = widths[:,None,None]*(1.-.49*t+.095*sinv(19*t))
    if divisions == 0:
        thick += widths[:,None,None]*1.1*exp(-((t-.91)/.17)**2)
        thick *= ramp(1.015,.89,t)**.3
    x = starts[:,0,None,None]+sinv(path_angle)*t*length+ext*cosv(angle)
    y = starts[:,1,None,None]-cosv(path_angle)*t*length+ext*sinv(angle)
    z = starts[:,2,None,None]+rz[:,None,None]*t*length
    across = sinv(u)*thick
    splat(x+across*cosv(phase),y+across*sinv(phase),z+cosv(u)*thick,col,
          light*(.78+.26*t+.22*cosv(u)+(.68 if divisions==0 else 0.)*t**4))
    if divisions:
        j = np.arange(count).repeat(3)
        branch = np.tile(np.array([-1.,0.,1.],dtype=f),count)
        k = np.tile(np.array([.53,1.,.76]),count)
        idx = np.minimum((k*(samples-1)).astype(int),samples-1)
        pos = np.stack((x[j,idx,0],y[j,idx,0],z[j,idx,0]),axis=-1)
        new_angle = phase[j,idx,0]*.91+branch*r(.43,1.01,len(j))+r(-.18,.18,len(j))
        length_mul = r(.48,.74,len(j))*(1.-abs(branch)*.14)
        limbs(pos,new_angle.astype(f),widths[j]*.67,(lengths[j]*length_mul).astype(f),
              r(-.26,.26,len(j)).astype(f),col,light*1.16,divisions-1)


def coral(x,y,z,length,lean,col,divisions=4):
    count=6
    starts = np.tile(np.array([x,y,z],dtype=f),(count,1))
    angles = (lean+r(-.74,.74,count)).astype(f)
    lengths = (length*r(.76,1.25,count)).astype(f)
    radii = (.068*lengths).astype(f)
    limbs(starts,angles,radii,lengths,r(-.33,.37,count).astype(f),col,.39,divisions)


def tuft(x,y,z,size,col):
    count = 65
    starts = np.tile(np.array([x,y,z],dtype=f),(count,1))
    starts[:,0] += r(-.28,.28,count)*size
    starts[:,1] += r(-.18,.18,count)*size
    starts[:,2] += r(-.10,.17,count)*size
    theta = r(-1.63,1.63,count).astype(f)+r(-.5,.5)
    lengths = (size*r(.44,1.,count)).astype(f)
    radii = (size*r(.013,.031,count)).astype(f)
    limbs(starts,theta,radii,lengths,r(-.22,.75,count).astype(f),col,.82,0)


def lichen(x,y,z,size,col):
    # Ridged and encrusted mounds give the larger plants a root structure.
    m = round(2.4*size*S)
    yy,xx = np.mgrid[0:m,0:m].astype(f)
    u,v = (xx/m-.5)*2.4,(yy/m-.5)*2.4
    sediment = field(m,m,36*S)*.16+field(m,m,14*S)*.094+field(m,m,4*S)*.027
    radial = u*u+v*v+sediment
    lump = np.sqrt(sat(1.-radial))
    furrow = field(m,m,10*S)+.38*field(m,m,5*S)+.085*field(m,m,1.8*S)
    valley = exp(-2.7*furrow**2)
    sand = field(m,m,1.2*S)
    high = field(m,m,26*S)
    height = lump*size*.54-4.2*valley+.46*sand+.6*high
    e = (.72-.54*valley+.07*sand+.3*high)*lump
    hit = radial<1.
    splat((x+size*u)[hit],(y+size*v)[hit],(z+height)[hit],col,e[hit])


def undergrowth(groups):
    # Preserve placement of the neighboring bank when editing this layer.
    saved = rand.bit_generator.state
    for x,y,size,z in groups:
        for j in range(12):
            px,py = x+r(-132,132),y+r(-18,57)
            pz = z+r(64,116)
            radius = r(31,88)*size
            col = [sea,ice,indigo,aqua,sea][j%5]
            lichen(px,py,pz,radius,col)
            if j%3==1:
                tuft(px,py-.52*radius,pz+.32*radius,r(31,70),col)
    if side>0:
        for j in range(5):
            kelp(415+r(-50,50),598,r(10,28),r(245,368),r(19,37),r(-.56,.16),[ice,sea,aqua][j%3])
        for j in range(8):
            kelp(1572+r(-42,42),556,r(18,84),r(168,272),r(15,34),r(.19,.84),[ice,sea][j%2])
        for j in range(3):
            sponge(807+r(-62,62),510,r(43,71),r(113,173),r(23,40),r(.31,.58),[ice,sea][j%2])
    else:
        for j in range(9):
            kelp(1417+r(-60,60),556,r(84,129),r(208,314),r(23,57),r(-1.,-.25),[ice,sea,aqua][j%3])
        for j in range(8):
            kelp(700+r(-50,50),603,r(46,85),r(135,225),r(28,61),r(-.64,.07),[ice,sea,aqua][j%3])
    rand.bit_generator.state = saved


def garden():
    # Coordinates use positive y away from the centre on both banks.
    anchors = ([130,375,560,920,1210,1510,1790,1910] if side>0
               else [160,300,680,930,1260,1510,1740,1910])
    for x in anchors:
        y = r(520.,705.)
        for i in range(2):
            coral(x+r(-80.,80.),y,r(-295.,-155.),r(69.,135.),r(-1.,1.),[sea,ice,violet][i])
        for i in range(5):
            kelp(x+r(-30.,30.),y,r(-210.,-115.),r(145.,337.),r(16.,53.),r(-.93,.93),[sea,ice,aqua][i%3])
    groups = ([(220,700,1.34,77),(532,583,1.17,16),(770,702,.96,49),(1230,699,1.,-81),(1620,578,1.05,26),(1890,671,.85,-90)]
              if side>0 else
              [(190,620,1.13,-114),(534,704,1.2,-73),(963,687,1.1,-73),(1330,575,1.31,40),(1570,612,1.05,20),(1870,684,.96,-63)])
    for i,(x,y,size,z) in enumerate(groups):
        color = [indigo,sea,ice,violet,aqua,sea][i]
        for j in range(8):
            kelp(x+r(-33,33),y,z+r(-98,-35),r(175,288)*size,r(21,49),r(-.82,.91),[sea,ice,aqua,indigo][j%4])
        stem_y = y+50 if i==3 and side<0 else y-43
        coral(x+size*75,stem_y,z-35,111*size,r(.1,.42),[violet,rose,sea,umber,ice,sea][i],5)
        coral(x-65,y-58,z-35,86*size,-.4,[aqua,ice,sea][i%3],4)
        for j in range(7):
            sponge(x+r(-95,95),y+r(-44,60),z+r(-35,50),size*r(78,206),r(15,37),r(-.57,.53),color)
        for j in range(8):
            tuft(x+r(-137,137),y+r(-107,32),z+r(-8,87),r(35,88),[aqua,ice,violet,sea][j%4])
    undergrowth(groups)


def blur(arr,radius):
    return np.asarray(Image.fromarray(np.clip(arr,0,255).astype("uint8")).filter(ImageFilter.GaussianBlur(radius)),dtype=f)


def shade():
    # Close isolated subpixel cracks in the depth buffer.
    z = zbuf.copy()
    for axis in [1,0]:
        lo,hi = np.roll(z,-1,axis),np.roll(z,1,axis)
        k = (abs(lo-hi)<4)&(lo>z+3)
        z[k] = (lo[k]+hi[k])*.5
        dye[k] = np.roll(dye,-1,axis)[k]
    yh,xh = np.where(z>-900)
    d = z[yh,xh]
    def sample(x,y):
        return z[(yh+y).clip(0,H-1),(xh+x).clip(0,W-1)]-d
    def deriv(dx,dy):
        a,b = sample(dx,dy),-sample(-dx,-dy)
        return np.where(abs(a-b)<2.,.5*(a+b),np.where(abs(a)<abs(b),a,b))*S
    dx,dy = deriv(1,0),deriv(0,1)*side
    # Ambient occlusion and a directional soft shadow from the upper left.
    ao = np.zeros_like(d)
    shadow = np.zeros_like(d)
    for i in range(8):
        angle = i*2.4
        dist = 1.5*1.69**i
        delta = sample(round(dist*cos(angle)),round(dist*sin(angle)))
        ao += sat(delta*S/dist-.29)*.111
        shadow += sat(sample(round(-.47*dist),round(-.75*side*dist))*S/dist-.66)*.204
    ao = exp(-1.77*ao)
    shadow = .27+.73*exp(-3.1*shadow)
    grain = (field(H,W,45)*.108+field(H,W,13)*.062+field(H,W,6)*.065+field(H,W,1)*.046)[yh,xh]
    caustic = (field(H,W,117)*.33+field(H,W,225)*.36)[yh,xh]
    caustic = .55+sat(.5+caustic)+.28*exp(-caustic*caustic*56)
    dx += grain*.51
    dy += grain*.44
    nz = 1./np.sqrt(1.+dx**2+dy**2)
    diff = sat((.466*dx+.693*dy+.55)*nz)
    spec = sat((.265*dx+.39*dy+.88)*nz)
    fresnel = (1.-nz)**2
    light = (diff**1.34*shadow+.097+.27*fresnel)*ao*caustic*(1.+grain)
    shine = (.14*spec**16+.41*spec**86+.096*fresnel)*shadow*ao*(1.+grain)
    fog = ramp(-380.,105.,d)
    rgb = (dye[yh,xh]*light[:,None] + shine[:,None]*np.array([161.,232.,245.],dtype=f))
    rgb *= (.094+.92*fog[:,None])
    # Longer paths through the water attenuate warm hues first.
    rgb *= np.array([.89,.96,1.06],dtype=f)
    rgb[:,0] *= .44+.56*fog
    rgb += np.array([1.,13.,21.],dtype=f)*(1.-fog[:,None])
    rgb = 239.*np.tanh(rgb/239.)
    # Depth of field with distant, milky silhouettes in blue.
    out = np.zeros((H,W,3),dtype=f)
    out[yh,xh] = rgb
    focus = ramp(50.,170.,abs(z-47.))[:,:,None]
    soft = blur(out,1.42*S)
    back = blur(out,3.7*S)
    img = (1.-focus)*out+focus*(.53*soft+.47*back)
    img += .19*blur(img,7.*S)
    img *= ramp(.0,.053,np.minimum(np.arange(W),W-1-np.arange(W))/W)[None,:,None]
    img *= (ramp(.15,.34,np.arange(H)/H)*ramp(.999,.90,np.arange(H)/H))[:,None,None]
    return np.clip(img,0,255).astype("uint8")


def render(which):
    clear(which)
    garden()
    return shade()


if __name__ == "__main__":
    atlas = np.vstack((render(-1)[::-1],render(1)))
    destination = Path(__file__).resolve().parents[1]/"art"/"abyss.webp"
    Image.fromarray(atlas).save(destination,quality=96,method=6)
