package com.example.pilinara;

import java.io.File;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.file.Files;
import java.util.Base64;

public final class WebpFramesTest {
    public static void main(String[] args) throws IOException {
        // 4x2 solid red and blue frames.
        byte[] red = Base64.getDecoder().decode(
            "UklGRjwAAABXRUJQVlA4IDAAAADQAQCdASoEAAIAAgA2JaACdLoB+AADsAD+8JtD/yC5YXXI1/8gP+QH/ID/+PIAAAA=");
        byte[] blue = Base64.getDecoder().decode(
            "UklGRjgAAABXRUJQVlA4ICwAAACQAQCdASoEAAIAAgA2JaACdLoAA5gA/vkd2/+QH/+QH/+QH/8gP+IXeyAwAA==");
        File out = File.createTempFile("frames", ".webp");
        try {
            try (var frames = new WebpFrames(out)) {
                frames.append(red, 100);
                try {
                    frames.append(new byte[8], 100);
                    throw new AssertionError("Accepted malformed input");
                } catch (IOException expected) { }
                frames.append(blue, 60);
            }
            byte[] bytes = Files.readAllBytes(out.toPath());
            var b = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN);
            assert b.getInt(4) == bytes.length - 8;
            assert b.getInt(20) == 2;
            assert b.get(24) == 3 && b.get(27) == 1;
            int pos = 44;
            for (int ms : new int[]{100, 60}) {
                assert b.getInt(pos) == 0x464d4e41; // ANMF
                assert (b.getInt(pos + 20) & 0xffffff) == ms;
                assert b.get(pos + 23) == 2;
                pos += 8 + b.getInt(pos + 4);
            }
            assert pos == bytes.length;
            System.out.println("WebpFrames PASS");
        } finally {
            Files.deleteIfExists(out.toPath());
        }
    }
}
