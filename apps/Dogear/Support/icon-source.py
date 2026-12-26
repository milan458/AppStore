bird='''<g transform="translate(512 512) scale(.88) translate(-534 -512)"><g filter="url(#s)">
<path d="M196 706 L404 546 L470 690 Z" fill="#BFE3E6"/>
<path d="M330 560 L604 404 C628 330 716 304 776 352 C806 376 816 412 808 446 L716 520 C700 668 580 762 430 724 Z" fill="#FFFFFF"/>
<path d="M628 390 L606 270 L748 338 Z" fill="#FFFFFF"/>
<path d="M800 392 L884 424 L806 458 Z" fill="#FFB347"/>
<path d="M322 286 L520 286 L606 372 L586 600 L384 588 Z" fill="#E4F4F5"/>
<path d="M520 286 L606 372 L520 372 Z" fill="#7FC4CB"/></g><circle cx="738" cy="398" r="19" fill="#0B4A57"/></g>'''
def svg(n): 
    return f'''<svg width="{n}" height="{n}" viewBox="0 0 1024 1024" xmlns="http://www.w3.org/2000/svg"><defs><linearGradient id="g" x1="0" y1="0" x2="0.35" y2="1"><stop offset="0" stop-color="#25B3B0"/><stop offset="1" stop-color="#0A5569"/></linearGradient><filter id="s" x="-20%" y="-20%" width="140%" height="140%"><feDropShadow dx="0" dy="12" stdDeviation="14" flood-opacity=".22"/></filter></defs><rect x="100" y="100" width="824" height="824" rx="186" fill="url(#g)" filter="url(#s)"/>{bird}</svg>'''
glyph='<path fill="{c}" fill-rule="evenodd" d="M3.700 2.300h3.900l1.900 1.900v1.900l.7-.4c.2-.5.5-.9.9-1.200L9.900 2.700l2.300 1.100c1.700-.2 3 .9 3.200 2.300l1.600.7-1.600.9-1.700 1.300c-.3 3.400-2.900 5.300-6 4.600L6 13.300.900 15.900l3.300-4.700zM7.500 3.200v1.200h1.200zM12.900 5.700a.65.65 0 1 0 0 1.300.65.65 0 0 0 0-1.300z"/>'
def g(n,c='#000'): return f'<svg width="{n}" height="{n}" viewBox="0 0 18 18" xmlns="http://www.w3.org/2000/svg">{glyph.replace("{c}",c)}</svg>'
import json; json.dump({'icon':{str(n):svg(n) for n in (16,32,64,128,256,512,1024)},'menu':{str(n):g(n) for n in (18,36,54)},'zoom':g(180)},open('final.json','w'))
