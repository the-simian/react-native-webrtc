# react-native-webrtc #1848 reproduction

A React Native 0.88 app (new architecture, bridgeless) that shows a JS reload
leaving the microphone recording on Android, and runs the reload scenarios
against a build of `react-native-webrtc`.

The call is a loopback between two `RTCPeerConnection`s in the same process, so
the audio device module records without a server. The banner at the top shows
the app's active recording sessions as `AudioManager` reports them
(`RecordingProbe.kt`), so a leaked session is visible on screen: red with a
session id while the microphone records, green when it does not. "JS loaded at"
changes on every reload.

## Run it by hand

```sh
npm install                 # installs react-native-webrtc 155.0.2 from npm (unfixed)
npx react-native start      # Metro, in its own terminal
npx react-native run-android
```

1. Tap **Start call**. The banner turns red.
2. Tap **Reload JS**. On 155.0.2 the banner stays red with the same session id.
3. Tap **Start call** and **Hang up**. The first session is still recording.

To run a local checkout of `react-native-webrtc` instead (for example the fix
branch), replace the installed copy and rebuild:

```sh
rsync -a --delete --exclude node_modules --exclude examples --exclude .git \
  ../react-native-webrtc/ node_modules/react-native-webrtc/
npx react-native run-android
```

## Run the scenarios

`prove.sh` installs an APK on the connected emulator, drives each scenario by
button text, and records the recording sessions that `dumpsys audio` lists for
the app at each step, whether the app process stayed the same, and the crash
buffer. Metro must be running.

```sh
(cd android && ./gradlew assembleDebug -PreactNativeArchitectures=x86_64)   # for an x86_64 emulator
./prove.sh android/app/build/outputs/apk/debug/app-debug.apk out \
  midcall noCall afterHangup video muted releasedTrack connecting screenStart screenActive twoReloads
cat out/transcript.txt
```

| Scenario | What it does |
|---|---|
| `midcall` | call, reload, check at +10 s and +30 s, second call, hang up |
| `noCall` | reload with no call, then a call |
| `afterHangup` | call, hang up, reload, call |
| `video` | video call, reload (camera must close), video call |
| `muted` | mute, unmute, mute, reload while muted, call |
| `releasedTrack` | `track.release()` on the audio track while its stream is kept, reload |
| `connecting` | ten rounds of a reload 0 to 50 ms after the call reaches `connecting`, while ICE checks run |
| `screenStart` | grant screen capture with a reload queued, so the reload lands while capture starts |
| `screenActive` | screen sharing, reload (projection service must stop) |
| `twoReloads` | two reloads during a call |
