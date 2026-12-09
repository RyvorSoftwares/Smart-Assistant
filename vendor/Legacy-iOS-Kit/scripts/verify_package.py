"""Verify identity, rootful layout, minimum OS, ARMv7 executable and code signature presence."""
import argparse
import pathlib
import plistlib
import struct
import subprocess
import tempfile

def require(condition, message):
    if not condition:
        raise SystemExit(message)

def verify_macho(data):
    require(len(data) >= 28, "truncated Mach-O")
    magic, cpu, subtype, kind, count, commands, flags = struct.unpack_from("<7I", data)
    require(magic == 0xfeedface and cpu == 12 and subtype & 0xffffff == 9 and kind == 2, "expected thin ARMv7 executable")
    require(28 + commands <= len(data), "truncated load commands")
    offset = 28
    signature = False
    minimum = False
    for _ in range(count):
        require(offset + 8 <= 28 + commands, "invalid load command")
        command, size = struct.unpack_from("<II", data, offset)
        require(size >= 8 and offset + size <= 28 + commands, "invalid command length")
        if command == 0x1d:
            require(size >= 16, "invalid signature command")
            start, length = struct.unpack_from("<II", data, offset + 8)
            signature = length >= 12 and start + length <= len(data) and data[start:start+4] == b"\xfa\xde\x0c\xc0"
        if command == 0x25:
            require(size >= 16, "invalid minimum OS command")
            minimum = struct.unpack_from("<I", data, offset + 8)[0] == 0x90000
        offset += size
    require(offset == 28 + commands and signature and minimum, "missing signature blob or iOS 9.0 deployment target")

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("deb", type=pathlib.Path)
    parser.add_argument("--package", required=True)
    parser.add_argument("--app", required=True)
    parser.add_argument("--bundle")
    args = parser.parse_args()
    require(args.app.isalnum(), "use an alphanumeric executable name")
    def field(name):
        return subprocess.check_output(["dpkg-deb", "-f", str(args.deb), name], text=True).strip()
    require(field("Architecture") == "iphoneos-arm", "wrong package architecture")
    require(field("Package") == args.package, "wrong package identity")
    with tempfile.TemporaryDirectory() as tmp:
        subprocess.run(["dpkg-deb", "-x", str(args.deb), tmp], check=True)
        root = pathlib.Path(tmp) / "Applications" / (args.app + ".app")
        with (root / "Info.plist").open("rb") as stream:
            info = plistlib.load(stream)
        require(info["CFBundleExecutable"] == args.app and info["CFBundleIdentifier"] == (args.bundle or args.package), "wrong bundle identity")
        require(info["MinimumOSVersion"] == "9.0" and 2 in info["UIDeviceFamily"], "wrong deployment metadata")
        binary = root / args.app
        require(binary.stat().st_mode & 0o111, "executable mode missing")
        verify_macho(binary.read_bytes())
    print("Package structure verified; signature trust and runtime behavior require device testing.")

if __name__ == "__main__":
    main()
