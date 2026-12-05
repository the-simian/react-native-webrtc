import React, { useEffect, useRef, useState } from 'react';
import { Button, DevSettings, NativeModules, StyleSheet, Text, View } from 'react-native';
import { mediaDevices, MediaStream, RTCPeerConnection } from 'react-native-webrtc';

// Reproduction for react-native-webrtc#1848: a JS reload during a call leaves the
// microphone recording. The call is a loopback between two peer connections in
// this process, so the audio device module records without any server.

const loadedAt = new Date().toLocaleTimeString();

function useActiveRecordingSessions(): number[] {
  const [sessions, setSessions] = useState<number[]>([]);
  useEffect(() => {
    const poll = async () => setSessions(await NativeModules.RecordingProbe.activeSessions());
    poll();
    const timer = setInterval(poll, 1000);
    return () => clearInterval(timer);
  }, []);
  return sessions;
}

export default function App() {
  const pcs = useRef<RTCPeerConnection[]>([]);
  const stream = useRef<MediaStream | null>(null);
  const [status, setStatus] = useState('idle');
  const sessions = useActiveRecordingSessions();

  const log = (message: string) => {
    console.log(`RNW_REPRO ${message}`);
    setStatus(message);
  };

  // reloadWhenConnecting reloads 0 to 50 ms after the call reaches "connecting",
  // while ICE checks run and peer connection callbacks are still arriving.
  const start = async (video: boolean, reloadWhenConnecting = false) => {
    log('call starting');
    const local = await mediaDevices.getUserMedia({ audio: true, video });
    stream.current = local;
    const a = new RTCPeerConnection({ iceServers: [] });
    const b = new RTCPeerConnection({ iceServers: [] });
    pcs.current = [a, b];
    a.addEventListener('icecandidate', (e: any) => e.candidate && b.addIceCandidate(e.candidate));
    b.addEventListener('icecandidate', (e: any) => e.candidate && a.addIceCandidate(e.candidate));
    b.addEventListener('connectionstatechange', () => {
      log(`call ${b.connectionState}`);
      if (reloadWhenConnecting && b.connectionState === 'connecting') {
        const delay = Math.floor(Math.random() * 50);
        log(`reloading ${delay} ms into connecting`);
        setTimeout(() => DevSettings.reload(), delay);
      }
    });
    local.getTracks().forEach(t => a.addTrack(t, local));
    const offer = await a.createOffer({});
    await a.setLocalDescription(offer);
    await b.setRemoteDescription(offer);
    const answer = await b.createAnswer();
    await b.setLocalDescription(answer);
    await a.setRemoteDescription(answer);
  };

  const toggleMute = () => {
    const track = stream.current?.getAudioTracks()[0];
    if (track) {
      track.enabled = !track.enabled;
      log(track.enabled ? 'unmuted' : 'muted');
    }
  };

  // Releases the audio track natively while it is still listed in its stream.
  const releaseAudioTrack = () => {
    const track = stream.current?.getAudioTracks()[0];
    if (track) {
      track.release();
      log('audio track released');
    }
  };

  const shareScreen = async () => {
    log('screen requested');
    try {
      await mediaDevices.getDisplayMedia();
      log('screen sharing');
    } catch (e) {
      log(`screen failed: ${String(e)}`);
    }
  };

  // React Native pauses JS timers while the permission prompt covers the app, so
  // this reload fires as soon as the prompt closes, while the capture is starting.
  const shareScreenThenReload = () => {
    setTimeout(() => DevSettings.reload(), 500);
    shareScreen();
  };

  const hangUp = () => {
    pcs.current.forEach(pc => pc.close());
    pcs.current = [];
    stream.current?.release();
    stream.current = null;
    log('hung up');
  };

  const recording = sessions.length > 0;

  return (
    <View style={styles.body}>
      <View testID="mic" style={[styles.mic, recording ? styles.micOn : styles.micOff]}>
        <Text style={styles.micText}>
          {recording ? `MIC RECORDING (session ${sessions.join(', ')})` : 'MIC IDLE'}
        </Text>
      </View>
      <Text testID="status" style={styles.status}>
        {status}
      </Text>
      <Text style={styles.loaded}>JS loaded at {loadedAt}</Text>
      <Button testID="start" title="Start call" onPress={() => start(false)} />
      <Button testID="startvideo" title="Start video call" onPress={() => start(true)} />
      <Button
        testID="startreload"
        title="Start call, reload when connecting"
        onPress={() => start(false, true)}
      />
      <Button testID="mute" title="Toggle mute" onPress={toggleMute} />
      <Button testID="release" title="Release audio track" onPress={releaseAudioTrack} />
      <Button testID="screen" title="Share screen" onPress={shareScreen} />
      <Button testID="screenreload" title="Share screen, then reload" onPress={shareScreenThenReload} />
      <Button testID="hangup" title="Hang up" onPress={hangUp} />
      <Button testID="reload" title="Reload JS" onPress={() => DevSettings.reload()} />
    </View>
  );
}

const styles = StyleSheet.create({
  body: { flex: 1, justifyContent: 'center', gap: 12, padding: 32 },
  mic: { padding: 16, borderRadius: 8 },
  micOn: { backgroundColor: '#c62828' },
  micOff: { backgroundColor: '#2e7d32' },
  micText: { color: 'white', fontSize: 20, fontWeight: 'bold', textAlign: 'center' },
  status: { fontSize: 22, textAlign: 'center' },
  loaded: { fontSize: 14, textAlign: 'center', color: '#666' },
});
