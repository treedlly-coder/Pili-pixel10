package com.example.pilinara;

import java.io.Closeable;
import java.io.File;
import java.io.IOException;
import java.io.RandomAccessFile;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;

/** Stream opaque full-frame Android WEBP_LOSSY stills into a looping WebP.
 * Only the VP8 chunk belongs inside ANMF. Do not copy color or Exif metadata.
 */
final class WebpFrames implements Closeable {
    private final RandomAccessFile output;
    private int width, height;

    WebpFrames(File target) throws IOException {
        output = new RandomAccessFile(target, "rw");
    }

    private void little(int value, int bytes) throws IOException {
        for (int i = 0; i < bytes; i++) output.write(value >>> (8 * i));
    }

    private void begin(int w, int h) throws IOException {
        output.setLength(0);
        output.writeBytes("RIFF");
        little(0, 4); // File length patched after the last complete frame.
        output.writeBytes("WEBPVP8X");
        little(10, 4);
        little(2, 4); // Animated, opaque.
        little(w - 1, 3);
        little(h - 1, 3);
        output.writeBytes("ANIM");
        little(6, 4);
        little(0, 4);
        little(0, 2);
        width = w;
        height = h;
    }

    void append(byte[] frame, int millis) throws IOException {
        if (millis < 1 || millis > 0xffffff) throw new IOException("Frame duration");
        int pos = imageChunk(frame);
        ByteBuffer bytes = ByteBuffer.wrap(frame).order(ByteOrder.LITTLE_ENDIAN);
        int len = bytes.getInt(pos + 4);
        int w = bytes.getShort(pos + 14) & 0x3fff;
        int h = bytes.getShort(pos + 16) & 0x3fff;
        if (w == 0 || h == 0) throw new IOException("Empty image");
        if (width == 0) begin(w, h);
        if (width != w || height != h) throw new IOException("Changing dimensions");
        int size = 8 + len + (len & 1);
        if (output.length() + 24 + size > (64L << 20)) throw new IOException("Image too large");
        output.writeBytes("ANMF");
        little(16 + size, 4);
        little(0, 3);
        little(0, 3);
        little(width - 1, 3);
        little(height - 1, 3);
        little(millis, 3);
        output.write(2); // Replace the previous frame.
        output.write(frame, pos, size);
    }

    private static int imageChunk(byte[] frame) throws IOException {
        ByteBuffer b = ByteBuffer.wrap(frame);
        if (frame.length < 30 || b.getInt(0) != 0x52494646 || b.getInt(8) != 0x57454250)
            throw new IOException("Not a WebP");
        for (int pos = 12; pos <= frame.length - 8;) {
            int length = Integer.reverseBytes(b.getInt(pos + 4));
            if (length < 0 || length + (length & 1L) > frame.length - pos - 8) break;
            if (b.getInt(pos) == 0x56503820 && length >= 10) return pos; // VP8
            pos += 8 + length + (length & 1);
        }
        throw new IOException("Missing WebP frame");
    }

    @Override public void close() throws IOException {
        try {
            if (width > 0) {
                output.seek(4);
                little((int) output.length() - 8, 4);
            }
        } finally {
            output.close();
        }
    }
}
