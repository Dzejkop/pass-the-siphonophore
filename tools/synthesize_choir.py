"""Render the small Siphonophore sample bank. Python 3, NumPy, no input audio."""
from pathlib import Path
from struct import pack
import numpy as np

OUT = Path(__file__).resolve().parent.parent / "audio"
OUT.mkdir(parents=True, exist_ok=True)
rng = np.random.default_rng(29713)
tau = 2.0*np.pi
sin, exp = np.sin, np.exp
FXRATE = 22050
ROOT = 146.832


def save(name, signal, rate, peak, loop=False):
    sig = signal.copy()
    if loop:
        sig -= sig.mean(axis=0)
    else:
        sig[-int(.065*rate):] *= np.linspace(1, 0, int(.065*rate))**1.5
    sig = sig * peak/np.max(abs(sig))
    noise = rng.triangular(-1, 0, 1, sig.shape)
    audio = np.rint(sig*32766+noise).astype("<i2").tobytes()
    ch = 1 if sig.ndim == 1 else 2
    fmt = pack("<HHIIHH", 1, ch, rate, rate*ch*2, ch*2, 16)
    smpl = pack("<15I", 0,0,round(1e9/rate),60,0,0,0,1,0,0,0,0,len(sig)-1,0,0)
    def chunk(tag, data):
        return tag+pack("<I",len(data))+data
    data = b"WAVE"+chunk(b"fmt ",fmt)+(chunk(b"smpl",smpl) if loop else b"")+chunk(b"data",audio)
    (OUT / (name+".wav")).write_bytes(chunk(b"RIFF",data))
    rms = 10*np.log10((sig*sig).mean())
    print(f"{name:10}  {len(sig)/rate:5.2f}s    {len(data):9} bytes   {rms:5.1f}dB RMS")
    if loop:
        print("  stereo separation",np.corrcoef(sig.T)[0,1],
              "  seam", abs(sig[0]-sig[-1]), "  slope", abs(np.diff(sig,axis=0)).mean(axis=0))
    return sig


def band(n, rate, center, width):
    f = np.fft.rfftfreq(n, 1/rate)
    shaped = np.fft.rfft(rng.standard_normal(n)) * exp(-.5*((f-center)/width)**2)
    shaped[0] = 0.
    sig = np.fft.irfft(shaped, n=n)
    return sig / sig.std()


def pan(signal, x):
    a = np.clip(.5+.5*x,0.,1.)*np.pi*.5
    return np.stack([signal*np.cos(a), signal*sin(a)], axis=1)


def env(t, attack, decay):
    return (1.-exp(-t/attack))*exp(-t/decay)


def space(signal, rate, length, wet, circular=False):
    # Diffuse reflection pattern with high frequencies absorbed first.
    m = round(rate*length)
    t = np.arange(m)/rate
    ir = (.8*band(m,rate,470,330) + .6*band(m,rate,1500,910)*exp(-t*10))
    ir *= env(t,.055,length/4.)*np.minimum(1.,np.maximum(0.,(t-.035)*110))
    for delay, amount in ((.077,.08),(.137,.13),(.238,-.11),(.301,.06)):
        ir[int(delay*rate)] += amount*np.linalg.norm(ir)
    ir /= np.linalg.norm(ir)
    size = len(signal) if circular else len(signal)+m
    tail = np.fft.irfft(np.fft.rfft(signal,size)*np.fft.rfft(ir,size),n=size)[:len(signal)]
    return signal + tail * wet * max(1e-6,signal.std())/max(1e-6,tail.std())


def pad():
    # Every oscillator and all modulators complete an integer number of cycles.
    rate, seconds = 12000, 30
    n = rate*seconds
    t = np.arange(n)/rate
    cycle = t*tau/seconds
    mix = np.zeros((n,2))
    for i,(f,v,p) in enumerate(((76,.19,0),(154,.12,.45),(210,.10,-.4),(495,.039,.6),(720,.024,-.7))):
        stream = band(n,rate,f, f*.48) * (.82+.17*sin(i+cycle*(i+1)))
        mix += pan(v*stream, p+.14*sin(4+i+cycle*2))
    # Low breath, suspended ninths, thirds appearing in waves.
    for i, (interval, value, width, speed) in enumerate((
        (.5,.31,.04,2),(.75,.115,.19,1),(1,.23,.29,2),(1.5,.16,.43,3),
        (2,.101,.36,3),(1.125,.08,.62,2),(1.1892,.115,.61,1),(1.782,.075,.67,2),
        (2.25,.053,.4,3),(3,.035,.4,2),(4.5,.021,.46,2))):
        q = rng.uniform(0.,tau,7)
        env_pad = (.5 + .5*sin(cycle*speed+q[0]))**(1.3+1.4*(i>4))
        env_pad += (.47 if i<4 else .04)+.08*sin(8*cycle+q[4])
        for j in (-1,1):
            freq = ROOT*interval*(1+j*.0014)
            pitch = round(freq*seconds)*cycle + q[1+j]
            pitch += .54*sin(7*cycle+q[2+j])+.21*sin(15*cycle+q[4+j])
            airy = band(n,rate,freq,max(1.,freq*.008))
            tone = sin(pitch) + .125*airy + .037*sin(2*pitch+.2)
            mix += pan(value*tone*env_pad, width*j+.13*sin(cycle+q[6]))
    # Distant creatures and tiny, infrequent bubbles.
    for start, ratio, x, falling in [(2.4,1.5,-.53,1.),(8.8,2.25,.66,-.6),(16.6,1.19,.42,.3),(24.5,1.,-.72,-.47)]:
        a = (t-start)%seconds
        mod = exp(-((a-1.0)/.53)**2)
        f = ROOT*ratio*(1+falling*.046*mod+.002*sin(a*tau*2.7))
        phase = tau*np.cumsum(f)/rate
        call = sin(phase) + .32*sin(phase*2+.3) + .102*sin(phase*3)
        mix += pan(.095*call*env(a,.32,.85),x+.2*sin(a*2))
    for _ in range(25):
        a = (t-rng.uniform(0,seconds))%seconds
        f = rng.uniform(340,1220)
        bubble = sin(tau*f*(a-.008*(1-exp(-a/.025))))
        mix += pan(.064*bubble*env(a,.006,.04), rng.uniform(-.85,.85))
    for i in range(2):
        mix[:,i] = space(mix[:,i],rate,2.4,.33,True)
    return save("tide",mix,rate,.25,True)


def cue(name, seconds):
    sr = FXRATE
    n = round(seconds*sr)
    t = np.arange(n)/sr
    sig = np.zeros(n)
    def bell(offset, degree, amp, decay, attack=.006):
        a = t-offset
        a = np.maximum(a,0)
        f = ROOT*2**(degree/12)
        phase = tau*f*(a-.00041*(1-exp(-a/.024)))
        common = env(a,attack,decay)*amp
        sig[:] += common*(sin(phase) + .20*sin(phase*2.002)*exp(-a*3) + .055*sin(phase*4.105)*exp(-a*9))
        sig[:] += common*.14*sin(phase*.998+.8)
    def drop(offset, start, end, amp=.6, length=.06, attack=.0018):
        a = np.maximum(0,t-offset)
        stretch = length*.47
        phase = tau*(end*a+(start-end)*stretch*(1.-exp(-a/stretch)))
        sig[:] += env(a,attack,length)*amp*(sin(phase)+.17*sin(phase*2.023)*exp(-a*17))
    def air(offset, center, width, amp, attack, length):
        sig[:] += band(n,sr,center,width)*amp*env(np.maximum(0.,t-offset),attack,length)
    wet = .32
    level = .36
    if name=="pulse":
        drop(0.,184.,355.,.5,.036)
        bell(0.,12,.87,.197,.009)
        bell(.039,19,.39,.21,.019)
        bell(.096,31,.123,.135)
        air(0.,900,350,.09,.012,.047)
        level = .305
    if name=="whistle":
        freq = ROOT*(2+.97*(1-exp(-t/.040))+1.02/(1+exp(-(t-.17)/.014))+.023*sin(t*34))
        phase = tau*np.cumsum(freq)/sr
        sig += (sin(phase)+.14*sin(phase*2))*env(t,.018,.25)*(.55+.45*sin(31*t))
        air(0.,610,165,.055,.022,.23)
        bell(.22,31,.115,.14,.03)
        wet = .49
        level = .28
    if name=="detach":
        drop(0.,523.,209.,.35,.049)
        drop(.032,289.,91.,1.,.071)
        drop(.048,1600.,432.,.16,.018)
        drop(.082,310.,676.,.25,.028)
        air(.021,1380,720,.103,.004,.032)
        wet = .22
    if name=="join":
        drop(0.,118.,278.,1.,.057)
        drop(.037,370.,703.,.36,.025)
        bell(.052,12,.59,.23)
        bell(.107,19,.40,.243)
        bell(.173,26,.21,.209)
        air(.022,443,200,.19,.013,.046)
        level = .415
    if name=="toggle":
        drop(.0,210.,730.,.65,.033)
        bell(.006,24,.45,.114)
        bell(.018,31,.2,.091)
        air(.0,1450,620,.075,.003,.022)
        level = .3
    if name=="depth":
        drop(0.,256.,80.,.62,.137,.056)
        air(0.,128,62,.29,.055,.14)
        air(.029,400,238,.223,.03,.09)
        for _ in range(9):
            f = rng.uniform(280,860)
            drop(rng.uniform(0,.2),f*.64,f,.109,.043)
        level = .345
    return save(name,space(sig,sr,min(1.22,seconds),wet),sr,level)


if __name__ == "__main__":
    pad()
    for name, duration in (("pulse",1.04),("whistle",1.05),("detach",.48),("join",1.15),
                          ("toggle",.52),("depth",.83)):
        cue(name,duration)
