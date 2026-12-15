// Comptage par la caméra : détecteur de posture MediaPipe (dans le navigateur, rien n'est envoyé),
// puis le même compteur que l'app iPhone (MotionRepCounter, signal hauteur tête/épaules).
const MP = "https://cdn.jsdelivr.net/npm/@mediapipe/tasks-vision@1.4.0";
const MODEL = "https://storage.googleapis.com/mediapipe-models/pose_landmarker/pose_landmarker_lite/float16/1/pose_landmarker_lite.task";

const FACE_MODEL = "https://storage.googleapis.com/mediapipe-models/face_detector/blaze_face_short_range/float16/1/blaze_face_short_range.tflite";

export const defaultConfig = {
  minAmplitudeFraction: 0.04, adaptiveFactor: 0.45, minRepInterval: 0.4, resetAfterLost: 2.5,
  maxJumpFraction: 0.25, maxRestForAmplitude: 5, amplitudeHistory: 5, calibratedFactor: 0.3,
  descentLead: 1.5, topTolerance: 0.25, maxRepDuration: 8,
};

/** Portage de MotionRepCounter (PushUpCore). Valeurs : hauteur, y vers le haut. */
export class MotionRepCounter {
  constructor(config = defaultConfig) { this.config = config; this.calibration = null; this.count = 0; this.amplitudes = []; this.lastRep = null; this.lastRepTime = -Infinity; this.resetTracking(); }
  resetTracking() {
    this.phase = "idle"; this.top = null; this.bottom = null; this.lastValue = null; this.lastSeen = null;
    this.pendingBottom = null; this.descent = null; this.upHistory = []; this.topTime = 0;
  }
  get typicalAmplitude() {
    if (!this.amplitudes.length) return null;
    return [...this.amplitudes].sort((a, b) => a - b)[Math.floor(this.amplitudes.length / 2)];
  }
  threshold(ref) {
    const config = this.config;
    const min = config.minAmplitudeFraction * ref;
    const t = this.typicalAmplitude;
    if (t != null) return Math.max(min, config.adaptiveFactor * t);
    if (this.calibration) return Math.max(min, config.calibratedFactor * this.calibration * ref);
    return min;
  }
  depth(v, ref) {
    if (this.top == null || this.phase === "idle") return null;
    const expected = this.typicalAmplitude ?? (this.calibration ? this.calibration * ref : 2 * this.threshold(ref));
    return Math.max(0, Math.min(1, (this.top - v) / expected));
  }
  process(v, ref, t) {
    const config = this.config;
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
    const config = this.config;
    const t = this.typicalAmplitude;
    if (t != null && a > 2.5 * t) return;
    this.amplitudes.push(a);
    if (this.amplitudes.length > config.amplitudeHistory) this.amplitudes.shift();
  }
}

/** Portage de CalibratedRepCounter : calibrage mémorisé + compteur témoin sans calibrage. */
export class CalibratedRepCounter {
  static needed = 3;
  constructor(config = defaultConfig, calibration = null) {
    this.config = config; this.calibration = calibration > 0 ? calibration : null;
    this.main = new MotionRepCounter(config); this.main.calibration = this.calibration;
    this.witness = this.calibration ? new MotionRepCounter(config) : null;
    this.aheadSince = null;
  }
  get count() { return this.main.count; }
  get lastRep() { return this.main.lastRep; }
  get calibrated() { return this.main.amplitudes.length >= CalibratedRepCounter.needed; }
  learnedAmplitude(ref) {
    if (!this.calibrated || ref <= 0) return null;
    return this.main.typicalAmplitude / ref;
  }
  threshold(ref) { return this.main.threshold(ref); }
  depth(v, ref) { return this.main.depth(v, ref); }
  process(v, ref, t) {
    const counted = this.main.process(v, ref, t);
    const w = this.witness;
    if (!w) return counted;
    w.process(v, ref, t);
    if (this.main.amplitudes.length >= 2) { this.witness = null; this.aheadSince = null; }
    else if (w.count - this.main.count >= 2) {
      this.aheadSince ??= t;
      if (t - this.aheadSince >= 1) {
        // Calibrage trop exigeant : on bascule sur le témoin.
        this.main = w; this.witness = null; this.aheadSince = null; this.calibration = null;
        return true;
      }
    } else this.aheadSince = null;
    return counted;
  }
}

/** Filtre « 1 € » (OneEuroFilter.swift). */
class OneEuroFilter {
  constructor(minCutoff, beta, dCutoff = 1) { this.minCutoff = minCutoff; this.beta = beta; this.dCutoff = dCutoff; this.reset(); }
  reset() { this.last = null; this.lastT = null; this.dx = 0; }
  static alpha(cutoff, dt) { const tau = 1 / (2 * Math.PI * cutoff); return 1 / (1 + tau / dt); }
  filter(v, t) {
    if (this.last == null || this.lastT == null || t <= this.lastT) { this.last = v; this.lastT = t; return v; }
    const dt = t - this.lastT;
    const aD = OneEuroFilter.alpha(this.dCutoff, dt);
    this.dx = aD * ((v - this.last) / dt) + (1 - aD) * this.dx;
    const a = OneEuroFilter.alpha(this.minCutoff + this.beta * Math.abs(this.dx), dt);
    this.last = a * v + (1 - a) * this.last; this.lastT = t;
    return this.last;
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

let visionPromise = null;
const vision = () => (visionPromise ??= (async () => {
  const mod = await import(`${MP}/vision_bundle.mjs`);
  return { mod, fileset: await mod.FilesetResolver.forVisionTasks(`${MP}/wasm`) };
})());

async function withDelegate(create) {
  try { return await create("GPU"); } catch { return await create("CPU"); }
}

const detectors = {};
function detector(kind) {
  detectors[kind] ??= (async () => {
    const { mod, fileset } = await vision();
    if (kind === "floor") {
      return withDelegate((delegate) => mod.FaceDetector.createFromOptions(fileset, {
        baseOptions: { modelAssetPath: FACE_MODEL, delegate }, runningMode: "VIDEO", minDetectionConfidence: 0.5,
      }));
    }
    return withDelegate((delegate) => mod.PoseLandmarker.createFromOptions(fileset, {
      baseOptions: { modelAssetPath: MODEL, delegate }, runningMode: "VIDEO", numPoses: 1,
      minPoseDetectionConfidence: 0.5, minPosePresenceConfidence: 0.5, minTrackingConfidence: 0.5,
    }));
  })();
  return detectors[kind];
}

/** Comptage par la caméra avant. kind : "body" (posé debout, à distance) ou "floor" (à plat sous la tête). */
export class CameraCounter {
  /** onRep({ duration, amplitude }) à chaque pompe ; onHint(texte) pour guider. */
  constructor(container, kind, calibration, onRep, onHint) {
    this.container = container; this.kind = kind; this.onRep = onRep; this.onHint = onHint;
    if (kind === "floor") {
      // Le visage peut disparaître tout en bas puis réapparaître un peu plus loin.
      this.counter = new CalibratedRepCounter({ ...defaultConfig, maxJumpFraction: 0.6, resetAfterLost: 4 }, calibration);
      this.filter = new OneEuroFilter(1.5, 0.01);
      this.lastFaceAt = null;
    } else {
      this.counter = new CalibratedRepCounter(defaultConfig, calibration);
      this.signal = new HeadHeightSignal();
    }
    this.running = false; this.lastSeenAt = -10; this.ref = 1000;
  }

  get setupHint() {
    return this.kind === "floor"
      ? "Posez le téléphone à plat au sol, écran vers le haut, sous votre tête"
      : "Posez le téléphone debout, à 1 à 2 m, pour qu'il voie votre tête et vos épaules";
  }

  async start() {
    this.container.innerHTML = `<video playsinline muted autoplay></video><canvas></canvas><div class="depth"><div></div></div>`;
    this.video = this.container.querySelector("video");
    this.canvas = this.container.querySelector("canvas");
    this.container.classList.add("on");
    if (this.kind === "floor") this.container.classList.add("small");
    this.onHint("Chargement de la détection…");
    this.stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: "user", width: { ideal: 640 }, height: { ideal: 480 } }, audio: false });
    this.video.srcObject = this.stream;
    await this.video.play();
    this.model = await detector(this.kind);
    this.running = true;
    this.t0 = performance.now();
    this.onHint(this.setupHint);
    this.loop();
  }

  loop() {
    if (!this.running) return;
    const v = this.video;
    if (v.readyState >= 2) {
      const ts = performance.now();
      try {
        if (this.kind === "floor") this.handleFace(this.model.detectForVideo(v, ts), ts);
        else this.model.detectForVideo(v, ts, (result) => this.handlePose(result, ts));
      } catch (e) { console.error(e); }
    }
    this.raf = requestAnimationFrame(() => this.loop());
  }

  handlePose(result, ts) {
    const t = (ts - this.t0) / 1000;
    const w = this.video.videoWidth, h = this.video.videoHeight;
    const lm = result.landmarks?.[0];
    this.ref = Math.min(w, h);
    const value = lm ? this.signal.value(lm, h) : null;
    this.drawPose(lm, w, h);
    this.feed(value, t);
  }

  handleFace(result, ts) {
    const t = (ts - this.t0) / 1000;
    const w = this.video.videoWidth, h = this.video.videoHeight;
    const short = Math.min(w, h);
    const faces = result?.detections ?? [];
    let size = null, box = null;
    for (const f of faces) {
      const b = f.boundingBox;
      if (!b) continue;
      const s = Math.max(b.width, b.height) / short;
      if (size == null || s > size) { size = s; box = b; }
    }
    this.ref = 1000;
    let value = null;
    if (size != null) {
      if (this.lastFaceAt != null && t - this.lastFaceAt > 0.5) this.filter.reset();
      value = this.filter.filter(100 / Math.max(size, 0.01), t);
      this.lastFaceAt = t;
    }
    this.drawBox(box, w, h);
    this.feed(value, t);
  }

  feed(value, t) {
    const counted = this.counter.process(value, this.ref, t);
    const bar = this.container.querySelector(".depth div");
    const depth = value != null ? this.counter.depth(value, this.ref) : null;
    if (bar) bar.style.height = `${Math.round((depth ?? 0) * 100)}%`;
    if (value != null) {
      if (t - this.lastSeenAt > 2) this.onHint(this.kind === "floor" ? "Visage détecté : allez-y !" : "Vous êtes détecté : allez-y !");
      this.lastSeenAt = t;
    } else if (t - this.lastSeenAt > 3) {
      this.onHint(this.kind === "floor" ? "Visage non détecté : placez le téléphone sous votre tête" : "Personne détectée : reculez le téléphone pour qu'on voie la tête et les épaules");
    }
    if (counted) {
      // Après une bascule sur le compteur témoin, le total peut avancer de plusieurs pompes d'un coup.
      const r = this.counter.lastRep;
      this.delivered ??= 0;
      while (this.delivered < this.counter.count) {
        this.delivered += 1;
        this.onRep({ duration: r.end - r.start, amplitude: r.amplitude / Math.max(this.ref, 1) });
      }
    }
  }

  prepareCanvas(w, h) {
    const c = this.canvas;
    if (c.width !== w) { c.width = w; c.height = h; }
    const g = c.getContext("2d");
    g.clearRect(0, 0, w, h);
    return g;
  }

  drawPose(lm, w, h) {
    const g = this.prepareCanvas(w, h);
    if (!lm) return;
    g.fillStyle = "#F97316";
    for (const i of [0, 11, 12, 13, 14, 15, 16, 23, 24]) {
      const p = lm[i];
      if (!p || (p.visibility ?? 1) < 0.3) continue;
      g.beginPath(); g.arc(p.x * w, p.y * h, i === 0 ? 8 : 6, 0, Math.PI * 2); g.fill();
    }
  }

  drawBox(b, w, h) {
    const g = this.prepareCanvas(w, h);
    if (!b) return;
    g.strokeStyle = "#F97316"; g.lineWidth = 4;
    g.strokeRect(b.originX, b.originY, b.width, b.height);
  }

  /** Amplitude apprise (à mémoriser pour la séance suivante), si assez de pompes ont été mesurées. */
  learnedAmplitude() { return this.counter.learnedAmplitude(this.ref); }

  stop() {
    this.running = false;
    cancelAnimationFrame(this.raf);
    this.stream?.getTracks().forEach((t) => t.stop());
    this.container.classList.remove("on", "small");
    this.container.innerHTML = "";
  }
}
