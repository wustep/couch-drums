"""Fetch only isolated attacks and tremolo exercises from the Oslo percussion study, CC BY 4.0.
Jensenius, Godøy, Voldsund & Løken, https://doi.org/10.5281/zenodo.21360429
"""
import hashlib
import io
from pathlib import Path
import struct
import subprocess
import zipfile
import zlib

ROOT = Path("build/eval-media/oslo")
FILES = {"WAV": (37954249, [(18565172, 22099622), (29760873, 31525961), (34372523, 36349470)]),
         "MP4": (123601640, [(62012148, 73311395), (99046092, 104261369), (112579895, 118533243)])}


def fetch(name, start, end):
    return subprocess.check_output([
        "curl", "-L", "-fsS", "--retry", "3", "--max-time", "120", "--range", f"{start}-{end-1}",
        "--max-filesize", str(end-start), f"https://zenodo.org/records/21360429/files/{name}.zip?download=1"])


def extract(name, size, ranges):
    # zipfile reports offsets relative to the supplied slice.
    tail = fetch(name, size-16000, size)
    entries = zipfile.ZipFile(io.BytesIO(tail)).infolist()
    for start, end in ranges:
        data = fetch(name, start, end)
        for e in entries:
            if not e.filename.startswith((name+"/suspeso_attack_", name+"/suspeso_tremolo_")):
                continue
            pos = e.header_offset + size - len(tail) - start
            if not 0 <= pos < len(data):
                continue
            n, m = struct.unpack_from("<HH", data, pos + 26)
            if data[pos+30:pos+30+n].decode() != e.filename or e.compress_type != zipfile.ZIP_DEFLATED:
                raise ValueError("Unexpected archive member")
            offset = pos + 30 + n + m
            content = zlib.decompress(data[offset:offset+e.compress_size], -15)
            if len(content) != e.file_size or zlib.crc32(content) != e.CRC:
                raise ValueError("Corrupt member")
            path = ROOT / Path(e.filename).name
            path.write_bytes(content)
            print(path, flush=True)


if __name__ == "__main__":
    ROOT.mkdir(parents=True, exist_ok=True)
    for key, (size, ranges) in FILES.items():
        extract(key, size, ranges)
    qtm = ROOT/"QTM_tsv.zip"
    if not qtm.exists():
        subprocess.run(["curl", "-L", "-fsS", "--retry", "2", "--max-time", "150", "-o", qtm,
                        "https://zenodo.org/records/21710617/files/QTM_tsv.zip?download=1"], check=True)
    if hashlib.md5(qtm.read_bytes()).hexdigest() != "65f8a95a0ae4bf797ade6a0eb8313631":
        raise ValueError("Unexpected motion capture archive")
