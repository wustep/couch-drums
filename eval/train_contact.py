"""Causal, dilated contact heatmap model. Run from repo root with numpy and PyTorch."""
import argparse
import base64
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import subprocess
import textwrap

import numpy as np

from r10_data import BUILD, ROOT, training
from r9_data import DATA, membership
from train_impacts import opportunities

H, W = 24, 40
SHAPES = [(8,32,1),(32,32,1),(32,32,2),(32,32,3),(32,32,4),(32,16,1)]


def features(frames):
    a,b,c,d = frames.astype(np.float32)
    # Current, 33, 100 and 200 ms. Split each temporal difference by
    # polarity before spatial pooling, preserving motion of thin edges.
    raw = np.stack([a-b,a-c,b-c,c-d])
    planes = np.clip(np.concatenate((raw,-raw))-6,0,80)
    y = (np.arange(H)*180+H-1)//H
    cells = np.add.reduceat(planes,y,axis=1).reshape(8,H,W,8).sum(-1)
    mass = (cells[:4]+cells[4:]).sum(axis=(1,2),keepdims=True)
    return np.sqrt(cells*(H*W)/np.maximum(1,np.tile(mass,(2,1,1))))


def decode(stem):
    path = BUILD/"maps"/(stem+".npy")
    if path.exists():
        return np.load(path)
    t = np.array(list(opportunities(stem)))[:,None,None] + np.array([-2,-1,0,1])[None,:,None]
    indices = np.maximum(0, t-np.array([0,1,3,6]))
    wanted, inv = np.unique(indices,return_inverse=True)
    select = "+".join(f"eq(n\\,{n})" for n in wanted)
    raw = subprocess.check_output(["ffmpeg","-v","error","-threads","2","-i",ROOT/(stem+"_mic.mp4"),
        "-an","-vf",f"select={select},scale=320:180:flags=area","-frames:v",str(len(wanted)),
        "-fps_mode","passthrough","-pix_fmt","gray","-f","rawvideo","-"])
    frames = np.frombuffer(raw,"u1").reshape(len(wanted),180,320)
    result = np.array([[features(frames[i]) for i in sample] for sample in inv.reshape(indices.shape)])
    np.save(path,result)
    return result


def examples():
    (BUILD/"maps").mkdir(exist_ok=True,parents=True)
    labels = dict(zip(membership()[0],(DATA/"contacts.txt").read_text().splitlines(),strict=True))
    stems = training()
    x,y = [],[]
    with ThreadPoolExecutor(5) as pool:
        for stem, data in zip(stems,pool.map(decode,stems)):
            for label,images in zip(labels[stem].split(),data,strict=True):
                if label=="----":
                    continue
                u,v = int(label[:2])*W/100,int(label[2:])*H/100
                dist = (np.arange(W)+.5-u)**2 + (np.arange(H)[:,None]+.5-v)**2
                heat = np.exp(-dist/(2*1.65**2))
                for frame in images:
                    x.append(frame)
                    y.append(heat/heat.sum())
    print(len(stems),"takes",len(x)//4,"points",len(x),"examples",flush=True)
    return np.array(x,"f"),np.array(y,"f")


def train(x,y,device):
    import torch
    from torch import nn
    import torch.nn.functional as F
    torch.manual_seed(1037)
    torch.set_num_threads(4)
    layers = []
    for i,o,d in SHAPES:
        layers += [nn.Conv2d(i,o,3,dilation=d,padding=d,bias=False),nn.BatchNorm2d(o),nn.ReLU()]
    model = nn.Sequential(*layers,nn.Conv2d(16,1,1,bias=False)).to(device)
    print(torch.__version__,device,sum(p.numel() for p in model.parameters()),flush=True)
    opt = torch.optim.AdamW(model.parameters(),lr=.002,weight_decay=.025)
    steps = 1300
    schedule = torch.optim.lr_scheduler.OneCycleLR(opt,.003,steps,pct_start=.09)
    x,y = torch.tensor(x,device=device),torch.tensor(y[:,None],device=device)
    for step in range(steps):
        # Resample labels and maps together. Reflections, scale, small
        # rotations, translation, polarity reversal and channel gain jitter.
        count = 32
        ids = torch.randint(len(x)//4,(count,))*4 + torch.multinomial(torch.tensor([1.,2.,5.,2.]),count,True)
        aug = torch.rand(count,6)
        scale = .8+.4*aug[:,0]
        sign = torch.where(aug[:,1]>.5,1.,-1.)
        angle = (aug[:,2]-.5)*.54
        c,s = angle.cos()*scale,angle.sin()*scale
        transform = torch.stack((c*sign,s*H/W,(aug[:,3]-.5)*.22,-s*sign*W/H,c,(aug[:,4]-.5)*.28),1)
        grid = F.affine_grid(transform.reshape(-1,2,3).to(device),(count,1,H,W),align_corners=False)
        sample = F.grid_sample(torch.cat((x[ids],y[ids]),1),grid,align_corners=False)
        a,b = sample[:,:8],sample[:,8].flatten(1)
        a = torch.where((aug[:,5]>.5).to(device)[:,None,None,None],a,a.roll(4,1))
        a = a*(.8+.4*torch.rand(count,8,1,1).to(device))
        b = b/b.sum(1,keepdim=True).clamp_min(.35)
        out = model(a).flatten(1)
        loss = -(out.log_softmax(1)*b).sum(1).mean()
        opt.zero_grad(set_to_none=True)
        loss.backward()
        torch.nn.utils.clip_grad_norm_(model.parameters(),2.)
        opt.step()
        schedule.step()
        if step%100==0 or step==steps-1:
            print(step,float(loss.detach()),flush=True)
    return model.eval().cpu()


def export(model,dest):
    import torch
    weights = []
    for i in range(0,len(model)-1,3):
        conv = torch.nn.utils.fuse_conv_bn_eval(model[i],model[i+1])
        weights.extend([conv.weight.permute(2,3,1,0).detach().numpy().flatten(),conv.bias.detach().numpy()])
    weights.append(model[-1].weight.detach().numpy().flatten())
    values = np.concatenate(weights).astype("<f2")
    if not np.isfinite(values).all():
        raise ValueError("invalid weights")
    data = base64.b64encode(values.tobytes()).decode()
    source = '''// Generated by eval/train_contact.py. Owens et al., Greatest Hits, CC BY 4.0.
// Folded convolutions in [y, x, input, output] order, little-endian binary16.
import Foundation

enum ContactNetworkWeights {
    static let values: [Float] = {
        let encoded = """
'''
    source += textwrap.indent("\n".join(textwrap.wrap(data,112)),"        ")
    source += '''
        """
        let bytes = Data(base64Encoded: encoded, options: .ignoreUnknownCharacters)!
        return bytes.withUnsafeBytes { raw in
            stride(from: 0, to: raw.count, by: 2).map {
                #if arch(x86_64)
                // The Intel Apple SDK lacks Swift.Float16. Export rejects non-finite weights.
                let bits = raw.loadUnaligned(fromByteOffset: $0, as: UInt16.self)
                let exponent = Int(bits >> 10 & 31)
                let significand = Int(bits & 1023) + (exponent == 0 ? 0 : 1024)
                return Float(sign: bits & 32768 == 0 ? .plus : .minus,
                             exponent: max(1, exponent) - 25, significand: Float(significand))
                #else
                Float(Float16(bitPattern: raw.loadUnaligned(fromByteOffset: $0, as: UInt16.self)))
                #endif
            }
        }
    }()
}
'''
    dest.write_text(source)
    # Fixture uses all channels and exercises boundaries and dilation.
    z = torch.arange(H*W*8).reshape(1,H,W,8).permute(0,3,1,2)
    z = ((z*37+11)%103).float()/53
    with torch.no_grad():
        for i in range(0,len(model)-1,3):
            conv = torch.nn.utils.fuse_conv_bn_eval(model[i],model[i+1])
            z = conv.half().float()(z).relu()
        p = model[-1].half().float()(z).flatten().softmax(0)
        print("export",len(values),"parity",p.argmax().item(),p.max().item(),p[:4].tolist())


if __name__=="__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache-only",action="store_true")
    parser.add_argument("--device",default="cpu",choices=["cpu","mps"])
    parser.add_argument("--out",type=Path,default=Path("Sources/CouchDrumsCore/ContactNetworkWeights.swift"))
    args = parser.parse_args()
    x,y = examples()
    if not args.cache_only:
        export(train(x,y,args.device),args.out)
