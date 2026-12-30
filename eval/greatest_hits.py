"""Fetch selected CC BY 4.0 microphone originals, never the denoised tracks.
Owens et al., Visually Indicated Sounds (CVPR 2016), https://andrewowens.com/vis/
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
import io
from pathlib import Path
import struct
import subprocess
import zipfile
import zlib

URL = "https://web.eecs.umich.edu/~ahowens/vis/vis-data.zip"
ROOT = Path("build/eval-media/vis-data")
SIZE = 53835731271
TAKES = ["2015-10-02-11-26-31-178", "2015-09-18-04-24-32-123", "2015-03-25-00-54-04"]


class Tail(io.BytesIO):
    """Present just the ZIP64 central directory at the archive's original offsets."""
    def __init__(self, data):
        super().__init__(data)
        self.start = SIZE - len(data)

    def seek(self, pos, whence=0):
        return super().seek(pos - self.start if whence == 0 else pos, whence) + self.start

    def tell(self):
        return super().tell() + self.start


def fetch(start, count):
    data = subprocess.check_output(["curl", "-L", "-fsS", "--retry", "2", "--max-time", "180",
                                    "--max-filesize", str(count), "--range", f"{start}-{start+count-1}", URL])
    if len(data) != count:
        raise ValueError("Unexpected range response")
    return data


def extract(entry, dest, *, cached=None):
    if dest.exists() and zlib.crc32(dest.read_bytes()) == entry.CRC:
        return
    print(dest, entry.header_offset, entry.compress_size, flush=True)
    data = (cached.read_bytes() if cached is not None and cached.exists()
            else fetch(entry.header_offset, entry.compress_size + 256))
    if not data.startswith(b'PK\x03\x04') or entry.compress_type != zipfile.ZIP_DEFLATED:
        raise ValueError("Unexpected archive member")
    n, m = struct.unpack_from("<HH", data, 26)
    begin = 30 + n + m
    if data[30:30+n].decode() != entry.filename:
        raise ValueError("Unexpected filename")
    content = zlib.decompress(data[begin:begin+entry.compress_size], -15)
    if len(content) != entry.file_size or zlib.crc32(content) != entry.CRC:
        raise ValueError("Corrupt member")
    dest.write_bytes(content)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--scenes", action="store_true", help="Get Round 7 splits and the bins diagnostic")
    parser.add_argument("--fresh", action="store_true", help="Get the frozen Round 8 takes")
    args = parser.parse_args()
    takes = TAKES
    if args.scenes:
        scenes = json.loads(Path("eval/scenes.json").read_text())
        takes = [s["stem"] for s in scenes] + [TAKES[1]]
    if args.fresh:
        fresh = json.loads(Path("eval/r8/scenes.json").read_text())
        takes = (takes if args.scenes else []) + [s["stem"] for s in fresh]
    ROOT.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(Tail(fetch(SIZE - 1048576, 1048576))) as directory:
        def download(take):
            for suffix in ["_times.txt", "_mic.mp4", "_mic.wav"]:
                name = take + suffix
                extract(directory.getinfo("vis-data/" + name), ROOT/name)
        with ThreadPoolExecutor(max_workers=4) as pool:
            list(pool.map(download, takes))
