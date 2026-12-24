"""Verify all ARM64 ELF load segments, including deflated APK members."""
import struct
import sys
import zipfile

PAGE = 16384


def verify(data):
    if (len(data) < 64 or data[:6] != b'\x7fELF\x02\x01'
            or struct.unpack_from('<H', data, 18)[0] != 183):
        raise ValueError('expected little-endian AArch64 ELF64')
    offset = struct.unpack_from('<Q', data, 32)[0]
    size, count = struct.unpack_from('<HH', data, 54)
    if offset < 64 or size < 56 or offset + size * count > len(data):
        raise ValueError('invalid program header table')
    alignments = []
    for i in range(count):
        kind, _, pos, addr, _, filesz, memsz, align = struct.unpack_from(
            '<IIQQQQQQ', data, offset + i * size)
        if kind != 1:
            continue
        if filesz > memsz or pos + filesz > len(data):
            raise ValueError('invalid PT_LOAD size')
        if align < PAGE or align & (align - 1) or (pos - addr) % align:
            raise ValueError('incompatible PT_LOAD alignment')
        alignments.append(align)
    if not alignments:
        raise ValueError('no PT_LOAD segment')
    return min(alignments)


def check(path):
    with zipfile.ZipFile(path) as apk:
        libs = [item for item in apk.infolist()
                if item.filename.startswith('lib/') and item.filename.endswith('.so')]
        if not libs:
            raise ValueError('no native libraries')
        for item in libs:
            if not item.filename.startswith('lib/arm64-v8a/'):
                raise ValueError('unexpected ABI ' + item.filename)
            try:
                alignment = verify(apk.read(item))
            except ValueError as error:
                raise ValueError(f'{item.filename}: {error}') from error
            print(f'ELF OK {item.filename} {alignment}')


if __name__ == '__main__':
    check(sys.argv[1])
