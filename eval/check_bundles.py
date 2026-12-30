"""Check the actual release binaries after scripts/build.sh and swift build -c release."""
import hashlib
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory


def output(*args):
    return subprocess.check_output(args, text=True).strip()


def check():
    mac = Path("build/Release/CouchDrums.app")
    phone = Path("build/Release/CouchDrumsIOS.app")
    runner = Path(".build/release/couch-drums-eval")
    subprocess.run(["codesign", "--verify", "--strict", "--deep", mac], check=True)
    signing = subprocess.check_output(["codesign", "-dvv", mac], stderr=subprocess.STDOUT, text=True)
    if "Signature=adhoc" not in signing or output("lipo", "-archs", mac/"Contents/MacOS/CouchDrums") != "arm64":
        raise ValueError("Expected an ad-hoc signed arm64 Mac build")
    if output("plutil", "-extract", "DTSDKName", "raw", phone/"Info.plist") != "iphonesimulator27.2":
        raise ValueError("Unexpected simulator SDK")
    print("Mac signature verified · ad hoc · arm64 · iOS Simulator 27.2")
    source = Path("Sources/CouchDrumsCore/ForecastWeights.swift").read_bytes()
    payload = source.split(b'"""')[1].strip()
    if len(payload) < 100_000:
        raise ValueError("Missing forecast coefficients")
    print("Generated Swift SHA-256", hashlib.sha256(source).hexdigest())
    for exe in (mac/"Contents/MacOS/CouchDrums", phone/"CouchDrumsIOS", runner):
        archs = output("lipo", "-archs", exe).split()
        if "arm64" not in archs:
            raise ValueError(f"No arm64 slice in {exe}")
        for arch in archs:
            with TemporaryDirectory() as folder:
                section = exe
                if len(archs) > 1:
                    section = Path(folder)/arch
                    subprocess.run(["lipo", exe, "-thin", arch, "-output", section], check=True)
                data = section.read_bytes()
                if payload not in data or b"LiveAnalyzer" not in data or b"CouchDrums.UDP.v2" not in data:
                    raise ValueError(f"Missing coefficients, analyzer or sensor v2 in {exe} ({arch})")
                print(exe.name, arch, "· complete forecast payload, LiveAnalyzer and sensor v2 present")


if __name__ == "__main__":
    check()
