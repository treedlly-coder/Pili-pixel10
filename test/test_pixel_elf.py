import io
import struct
import unittest
import zipfile

from lib.scripts.check_pixel_elf import check, verify


def binary(align=16384, addr=0, kind=1):
    data = bytearray(120)
    data[:6] = b'\x7fELF\x02\x01'
    struct.pack_into('<H', data, 18, 183)
    struct.pack_into('<Q', data, 32, 64)
    struct.pack_into('<HH', data, 54, 56, 1)
    struct.pack_into('<IIQQQQQQ', data, 64, kind, 0, 0, addr, 0, 120, 120, align)
    return data


class TestSegments(unittest.TestCase):
    def test_valid_alignments(self):
        for align in (16384, 65536):
            self.assertEqual(verify(binary(align)), align)

    def test_invalid_headers_and_segments(self):
        for data in (binary(4096), binary(24576), binary(addr=1),
                     binary(kind=2), binary()[:-1], b''):
            with self.assertRaises(ValueError):
                verify(data)

    def test_compressed_member_is_checked(self):
        package = io.BytesIO()
        with zipfile.ZipFile(package, 'w', zipfile.ZIP_DEFLATED) as apk:
            apk.writestr('lib/arm64-v8a/libbad.so', binary(4096))
        with self.assertRaisesRegex(ValueError, 'libbad.so'):
            check(package)
