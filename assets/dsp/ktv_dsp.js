(function () {
  'use strict';
  if (window.__myKtvDspInstalled) return;
  window.__myKtvDspInstalled = true;

  const cfg = { vocal: 0, bass: 0, treble: 0, master: 0.85 };
  const attached = new WeakMap();
  const graphs = new Set();
  let audioContext = null;
  let primaryMedia = null;
  let lastCorsBlocked = false;
  let lastMessageAt = 0;

  function report(force) {
    const now = Date.now();
    if (!force && now - lastMessageAt < 400) return;
    lastMessageAt = now;
    const media = primaryMedia && document.contains(primaryMedia)
      ? primaryMedia : document.querySelector('video, audio');
    const graph = media ? attached.get(media) : null;
    let mode = 'idle';
    if (graph) mode = 'active';
    else if (lastCorsBlocked) mode = 'cors_unsupported';
    const payload = {
      hasMedia: !!media,
      playing: !!(media && !media.paused && !media.ended),
      title: document.title || 'YouTube',
      dspMode: mode
    };
    try {
      if (window.MyKtvBridge) window.MyKtvBridge.postMessage(JSON.stringify(payload));
    } catch (_) {}
  }

  function getContext() {
    if (audioContext) return audioContext;
    const Ctx = window.AudioContext || window.webkitAudioContext;
    if (!Ctx) return null;
    try { audioContext = new Ctx({ latencyHint: 'playback' }); }
    catch (_) { audioContext = new Ctx(); }
    return audioContext;
  }

  function resume() {
    if (audioContext && audioContext.state === 'suspended') {
      audioContext.resume().catch(function () {});
    }
  }

  function isCapturable(media) {
    const src = media.currentSrc || media.getAttribute('src') || '';
    if (!src) return null;
    if (src.indexOf('blob:') === 0 || src.indexOf('data:') === 0) return true;
    try {
      const parsed = new URL(src, location.href);
      if (parsed.origin === location.origin) return true;
    } catch (_) { return false; }
    const cors = (media.crossOrigin || '').toLowerCase();
    return cors === 'anonymous' || cors === 'use-credentials';
  }

  function makeGraph(media) {
    const ctx = getContext();
    if (!ctx) return null;

    const source = ctx.createMediaElementSource(media);
    const splitter = ctx.createChannelSplitter(2);
    const merger = ctx.createChannelMerger(2);
    const lMid = ctx.createGain();
    const rMid = ctx.createGain();
    const lSide = ctx.createGain();
    const rSide = ctx.createGain();
    const mid = ctx.createGain();
    const side = ctx.createGain();
    const midLowPass = ctx.createBiquadFilter();
    const midBandHighPass = ctx.createBiquadFilter();
    const midBandLowPass = ctx.createBiquadFilter();
    const midAirHighPass = ctx.createBiquadFilter();
    const midLow = ctx.createGain();
    const midBand = ctx.createGain();
    const midAir = ctx.createGain();
    const sideLeft = ctx.createGain();
    const sideRight = ctx.createGain();
    const bass = ctx.createBiquadFilter();
    const treble = ctx.createBiquadFilter();
    const master = ctx.createGain();
    const limiter = ctx.createDynamicsCompressor();

    lMid.gain.value = 0.5;
    rMid.gain.value = 0.5;
    lSide.gain.value = 0.5;
    rSide.gain.value = -0.5;
    // Three-way center split: retain bass fundamentals and upper instrument detail,
    // while applying the main reduction only to the vocal-heavy presence band.
    midLowPass.type = 'lowpass';
    midLowPass.frequency.value = 220;
    midLowPass.Q.value = Math.SQRT1_2;
    midBandHighPass.type = 'highpass';
    midBandHighPass.frequency.value = 220;
    midBandHighPass.Q.value = Math.SQRT1_2;
    midBandLowPass.type = 'lowpass';
    midBandLowPass.frequency.value = 4200;
    midBandLowPass.Q.value = Math.SQRT1_2;
    midAirHighPass.type = 'highpass';
    midAirHighPass.frequency.value = 4200;
    midAirHighPass.Q.value = Math.SQRT1_2;
    bass.type = 'lowshelf';
    bass.frequency.value = 120;
    treble.type = 'highshelf';
    treble.frequency.value = 8000;
    limiter.threshold.value = -1;
    limiter.knee.value = 3;
    limiter.ratio.value = 16;
    limiter.attack.value = 0.003;
    limiter.release.value = 0.14;

    source.connect(splitter);
    splitter.connect(lMid, 0);
    splitter.connect(rMid, 1);
    lMid.connect(mid);
    rMid.connect(mid);
    splitter.connect(lSide, 0);
    splitter.connect(rSide, 1);
    lSide.connect(side);
    rSide.connect(side);

    // Preserve center bass and high-frequency instrument detail. Most of the
    // reduction is limited to 220 Hz–4.2 kHz, where vocals are prominent.
    mid.connect(midLowPass);
    midLowPass.connect(midLow);
    mid.connect(midBandHighPass);
    midBandHighPass.connect(midBandLowPass);
    midBandLowPass.connect(midBand);
    mid.connect(midAirHighPass);
    midAirHighPass.connect(midAir);
    [midLow, midBand, midAir].forEach(function (node) {
      node.connect(merger, 0, 0);
      node.connect(merger, 0, 1);
    });
    side.connect(sideLeft);
    side.connect(sideRight);
    sideLeft.connect(merger, 0, 0);
    sideRight.connect(merger, 0, 1);

    merger.connect(bass);
    bass.connect(treble);
    treble.connect(master);
    master.connect(limiter);
    limiter.connect(ctx.destination);

    const graph = { media, midLow, midBand, midAir, sideLeft, sideRight, bass, treble, master };
    graphs.add(graph);
    applyGraph(graph);
    return graph;
  }

  function applyGraph(graph) {
    const vocal = Math.max(0, Math.min(1, Number(cfg.vocal) || 0));
    // Keep bass/kick and upper instrument detail. Attenuate the vocal-heavy
    // center presence band more gently so centered instruments remain audible.
    graph.midLow.gain.setTargetAtTime(1, audioContext.currentTime, 0.025);
    graph.midBand.gain.setTargetAtTime(1 - 0.62 * vocal, audioContext.currentTime, 0.025);
    graph.midAir.gain.setTargetAtTime(1 - 0.10 * vocal, audioContext.currentTime, 0.025);
    graph.sideLeft.gain.setTargetAtTime(1, audioContext.currentTime, 0.025);
    graph.sideRight.gain.setTargetAtTime(-1, audioContext.currentTime, 0.025);
    graph.bass.gain.setTargetAtTime(((Number(cfg.bass) || 0.5) - 0.5) * 12, audioContext.currentTime, 0.025);
    graph.treble.gain.setTargetAtTime(((Number(cfg.treble) || 0.5) - 0.5) * 12, audioContext.currentTime, 0.025);
    const master = Number.isFinite(Number(cfg.master)) ? Number(cfg.master) : 0.85;
    const compensation = 1 + 0.08 * vocal;
    graph.master.gain.setTargetAtTime(Math.max(0, Math.min(1, master * compensation)), audioContext.currentTime, 0.025);
  }

  function attach(media) {
    if (!(media instanceof HTMLMediaElement)) return;
    const previous = attached.get(media);
    if (previous && !previous.blocked) return;
    const capturable = isCapturable(media);
    if (capturable === null) return;
    if (!capturable) {
      lastCorsBlocked = true;
      attached.set(media, { blocked: true });
      report(true);
      return;
    }
    try {
      const graph = makeGraph(media);
      if (!graph) return;
      attached.set(media, graph);
      lastCorsBlocked = false;
      primaryMedia = media;
      resume();
      report(true);
    } catch (error) {
      lastCorsBlocked = true;
      attached.set(media, { blocked: true, error: String(error) });
      report(true);
    }
  }

  function scan() {
    document.querySelectorAll('video, audio').forEach(function (media) {
      if (!attached.has(media)) attach(media);
    });
    report(false);
  }

  window.MyKTVDSP = {
    setConfig: function (next) {
      if (!next || typeof next !== 'object') return;
      ['vocal', 'bass', 'treble', 'master'].forEach(function (key) {
        if (Number.isFinite(Number(next[key]))) cfg[key] = Number(next[key]);
      });
      graphs.forEach(applyGraph);
      report(true);
    },
    rescan: scan
  };

  ['pointerdown', 'touchstart', 'click'].forEach(function (eventName) {
    document.addEventListener(eventName, function () {
      resume();
      scan();
    }, { capture: true, passive: true });
  });
  ['play', 'playing', 'loadedmetadata', 'durationchange', 'pause', 'ended'].forEach(function (eventName) {
    document.addEventListener(eventName, function (event) {
      const media = event.target;
      if (!(media instanceof HTMLMediaElement)) return;
      if (eventName === 'play' || eventName === 'playing') primaryMedia = media;
      attach(media);
      resume();
      report(true);
    }, true);
  });

  const observer = new MutationObserver(function () { scan(); });
  observer.observe(document.documentElement || document, { childList: true, subtree: true });
  window.addEventListener('yt-navigate-finish', scan);
  window.addEventListener('popstate', scan);
  scan();
})();
