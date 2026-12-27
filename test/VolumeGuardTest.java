package com.example.pilinara;

import java.util.List;

public final class VolumeGuardTest {
    public static void main(String[] args) {
        var a = List.of(9,0,15,"speaker",false,false);
        var fixed = List.of(9,0,15,"speaker",true,false);
        assert VolumeGuard.accepts(true,a,a,.3);
        assert !VolumeGuard.accepts(false,a,a,.3);
        assert !VolumeGuard.accepts(true,a,null,.3);
        assert !VolumeGuard.accepts(true,null,a,.3);
        assert !VolumeGuard.accepts(true,fixed,fixed,.3);
        assert !VolumeGuard.accepts(true,a,a,Double.NaN);
        assert !VolumeGuard.accepts(true,a,List.of(2,0,15,"speaker",false,false),.7);
        assert !VolumeGuard.accepts(true,a,List.of(9,0,15,"bt",false,false),.7);
        assert !VolumeGuard.accepts(true,a,List.of(9,0,15,"speaker",false,true),.7);
        assert !VolumeGuard.accepts(true,a,List.of(9,0,16,"speaker",false,false),.7);
        assert VolumeGuard.valid(0,2,10,true);
        assert !VolumeGuard.valid(0,2,10,false);
        assert !VolumeGuard.valid(2,2,2,false);
        assert VolumeGuard.relevant("volume_music_speaker");
        assert VolumeGuard.relevant(null);
        assert !VolumeGuard.relevant("screen_brightness");
        System.out.println("VolumeGuard PASS");
    }
}
