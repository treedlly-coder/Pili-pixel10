"""Reattach the public APK headers and signature records to the exact CI build."""
import hashlib, io, lzma, struct, subprocess, zipfile
from pathlib import Path

name = "PiliPixel-0.24.0-3801-arm64-v8a"
def checked(data, expected):
    if hashlib.sha256(data).hexdigest() != expected:
        raise ValueError("Unexpected digest for release input or output")
    return data

artifact = checked(Path("build.zip").read_bytes(), "10b82a2401050129caa0f579faa4351e30ea028c1599f09b5b295ba844d307c9")
with zipfile.ZipFile(io.BytesIO(artifact)) as build:
    unsigned = checked(build.read(name + ".unsigned"), "6cc97469b3254a5ebf3392fb08792a49db1e87079cc3e77b1d5f35aa205a0a7c")
meta = io.BytesIO(lzma.decompress(checked(Path("metadata.xz").read_bytes(), "14b9e00d28127e7caa7490d82c4b762f3f330dea954e7101d6c2bc1a87941b8b")))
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
apk.write_bytes(checked(signed, "9c295bfbb06955ec3047825c134a150d23514c299b292fc714184ee108291d28"))
# Restore the original ZIP timestamps and attributes when Info-ZIP matches.
archive = Path(name + ".zip")
subprocess.run(["zip", "-q", archive.name, apk.name], check=True)
frame = bytes.fromhex(Path("zipframe.hex").read_text())
with zipfile.ZipFile(archive) as z:
    info = z.getinfo(apk.name)
    data = archive.read_bytes()
    begin = 30 + sum(struct.unpack_from("<HH", data, 26))
    original = frame[:93] + data[begin:begin + info.compress_size] + frame[93:]
archive.write_bytes(checked(original, "babbc1589d72a57766da59f980c5822c45a27a988494c43c15b9e5429330db67"))
with zipfile.ZipFile(archive) as z:
    if z.namelist() != [apk.name, apk.name + ".sha256"] or z.read(apk.name) != signed:
        raise ValueError("APK mismatch inside ZIP")
