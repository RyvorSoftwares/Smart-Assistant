"""Fail packaging if any expected icon or trained model is absent."""
import pathlib, plistlib, struct, subprocess, sys, tempfile
with tempfile.TemporaryDirectory() as temp:
    subprocess.run(["dpkg-deb","-x",sys.argv[1],temp],check=True)
    p=pathlib.Path(temp)/"Applications/SmartAssistant.app"
    info=plistlib.loads((p/"Info.plist").read_bytes())
    assert "Icon-76" in info["CFBundleIcons~ipad"]["CFBundlePrimaryIcon"]["CFBundleIconFiles"]
    for name,n in (("Icon-76.png",76),("Icon-76@2x.png",152),("Icon-72.png",72),("Icon-72@2x.png",144)):
        data=(p/name).read_bytes()
        assert data[:8]==b"\x89PNG\r\n\x1a\n" and struct.unpack(">II",data[16:24])==(n,n),name
    data=(p/"assistant.bin").read_bytes()
    magic,version,dim,hidden,layers,heads,kv,vocab,seq=struct.unpack_from("<9I",data)
    assert (magic,version,dim,hidden,layers,heads,kv,vocab,seq)==(0x616b3432,2,96,256,3,4,4,259,128)
    assert 200000<len(data)<2000000
    assert (p/"tokenizer.bin").stat().st_size>2000
    assert (p/"LLAMA2C-LICENSE.txt").is_file()
print("App icon, trained transformer weights, tokenizer and license verified.")
