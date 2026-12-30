"""Reproduce local guide sheets and stratified error filmstrips. Never save images under eval."""
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
import csv
from itertools import combinations
import math
import subprocess
import sys

import numpy as np
from PIL import Image, ImageDraw
from r10_data import BUILD, DATA, ROOT, OLD, roster
from round9_summary import write

FPS = 30000/1001
COLORS = ["#ffcc25","#36ffef","#ff89e6"]


def times(r):
    return np.array([float(row.split()[0]) for row in (ROOT/(r["stem"]+"_times.txt")).read_text().splitlines()])


def decode(r, wanted):
    wanted = sorted(set(wanted))
    selection = "+".join(f"eq(n\\,{i})" for i in wanted)
    raw = subprocess.check_output(["ffmpeg","-v","error","-threads","2","-i",ROOT/(r["stem"]+"_mic.mp4"),
        "-an","-vf",f"select={selection},scale=320:180:flags=area","-frames:v",str(len(wanted)),
        "-fps_mode","passthrough","-pix_fmt","rgb24","-f","rawvideo","-"])
    return dict(zip(wanted, np.frombuffer(raw,"u1").reshape(-1,180,320,3)))


def displacement(a, b):
    h,w = a.shape[:2]
    f = np.fft.rfft2(a.mean(2)) * np.conj(np.fft.rfft2(b.mean(2)))
    response = np.fft.irfft2(f/np.maximum(abs(f),1e-6))
    y,x = np.unravel_index(response.argmax(), response.shape)
    return max(min(y,h-y)/h,min(x,w-x)/w)


def separated(zones):
    for a,b in combinations(zones,2):
        x,y,w,h = a["rect"]
        u,v,s,t = b["rect"]
        dx,dy = abs(x+w/2-u-s/2),abs(y+h/2-v-t/2)
        area = max(0,min(x+w,u+s)-max(x,u))*max(0,min(y+h,v+t)-max(y,v))
        if (math.hypot(dx,dy) < .20 or area > .1000001*min(w*h,s*t)
                or (dx<=w/2 and dy<=h/2) or (dx<=s/2 and dy<=t/2)):
            return False
    return True


def tile(r):
    marks = times(r)
    ids = [[round(marks[i-1]*FPS) for a,b in z["guide"] for i in range(a,b+1)] for z in r["zones"]]
    frames = decode(r, sum(ids, []))
    shift = max(displacement(frames[min(frames)],f) for f in frames.values())
    boxed = bool(r["zones"][0]["rect"])
    geom = ("pass" if separated(r["zones"]) else "fail") if boxed else "pending"
    w,h = (176,99) if boxed else (240,135)
    page = Image.new("RGB",(w*max(map(len,ids)),(h+18)*len(ids)))
    d = ImageDraw.Draw(page)
    for j,ns in enumerate(ids):
        y = j*(h+18)
        d.text((2,y+1),f"{r['name']}   {r['zones'][j]['id']}    shift {shift:.3f}    geometry {geom}",fill=COLORS[j])
        for i,n in enumerate(ns):
            page.paste(Image.fromarray(frames[n]).resize((w,h)),(i*w,y+18))
    return page, dict(scene=r["name"],shift=round(shift,5),geometry=geom)


def pages(tiles, per, name):
    for start in range(0,len(tiles),per):
        block = tiles[start:start+per]
        out = Image.new("RGB",(max(t.width for t in block),sum(t.height for t in block)))
        y=0
        for t in block:
            out.paste(t,(0,y))
            y+=t.height
        out.save(BUILD/f"{name}-{start}.jpg",quality=94)


def audit_counts():
    """Context flags overlap. Preserve each scene instead of adding their totals."""
    with (DATA/"old-screen.csv").open() as f:
        screen = {r["scene"]: r for r in csv.DictReader(f)}
    rows = []
    for index, record in enumerate(OLD):
        name = record["name"]
        with (BUILD/"trace"/(name+".csv")).open() as f:
            counts = Counter(r["kind"] for r in csv.DictReader(f))
        rows.append(dict(part="fixed" if index < 22 else "blind", scene=name,
                         decision=screen[name]["decision"], geometry=screen[name]["geometry"],
                         wrong_zone=counts["zone"], extra_crossing=counts["extra"]))
    return rows


def sample():
    result=[]
    for part,records,counts in [("fixed",OLD[:22],(127,103)),("blind",OLD[22:],(95,61))]:
        for kind,count in zip(["zone","extra"],counts):
            cases=[]
            for r in records:
                with (BUILD/"trace"/(r["name"]+".csv")).open() as f:
                    cases.extend(dict(part=part,scene=r["name"],**x) for x in csv.DictReader(f) if x["kind"]==kind)
            if len(cases)!=count:
                raise ValueError("R9 counts disagree")
            for j in range(12):
                result.append(cases[int((j+.5)*count/12)])
    return result


def strip(pair, records=OLD):
    i,e = pair
    r = next(r for r in records if r["name"]==e["scene"])
    t = float(e["time"])
    ids = [round(t*FPS)+k for k in [-2,-1,0,1,2]]
    frames = decode(r,ids)
    marks = times(r)
    near = marks[np.argmin(abs(marks-t))]
    shift = max(displacement(frames[ids[0]],f) for f in frames.values())
    e.update(nearest_ms=round((t-near)*1000,1),shift=round(shift,5))
    page = Image.new("RGB",(1500,176))
    d = ImageDraw.Draw(page)
    d.text((6,1),f"{i+1:02} {e['scene']} {t:.4f} {e['kind']} {e['reference']} > {e['prediction']}   bg {shift:.3f}  mark delta {e['nearest_ms']} ms",fill="white")
    for j,z in enumerate(r["zones"]):
        d.text((530+110*j,1),z["id"],fill=COLORS[j])
    w,h=240,135
    for k,n in enumerate(ids):
        if n not in frames:
            d.text((k*w+8,60),"End of recording",fill="white")
            continue
        page.paste(Image.fromarray(frames[n]).resize((w,h)),(k*w,21))
        if k==2:
            for j,z in enumerate(r["zones"]):
                x,y,a,b=z["rect"]
                d.rectangle((k*w+x*w,21+y*h,k*w+(x+a)*w,21+(y+b)*h),outline=COLORS[j])
    raw = subprocess.check_output(["ffmpeg","-v","error","-ss",str(t-.15),"-i",ROOT/(r["stem"]+"_mic.wav"),
        "-t","0.300","-af","pan=mono|c0=c0","-f","f32le","-"])
    pcm = np.frombuffer(raw,"<f4")
    d.text((1204,1),"±150 ms    cyan mark    red crossing",fill="white")
    for j in range(300):
        a=pcm[96*j:96*(j+1)]/max(.0001,np.max(abs(pcm)))
        if len(a):
            d.line((1200+j,89-64*max(a),1200+j,89-64*min(a)),fill="#d2d2d2")
    for m in marks:
        if abs(m-t)<.15:
            x=1350+round((m-t)*1000)
            d.line((x,19,x,158),fill="cyan",width=2)
    x=1350+round((float(e["crossing"])-t)*1000)
    d.line((x,19,x,158),fill="red")
    return page


if __name__ == "__main__":
    stage=sys.argv[1]
    with ThreadPoolExecutor(4) as pool:
        if stage=="audit":
            entries=sample()
            write(BUILD/"audit-counts.csv", audit_counts())
            pages(list(pool.map(strip,enumerate(entries))),6,"audit")
            write(BUILD/"audit.csv",entries)
        elif stage in ("old","guide"):
            tiles,rows=zip(*pool.map(tile,OLD if stage=="old" else roster()))
            pages(tiles,5 if stage=="old" else 4,stage)
            write(BUILD/(stage+".csv"),rows)
