"""Reattach the public APK headers and signature records to the exact CI build."""
import hashlib, io, lzma, struct, subprocess, zipfile
from pathlib import Path

name = "PiliPixel-0.23.0-3601-arm64-v8a"
def checked(data, expected):
    if hashlib.sha256(data).hexdigest() != expected:
        raise ValueError("Unexpected digest for release input or output")
    return data

artifact = checked(Path("build.zip").read_bytes(), "43caab1fa0fe1e2f8ffe80c782eaf4c9f280cd7f24b243d9208d9080fbff3bd8")
with zipfile.ZipFile(io.BytesIO(artifact)) as build:
    unsigned = checked(build.read(name + ".unsigned"), "c781f875a1e63e2a0920fa4a29442b2c107cd88e7547fb6ef63abfa2722b1021")
meta = io.BytesIO(lzma.decompress(checked(Path("metadata.xz").read_bytes(), "4f84fb2fa2d71398e9cb0dd35ad52ba4eb14f01909fe989ce78e3b9687f44c4a")))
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
apk.write_bytes(checked(signed, "dc584e544d3c7b1c506a8b00933a4c31ca286fee70921061937248c6e43ed493"))
# Restore the original ZIP timestamps and attributes when Info-ZIP matches.
archive = Path(name + ".zip")
subprocess.run(["zip", "-q", archive.name, apk.name], check=True)
frame = bytes.fromhex(Path("zipframe.hex").read_text())
with zipfile.ZipFile(archive) as z:
    info = z.getinfo(apk.name)
    data = archive.read_bytes()
    begin = 30 + sum(struct.unpack_from("<HH", data, 26))
    original = frame[:93] + data[begin:begin + info.compress_size] + frame[93:]
archive.write_bytes(checked(original, "5bc5b1a85be86484fa8ac990e44a34e9b68e3b0a5bdc93b6ee21eac1f80e985c"))
with zipfile.ZipFile(archive) as z:
    if z.namelist() != [apk.name, apk.name + ".sha256"] or z.read(apk.name) != signed:
        raise ValueError("APK mismatch inside ZIP")
