import math, sys, random
out = sys.argv[1]
S = 1024; cx = 512
moon_cy, moon_r = 392, 168
horizon = 618
random.seed(7)

# Moonlight on the water, drawn as a waveform: each row is a bright capsule
# whose width follows a pulsing envelope, with small glints to its sides.
rows = []
y = horizon + 26; i = 0; h = 20.0
amps = [1.0, 0.72, 0.9, 0.55, 0.8, 0.6, 0.68, 0.42, 0.56, 0.36, 0.44, 0.3]
while y < 990 and i < len(amps):
    t = (y - horizon) / (990 - horizon)
    w = 2 * moon_r * 1.05 * amps[i] * (1 - 0.35 * t)
    op = 1.0 - 0.75 * t
    rows.append(f'<rect x="{cx-w/2:.1f}" y="{y:.1f}" width="{w:.1f}" height="{h:.1f}" rx="{h/2:.1f}" fill="url(#glint)" opacity="{op:.2f}"/>')
    # side glints
    for side in (-1, 1):
        if random.random() < 0.7:
            gw = random.uniform(18, 46) * (1 - 0.4 * t)
            off = w / 2 + random.uniform(16, 34)
            gx = cx + side * (off + gw / 2) - gw / 2
            rows.append(f'<rect x="{gx:.1f}" y="{y + h*0.25:.1f}" width="{gw:.1f}" height="{h*0.5:.1f}" rx="{h*0.25:.1f}" fill="#CFFAF5" opacity="{op*0.55:.2f}"/>')
    y += h + 13 + i * 1.6
    h = max(9.0, h * 0.9)
    i += 1

stars = []
for _ in range(16):
    sx, sy = random.uniform(70, 954), random.uniform(60, horizon - 90)
    if math.hypot(sx - cx, sy - moon_cy) < moon_r + 110: continue
    r = random.choice([1.6, 2.0, 2.4, 3.0])
    stars.append(f'<circle cx="{sx:.0f}" cy="{sy:.0f}" r="{r}" fill="#E8FFFC" opacity="{random.uniform(0.35,0.8):.2f}"/>')

svg = f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {S} {S}" width="{S}" height="{S}">
  <defs>
    <linearGradient id="sky" x1="0" y1="0" x2="0" y2="{horizon}" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#062B36"/>
      <stop offset="0.6" stop-color="#0C4B59"/>
      <stop offset="1" stop-color="#17707A"/>
    </linearGradient>
    <linearGradient id="sea" x1="0" y1="{horizon}" x2="0" y2="{S}" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#0A3B47"/>
      <stop offset="1" stop-color="#021219"/>
    </linearGradient>
    <radialGradient id="halo" cx="{cx}" cy="{moon_cy}" r="470" gradientUnits="userSpaceOnUse">
      <stop offset="0.3" stop-color="#9BF3EC" stop-opacity="0.42"/>
      <stop offset="0.55" stop-color="#4CC9C8" stop-opacity="0.14"/>
      <stop offset="1" stop-color="#4CC9C8" stop-opacity="0"/>
    </radialGradient>
    <radialGradient id="seaglow" cx="{cx}" cy="{horizon}" r="420" gradientUnits="userSpaceOnUse" gradientTransform="translate(0 {horizon}) scale(1 0.55) translate(0 -{horizon})">
      <stop offset="0" stop-color="#7FE6E0" stop-opacity="0.32"/>
      <stop offset="1" stop-color="#7FE6E0" stop-opacity="0"/>
    </radialGradient>
    <radialGradient id="moon" cx="0.4" cy="0.36" r="0.75">
      <stop offset="0" stop-color="#FFFFFF"/>
      <stop offset="0.65" stop-color="#EEFDFB"/>
      <stop offset="1" stop-color="#BDEFEA"/>
    </radialGradient>
    <linearGradient id="glint" x1="0" y1="0" x2="1" y2="0">
      <stop offset="0" stop-color="#A8F5EF" stop-opacity="0.2"/>
      <stop offset="0.5" stop-color="#FFFFFF"/>
      <stop offset="1" stop-color="#A8F5EF" stop-opacity="0.2"/>
    </linearGradient>
  </defs>
  <rect width="{S}" height="{horizon}" fill="url(#sky)"/>
  <rect y="{horizon}" width="{S}" height="{S-horizon}" fill="url(#sea)"/>
  {''.join(stars)}
  <rect width="{S}" height="{horizon}" fill="url(#halo)"/>
  <circle cx="{cx}" cy="{moon_cy}" r="{moon_r}" fill="url(#moon)"/>
  <rect y="{horizon}" width="{S}" height="{S-horizon}" fill="url(#seaglow)"/>
  <rect y="{horizon-1}" width="{S}" height="2" fill="#A6F0EA" opacity="0.5"/>
  {''.join(rows)}
</svg>
'''
open(out, "w").write(svg)
