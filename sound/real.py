"""The sounds of Last Light from one recording:   uv run --with numpy python sound/real.py   (needs ffmpeg)
real/gw150914.wav  two black holes merging, 14 September 2015, as LIGO Hanford heard it, raised by 400 Hz
  https://gwosc.org/GW150914data/GW150914_H1_shifted.wav   CC BY 4.0: credit the Gravitational Wave Open Science Center
low    it eight times slower and lower still, a loop.   hit  slower again, dying away.
birth  the merger itself, eight times slower.
wall   the detector at five speeds at once: a roar with no top, 1/5 under 60 Hz, 1/3 to 150, 2/5 to 500.
rise   a Shepard tone: eight copies an octave apart, each speeding up to exactly the next one's pace over one loop, under
       a fixed bell of loudness. It climbs and never arrives."""
import os, subprocess, wave
import numpy as np
SR = 32000
H = os.path.dirname(os.path.abspath(__file__))

def load(f):
    raw = subprocess.run(['ffmpeg', '-v', 'error', '-i', os.path.join(H, 'real', f), '-f', 'f32le', '-ac', '2', '-ar', str(SR), '-'], capture_output=True, check=True).stdout
    return np.frombuffer(raw, '<f4').reshape(-1, 2).astype(float)
def at(x, pos):                                         # read a circular sound at fractional places
    i = np.floor(pos).astype(int); f = (pos - i)[:, None]; n = len(x)
    return x[i % n] * (1 - f) + x[(i + 1) % n] * f
def ring(x, fade):                                      # bend the end into the beginning
    n = int(SR * fade); w = np.sqrt(np.linspace(0, 1, n))[:, None]
    y = x[:-n].copy(); y[:n] = y[:n] * w + x[-n:] * w[::-1]; return y
def band(x, lo, hi):
    f = np.fft.rfftfreq(len(x), 1 / SR)[:, None]
    m = 1 / (1 + (np.maximum(f, 1e-3) / hi) ** 8) * (1 - 1 / (1 + (f / lo) ** 6))
    return np.fft.irfft(np.fft.rfft(x, axis=0) * m, len(x), axis=0)
def save(name, x, peak=.9):
    x = x / np.abs(x).max() * peak
    with wave.open(os.path.join(H, name + '.wav'), 'wb') as w:
        w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR); w.writeframes((x * 32767).astype('<i2').tobytes())

# 3.6 s of the detector, twice slower on each side, not in step
q = load('gw150914.wav')[int(SR * .3):int(SR * 3.9)]
k = np.arange(int(len(q) * 4 - 8))
p = ring(np.stack([at(q[:, :1], k / 4)[:, 0], at(q[::-1, 1:], k / 4)[:, 0]], 1), 1.5)
p /= np.sqrt((p ** 2).mean())
up = 2.0              # LIGO comes out an octave under what a laptop can play
slow = lambda rate, s, start=0.0: at(p, start * SR + np.arange(int(SR * s)) * rate)

save('low', ring(np.tanh(.5 * band(slow(.25 * up, 44), 16, 260)), 4))

t = np.arange(int(SR * 16)) / SR
hit = np.tanh(1.3 * (slow(.36 * up, 16, 2.6) * np.exp(-t * .28)[:, None] + .8 * slow(.18 * up, 16, 14) * np.exp(-t * .16)[:, None]))
save('hit', band(hit, 16, 2400) * (np.minimum(1, t / .02) * np.minimum(1, (16 - t) / 4))[:, None])

n = int(SR * 20)
roar = sum(w * at(p, k0 * SR + np.arange(n + 3 * SR) * v) for v, w, k0 in ((.5, 1, 0), (1, 1, 3), (1.9, 1, 7), (3.3, .8, 2), (5.6, .6, 9)))
roar = ring(roar, 3)
f = np.fft.rfftfreq(len(roar), 1 / SR); X = np.fft.rfft(roar, axis=0)
for lo, hi, share in ((18, 60, .21), (60, 150, .34), (150, 500, .38), (500, 2600, .07)):
    k = (f >= lo) & (f < hi); X[k] *= np.sqrt(share / (np.abs(X[k]) ** 2).sum())
X[(f < 18) | (f >= 2600)] = 0
roar = np.fft.irfft(X, len(roar), axis=0); roar /= np.sqrt((roar ** 2).mean())
m = np.arange(len(roar)) / len(roar) * 2 * np.pi
roar *= (1 + .16 * np.sin(29 * m) + .13 * np.sin(47 * m + 1) + .10 * np.sin(83 * m + 2))[:, None]
save('wall', np.tanh(.62 * roar))

g = load('gw150914.wav')
s = 5.6; pos = (2.115 - s / 2 / 8) * SR + np.arange(int(SR * s)) / 8
u = np.linspace(-1, 1, len(pos))
save('birth', at(g, pos) * np.exp(-(u / .42) ** 2)[:, None])

s, n = 18.0, 8
u = np.arange(int(SR * s)) / SR / s
out, start = np.zeros((len(u), 2)), 0.0
for i in range(n):
    r = 2.0 ** (i - 5)                                  # paces from 1/32 to 8
    o = i + u
    loud = np.exp(-((o - 3.9) / 1.55) ** 2) * np.minimum(1, o) * np.minimum(1, n - o)
    out += at(p, start + r * s / np.log(2) * (2 ** u - 1) * SR) * loud[:, None]
    start += r * s / np.log(2) * SR                     # the next copy begins where this one ends
save('rise', np.tanh(.55 * out))
