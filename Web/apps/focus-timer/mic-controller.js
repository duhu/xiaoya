/**
 * Race-free hold-to-talk microphone capture controller.
 * Ensures releasing/cancelling/suspending while awaiting getUserMedia()
 * immediately stops all media tracks and never starts recording or sends audio.
 */

export function createHoldToTalkController({
  getUserMedia,
  createAudioContext,
  encodeWavBase64,
  onRecordingStateChange = () => {},
  onRecognizeAudio = async () => {},
  onError = () => {},
  onUnsupported = () => {},
}) {
  let pressSeq = 0;
  let activePress = null;

  function stopTracks(stream) {
    if (!stream || typeof stream.getTracks !== "function") return;
    for (const track of stream.getTracks()) {
      try {
        track.stop();
      } catch (_) {}
    }
  }

  async function safeCloseAudioContext(ctx) {
    if (!ctx || typeof ctx.close !== "function") return;
    try {
      await ctx.close();
    } catch (_) {}
  }

  async function startPress() {
    if (typeof getUserMedia !== "function") {
      onUnsupported();
      return;
    }

    // Cancel any leftover press before starting a new one
    if (activePress) {
      await endPress({ cancel: true });
    }

    const press = {
      id: ++pressSeq,
      active: true,
      recording: false,
      stream: null,
      ctx: null,
      src: null,
      node: null,
      chunks: [],
    };
    activePress = press;

    let stream = null;
    try {
      stream = await getUserMedia({ audio: true });

      // User released, cancelled, suspended, or started a newer press while waiting for permission
      if (!press.active || activePress !== press) {
        stopTracks(stream);
        return;
      }

      press.stream = stream;
      const ctx = createAudioContext({ sampleRate: 16000 });
      press.ctx = ctx;

      const src = ctx.createMediaStreamSource(stream);
      press.src = src;

      const node = ctx.createScriptProcessor(4096, 1, 1);
      press.node = node;
      node.onaudioprocess = (e) => {
        if (!press.active) return;
        press.chunks.push(new Float32Array(e.inputBuffer.getChannelData(0)));
      };

      src.connect(node);
      node.connect(ctx.destination);

      if (!press.active || activePress !== press) {
        try { node.disconnect(); } catch (_) {}
        try { src.disconnect?.(); } catch (_) {}
        stopTracks(stream);
        await safeCloseAudioContext(ctx);
        return;
      }

      press.recording = true;
      onRecordingStateChange(true);
    } catch (err) {
      // Clean up any partially initialized resources on failure
      try { press.node?.disconnect(); } catch (_) {}
      try { press.src?.disconnect?.(); } catch (_) {}
      stopTracks(press.stream || stream);
      await safeCloseAudioContext(press.ctx);

      const wasActive = press.active && activePress === press;
      press.active = false;
      press.recording = false;
      if (activePress === press) {
        activePress = null;
      }
      onRecordingStateChange(false);
      if (wasActive) {
        onError(err);
      }
    }
  }

  async function endPress({ cancel = false } = {}) {
    const press = activePress;
    if (!press) return;

    press.active = false;
    activePress = null;
    const wasRecording = press.recording;
    press.recording = false;
    onRecordingStateChange(false);

    // If getUserMedia has not resolved yet, startPress will stop all tracks upon resolution
    if (!press.stream) {
      return;
    }

    try { press.node?.disconnect(); } catch (_) {}
    try { press.src?.disconnect?.(); } catch (_) {}
    stopTracks(press.stream);
    const sampleRate = press.ctx?.sampleRate || 16000;
    await safeCloseAudioContext(press.ctx);
    press.stream = null;
    press.ctx = null;
    press.node = null;
    press.src = null;

    if (cancel || !wasRecording) {
      return;
    }

    try {
      const wavB64 = encodeWavBase64(press.chunks, sampleRate);
      await onRecognizeAudio(wavB64);
    } catch (err) {
      onError(err);
    }
  }

  return {
    startPress,
    endPress,
    cancel: () => endPress({ cancel: true }),
    isRecording: () => Boolean(activePress?.recording),
    hasActivePress: () => Boolean(activePress?.active),
  };
}
