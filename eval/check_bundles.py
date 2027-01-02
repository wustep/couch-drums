"""Check the actual release binaries after scripts/build.sh and swift build -c release."""
import argparse
import hashlib
from pathlib import Path
import plistlib
import subprocess
from tempfile import TemporaryDirectory


# Apple wants a stated reason for each of these. Symbols an app imports when it uses one.
RESTRICTED = {
    "UserDefaults": {"_OBJC_CLASS_$_NSUserDefaults"},
    "SystemBootTime": {"_mach_absolute_time", "_mach_continuous_time"},
    "FileTimestamp": {"_stat", "_fstat", "_lstat", "_fstatat", "_getattrlist", "_getattrlistbulk", "_fgetattrlist",
                      "_NSFileCreationDate", "_NSFileModificationDate", "_NSURLContentModificationDateKey",
                      "_NSURLCreationDateKey"},
    "DiskSpace": {"_statfs", "_fstatfs", "_statvfs", "_fstatvfs", "_NSFileSystemFreeSize", "_NSFileSystemSize",
                  "_NSURLVolumeAvailableCapacityKey", "_NSURLVolumeAvailableCapacityForImportantUsageKey"},
    "ActiveKeyboards": {"_OBJC_CLASS_$_UITextInputMode"},
}
PERMISSIONS = ("NSCameraUsageDescription", "NSMicrophoneUsageDescription", "NSLocalNetworkUsageDescription")


def undeclared(symbols, manifest):
    """Restricted APIs that the app imports and its privacy manifest leaves out."""
    declared = {entry["NSPrivacyAccessedAPIType"].removeprefix("NSPrivacyAccessedAPICategory")
                for entry in manifest.get("NSPrivacyAccessedAPITypes", []) if entry.get("NSPrivacyAccessedAPITypeReasons")}
    return sorted(name for name, used in RESTRICTED.items() if used & set(symbols) and name not in declared)


def output(*args):
    return subprocess.check_output(args, text=True).strip()


def check_ios(app, platform):
    info = plistlib.loads((app/"Info.plist").read_bytes())
    if info["CFBundleIdentifier"] != "com.wustep.couchdrums.ios" or info["DTPlatformName"] != platform:
        raise ValueError(f"Unexpected iOS app or platform in {app}")
    if "ITSAppUsesNonExemptEncryption" in info:
        raise ValueError(f"Export compliance must remain unset in {app}")
    manifest = "PrivacyInfo.xcprivacy"
    if plistlib.loads((app/manifest).read_bytes()) != plistlib.loads((Path("Apps")/manifest).read_bytes()):
        raise ValueError(f"Privacy manifest differs from Apps/PrivacyInfo.xcprivacy in {app}")
    missing = [key for key in PERMISSIONS if not info.get(key, "").strip()]
    if missing:
        raise ValueError(f"No permission text for {', '.join(missing)} in {app}")
    missing = undeclared(output("nm", "-u", "-j", app/"CouchDrumsIOS").split(), plistlib.loads((app/manifest).read_bytes()))
    if missing:
        raise ValueError(f"Privacy manifest has no reason for {', '.join(missing)} in {app}")
    print(platform, "· bundle identifier, permissions, privacy manifest and export key verified")


def check(device_app=None):
    mac = Path("build/Release/CouchDrums.app")
    phone = Path("build/Release/CouchDrumsIOS.app")
    runner = Path(".build/release/couch-drums-eval")
    subprocess.run(["codesign", "--verify", "--strict", "--deep", mac], check=True)
    signing = subprocess.check_output(["codesign", "-dvv", mac], stderr=subprocess.STDOUT, text=True)
    if "Signature=adhoc" not in signing or output("lipo", "-archs", mac/"Contents/MacOS/CouchDrums") != "arm64":
        raise ValueError("Expected an ad-hoc signed arm64 Mac build")
    if output("plutil", "-extract", "DTSDKName", "raw", phone/"Info.plist") != "iphonesimulator27.2":
        raise ValueError("Unexpected simulator SDK")
    check_ios(phone, "iphonesimulator")
    if device_app:
        check_ios(device_app, "iphoneos")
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
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device-app", type=Path, help="Also verify the unsigned device or archived app")
    check(parser.parse_args().device_app)
