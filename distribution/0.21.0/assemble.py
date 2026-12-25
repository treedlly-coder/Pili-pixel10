"""Reattach the public APK headers and signature records to the exact CI build."""
import hashlib, io, lzma, struct, subprocess, zipfile
from pathlib import Path

name = "PiliPixel-0.21.0-3201-arm64-v8a"
def checked(data, expected):
    if hashlib.sha256(data).hexdigest() != expected:
        raise ValueError("Unexpected digest for release input or output")
    return data

artifact = checked(Path("build.zip").read_bytes(), "de1f396270d2d78d0b26580ab7561ae61bb127164e1403816906bb32346f7e43")
with zipfile.ZipFile(io.BytesIO(artifact)) as build:
    unsigned = checked(build.read(name + ".unsigned"), "d2d41c4c4b5e4e9773c51d8de29255191293a7ade78b5ea75f6deb9e147ec5c3")
meta = io.BytesIO(lzma.decompress(checked(Path("metadata.xz").read_bytes(), "0550964b3601fca108cc78cb5fe31955dc5e6f686c05d5f4d0651fa140937fd2")))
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
apk.write_bytes(checked(signed, "b210e2cef2bd082a898bf3b1aaf2adb0c88f5348604ff4ca602faadd3d44655f"))
# Restore the original ZIP timestamps and attributes when Info-ZIP matches.
archive = Path(name + ".zip")
subprocess.run(["zip", "-q", archive.name, apk.name], check=True)
frame = bytes.fromhex(Path("zipframe.hex").read_text())
with zipfile.ZipFile(archive) as z:
    info = z.getinfo(apk.name)
    data = archive.read_bytes()
    begin = 30 + sum(struct.unpack_from("<HH", data, 26))
    original = frame[:93] + data[begin:begin + info.compress_size] + frame[93:]
archive.write_bytes(checked(original, "0c39124232c313712555841f2f3612e7da9dbd6d7e25bf22f5b01a2f7411b7f0"))
with zipfile.ZipFile(archive) as z:
    if z.namelist() != [apk.name, apk.name + ".sha256"] or z.read(apk.name) != signed:
        raise ValueError("APK mismatch inside ZIP")
