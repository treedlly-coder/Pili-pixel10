package com.example.pilinara;

import java.util.List;

/** Compare the complete observation, not just the output id. */
public final class VolumeGuard {
    private VolumeGuard() {}

    public static boolean valid(int index, int low, int high, boolean muted) {
        return low >= 0 && high > low && (index >= low && index <= high || muted && index == 0);
    }

    public static boolean accepts(boolean foreground, List<?> seen, List<?> now, double fraction) {
        return foreground && Double.isFinite(fraction) && fraction >= 0 && fraction <= 1
            && now != null && now.size() == 6 && now.equals(seen) && Boolean.FALSE.equals(now.get(4));
    }

    public static boolean relevant(String name) {
        return name == null || name.equals("system") || name.startsWith("volume_")
            || name.startsWith("mute_streams_affected");
    }
}
