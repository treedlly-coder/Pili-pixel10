"""Reattach the public APK headers and signature records to the exact CI build."""
import hashlib, io, lzma, struct, subprocess, zipfile
from pathlib import Path

name = "PiliPixel-0.23.1-3701-arm64-v8a"
def checked(data, expected):
    if hashlib.sha256(data).hexdigest() != expected:
        raise ValueError("Unexpected digest for release input or output")
    return data

artifact = checked(Path("build.zip").read_bytes(), "144532c60aa3fdb0880b774224b311e6747be39a84eef6d81644ec3d0b4e24ac")
with zipfile.ZipFile(io.BytesIO(artifact)) as build:
    unsigned = checked(build.read(name + ".unsigned"), "bb6e73c4d0d79fc07784c713c28085a2964ffb67f45982015c8ef1f7a94a9c51")
meta = io.BytesIO(lzma.decompress(checked(Path("metadata.xz").read_bytes(), "6b3bc4a109f2c23e5ca0c615951d0b8153008b2126a45ec019cb3c186f6d95d4")))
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
apk.write_bytes(checked(signed, "35009584c9bfe1ed19559072df86cda967980e7bffd1fef3d57a03ff1667c800"))
# Restore the original ZIP timestamps and attributes when Info-ZIP matches.
archive = Path(name + ".zip")
subprocess.run(["zip", "-q", archive.name, apk.name], check=True)
frame = bytes.fromhex(Path("zipframe.hex").read_text())
with zipfile.ZipFile(archive) as z:
    info = z.getinfo(apk.name)
    data = archive.read_bytes()
    begin = 30 + sum(struct.unpack_from("<HH", data, 26))
    original = frame[:93] + data[begin:begin + info.compress_size] + frame[93:]
archive.write_bytes(checked(original, "191921318d15c194113661d21f080c0ef54bc0439d3767b20affe92af466a35e"))
with zipfile.ZipFile(archive) as z:
    if z.namelist() != [apk.name, apk.name + ".sha256"] or z.read(apk.name) != signed:
        raise ValueError("APK mismatch inside ZIP")
