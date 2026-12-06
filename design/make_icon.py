import sys
def svg(variant):
    if variant == "light":
        bg = '<linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#FFA23A"/><stop offset="1" stop-color="#FF2D6F"/></linearGradient>'
        fill = 'url(#g)'; fg = '#FFFFFF'; accent = 'rgba(255,255,255,0.55)'
    elif variant == "dark":
        bg = '<linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#2A1A12"/><stop offset="1" stop-color="#140A10"/></linearGradient><linearGradient id="f" gradientUnits="userSpaceOnUse" x1="180" y1="420" x2="860" y2="800"><stop offset="0" stop-color="#FFA23A"/><stop offset="1" stop-color="#FF2D6F"/></linearGradient>'
        fill = 'url(#g)'; fg = 'url(#f)'; accent = 'rgba(255,140,80,0.45)'
    else:  # tinted : niveaux de gris sur fond noir
        bg = ''
        fill = '#000000'; fg = '#FFFFFF'; accent = 'rgba(255,255,255,0.45)'
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
<defs>{bg}</defs>
<rect width="1024" height="1024" fill="{fill}"/>
<!-- flèches haut / bas -->
<g fill="none" stroke="{accent}" stroke-width="34" stroke-linecap="round" stroke-linejoin="round">
  <polyline points="232,300 300,232 368,300"/>
  <polyline points="232,392 300,460 368,392"/>
</g>
<!-- sol -->
<line x1="150" y1="790" x2="874" y2="790" stroke="{accent}" stroke-width="30" stroke-linecap="round"/>
<!-- silhouette en pompe, tournée vers la droite -->
<g fill="none" stroke="{fg}" stroke-linecap="round" stroke-linejoin="round">
  <line x1="190" y1="728" x2="664" y2="540" stroke-width="88"/>
  <polyline points="664,540 702,640 696,730" stroke-width="70"/>
</g>
<circle cx="778" cy="478" r="74" fill="{fg}"/>
</svg>'''
for v in ["light","dark","tinted"]:
    open(f"{v}.svg","w").write(svg(v))
