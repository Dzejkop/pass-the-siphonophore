"""Render a twilight layer of suspended silica skeletons and microalgae.

Run with Python 3, NumPy and Pillow. The scene uses world coordinates, with
positive Y down and two texels per world unit. Encoded as colour on black to
support additive transmission through the cell membranes.
"""

from pathlib import Path
from math import ceil, pi
import numpy as np
from PIL import Image, ImageFilter

SCALE = 2
ORIGIN = 1060 + 630j
WIDTH, HEIGHT = 2048 * SCALE, 1260 * SCALE
rand = np.random.default_rng(39512)
uniform = rand.uniform
sin, cos, exp = np.sin, np.cos, np.exp
SEA = np.array((.22, .92, .86), 'f')
JADE = np.array((.48, .96, .71), 'f')
SKY = np.array((.34, .76, 1.), 'f')
ICE = np.array((.75, .96, 1.), 'f')
AMBER = np.array((.98, .71, .32), 'f')
LILAC = np.array((.73, .61, 1.), 'f')
ROSE = np.array((1., .58, .66), 'f')


def fade(a, b, v):
    s = np.clip((v - a) / (b - a), 0., 1.)
    return s * s * (3. - 2. * s)


def bell(d, width):
    return exp(-(d / width) ** 2)


def unit(a):
    return np.cos(a) + 1j * np.sin(a)


def tint(c, alpha):
    return c * alpha[..., None]


class Specimen:
    """One isolated specimen. Scatter the light locally before compositing."""

    def __init__(self, pos, extent):
        self.offset = int(extent * SCALE)
        centre = (pos + ORIGIN) * SCALE
        self.x, self.y = round(centre.real) - self.offset, round(centre.imag) - self.offset
        self.n = self.offset * 2
        self.film = np.zeros((self.n, self.n, 3), 'f')

    def frame(self, pos, extent):
        a = max(0, int(self.offset + (pos.real - extent)*SCALE))
        b = max(0, int(self.offset + (pos.imag - extent)*SCALE))
        c = min(self.n, ceil(self.offset + (pos.real + extent)*SCALE))
        d = min(self.n, ceil(self.offset + (pos.imag + extent)*SCALE))
        y = np.arange(b, d, dtype='f')[:, None] - self.offset
        x = np.arange(a, c, dtype='f')[None, :] - self.offset
        return self.film[b:d, a:c], (x + 1j*y) / SCALE - pos

    def strand(self, path, thickness, strength, color):
        # Integrate along arc length. Thickness below one texel rolls into
        # the Gaussian footprint of the lens instead of flickering away.
        axis = np.gradient(path)
        norm = 1j * axis / np.maximum(abs(axis), .001)
        radius = np.sqrt(thickness**2 + .09)
        across = np.arange(-ceil(np.max(radius)*SCALE*2.5), ceil(np.max(radius)*SCALE*2.5)+1)[:, None]
        u = across / SCALE / radius
        spots = (path * SCALE + norm*across) + (1+1j)*self.offset
        energy = strength * thickness/radius * abs(axis)*SCALE
        weight = energy * (.76*bell(u, .82) + .5*bell(u+.32, .26) + .09*bell(u, 2.3))
        ix = np.floor(spots.real).astype(int)
        iy = np.floor(spots.imag).astype(int)
        tx, ty = spots.real - ix, spots.imag - iy
        for k, fx in [(0, 1.-tx), (1, tx)]:
            for m, fy in [(0, 1.-ty), (1, ty)]:
                valid = (ix+k >= 0) & (ix+k < self.n) & (iy+m >= 0) & (iy+m < self.n)
                index = (iy[valid] + m, ix[valid] + k)
                np.add.at(self.film, index, tint(color, (weight * fx * fy)[valid]))

    def noise(self, spacing):
        n = max(2, round(self.n / (SCALE * spacing)))
        grid = rand.standard_normal((n, n), dtype='f')
        return np.asarray(Image.fromarray(grid).resize((self.n, self.n), Image.Resampling.BICUBIC))

    def expose(self, atlas, exposure, blur):
        grain = (.115*self.noise(.75) + .128*self.noise(3.) + .141*self.noise(12.))
        film = self.film * (1. + grain[..., None]) * exposure
        source = Image.fromarray((255.*np.clip(np.tanh(film), 0., 1.)).astype('uint8'))
        scatter = np.asarray(source.filter(ImageFilter.GaussianBlur(2.9*SCALE)))
        bloom = np.asarray(source.filter(ImageFilter.GaussianBlur(8.5*SCALE)))
        layer = np.asarray(source.filter(ImageFilter.GaussianBlur(blur*SCALE))).astype('f')
        layer += scatter*.25 + bloom*.11
        x0, y0 = max(self.x, 0), max(self.y, 0)
        x1, y1 = min(self.x+self.n, WIDTH), min(self.y+self.n, HEIGHT)
        part = layer[y0-self.y:y1-self.y, x0-self.x:x1-self.x]
        region = atlas[y0:y1, x0:x1]
        region[:] = np.minimum(255., part+region)


def pennate(specie, pos, angle, length, width, glass, alga, power):
    """Etched shell halves with curved striae and a granular chloroplast."""
    image, p = specie.frame(pos, length + 3.)
    q = p * unit(-angle)
    u = q.real / length
    v = (q.imag - .074 * width * sin(u*4.)) / width
    rho = np.sqrt(u*u + v*v * (1. + .49*u*u))
    face = fade(1.04, .96, rho)
    slope = .48+.52*cos(2.*np.angle(u+1j*v)+2.1)
    groove = (u - .16*u*v*v) * length * 2.6
    striae = (.5 + .5*cos(groove))**2
    inside = .074 + (.04+.37*abs(v))*striae*(.65+.35*cos(v*14.))
    etch = .47*bell(rho-.93, .048) + .23*bell(rho-.79, .033)
    etched = inside*face + etch + .34*bell(v, .09)*face
    image += tint(glass, power*etched*(.61 + .7*slope))
    image += tint(ICE, power*.32*bell(rho-.995, .022)*(slope**2))
    for sign in [-1, 1]:
        core = bell(u-.318*sign, .17) * bell(v+sign*.11, .37)
        image += tint(alga, power*core*(.24+.21*cos(groove*1.13)**2))


def diatoms(atlas, pos, angle, size, count, colors, power, blur):
    """A colony of interlocking diatoms with hollow discs and paired setae."""
    glass, pigment = colors
    obj = Specimen(pos, size*(count*.64+2.6)+19.)
    phase = uniform(-.37, .45)

    def bone(t):
        # Physical position along a curved backbone, in cell lengths.
        curve = (.55*(cos(.72*t+phase)-cos(phase)) + .025*t*t)
        return unit(angle)*size*(t+1j*curve)

    for i in range(count):
        t = i-(count-1)*.5
        wavelength = uniform(0., 6.)
        taper = 1. - .26*abs(t*2./count)**2
        radius = size*.55*taper*uniform(.93,1.04)
        here, nxt = bone(t-.5), bone(t+.5)
        centre = (here+nxt)*.5
        half = abs(nxt-here)*.47
        axis = (nxt-here)/abs(nxt-here)
        image, p = obj.frame(centre, max(half,radius)*2.+6.)
        q = p*np.conj(axis)
        v = q.imag/radius
        projection = np.sqrt(np.clip(1.-v*v, 0., 1.))
        u = (q.real + projection*half*.24)/half
        av = abs(v)
        au = abs(u)
        # Complex silica wall with herringbone perforation, beveled girdle
        # bands, inner septum and warm photosynthetic inclusions.
        outer = (.81+.156*u*u+.029*cos(u*5.+wavelength))
        edge = av-outer
        mask = fade(.046, -.04, edge) * fade(1.04, .96, au)
        ribs = (.5+.5*cos(12.*np.arcsin(np.clip(v,-1.,1.)) + .58*sin(2.2*u)))**3
        ridges = .085 + .168*ribs + .084*cos(15.*u+4.*v)**4
        rim = .36*bell(edge,.057)+.13*bell(edge+.12,.035)
        fascia = .48*bell(au-.969,.05)+.23*bell(au-.79,.04)+.1*bell(u+.14,.134)
        cool = 1.02+.43*cos(v*3.7+1.+wavelength*.19)
        reflect = (mask*(ridges+.19*v*v)+rim*fade(1.08,.98,au)+fascia*fade(.06,-.06,edge))
        image += tint(glass, (reflect*cool+.024*bell(v,1.1)*bell(u,1.35))*taper)
        image += tint(ICE,.32*bell(au-.9,.12)*bell(v+.42,.26)*taper)
        for _ in range(6):
            a,b = uniform(-.57,.57), uniform(-.6,.6)
            nodule = bell(u-a,uniform(.079,.31))*bell(v-b,uniform(.071,.235))
            image += tint(pigment, nodule*uniform(.14,.42)*taper)
        # Silicate setae sweep in the same fluid current but vary in length.
        for flank in [-1.,1.]:
            start = here+axis*(flank*1j*radius*.903)
            theta = uniform(-.33,.12)
            step = uniform(.65,2.02)*size
            a = np.linspace(0,1,ceil(step*6)+2)
            path = start + axis*step*((theta-.12)*a-a*a*.64 + 1j*flank*(a-.47*a*a))
            obj.strand(path,.46-.32*a,.62*(1.-a),glass)
        if i==0:
            for j in range(4):
                a = np.linspace(0,1,370)
                path = here - axis*(size*(a*uniform(1.5,2.55)+1j*((j-1.5)*(.31+.32*a)+.246*sin(a*5.))))
                obj.strand(path,.38-.25*a,.53*(1.-a),glass)
    obj.expose(atlas,power,blur)


def fern(atlas,pos,angle,size,glass,pigment,power,blur,hero=False):
    """A detached, translucent silicate frond, feathered with long valves."""
    obj = Specimen(pos,size*.84+24)

    def stem(t):
        warp = .073*sin(t*6.) + .34*t*t
        if hero:
            warp += .025*sin(t*11.7+.46) - .22*t*t
        return size*unit(angle)*(t + 1j*warp)

    t = np.linspace(-.63,.52,ceil(size*4.))
    shaft = 1.64 if hero else 1.09
    obj.strand(stem(t),shaft-.92*t,.74*fade(-.63,-.32,t)*fade(.54,.41,t),glass)
    if hero:
        glint = .8*fade(-.50,-.34,t)*fade(.48,.27,t)*(.61+.39*sin(t*56.))
        obj.strand(stem(t)+1.07j*unit(angle),.46,glint,ICE)
    for flank in [-1.,1.]:
        count = round(size/(12.4 if hero else 8.3))
        for j in range(count):
            t = (.90*(j+.15)/count)-.4 + uniform(-.007,.007)
            leaf = size*(.027+.218*(sin((t+.4)*pi/.91))**.79)*uniform(.72,1.17)
            theta = np.angle(stem(t+.03)-stem(t))+flank*(1.01-.84*t)*uniform(.84,1.19)
            if hero:
                leaf *= .98+.18*sin(flank*2.+t*8.)
                if (flank<0 and j in (4,8)) or (flank>0 and j in (1,13,14)):
                    leaf *= .31
                theta += .09*cos(t*23.)
            centre = stem(t)+.48*leaf*unit(theta)
            width = leaf*(.105 if hero else .079)+1.
            hues = (1.-t)*glass+t*SKY if hero else glass
            pennate(obj,centre,theta,leaf*.52,width,hues,pigment,uniform(.55,1.15))
            a = np.linspace(0,1,130)
            hair = stem(t)+leaf*unit(theta)*(a*1.29-1j*flank*.116*a*a)
            obj.strand(hair,.23*(1.-.58*a),.47*(1.-a),ICE)
    obj.expose(atlas,power,blur)


def radiolarian(atlas,pos,size,colors,power,blur):
    """A glass skeleton. Project a Fibonacci lattice onto a curved surface."""
    obj = Specimen(pos,size*2.21+13.)
    glass, core = colors
    image, p = obj.frame(0j,size*1.13+4.)
    q = p/size
    x,y = q.real,q.imag
    rho = np.abs(q)
    z = np.sqrt(np.clip(1.-rho*rho,0.,1.))
    count = max(40, round(size*3.36))
    theta = uniform(0,6.3)
    front = np.zeros_like(x)
    second = np.zeros_like(x)
    for i in range(count):
        h = (i+.5)/count
        normal = np.sqrt(1.-h*h)*unit(2.399963*i+theta)
        dot = h*z + x*normal.real + y*normal.imag
        second = np.maximum(second,np.minimum(front,dot))
        front = np.maximum(dot,front)
    lattice = bell((front-second)*count,.276)
    holes = fade(.46,.78,(1.-front)*count)
    edge = bell(rho-.975,.038)
    key = .77+.25*(z-y-x)
    face = (.117+.354*lattice+.14*holes)*fade(1.01,.97,rho)
    image += tint(glass,key*(face+.57*edge+.21*bell(rho-.825,.02)))
    image += tint(ICE,.39*bell(x+.36,.18)*bell(y+.52,.17))
    image += tint(core,.27*bell(rho,.35)+.21*bell(rho-.265,.06))
    for i in range(29):
        frac = i/29
        axis = unit(theta+frac*pi*2+uniform(-.07,.07))
        t = np.linspace(0.,1.,int(size*3+2))
        ray = size*axis*(.87+uniform(.25,1.18)*t+1j*uniform(-.08,.08)*t*t)
        obj.strand(ray,.16+size*.021*(1.-t),.58*(1.-t),glass)
    obj.expose(atlas,power,blur)


def flora(atlas,pos,angle,size,col,power,blur):
    obj = Specimen(pos,size*1.13+17)
    for i in range(7):
        offset = unit(uniform(0.,6.28))*size*uniform(.014,.70)
        length = size*uniform(.115,.31)
        pennate(obj,offset,angle+uniform(-1.1,1.1),length,.297*length,col,AMBER,uniform(.58,1.))
    obj.expose(atlas,power,blur)


def streamer(atlas,pos,angle,length,col,power,blur):
    """Lightly torn ribbons of mucus with diatoms suspended in the strands."""
    obj = Specimen(pos,length*.91+16)
    bend = uniform(-.28,.23)
    frequency = uniform(6.5,9.5)
    phase = uniform(-.7,.7)

    def arch(v, offset):
        a = sin(frequency*v + phase) * .064 + bend*v*v
        width = .067 + .024*sin(v*12.) - .042*cos(v*6.)
        return length*unit(angle)*(v + 1j*(a + width*offset))

    t = np.linspace(-.63,.63,round(length*4.))
    for k in range(22):
        h = uniform(-1.,1.)
        waver = uniform(.05,.27)*cos(uniform(7.,23.)*t+uniform(0.,6.))
        path = arch(t,h+waver)
        strength = fade(uniform(-.62,-.32),-.17,t)*fade(uniform(.25,.61),.17,t)
        strength *= (.63+.37*sin(uniform(-12.,21.)*t+uniform(0.,6.)))
        obj.strand(path, uniform(.12,.39),strength*uniform(.23,.52),col)
    for i in range(9):
        v,h = uniform(-.36,.34),uniform(-.95,.95)
        orient = np.angle(arch(v+.02,h)-arch(v,h))+uniform(-.26,.26)
        l = uniform(3.,.083*length)
        pennate(obj,arch(v,h),orient,l,l*uniform(.14,.33),col,AMBER,uniform(.42,1.27))
    obj.expose(atlas,power,blur)


def atlas():
    scene = np.zeros((HEIGHT,WIDTH,3),dtype='uint8')
    diatoms(scene,-271-188j,-.44,15.,11,(SEA,AMBER),.66,.74)
    flora(scene,-265-59j,-.46,44.,SKY,.59,.61)
    radiolarian(scene,-578+169j,23.,(SKY,ROSE),.57,.73)
    fern(scene,-482-318j,.37,154.,SKY,JADE,.57,1.1)
    radiolarian(scene,-636-16j,12.,(SEA,LILAC),.41,.57)
    flora(scene,-146+257j,.91,52.,JADE,.63,.64)
    # Keep the middle of the pond open for passing swimmers.
    radiolarian(scene,83+41j,17.,(SEA,ROSE),.58,1.01)
    flora(scene,-39-118j,.57,58.,ICE,.35,1.23)
    flora(scene,57+148j,.39,55.,SKY,.39,1.42)
    # The same medium-scale fragments drift beneath the second open area
    # one tile to the right of spawn.
    fern(scene,252-50j,.89,210.,SEA,AMBER,.77,.27)
    radiolarian(scene,332+79j,25.,(SKY,AMBER),.56,.96)
    flora(scene,433-92j,.51,72.,LILAC,.72,.68)
    radiolarian(scene,652-90j,39.,(JADE,AMBER),.83,.27)
    diatoms(scene,720+104j,.48,18.,9,(SKY,JADE),.71,.43)
    fern(scene,530+165j,-1.23,125.,SKY,JADE,.64,.74)
    flora(scene,194+273j,1.81,65.,SEA,.52,.68)
    radiolarian(scene,449+302j,16.,(JADE,LILAC),.61,.8)
    fern(scene,884-221j,2.78,128.,LILAC,JADE,.6,.68)
    flora(scene,899-55j,.7,59.,SEA,.72,.52)
    radiolarian(scene,807+233j,23.,(ICE,ROSE),.47,1.48)
    radiolarian(scene,-867-209j,22.,(LILAC,AMBER),.51,.42)
    fern(scene,-889+35j,-.92,174.,SEA,AMBER,.50,.66)
    flora(scene,-774+217j,.14,54.,SKY,.52,.63)
    flora(scene,322-298j,1.21,72.,JADE,.62,.61)
    streamer(scene,-242+39j,1.3,189.,LILAC,.34,1.19)
    streamer(scene,-460+232j,-.20,167.,SEA,.53,.52)
    streamer(scene,-678-112j,.87,160.,SKY,.34,.69)
    streamer(scene,165-218j,-.32,189.,ICE,.47,.86)
    streamer(scene,513+8j,.74,249.,SEA,.62,.43)
    streamer(scene,813-111j,-.65,218.,SKY,.51,.62)
    streamer(scene,278+173j,2.2,158.,LILAC,.55,.78)
    # The opening specimen crosses the head obliquely and continues on both
    # sides so the displacement inside its curved body is easy to read.
    fern(scene,-384+63j,-1.26,265.,JADE*.71+SEA*.29,AMBER,1.13,.23,hero=True)
    # Fall off smoothly at the atlas seams for repeat sampling.
    rim = fade(0,40,np.arange(40))
    for edges in (scene, scene[::-1], scene.swapaxes(0,1), scene.swapaxes(0,1)[::-1]):
        edges[:40] = edges[:40]*rim[:,None,None]
    return Image.fromarray(scene)


if __name__ == '__main__':
    destination = Path(__file__).resolve().parents[1]/'art'/'plankton.webp'
    atlas().save(destination,quality=98,method=6)
