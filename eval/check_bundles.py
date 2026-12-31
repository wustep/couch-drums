"""Check the actual release binaries after scripts/build.sh and swift build -c release."""
import hashlib
from pathlib import Path
import plistlib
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
    manifest = "PrivacyInfo.xcprivacy"
    if plistlib.loads((phone/manifest).read_bytes()) != plistlib.loads((Path("Apps")/manifest).read_bytes()):
        raise ValueError("Bundled iOS privacy manifest differs from Apps/PrivacyInfo.xcprivacy")
    print("Mac signature verified · ad hoc · arm64 · iOS Simulator 27.2")
    core = Path("Sources/CouchDrumsCore")
    print("SceneMotion.swift SHA-256", hashlib.sha256((core/"SceneMotion.swift").read_bytes()).hexdigest())
    # Symbols prove inclusion only. SceneTests and TrackingTests exercise the
    # default selection and live/replay agreement separately.
    symbols = [b"ImpactLocator", b"SceneMotion", b"SurfaceGuide", b"LiveAnalyzer", b"CouchDrums.UDP.v2",
               b"_cd_approach", b"_cd_strikeFloor"]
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
                if not all(symbol in data for symbol in symbols):
                    raise ValueError(f"Missing scene calibration, analyzer or sensor v2 in {exe} ({arch})")
                print(exe.name, arch, "· camera, guide, mic gate and sensor v2 present")


if __name__ == "__main__":
    check()
