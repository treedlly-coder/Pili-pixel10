"""Reattach the public APK headers and signature records to the exact CI build."""
import hashlib, io, lzma, struct, subprocess, zipfile
from pathlib import Path

name = "PiliPixel-0.18.0-2401-arm64-v8a"
def checked(data, expected):
    if hashlib.sha256(data).hexdigest() != expected:
        raise ValueError("Unexpected digest for release input or output")
    return data

artifact = checked(Path("build.zip").read_bytes(), "776d1a1bd3a4f93e6fbe130f826a552e4399de6885c2ca9cd89235919cbdb5be")
with zipfile.ZipFile(io.BytesIO(artifact)) as build:
    unsigned = checked(build.read(name + ".unsigned"), "21337fd705094c372e995c7aa76c6e1a639e56e74100369ff2be920a3c91fc2e")
meta = io.BytesIO(lzma.decompress(checked(Path("metadata.xz").read_bytes(), "40b6077603707138f104893e08d48fa7f27843e14f805cafb705e854c392c7a2")))
signed = bytearray()
with zipfile.ZipFile(io.BytesIO(unsigned)) as files:
    for item in files.infolist():
        length, = struct.unpack("<I", meta.read(4))
        signed.extend(meta.read(length))
        offset = item.header_offset
        data = offset + 30 + sum(struct.unpack_from("<HH",unsigned,offset + 26))
        signed.extend(unsigned[data:data + item.compress_size])
signed.extend(meta.read())
apk = Path(name + ".apk")
apk.write_bytes(checked(signed, "11866e5b12e982eb454af310142402479cabc275062d2d67808ebe24e3d98679"))
# Restore the original ZIP timestamps and attributes when Info-ZIP matches.
archive = Path(name + ".zip")
subprocess.run(["zip", "-q", archive.name, apk.name], check=True)
frame = bytes.fromhex(Path("zipframe.hex").read_text())
original = frame[:93] + archive.read_bytes()[93:-127] + frame[93:]
if hashlib.sha256(original).hexdigest() == "de2a5f9b72a46bc7128ceac6bc8ac8c1046e35a1cca168f29675ec84fed2d1cf":
    archive.write_bytes(original)
with zipfile.ZipFile(archive) as z:
    if z.namelist() != [apk.name] or z.read(apk.name) != signed:
        raise ValueError("APK mismatch inside ZIP")
