"""Reattach the public APK headers and signature records to the exact CI build."""
import hashlib, io, lzma, struct, subprocess, zipfile
from pathlib import Path

name = "PiliPixel-0.19.0-2601-arm64-v8a"
def checked(data, expected):
    if hashlib.sha256(data).hexdigest() != expected:
        raise ValueError("Unexpected digest for release input or output")
    return data

artifact = checked(Path("build.zip").read_bytes(), "c4a9a5e15be2de7f3daaf376aa18531a49734a78873fcf3e72492e9d8f4cdac3")
with zipfile.ZipFile(io.BytesIO(artifact)) as build:
    unsigned = checked(build.read(name + ".unsigned"), "98708d483853d5cf864a754ff2ff57aa86cb535fc736a872658429b3e581c590")
meta = io.BytesIO(lzma.decompress(checked(Path("metadata.xz").read_bytes(), "9bc69ce45ee0b79eac0df0759c669185d91f3787a09da47fbcff582b56981c15")))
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
apk.write_bytes(checked(signed, "fedb4dee624dbd535b40c37a23d7f6ebb642aa27caeccf211537eda2007709a2"))
# Restore the original ZIP timestamps and attributes when Info-ZIP matches.
archive = Path(name + ".zip")
subprocess.run(["zip", "-q", archive.name, apk.name], check=True)
frame = bytes.fromhex(Path("zipframe.hex").read_text())
original = frame[:93] + archive.read_bytes()[93:-127] + frame[93:]
if hashlib.sha256(original).hexdigest() == "867af69764ad0b9080a2ae03faca8698754ea82e35256ed470c41564def5a136":
    archive.write_bytes(original)
else:
    raise ValueError("Archive changed")
with zipfile.ZipFile(archive) as z:
    if z.namelist() != [apk.name] or z.read(apk.name) != signed:
        raise ValueError("APK mismatch inside ZIP")
