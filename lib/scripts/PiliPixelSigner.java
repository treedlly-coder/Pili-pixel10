import java.io.IOException;
import com.android.apksig.ApkSigner;
import com.android.apksig.ApkVerifier;
import com.android.apksig.KeyConfig;
import com.android.apksig.apk.ApkUtils;

import java.nio.ByteBuffer;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyStore;
import java.security.MessageDigest;
import java.security.PrivateKey;
import java.security.cert.X509Certificate;
import java.util.Arrays;
import java.util.HexFormat;
import java.util.List;
import java.util.regex.Pattern;
import java.util.zip.ZipFile;

// JDK 17+ single-file launcher, official AOSP apksig library. Never run in CI.
class PiliPixelSigner {
    private static final String ID = "io.github.treedllycoder.pilipixel10";
    private static final int FIRST_CODE = 401;
    private static final Pattern INPUT = Pattern.compile(
            "PiliPixel-[0-9]+\\.[0-9]+\\.[0-9]+-([1-9][0-9]*)-arm64-v8a\\.unsigned");

    private static void require(boolean valid, String message) {
        if (!valid) throw new IllegalArgumentException(message);
    }

    private static String sha256(byte[] bytes) throws Exception {
        return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(bytes));
    }

    private static int code(Path apk) throws Exception {
        try (var zip = new ZipFile(apk.toFile())) {
            var entry = zip.getEntry("AndroidManifest.xml");
            require(entry != null && entry.getSize() < 4_194_304, "Invalid manifest");
            try (var stream = zip.getInputStream(entry)) {
                byte[] xml = stream.readAllBytes();
                require(ID.equals(ApkUtils.getPackageNameFromBinaryAndroidManifest(ByteBuffer.wrap(xml))),
                        "Wrong application ID");
                require(!ApkUtils.getDebuggableFromBinaryAndroidManifest(ByteBuffer.wrap(xml)),
                        "Cannot sign a debuggable build");
                return ApkUtils.getVersionCodeFromBinaryAndroidManifest(ByteBuffer.wrap(xml));
            }
        }
    }

    private static void verify(Path apk, String pin) throws Exception {
        var result = new ApkVerifier.Builder(apk.toFile()).build().verify();
        require(result.isVerified(), "APK verification failed: " + result.getErrors());
        var certs = result.getSignerCertificates();
        require(certs.size() == 1 && pin.equals(sha256(certs.get(0).getEncoded())),
                "APK signing certificate changed");
        // With a minimum API of 28+ apksig may skip verification of the v2
        // block. Check both schemes across the full range as well as the
        // manifest-selected platform above. This does not edit the manifest.
        var both = new ApkVerifier.Builder(apk.toFile())
                .setMinCheckedPlatformVersion(24).build().verify();
        require(both.isVerified() && both.isVerifiedUsingV2Scheme() && both.isVerifiedUsingV3Scheme(),
                "Both v2 and v3 signatures are required");
    }

    private static Path previousIn(Path directory) throws IOException {
        try (var list = Files.list(directory)) {
            var matches = list.filter(p -> Files.isRegularFile(p)
                    && p.getFileName().toString().matches("(?i)PiliPixel-.*-arm64-v8a\\.apk"))
                    .limit(2).toList();
            require(matches.size() == 1, "Put exactly one previous signed PiliPixel ARM64 APK in private");
            return matches.get(0);
        }
    }

    public static void main(String[] args) throws Exception {
        require(args.length == 2 || args.length == 3,
                "Expected unsigned file, signing directory and previous signed APK (after first release)");
        var input = Path.of(args[0]);
        var dir = Path.of(args[1]);
        var pin = Files.readString(Path.of("lib/scripts/pilipixel-cert.sha256")).strip();
        var name = input.getFileName().toString();
        var match = INPUT.matcher(name);
        require(match.matches(), "Unexpected input name");
        int current = code(input);
        require(current == Integer.parseInt(match.group(1)) && current <= 2100000000,
                "Invalid version code");
        if (args.length == 3) {
            boolean auto = "--previous-in-dir".equals(args[2]);
            var previous = auto ? previousIn(dir) : Path.of(args[2]);
            verify(previous, pin);
            int prior = code(previous);
            if (auto) {
                require(prior >= 3201, "Use the installed 0.21 or newer baseline in the Windows kit");
                String filename = previous.getFileName().toString();
                var label = INPUT.matcher(filename.substring(0, filename.length()-4) + ".unsigned");
                require(label.matches() && Integer.parseInt(label.group(1)) == prior,
                        "Previous APK filename must match its manifest version code");
            }
            require(current > prior, "Version code must increase");
        } else {
            require(current == FIRST_CODE, "Provide the last signed APK before upgrading");
        }
        var target = input.resolveSibling(name.replace(".unsigned", ".apk"));
        require(!Files.exists(target), "Refusing to replace an existing APK");
        var password = Files.readString(dir.resolve("PiliPixel-keystore-password.txt")).strip().toCharArray();
        var ks = KeyStore.getInstance("PKCS12");
        PrivateKey key;
        try (var file = Files.newInputStream(dir.resolve("PiliPixel-signing.p12"))) {
            ks.load(file, password);
            key = (PrivateKey) ks.getKey("pilipixel", password);
        } finally {
            Arrays.fill(password, '\0');
        }
        var cert = (X509Certificate) ks.getCertificate("pilipixel");
        require(cert != null && pin.equals(sha256(cert.getEncoded())), "Wrong signing key");
        cert.checkValidity();
        var signer = new ApkSigner.SignerConfig.Builder(
                "PiliPixel", new KeyConfig.Jca(key), List.of(cert)).build();
        var tmp = Files.createTempFile(input.toAbsolutePath().getParent(), "signed-", ".tmp");
        try {
            new ApkSigner.Builder(List.of(signer)).setInputApk(input.toFile()).setOutputApk(tmp.toFile())
                    .setMinSdkVersion(24).setV1SigningEnabled(true).setV2SigningEnabled(true)
                    .setV3SigningEnabled(true).setV4SigningEnabled(false).build().sign();
            verify(tmp, pin);
            require(code(tmp) == current, "Signed version code mismatch");
            Files.move(tmp, target);
            System.out.println("Verified APK v2/v3, " + ID + " versionCode=" + current + " cert=" + pin);
            System.out.println(sha256(Files.readAllBytes(target)) + "  " + target.getFileName());
        } finally {
            Files.deleteIfExists(tmp);
        }
    }
}
