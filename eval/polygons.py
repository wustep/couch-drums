"""Generate diagnostic overlay instructions from real per-frame tracker polygons."""
import json
from pathlib import Path
import subprocess
from extract import CENTERS

root = Path('build/r5')
for k,(frame,zones) in enumerate(sorted(json.loads((root/'audit.json').read_text()).items())):
    cmd = ['magick',str(root/f'p-{k*8+4}.png'),'-crop','1534x718+0+0','+repage']
    for zone,(x,y) in zip(zones,CENTERS):
        points = [(round(p['x']*1534),round(p['y']*718)) for p in zone['points']]
        xy = ' '.join(f'{a},{b}' for a,b in points)
        cmd += ['-fill','none','-strokewidth','5','-stroke','black','-draw','polygon '+xy,
                '-strokewidth','2','-stroke','#42f7f2','-draw','polygon '+xy,
                '-stroke','black','-fill','#fff471','-draw',f'circle {x},{y-720} {x+7},{y-720}']
    subprocess.run(cmd+[str(root/f'polygons-{frame}.jpg')],check=True)
