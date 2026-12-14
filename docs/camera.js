// Comptage par la caméra : détecteur de posture MediaPipe (dans le navigateur, rien n'est envoyé),
// puis le même compteur que l'app iPhone (MotionRepCounter, signal hauteur tête/épaules).
const MP = "https://cdn.jsdelivr.net/npm/@mediapipe/tasks-vision@1.4.0";
const MODEL = "https://storage.googleapis.com/mediapipe-models/pose_landmarker/pose_landmarker_lite/float16/1/pose_landmarker_lite.task";

const config = {
  minAmplitudeFraction: 0.04, adaptiveFactor: 0.45, minRepInterval: 0.4, resetAfterLost: 2.5,
  maxJumpFraction: 0.25, maxRestForAmplitude: 5, amplitudeHistory: 5, descentLead: 1.5, topTolerance: 0.25,
  maxRepDuration: 8,
};

/** Portage de MotionRepCounter (PushUpCore). Valeurs : hauteur, y vers le haut. */
export class MotionRepCounter {
  constructor() { this.count = 0; this.amplitudes = []; this.lastRep = null; this.lastRepTime = -Infinity; this.resetTracking(); }
  resetTracking() {
    this.phase = "idle"; this.top = null; this.bottom = null; this.lastValue = null; this.lastSeen = null;
    this.pendingBottom = null; this.descent = null; this.upHistory = []; this.topTime = 0;
  }
  get typicalAmplitude() {
    if (!this.amplitudes.length) return null;
    return [...this.amplitudes].sort((a, b) => a - b)[Math.floor(this.amplitudes.length / 2)];
  }
  threshold(ref) {
    const min = config.minAmplitudeFraction * ref;
    const t = this.typicalAmplitude;
    return t != null ? Math.max(min, config.adaptiveFactor * t) : min;
  }
  depth(v, ref) {
    if (this.top == null || this.phase === "idle") return null;
    const expected = this.typicalAmplitude ?? 2 * this.threshold(ref);
    return Math.max(0, Math.min(1, (this.top - v) / expected));
  }
  process(v, ref, t) {
    if (v == null) { if (this.lastSeen != null && t - this.lastSeen > config.resetAfterLost) this.resetTracking(); return false; }
    if (this.lastValue != null && Math.abs(v - this.lastValue) > config.maxJumpFraction * ref) this.resetTracking();
    this.lastValue = v; this.lastSeen = t;
    const th = this.threshold(ref);
    switch (this.phase) {
      case "idle":
        this.top = v; this.bottom = v; this.topTime = t; this.phase = "up"; break;
      case "up": {
        if (v >= (this.top ?? v)) this.topTime = t;
        const currentTop = Math.max(this.top ?? v, v);
        this.top = currentTop;
        this.upHistory.push({ t, v });
        if (t - this.upHistory[0].t > config.descentLead) this.upHistory = this.upHistory.filter((p) => t - p.t <= config.descentLead);
        if (currentTop - v >= th) {
          const recentTop = this.upHistory.length ? Math.max(...this.upHistory.map((p) => p.v)) : currentTop;
          const left = [...this.upHistory].reverse().find((p) => recentTop - p.v <= config.topTolerance * th);
          const leftTop = left ? left.t : this.topTime;
          this.upHistory = [];
          if (this.pendingBottom && t - this.pendingBottom.time <= config.maxRestForAmplitude) this.recordAmplitude(recentTop - this.pendingBottom.value);
          this.pendingBottom = null;
          this.phase = "down"; this.bottom = v;
          this.descent = { top: recentTop, start: Math.max(this.topTime, leftTop) };
        }
        break;
      }
      case "down": {
        if (this.descent && t - this.descent.start > config.maxRepDuration) {
          this.phase = "up"; this.top = v; this.topTime = t; this.bottom = v; this.descent = null; this.pendingBottom = null;
          this.upHistory = [{ t, v }];
          return false;
        }
        const currentBottom = Math.min(this.bottom ?? v, v);
        this.bottom = currentBottom;
        if (v - currentBottom >= th) {
          this.phase = "up"; this.top = v; this.topTime = t; this.pendingBottom = { value: currentBottom, time: t };
          if (t - this.lastRepTime >= config.minRepInterval) {
            this.count += 1; this.lastRepTime = t;
            const start = this.descent?.start ?? t;
            this.lastRep = { start, end: t, amplitude: (this.descent?.top ?? v) - currentBottom };
            return true;
          }
        }
        break;
      }
    }
    return false;
  }
  recordAmplitude(a) {
    const t = this.typicalAmplitude;
    if (t != null && a > 2.5 * t) return;
    this.amplitudes.push(a);
    if (this.amplitudes.length > config.amplitudeHistory) this.amplitudes.shift();
  }
}

/** Hauteur tête/épaules (nez 0, épaules 11 et 12), avec correction quand un point disparaît. */
class HeadHeightSignal {
  constructor() { this.offsets = new Map(); }
  value(landmarks, h) {
    const visible = [0, 11, 12].map((i) => [i, landmarks[i]]).filter(([, p]) => p && (p.visibility ?? 1) >= 0.3).map(([i, p]) => [i, (1 - p.y) * h]);
    if (!visible.length) return null;
    if (visible.length === 3) {
      const mean = visible.reduce((a, [, y]) => a + y, 0) / 3;
      for (const [i, y] of visible) this.offsets.set(i, y - mean);
    }
    const corrected = visible.map(([i, y]) => y - (this.offsets.get(i) ?? 0));
    return corrected.reduce((a, b) => a + b, 0) / corrected.length;
  }
}

let landmarkerPromise = null;
async function landmarker() {
  landmarkerPromise ??= (async () => {
    const { FilesetResolver, PoseLandmarker } = await import(`${MP}/vision_bundle.mjs`);
    const fileset = await FilesetResolver.forVisionTasks(`${MP}/wasm`);
    const options = (delegate) => ({
      baseOptions: { modelAssetPath: MODEL, delegate }, runningMode: "VIDEO", numPoses: 1,
      minPoseDetectionConfidence: 0.5, minPosePresenceConfidence: 0.5, minTrackingConfidence: 0.5,
    });
    try { return await PoseLandmarker.createFromOptions(fileset, options("GPU")); }
    catch { return await PoseLandmarker.createFromOptions(fileset, options("CPU")); }
  })();
  return landmarkerPromise;
}

export class CameraCounter {
  /** onRep({ duration, amplitude }) à chaque pompe ; onHint(texte) pour guider. */
  constructor(container, onRep, onHint) {
    this.container = container; this.onRep = onRep; this.onHint = onHint;
    this.counter = new MotionRepCounter(); this.signal = new HeadHeightSignal();
    this.running = false; this.lastSeenAt = 0;
  }

  async start() {
    this.container.innerHTML = `<video playsinline muted autoplay></video><canvas></canvas><div class="depth"><div></div></div>`;
    this.video = this.container.querySelector("video");
    this.canvas = this.container.querySelector("canvas");
    this.container.classList.add("on");
    this.onHint("Chargement de la détection…");
    this.stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: "user", width: { ideal: 640 }, height: { ideal: 480 } }, audio: false });
    this.video.srcObject = this.stream;
    await this.video.play();
    this.pose = await landmarker();
    this.running = true;
    this.t0 = performance.now();
    this.onHint("Posez le téléphone debout, à 1 à 2 m, et mettez-vous de profil ou de face");
    this.loop();
  }

  loop() {
    if (!this.running) return;
    const v = this.video;
    if (v.readyState >= 2) {
      const ts = performance.now();
      try {
        this.pose.detectForVideo(v, ts, (result) => this.handle(result, ts));
      } catch (e) { console.error(e); }
    }
    this.raf = requestAnimationFrame(() => this.loop());
  }

  handle(result, ts) {
    const t = (ts - this.t0) / 1000;
    const w = this.video.videoWidth, h = this.video.videoHeight;
    const lm = result.landmarks?.[0];
    const ref = Math.min(w, h);
    const value = lm ? this.signal.value(lm, h) : null;
    const counted = this.counter.process(value, ref, t);
    this.draw(lm, w, h);
    const bar = this.container.querySelector(".depth div");
    const depth = value != null ? this.counter.depth(value, ref) : null;
    if (bar) bar.style.height = `${Math.round((depth ?? 0) * 100)}%`;
    if (lm) {
      if (t - this.lastSeenAt > 2) this.onHint("Vous êtes détecté : allez-y !");
      this.lastSeenAt = t;
    } else if (t - this.lastSeenAt > 2 && Math.floor(t) % 3 === 0) {
      this.onHint("Personne détectée : reculez le téléphone pour qu'on voie la tête et les épaules");
    }
    if (counted) {
      const r = this.counter.lastRep;
      this.onRep({ duration: r.end - r.start, amplitude: r.amplitude / Math.max(ref, 1) });
    }
  }

  draw(lm, w, h) {
    const c = this.canvas;
    if (c.width !== w) { c.width = w; c.height = h; }
    const g = c.getContext("2d");
    g.clearRect(0, 0, w, h);
    if (!lm) return;
    g.fillStyle = "#F97316";
    for (const i of [0, 11, 12, 13, 14, 15, 16, 23, 24]) {
      const p = lm[i];
      if (!p || (p.visibility ?? 1) < 0.3) continue;
      g.beginPath(); g.arc(p.x * w, p.y * h, i === 0 ? 8 : 6, 0, Math.PI * 2); g.fill();
    }
  }

  stop() {
    this.running = false;
    cancelAnimationFrame(this.raf);
    this.stream?.getTracks().forEach((t) => t.stop());
    this.container.classList.remove("on");
    this.container.innerHTML = "";
  }
}
