package pilipixel.probe;

import android.app.Activity;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.Process;
import android.util.Base64;
import android.util.Log;

import java.io.InputStream;
import java.util.Arrays;

/** Separate, permission-free UID. Only installed on the disposable test emulator. */
public final class Receive extends Activity {
    private boolean handled;
    private static final String TAG = "PiliProbe";
    private static final byte[] PNG = Base64.decode(
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=",
            Base64.DEFAULT);

    @Override public void onWindowFocusChanged(boolean focused) {
        super.onWindowFocusChanged(focused);
        if (!focused || handled) return;
        handled = true;
        String stage = "clipboard";
        try {
            ClipboardManager clipboard = getSystemService(ClipboardManager.class);
            Intent intent = getIntent();
            if ("pilipixel.probe.RESET".equals(intent.getAction())) {
                // Discard the PNG from the previous smoke case, so stale data cannot pass.
                clipboard.clearPrimaryClip();
                require(!clipboard.hasPrimaryClip());
                Log.i(TAG, "RESET");
                return;
            }
            require(Intent.ACTION_SEND.equals(intent.getAction()));
            Uri copied = verify(clipboard.getPrimaryClip());
            stage = "share";
            require("image/png".equals(intent.getType()));
            Uri shared = verify(intent.getClipData());
            require(shared.equals(intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri.class)));
            require(!shared.equals(copied));
            Log.i(TAG, "PASS paste + share: two distinct read-only PNGs match the original");
        } catch (Exception error) {
            Log.e(TAG, "FAIL " + stage + " " + error.getClass().getSimpleName());
        } finally {
            finish();
        }
    }

    private Uri verify(ClipData data) throws Exception {
        require(data != null && data.getItemCount() == 1 && data.getDescription().hasMimeType("image/png"));
        Uri uri = data.getItemAt(0).getUri();
        require(uri != null && "content".equals(uri.getScheme()) &&
                "io.github.treedllycoder.pilipixel10.pixel_images".equals(uri.getAuthority()));
        require("image/png".equals(getContentResolver().getType(uri)));
        require(checkUriPermission(uri, Process.myPid(), Process.myUid(),
                Intent.FLAG_GRANT_WRITE_URI_PERMISSION) == PackageManager.PERMISSION_DENIED);
        try (InputStream input = getContentResolver().openInputStream(uri)) {
            require(input != null && Arrays.equals(PNG, input.readNBytes(PNG.length + 1)));
        }
        return uri;
    }

    private static void require(boolean condition) {
        if (!condition) throw new IllegalStateException();
    }
}
