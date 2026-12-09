"""Check actual optional .debs and thin signed ARMv7 executables."""
import pathlib
import subprocess
import sys
import tempfile
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "vendor/Legacy-iOS-Kit/scripts"))
from verify_package import verify_macho, require

def main():
    root = pathlib.Path(sys.argv[1])
    for suffix, tool in (("speech", "stt"), ("llm", "llm")):
        name = "uk.co.ryvor.smartassistant." + suffix
        deb = root / (name + ".deb")
        for field, value in (("Package",name), ("Architecture","iphoneos-arm")):
            require(subprocess.check_output(["dpkg-deb","-f",str(deb),field],text=True).strip()==value, "wrong package metadata")
        with tempfile.TemporaryDirectory() as tmp:
            subprocess.run(["dpkg-deb","-x",str(deb),tmp],check=True)
            base = pathlib.Path(tmp)/"usr/libexec/smartassistant"
            binary=base/tool
            require(binary.stat().st_mode & 0o111,"missing executable mode")
            verify_macho(binary.read_bytes())
            if tool=="stt":
                require((base/"en-us/en-us").is_dir(),"missing acoustic model")
                require((base/"en-us/cmudict-en-us.dict").is_file(),"missing dictionary")
                require((base/"commands.jsgf").is_file(),"missing grammar")
    print("Optional package structure verified; real-device execution still required.")

if __name__ == "__main__":
    main()
