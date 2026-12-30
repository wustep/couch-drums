"""Train a shared small fully convolutional point localizer on independent Greatest Hits takes.

Each row in contacts.txt corresponds to the same row of training.txt. For
each of the two most frequent hit materials (stable ties), use the strikes
at zero-based indices n//4 and 3*n//4. Each XXYY pair is a manually estimated
contact as a percentage of the guide image. ---- indicates an unclear point.
Only training movies and annotations are decoded. Original media stays local.
"""
import argparse
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import subprocess

import numpy as np

from r9_data import DATA, BUILD, ROOT, membership

H, W, C, K = 12, 20, 4, 7
CELLS = W*H


def opportunities(stem):
    rows = [line.split() for line in (ROOT/(stem+"_times.txt")).read_text().splitlines()]
    counts = Counter(m for _, m, a, _ in rows if a == "hit" and m != "None")
    for material, _ in counts.most_common(2):
        times = [float(t) for t, m, a, _ in rows if m == material and a == "hit"]
        for j in (len(times)//4, 3*len(times)//4):
            yield int(times[j]*30000/1001)


def maps(frames):
    # 0, 33, 100 and 200 ms ago. Match the live 20x12 area sums exactly.
    a, b, c, d = frames.astype(np.float32)
    channels = np.stack([np.clip(abs(x-y)-6, 0, 80) for x, y in ((a,b), (a,c), (b,d), (a,d))])
    sums = channels.reshape(C, H, 15, W, 16).sum(axis=(2, 4))
    return np.sqrt(sums * CELLS / np.maximum(1, sums.sum(axis=(1, 2), keepdims=True))).transpose(1, 2, 0)


def decode(stem):
    cache = BUILD/"points"/(stem+".npy")
    if cache.exists():
        return np.load(cache)
    indices = np.array(list(opportunities(stem)))[:, None, None] + np.array([-2, -1, 0, 1])[None, :, None]
    indices = np.maximum(0, indices - np.array([0, 1, 3, 6]))
    wanted, inverse = np.unique(indices, return_inverse=True)
    select = "+".join(f"eq(n\\,{n})" for n in wanted)
    data = subprocess.check_output([
        "ffmpeg", "-v", "error", "-threads", "2", "-i", ROOT/(stem+"_mic.mp4"), "-an", "-vf",
        "select="+select+",scale=320:180:flags=area", "-frames:v", str(len(wanted)), "-fps_mode", "passthrough",
        "-pix_fmt", "gray", "-f", "rawvideo", "-"])
    frames = np.frombuffer(data, "u1").reshape(len(wanted), 180, 320)
    result = np.array([[maps(frames[t]) for t in sample] for sample in inverse.reshape(indices.shape)])
    np.save(cache, result)
    return result


def patches(x):
    r = K//2
    padded = np.pad(x, ((0,0), (r,r), (r,r), (0,0)))
    view = np.lib.stride_tricks.sliding_window_view(padded, (K,K), axis=(1,2))
    return np.ascontiguousarray(view.transpose(0,1,2,4,5,3).reshape(len(x), CELLS, -1))


def inputs(stems, points):
    x, y = [], []
    with ThreadPoolExecutor(5) as pool:
        for video, labels in zip(pool.map(decode, stems), points):
            for features, label in zip(video, labels.split(), strict=True):
                if label == "----":
                    continue
                u, v = int(label[:2])*W/100, int(label[2:])*H/100
                dist = (np.arange(W)+.5-u)**2 + (np.arange(H)[:, None]+.5-v)**2
                heat = np.exp(-dist/(2*1.12**2))
                for image in features:
                    x.append(image)
                    y.append(heat/heat.sum())
    return np.array(x, "f"), np.array(y, "f")


# Accelerate can leave stale floating-point flags after matmul. Check the actual arrays.
@np.errstate(invalid='ignore', divide='ignore', over='ignore')
def fit(x, y):
    x = patches(np.concatenate([x, x[:, :, ::-1]]))
    y = np.concatenate([y, y[:, :, ::-1]]).reshape(-1, CELLS)
    rng = np.random.default_rng(913)
    hidden = 16
    weights = [rng.normal(0, .07, (C*K*K, hidden)).astype("f"), np.zeros(hidden, "f"),
               rng.normal(0, .14, (hidden, 1)).astype("f")]
    first, second = [np.zeros_like(w) for w in weights], [np.zeros_like(w) for w in weights]
    # Translation-equivariant 7x7 convolution, ReLU, 1x1 convolution,
    # spatial softmax. Only the three small arrays are shipped.
    for step in range(1, 801):
        ids = rng.integers(0, len(x), 32)
        a = x[ids].reshape(-1, C*K*K)
        h = np.maximum(0, a @ weights[0] + weights[1])
        z = (h @ weights[2]).reshape(-1, CELLS)
        probabilities = np.exp(z-z.max(1, keepdims=True))
        probabilities /= probabilities.sum(1, keepdims=True)
        dz = (probabilities-y[ids]).reshape(-1, 1)/len(ids)
        dh = (dz @ weights[2].T)*(h > 0)
        for i, gradient in enumerate([a.T @ dh, dh.sum(0), h.T @ dz]):
            if not np.isfinite(gradient).all():
                raise ArithmeticError("Non-finite training gradient")
            gradient += .0015 * weights[i]
            first[i] = .9*first[i] + .1*gradient
            second[i] = .999*second[i] + .001*gradient**2
            rate = (.004 if step < 600 else .001)*np.sqrt(1-.999**step)/(1-.9**step)
            weights[i] -= rate*first[i]/(np.sqrt(second[i])+1e-8)
    if not all(np.isfinite(w).all() for w in weights):
        raise ArithmeticError("Non-finite weights")
    return weights


def export(weights, dest):
    text = "// Generated by eval/train_impacts.py from credited Greatest Hits training takes.\n"
    text += "enum ImpactWeights {\n"
    for key, matrix in zip(("kernel", "bias", "output"), weights):
        text += f"    static let {key}: [Float] = [\n"
        values = matrix.flatten()
        for i in range(0, len(values), 8):
            text += "        " + ", ".join(f"{v:.7g}" for v in values[i:i+8]) + ",\n"
        text += "    ]\n"
    dest.write_text(text+"}\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache-only", action="store_true")
    parser.add_argument("--out", type=Path, default=Path("Sources/CouchDrumsCore/ImpactWeights.swift"))
    args = parser.parse_args()
    train, _ = membership()
    (BUILD/"points").mkdir(parents=True, exist_ok=True)
    if args.cache_only:
        with ThreadPoolExecutor(5) as pool:
            list(pool.map(decode, (s for s in train if (ROOT/(s+"_mic.mp4")).exists())))
    else:
        coords = (DATA/"contacts.txt").read_text().splitlines()
        if len(coords) != len(train) or any(len(row.split()) != 4 for row in coords):
            raise ValueError("Incomplete contact annotations")
        x, y = inputs(train, coords)
        print(len(train), "takes,", len(x)//4, "points,", len(x), "temporal examples before flips", flush=True)
        export(fit(x, y), args.out)
