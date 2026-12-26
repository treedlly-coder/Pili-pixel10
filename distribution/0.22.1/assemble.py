"""Reattach the public APK headers and signature records to the exact CI build."""
import hashlib, io, lzma, struct, subprocess, zipfile
from pathlib import Path

name = "PiliPixel-0.22.1-3401-arm64-v8a"
def checked(data, expected):
    if hashlib.sha256(data).hexdigest() != expected:
        raise ValueError("Unexpected digest for release input or output")
    return data

artifact = checked(Path("build.zip").read_bytes(), "5ff6c24ab5712c02d8cea0417a6c9ef1111257cd2e199eb62902e56b7bc169e0")
with zipfile.ZipFile(io.BytesIO(artifact)) as build:
    unsigned = checked(build.read(name + ".unsigned"), "01c444bda17f47eba891deb9ad6a221717da53481731db13921c755d58a96872")
meta = io.BytesIO(lzma.decompress(checked(Path("metadata.xz").read_bytes(), "30c993e36652f1aa80419d16cf6b82a69d74de3e4c54b97f8fed7a938aa9b1c9")))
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
apk.write_bytes(checked(signed, "7e6ee5a19b0e4c6300f59c0011433fb7de037f16e43fdec3c26367a7f7294a49"))
# Restore the original ZIP timestamps and attributes when Info-ZIP matches.
archive = Path(name + ".zip")
subprocess.run(["zip", "-q", archive.name, apk.name], check=True)
frame = bytes.fromhex(Path("zipframe.hex").read_text())
with zipfile.ZipFile(archive) as z:
    info = z.getinfo(apk.name)
    data = archive.read_bytes()
    begin = 30 + sum(struct.unpack_from("<HH", data, 26))
    original = frame[:93] + data[begin:begin + info.compress_size] + frame[93:]
archive.write_bytes(checked(original, "020e59837c6d1af96e51b49b4c29575cab037f9a1d571cefdd4daf9ec4e67b26"))
with zipfile.ZipFile(archive) as z:
    if z.namelist() != [apk.name, apk.name + ".sha256"] or z.read(apk.name) != signed:
        raise ValueError("APK mismatch inside ZIP")
