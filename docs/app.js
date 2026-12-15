// PushUp, version web : Aujourd'hui, Progrès, Profil, séance guidée (comptage au toucher ou par la caméra).
import * as E from "./engine.js";
import * as S from "./store.js";

const app = document.getElementById("app");
let data = S.load();
let tab = "today";
let overlay = null; // { kind, ... }
let monthShown = new Date();

// ---------- Utilitaires ----------
const esc = (s) => String(s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
const fmtDay = (d, opts = { weekday: "long", day: "numeric", month: "long" }) => new Date(d).toLocaleDateString("fr-FR", opts);
const fmtTime = (d) => new Date(d).toLocaleTimeString("fr-FR", { hour: "2-digit", minute: "2-digit" });
const fmtDuration = (s) => { s = Math.round(s); return s >= 60 ? `${Math.floor(s / 60)} min ${String(s % 60).padStart(2, "0")}` : `${s} s`; };
const cap = (s) => s.charAt(0).toUpperCase() + s.slice(1);
const goal = () => data.settings.dailyGoal ?? S.DEFAULT_GOAL;
const isCameraMode = (m) => m === "camera" || m === "floor";
const countMode = () => data.settings.webCountMode ?? (data.settings.webCamera ? "camera" : "series");
const persist = () => S.save(data);
const todaySessions = () => data.sessions.filter((s) => E.sameDay(s.startedAt, new Date()));
const todayTotal = () => todaySessions().reduce((a, s) => a + s.count, 0);
const WEEKDAYS = [[2, "L"], [3, "M"], [4, "M"], [5, "J"], [6, "V"], [7, "S"], [1, "D"]];
const WEEKDAY_NAMES = { 1: "dimanche", 2: "lundi", 3: "mardi", 4: "mercredi", 5: "jeudi", 6: "vendredi", 7: "samedi" };

function planLabel(plan, state) {
  if (plan.isMini) return "Mini-série";
  if (plan.isTest) return state?.afterTaper ? "Test final" : "Test du maximum";
  if (plan.isTaper) return "Séance légère";
  return `Niveau ${plan.level} · Jour ${plan.day}`;
}
function setsText(plan) {
  if (plan.isTest) return "1 série : le plus possible";
  return plan.sets.map((s) => `${s.target}${s.isMax ? "+" : ""}`).join(" · ");
}
function sessionLabel(s) {
  if (s.isTest) return "Test";
  if (s.isMiniSet) return "Mini-série";
  if (s.programLevel != null && s.programDay != null) return s.programDay === 0 ? "Séance légère" : `Niveau ${s.programLevel} · J${s.programDay}`;
  return s.source === "manual" ? "Saisie manuelle" : "Séance libre";
}

function ring(value, total, size = 150, stroke = 14, inner = "") {
  const r = (size - stroke) / 2, c = 2 * Math.PI * r;
  const p = Math.min(1, total > 0 ? value / total : 0);
  return `<svg class="ring" width="${size}" height="${size}" viewBox="0 0 ${size} ${size}">
    <circle cx="${size / 2}" cy="${size / 2}" r="${r}" stroke-width="${stroke}" class="ring-bg"/>
    <circle cx="${size / 2}" cy="${size / 2}" r="${r}" stroke-width="${stroke}" class="ring-fg"
      stroke-dasharray="${c}" stroke-dashoffset="${c * (1 - p)}" transform="rotate(-90 ${size / 2} ${size / 2})"/>
    ${inner}</svg>`;
}

function toast(msg) {
  const t = document.createElement("div");
  t.className = "toast"; t.textContent = msg;
  document.body.appendChild(t);
  setTimeout(() => t.remove(), 2600);
}

// ---------- Rendu ----------
function render() {
  if (data.program) {
    const checked = E.checkInactivity(data.program, new Date());
    if (checked !== data.program) { data.program = checked; persist(); }
  }
  if (overlay?.kind === "workout") return; // la séance gère son propre affichage
  const views = { today: todayView, progress: progressView, profile: profileView };
  app.innerHTML = `
    <main class="screen">${overlay ? overlayView() : views[tab]()}</main>
    ${overlay ? "" : `<nav class="tabbar">
      ${[["today", "Aujourd'hui", "🏠"], ["progress", "Progrès", "📊"], ["profile", "Profil", "👤"]].map(([k, l, i]) =>
        `<button data-tab="${k}" class="${tab === k ? "on" : ""}"><span>${i}</span>${l}</button>`).join("")}
    </nav>`}`;
}

function overlayView() {
  switch (overlay.kind) {
    case "manual": return manualView();
    case "end": return endView();
    case "plan": return planView();
    case "setup": return setupView();
    case "session": return sessionDetailView();
    case "month": return monthView();
    default: return "";
  }
}

// ---------- Aujourd'hui ----------
function todayView() {
  const total = todayTotal(), g = goal();
  const st = E.streak(data.sessions, g, new Date());
  const remaining = Math.max(0, g - total);
  return `
    <header class="title"><p class="eyebrow">${cap(fmtDay(new Date()))}</p><h1>Aujourd'hui</h1></header>
    <section class="card hero">
      ${ring(total, g, 170, 16, `<text x="85" y="82" class="ring-num">${total}</text><text x="85" y="108" class="ring-sub">/ ${g}</text>`)}
      <div class="hero-side">
        <p class="big">${remaining === 0 ? "Objectif atteint ✅" : `Encore ${remaining}`}</p>
        <p class="muted">${st.current > 0 ? `🔥 ${st.current} jour${st.current > 1 ? "s" : ""} de suite` : "Atteignez l'objectif pour lancer une série"}</p>
        ${st.jokers ? `<p class="muted">🛡️ ${st.jokers} joker${st.jokers > 1 ? "s" : ""} en réserve</p>` : ""}
      </div>
    </section>
    ${programCard()}
    <section class="row2">
      <button class="btn secondary" data-action="free">▶︎ Séance libre</button>
      <button class="btn secondary" data-action="manual">✏️ Ajouter</button>
    </section>
    ${todaySessions().length ? `<h2>Séances du jour</h2><section class="card list">
      ${todaySessions().sort((a, b) => b.startedAt - a.startedAt).map(sessionRow).join("")}</section>` : ""}`;
}

function sessionRow(s) {
  return `<button class="list-row" data-session="${s.id}">
    <span><strong>${s.count} pompes</strong><small>${sessionLabel(s)} · ${fmtTime(s.startedAt)}</small></span><span class="chev">›</span></button>`;
}

function programCard() {
  const s = data.program;
  if (!s) {
    return `<section class="card"><p class="eyebrow">Programme</p><h3>Pas de programme en cours</h3>
      <p class="muted">Un programme guidé pour atteindre un nombre de pompes d'affilée.</p>
      <button class="btn" data-action="setup">Créer un programme</button></section>`;
  }
  if (s.completed) {
    return `<section class="card"><p class="eyebrow">Programme</p><h3>Objectif atteint : ${s.goalReps} d'affilée 🎉</h3>
      <button class="btn" data-action="setup">Nouvel objectif</button></section>`;
  }
  const now = new Date();
  const plan = E.plannedSession(s);
  const doneToday = s.lastSessionAt && E.sameDay(s.lastSessionAt, now);
  if (E.isSessionDue(s, now)) {
    const detail = plan.isTest
      ? (s.afterTaper ? `Objectif : ${s.goalReps} d'affilée. Vous êtes reposé, c'est le moment.` : "Une seule série, le plus de pompes possible : les séances seront recalculées.")
      : plan.isTaper ? "3 séries faciles, aucune jusqu'à l'échec : on garde la forme avant le test final."
      : `${plan.sets.length} séries · repos ${fmtDuration(plan.restSeconds)} · dernière série : le plus possible`;
    return `<section class="card accent"><p class="eyebrow">Séance du programme</p>
      <h3>${planLabel(plan, s)}</h3>
      <p class="sets">${setsText(plan)}</p><p class="muted">${detail}</p>
      <button class="btn" data-action="program">▶︎ Commencer</button></section>`;
  }
  const next = E.nextSessionDay(s, now);
  const nextText = fmtDay(next, { weekday: "long", day: "numeric" });
  let title, detail;
  if (doneToday) { title = "Séance du programme faite"; detail = `Prochaine séance : ${nextText}. Au moins 48 h entre deux séances : c'est au repos que le muscle se renforce.`; }
  else if (s.afterTaper) { title = "Repos complet avant le test final"; detail = `Test final ${nextText}. Pas de pompes d'ici là : vous arriverez frais pour viser ${s.goalReps} d'affilée.`; }
  else { title = "Jour de repos pour le programme"; detail = `Prochaine séance du programme : ${nextText}. Vous pouvez quand même faire des pompes pour l'objectif du jour.`; }
  let mini = "";
  if (data.settings.miniSets && !E.isFullRestDay(s) && !doneToday) {
    const m = E.miniSet(s);
    const done = todaySessions().filter((x) => x.isMiniSet).length;
    mini = `<div class="mini"><p><strong>Mini-séries</strong> : ${done} / ${E.miniSetsPerDay} · ${m.sets[0].target} pompes faciles</p>
      ${done < E.miniSetsPerDay ? `<button class="btn small" data-action="mini">Faire une mini-série</button>` : ""}</div>`;
  }
  return `<section class="card"><p class="eyebrow">Programme</p><h3>${title}</h3><p class="muted">${detail}</p>${mini}
    <button class="link" data-action="program">Avancer la séance du programme</button></section>`;
}

// ---------- Saisie manuelle ----------
function manualView() {
  return `<header class="bar"><button class="link" data-action="close">Annuler</button><strong>Ajouter des pompes</strong><span></span></header>
    <section class="card">
      <label>Nombre de pompes<input id="m-count" type="number" inputmode="numeric" min="1" max="1000" value="${overlay.count ?? 10}"></label>
      <label>Jour<input id="m-date" type="date" value="${new Date().toISOString().slice(0, 10)}"></label>
      <button class="btn" data-action="manual-save">Enregistrer</button>
    </section>`;
}

// ---------- Séance ----------
let wk = null; // séance en cours
let tick = null;
let wakeLock = null;

function startWorkout(plan, opts = {}) {
  wk = {
    plan, programBefore: plan && !plan.isMini ? data.program : null, started: Date.now(), total: 0,
    tracker: plan ? new E.GuidedTracker(plan) : null, reps: [], lastTap: 0, setStart: 0, camera: null,
    countdown: data.settings.countdown === false || opts.mode === "series" ? 0 : 3, mode: opts.mode ?? "series",
    freeSets: [], entry: 0,
  };
  wk.entry = defaultEntry();
  overlay = { kind: "workout" };
  app.innerHTML = workoutShell();
  requestWakeLock();
  if (wk.countdown > 0) {
    const t0 = Date.now();
    const cd = setInterval(() => {
      const left = 3 - Math.floor((Date.now() - t0) / 1000);
      if (left <= 0) { clearInterval(cd); wk.countdown = 0; wk.started = Date.now(); say("C'est parti"); beginCounting(); }
      else { wk.countdown = left; say(String(left)); updateWorkout(); }
    }, 250);
  } else beginCounting();
  updateWorkout();
}

function beginCounting() {
  if (wk.tracker) say(setAnnouncement(0));
  if (isCameraMode(wk.mode)) startCamera();
  tick = setInterval(() => step(), 200);
}

function setAnnouncement(i) {
  const set = wk.plan.sets[i];
  if (wk.plan.isTest) return "Le plus de pompes possible";
  return `Série ${i + 1}${set.isMax ? ", le plus possible, au moins " + set.target : ", " + set.target + " pompes"}`;
}

const now = () => (Date.now() - wk.started) / 1000;

function addRep(measured = null) {
  if (!wk || wk.countdown > 0) return;
  if (wk.tracker && wk.tracker.phase !== "counting") return;
  const t = now();
  if (!measured && t - wk.lastTap < 0.35) return;
  const setIndex = wk.tracker ? wk.tracker.setIndex : 0;
  const prev = wk.reps.filter((r) => r.set === setIndex).at(-1);
  const duration = measured ? measured.duration : prev ? t - prev.time : t - wk.setStart;
  wk.lastTap = t;
  wk.total += 1;
  wk.reps.push({ time: t, duration, set: setIndex, amplitude: measured ? measured.amplitude : -1 });
  if (data.settings.voiceEnabled !== false) say(String(wk.tracker ? wk.tracker.currentCount + 1 : wk.total));
  step();
}

function undoRep() {
  if (!wk || wk.total === 0) return;
  if (wk.tracker && (wk.tracker.phase !== "counting" || wk.tracker.currentCount === 0)) return;
  wk.reps.pop(); wk.total -= 1;
  if (wk.tracker) { wk.tracker.lastTotal = wk.total; wk.tracker.currentCount = wk.total - wk.tracker.setStartTotal; }
  updateWorkout();
}

function step() {
  if (!wk || wk.countdown > 0) return;
  if (wk.tracker) handleEvents(wk.tracker.update(wk.total, now()));
  updateWorkout();
}

function handleEvents(events) {
  for (const e of events) {
    if (e.type === "setCompleted" && !e.isLast) { say(`Série terminée, ${e.reps}. Repos`); }
    if (e.type === "restOver") { beep(); wk.setStart = now(); wk.entry = defaultEntry(); say(setAnnouncement(e.nextIndex)); }
    if (e.type === "finished") { finishWorkout(); return; }
  }
}

function workoutShell() {
  return `<div class="workout" id="workout">
    <header class="bar dark"><button class="link" data-action="wk-end">Terminer</button><strong id="wk-title"></strong><span id="wk-time"></span></header>
    <div class="wk-camera" id="wk-camera"></div>
    <div class="wk-main" id="wk-main"></div>
    <div class="wk-foot" id="wk-foot"></div>
  </div>`;
}

function updateWorkout() {
  if (!wk) return;
  const main = document.getElementById("wk-main");
  if (!main) return;
  const title = wk.plan ? planLabel(wk.plan, wk.programBefore) : "Séance libre";
  document.getElementById("wk-title").textContent = title;
  document.getElementById("wk-time").textContent = wk.countdown > 0 ? "" : fmtDuration(now());
  const foot = document.getElementById("wk-foot");
  const tapHint = isCameraMode(wk.mode) ? (wk.hint ?? "La caméra compte vos pompes") : "Touchez l'écran avec le nez ou le menton à chaque pompe";
  if (wk.countdown > 0) {
    main.innerHTML = `<div class="wk-count">${wk.countdown}</div><p class="wk-hint">Mettez-vous en position</p>`;
    foot.innerHTML = "";
    return;
  }
  const t = wk.tracker;
  if (t && t.phase === "resting") {
    const left = Math.ceil(t.restRemaining(now()));
    const next = t.plan.sets[t.setIndex + 1];
    main.innerHTML = `<p class="wk-label">Repos</p><div class="wk-count">${Math.floor(left / 60)}:${String(left % 60).padStart(2, "0")}</div>
      <p class="wk-hint">Série ${t.setIndex + 1} : ${t.setReps.at(-1)} pompes. Ensuite : ${next.target}${next.isMax ? "+ (le plus possible)" : ""}</p>`;
    foot.innerHTML = `<button class="btn" data-action="wk-skip">Passer le repos</button>`;
    return;
  }
  if (wk.mode === "series") {
    const label = t ? `${t.plan.sets.length > 1 ? `Série ${t.setIndex + 1} / ${t.plan.sets.length} · ` : ""}${t.currentSet.isMax ? (t.plan.isTest ? "le plus possible" : `au moins ${t.currentSet.target}, puis le plus possible`) : `objectif ${t.currentSet.target}`}`
      : `Série ${wk.freeSets.length + 1}${wk.total ? ` · total ${wk.total}` : ""}`;
    main.innerHTML = `<p class="wk-label">${label}</p>
      <p class="wk-hint">Faites la série, puis indiquez combien vous en avez fait.</p>
      <div class="entry"><button data-action="entry-minus">−</button><div class="wk-count">${wk.entry}</div><button data-action="entry-plus">+</button></div>
      ${t ? `<div class="wk-sets">${t.plan.sets.map((s, i) => `<span class="${i < t.setIndex ? "done" : i === t.setIndex ? "cur" : ""}">${i < t.setIndex ? t.setReps[i] : s.target}${s.isMax && i >= t.setIndex ? "+" : ""}</span>`).join("")}</div>` : ""}`;
    foot.innerHTML = t ? `<button class="btn" data-action="entry-done">Série faite : ${wk.entry}</button>`
      : `<button class="btn ghost wide" data-action="wk-finish" ${wk.total ? "" : "disabled"}>Terminer</button><button class="btn" data-action="entry-done">Ajouter ${wk.entry}</button>`;
    return;
  }
  if (t) {
    const set = t.currentSet;
    const target = set.isMax ? (t.plan.isTest ? "le plus possible" : `au moins ${set.target}, puis le plus possible`) : `objectif ${set.target}`;
    main.innerHTML = `<p class="wk-label">${t.plan.sets.length > 1 ? `Série ${t.setIndex + 1} / ${t.plan.sets.length} · ` : ""}${target}</p>
      <div class="wk-count">${t.currentCount}</div>
      <div class="wk-sets">${t.plan.sets.map((s, i) => `<span class="${i < t.setIndex ? "done" : i === t.setIndex ? "cur" : ""}">${i < t.setIndex ? t.setReps[i] : s.target}${s.isMax && i >= t.setIndex ? "+" : ""}</span>`).join("")}</div>
      <p class="wk-hint">${tapHint}</p>`;
    foot.innerHTML = `<button class="btn ghost" data-action="wk-undo">−1</button><button class="btn" data-action="wk-endset">Fin de la série</button>`;
  } else {
    main.innerHTML = `<p class="wk-label">Total</p><div class="wk-count">${wk.total}</div><p class="wk-hint">${tapHint}</p>`;
    foot.innerHTML = `<button class="btn ghost" data-action="wk-undo">−1</button><button class="btn" data-action="wk-finish">Terminer la séance</button>`;
  }
}

function defaultEntry() {
  const set = wk.tracker?.currentSet;
  if (!set) return wk.freeSets.at(-1) ?? 10;
  if (wk.plan.isTest) return data.program?.estimatedMax ?? 10;
  return set.target;
}

/** Mode « par série » : la série saisie est ajoutée d'un coup. */
function confirmEntry() {
  if (!wk) return;
  const n = wk.entry;
  const t = now();
  const setIndex = wk.tracker ? wk.tracker.setIndex : wk.freeSets.length;
  if (n > 0) wk.lastEntryAt = t;
  wk.total += n;
  if (wk.tracker) {
    handleEvents(wk.tracker.update(wk.total, t));
    if (wk?.tracker?.phase === "counting" && wk.tracker.setIndex === setIndex) handleEvents(wk.tracker.endSet(t));
    if (wk) wk.entry = defaultEntry();
  } else if (n > 0) {
    wk.freeSets.push(n);
    say(`${wk.total} au total`);
  }
  updateWorkout();
}

function stopWorkoutClock() {
  clearInterval(tick); tick = null;
  stopCamera();
  releaseWakeLock();
}

function finishWorkout() {
  stopWorkoutClock();
  const setReps = wk.tracker ? wk.tracker.resultReps : wk.freeSets.length > 1 ? [...wk.freeSets] : [];
  const count = wk.tracker ? setReps.reduce((a, b) => a + b, 0) : wk.total;
  const result = { count, setReps, startedAt: new Date(wk.started), duration: now(), reps: wk.reps.filter((r) => r.set < Math.max(1, setReps.length) || !wk.tracker) };
  const plan = wk.plan;
  const programBefore = wk.programBefore;
  const mode = wk.mode;
  wk = null;
  if (count === 0) { overlay = null; render(); return; }
  overlay = { kind: "end", result, plan, programBefore, effort: "ok", mode };
  render();
  window.scrollTo(0, 0);
}

function confirmEnd() {
  if (!wk) return;
  if (wk.countdown > 0 || (wk.total === 0)) { stopWorkoutClock(); wk = null; overlay = null; render(); return; }
  const choice = confirm("Terminer la séance et enregistrer les pompes faites ?\n\nAnnuler : reprendre la séance.");
  if (choice) finishWorkout();
}

// ---------- Bilan ----------
function asksEffort(o) { return o.plan && o.programBefore && !o.plan.isTest && !o.plan.isTaper && !o.plan.isMini; }
function programSetReps(o) { return o.result.setReps.length ? o.result.setReps : [o.result.count]; }

function endView() {
  const o = overlay;
  const after = todayTotal() + o.result.count, g = goal();
  let programMsg = "";
  if (o.programBefore && o.plan && !o.plan.isMini) {
    const [next, outcome] = E.apply(programSetReps(o), asksEffort(o) ? o.effort : null, o.programBefore, new Date());
    if (outcome.kind === "completed") programMsg = E.messageFor(outcome);
    else {
      const p = E.plannedSession(next);
      const following = next.afterTaper ? "le test final" : p.isTest ? "un test du maximum" : p.isTaper ? "une séance légère avant le test final" : `niveau ${p.level}, jour ${p.day}`;
      programMsg = `${E.messageFor(outcome)} Prochaine séance : ${following}, ${fmtDay(E.nextSessionDay(next, new Date()), { weekday: "long" })}.`;
    }
  }
  return `<header class="title"><p class="eyebrow">Séance terminée</p><h1>${o.result.count} pompes</h1></header>
    <section class="card">
      ${o.result.setReps.length > 1 ? `<p class="sets">${o.result.setReps.join(" · ")}</p>` : ""}
      <p class="muted">Durée ${fmtDuration(o.result.duration)}</p>
      <p>${after >= g ? "Objectif du jour atteint ✅" : `Encore ${g - after} pour l'objectif du jour (${after} / ${g}).`}</p>
      ${programMsg ? `<p><strong>Programme :</strong> ${esc(programMsg)}</p>` : ""}
    </section>
    ${asksEffort(o) ? `<h2>Comment c'était ?</h2><section class="seg">
      ${[["easy", "Facile"], ["ok", "Correct"], ["hard", "Difficile"]].map(([k, l]) => `<button data-effort="${k}" class="${o.effort === k ? "on" : ""}">${l}</button>`).join("")}
    </section>` : ""}
    <button class="btn" data-action="end-save">Enregistrer</button>
    <button class="link danger" data-action="end-discard">Ne pas enregistrer</button>`;
}

function saveEnd() {
  const o = overlay;
  const r = o.result;
  data.sessions.push({
    id: S.uuid(), startedAt: r.startedAt, duration: r.duration, count: r.count, source: "camera",
    isTest: !!o.plan?.isTest, programLevel: o.plan && !o.plan.isMini ? o.plan.level : null,
    programDay: o.plan && !o.plan.isMini ? o.plan.day : null, isMiniSet: !!o.plan?.isMini,
    setReps: r.setReps, repTimes: r.reps.map((x) => x.time), repDurations: r.reps.map((x) => x.duration),
    repAmplitudes: r.reps.map((x) => x.amplitude ?? -1), repScores: r.reps.map(() => -1), repSets: r.reps.map((x) => x.set),
    mode: o.mode === "camera" ? "body" : o.mode === "floor" ? "floor" : o.mode === "tap" ? "web-tap" : "",
  });
  if (o.plan && !o.plan.isMini && data.program) {
    const [next, outcome] = E.apply(programSetReps(o), asksEffort(o) ? o.effort : null, data.program, new Date());
    data.program = next;
    if (outcome.kind === "completed") data.settings.programCompletions = [...(data.settings.programCompletions ?? []), Date.now() / 1000];
  }
  persist();
  overlay = null; tab = "today"; render();
}

// ---------- Progrès ----------
function progressView() {
  const rec = E.records(data.sessions);
  const st = E.streak(data.sessions, goal(), new Date());
  const totals = E.dailyTotals(data.sessions);
  const days = Array.from({ length: 7 }, (_, i) => E.addDays(new Date(), i - 6));
  const maxDay = Math.max(goal(), ...days.map((d) => totals.get(E.dayKey(d)) ?? 0));
  const sorted = [...data.sessions].sort((a, b) => b.startedAt - a.startedAt);
  return `<header class="title"><h1>Progrès</h1></header>
    <section class="stats">
      <div class="card stat"><strong>${rec.totalPushUps}</strong><small>pompes au total</small></div>
      <div class="card stat"><strong>${st.current}</strong><small>jours de suite (record ${st.best})</small></div>
      <div class="card stat"><strong>${rec.bestSet}</strong><small>meilleure série</small></div>
      <div class="card stat"><strong>${rec.bestDay?.total ?? 0}</strong><small>meilleure journée</small></div>
    </section>
    <h2>7 derniers jours</h2>
    <section class="card bars">
      ${days.map((d) => { const v = totals.get(E.dayKey(d)) ?? 0; return `<div class="bar-col"><small>${v || ""}</small>
        <div class="bar ${v >= goal() ? "hit" : ""}" style="height:${Math.round((v / maxDay) * 100)}%"></div>
        <span>${fmtDay(d, { weekday: "narrow" })}</span></div>`; }).join("")}
      <div class="goal-line" style="bottom:calc(${Math.round((goal() / maxDay) * 100)}% * 0.7 + 30px)"></div>
    </section>
    <button class="card list-row" data-action="month"><span><strong>Calendrier du mois</strong><small>${monthLine()}</small></span><span class="chev">›</span></button>
    <h2>Historique</h2>
    <section class="card list">${sorted.length ? sorted.slice(0, overlay?.all ? 1e9 : 60).map((s) =>
      `<button class="list-row" data-session="${s.id}"><span><strong>${s.count} pompes</strong>
        <small>${cap(fmtDay(s.startedAt, { weekday: "short", day: "numeric", month: "short" }))} · ${sessionLabel(s)}</small></span><span class="chev">›</span></button>`).join("")
      : `<p class="muted pad">Aucune séance pour l'instant.</p>`}</section>`;
}

function monthLine() {
  const totals = E.dailyTotals(data.sessions);
  const today = E.startOfDay(new Date());
  const days = E.monthGrid(today).filter((d) => d && d <= today);
  const goalDays = days.filter((d) => (totals.get(E.dayKey(d)) ?? 0) >= goal()).length;
  return `${goalDays} jour${goalDays > 1 ? "s" : ""} objectif atteint sur ${days.length}`;
}

function monthView() {
  const totals = E.dailyTotals(data.sessions);
  const today = E.startOfDay(new Date());
  const cells = E.monthGrid(monthShown);
  const st = E.streak(data.sessions, goal(), new Date());
  const jokers = new Set(st.jokerDays.map(E.dayKey));
  const past = cells.filter((d) => d && d <= today);
  const vals = past.map((d) => totals.get(E.dayKey(d)) ?? 0);
  const active = vals.filter((v) => v > 0);
  const first = data.sessions.length ? new Date(Math.min(...data.sessions.map((s) => s.startedAt))) : today;
  const canPrev = monthShown.getFullYear() * 12 + monthShown.getMonth() > first.getFullYear() * 12 + first.getMonth();
  const canNext = monthShown.getFullYear() * 12 + monthShown.getMonth() < today.getFullYear() * 12 + today.getMonth();
  return `<header class="bar"><button class="link" data-action="close">‹ Progrès</button><strong>Calendrier</strong><span></span></header>
    <section class="card">
      <div class="month-nav"><button class="link" data-action="month-prev" ${canPrev ? "" : "disabled"}>‹</button>
        <strong>${cap(monthShown.toLocaleDateString("fr-FR", { month: "long", year: "numeric" }))}</strong>
        <button class="link" data-action="month-next" ${canNext ? "" : "disabled"}>›</button></div>
      <div class="month-grid">${["L", "M", "M", "J", "V", "S", "D"].map((d) => `<small>${d}</small>`).join("")}
        ${cells.map((d) => {
          if (!d) return "<span></span>";
          const v = totals.get(E.dayKey(d)) ?? 0, k = E.dayKey(d);
          const cls = [d > today ? "future" : "", E.sameDay(d, today) ? "today" : "", v >= goal() ? "hit" : "", jokers.has(k) ? "joker" : ""].join(" ");
          return `<div class="day ${cls}">${v >= goal() ? `<b>${d.getDate()}</b>` : ring(v, goal(), 38, 4, `<text x="19" y="23" class="day-num">${d.getDate()}</text>`)}${jokers.has(k) ? "<i>🛡️</i>" : ""}</div>`;
        }).join("")}</div>
    </section>
    <section class="stats">
      <div class="card stat"><strong>${vals.reduce((a, b) => a + b, 0)}</strong><small>pompes ce mois</small></div>
      <div class="card stat"><strong>${vals.filter((v) => v >= goal()).length} / ${past.length}</strong><small>jours objectif atteint</small></div>
      <div class="card stat"><strong>${active.length}</strong><small>jours actifs</small></div>
      <div class="card stat"><strong>${active.length ? Math.round(active.reduce((a, b) => a + b, 0) / active.length) : 0}</strong><small>par jour actif</small></div>
    </section>`;
}

function sessionDetailView() {
  const s = data.sessions.find((x) => x.id === overlay.id);
  if (!s) { overlay = null; return progressView(); }
  const durations = s.repDurations.filter((d, i) => d > 0 && d <= 8 && !(i === 0 || s.repSets[i] !== s.repSets[i - 1]));
  const avg = durations.length ? durations.reduce((a, b) => a + b, 0) / durations.length : 0;
  return `<header class="bar"><button class="link" data-action="close">‹ Retour</button><strong>Séance</strong><span></span></header>
    <section class="card">
      <h3>${s.count} pompes</h3>
      <p class="muted">${cap(fmtDay(s.startedAt))} à ${fmtTime(s.startedAt)} · ${sessionLabel(s)}</p>
      ${s.setReps.length ? `<p class="sets">${s.setReps.join(" · ")}</p>` : ""}
      ${s.duration ? `<p>Durée : ${fmtDuration(s.duration)}</p>` : ""}
      ${avg ? `<p>Rythme moyen : ${avg.toFixed(1)} s par pompe</p>` : ""}
    </section>
    <button class="link danger" data-action="delete-session">Supprimer cette séance</button>`;
}

// ---------- Profil ----------
function profileView() {
  const p = data.program;
  return `<header class="title"><h1>Profil</h1></header>
    <h2>Mes objectifs</h2>
    <section class="card list">
      <div class="list-row"><span>Objectif du jour</span><span class="stepper">
        <button data-action="goal-minus">−</button><strong>${goal()}</strong><button data-action="goal-plus">+</button></span></div>
      ${p ? `<button class="list-row" data-action="plan"><span><strong>Programme : ${p.goalReps} d'affilée</strong>
        <small>${p.completed ? "Terminé 🎉" : `Max estimé ${p.estimatedMax} · niveau ${p.level}`}</small></span><span class="chev">›</span></button>`
        : `<button class="list-row" data-action="setup"><span>Créer un programme</span><span class="chev">›</span></button>`}
    </section>
    <h2>Séance</h2>
    <section class="card list">
      ${toggleRow("countdown", "Compte à rebours de 3 s", true)}
      ${toggleRow("voiceEnabled", "Coach vocal", true)}
      ${toggleRow("miniSets", "Mini-séries les jours de repos", false)}
    </section>
    <h2>Comptage</h2>
    <section class="seg seg2">${[["series", "Par série"], ["floor", "Caméra au sol"], ["camera", "Caméra debout"], ["tap", "Au nez"]].map(([k, l]) =>
      `<button data-count-mode="${k}" class="${countMode() === k ? "on" : ""}">${l}</button>`).join("")}</section>
    <p class="foot">${{ series: "Faites la série, puis confirmez le nombre d'un tap : il est déjà rempli avec l'objectif.",
      floor: "Comme dans l'app : téléphone à plat au sol, écran vers le haut, sous votre tête. La caméra avant suit la taille du visage (rien n'est envoyé).",
      camera: "Comme dans l'app : téléphone posé debout à 1 à 2 m, de profil ou de face. La caméra suit la tête et les épaules (rien n'est envoyé).",
      tap: "Téléphone à plat sous le visage : touchez l'écran avec le nez ou le menton à chaque pompe." }[countMode()]}</p>
    <h2>Sauvegarde</h2>
    <section class="card list">
      <button class="list-row" data-action="export"><span>⬆️ Exporter une sauvegarde</span></button>
      <button class="list-row" data-action="import"><span>⬇️ Importer une sauvegarde</span></button>
      <div class="list-row"><span>Séances enregistrées</span><strong>${data.sessions.length}</strong></div>
    </section>
    <p class="foot">Même fichier que l'app iPhone (Profil › Mes données). L'import remplace les données de cette page. Les données restent dans ce navigateur : exportez de temps en temps.</p>
    <h2>Installer</h2>
    <p class="foot">Dans Safari : bouton Partager › « Sur l'écran d'accueil ». PushUp s'ouvre alors en plein écran, comme une app.</p>
    <button class="link danger" data-action="erase">Effacer toutes les données de cette page</button>
    <input type="file" id="import-file" accept="application/json,.json" hidden>`;
}

function toggleRow(key, label, def) {
  const on = data.settings[key] ?? def;
  return `<label class="list-row"><span>${label}</span><input type="checkbox" class="switch" data-setting="${key}" ${on ? "checked" : ""}></label>`;
}

// ---------- Programme ----------
function planView() {
  const s = data.program;
  if (!s) { overlay = null; return profileView(); }
  const proj = E.projection(s, new Date());
  const last = proj.at(-1);
  return `<header class="bar"><button class="link" data-action="close">‹ Profil</button><strong>Programme</strong><span></span></header>
    <section class="card">
      <h3>Objectif : ${s.goalReps} pompes d'affilée</h3>
      <p class="muted">Max estimé ${s.estimatedMax} · meilleure série ${s.bestSet} · niveau ${s.level}</p>
      ${last?.isFinalTest ? `<p>Test final prévu le <strong>${fmtDay(last.date, { weekday: "long", day: "numeric", month: "long", year: "numeric" })}</strong> si chaque séance est réussie.</p>` : ""}
    </section>
    <h2>Jours d'entraînement</h2>
    <section class="card"><div class="weekdays">${WEEKDAYS.map(([v, l]) =>
      `<button data-weekday="${v}" class="${s.trainingWeekdays.includes(v) ? "on" : ""}">${l}</button>`).join("")}</div>
      <p class="muted small">3 jours conseillés : au moins 48 h entre deux séances, quels que soient les jours cochés.</p></section>
    <h2>Objectif d'affilée</h2>
    <section class="card list"><div class="list-row"><span>Pompes d'affilée</span><span class="stepper">
      <button data-action="pgoal-minus">−</button><strong>${s.goalReps}</strong><button data-action="pgoal-plus">+</button></span></div></section>
    <h2>Au programme</h2>
    <section class="card list">${proj.slice(0, 12).map((x) => `<div class="list-row"><span><strong>${cap(fmtDay(x.date, { weekday: "short", day: "numeric", month: "short" }))}</strong>
      <small>${x.isFinalTest ? "Test final" : planLabel(x.plan, x.plan.isTest ? null : null)}</small></span><span class="muted">${setsText(x.plan)}</span></div>`).join("")}
      ${proj.length > 12 ? `<p class="muted pad">… ${proj.length - 12} séances de plus jusqu'au test final.</p>` : ""}</section>
    <section class="card list">
      <button class="list-row" data-action="schedule-test"><span>Faire un test à la prochaine séance</span></button>
      <button class="list-row danger" data-action="stop-program"><span>Arrêter le programme</span></button>
    </section>`;
}

function setupView() {
  const o = overlay;
  return `<header class="bar"><button class="link" data-action="close">Annuler</button><strong>Nouveau programme</strong><span></span></header>
    <section class="card">
      <label>Objectif : pompes d'affilée<input id="s-goal" type="number" inputmode="numeric" min="5" max="500" value="${o.goal ?? 100}"></label>
      <label>Mon maximum actuel (vide : test à la première séance)<input id="s-max" type="number" inputmode="numeric" min="0" max="500" placeholder="Test à la 1re séance"></label>
    </section>
    <h2>Jours d'entraînement</h2>
    <section class="card"><div class="weekdays">${WEEKDAYS.map(([v, l]) =>
      `<button data-setup-weekday="${v}" class="${o.weekdays.includes(v) ? "on" : ""}">${l}</button>`).join("")}</div></section>
    <button class="btn" data-action="setup-save">Démarrer le programme</button>`;
}

// ---------- Actions ----------
document.addEventListener("click", async (ev) => {
  const el = ev.target.closest("[data-action],[data-tab],[data-session],[data-effort],[data-weekday],[data-setup-weekday],[data-count-mode]");
  if (!el) {
    if (wk && ev.target.closest("#workout") && !ev.target.closest("button")) { /* comptage par pointerdown */ }
    return;
  }
  if (el.dataset.countMode) { data.settings.webCountMode = el.dataset.countMode; persist(); render(); return; }
  if (el.dataset.tab) { tab = el.dataset.tab; overlay = null; render(); window.scrollTo(0, 0); return; }
  if (el.dataset.session) { overlay = { kind: "session", id: el.dataset.session }; render(); window.scrollTo(0, 0); return; }
  if (el.dataset.effort) { overlay.effort = el.dataset.effort; render(); return; }
  if (el.dataset.weekday) {
    const v = Number(el.dataset.weekday), w = data.program.trainingWeekdays;
    data.program = { ...data.program, trainingWeekdays: w.includes(v) ? w.filter((x) => x !== v) : [...w, v].sort() };
    persist(); render(); return;
  }
  if (el.dataset.setupWeekday) {
    const v = Number(el.dataset.setupWeekday), w = overlay.weekdays;
    overlay.weekdays = w.includes(v) ? w.filter((x) => x !== v) : [...w, v].sort();
    overlay.goal = Number(document.getElementById("s-goal").value) || 100;
    render(); return;
  }
  const a = el.dataset.action;
  const mode = countMode();
  switch (a) {
    case "close": overlay = null; render(); break;
    case "free": startWorkout(null, { mode }); break;
    case "program": startWorkout(E.plannedSession(data.program), { mode }); break;
    case "mini": startWorkout(E.miniSet(data.program), { mode }); break;
    case "entry-minus": wk.entry = Math.max(0, wk.entry - 1); updateWorkout(); break;
    case "entry-plus": wk.entry = Math.min(500, wk.entry + 1); updateWorkout(); break;
    case "entry-done": confirmEntry(); break;
    case "manual": overlay = { kind: "manual" }; render(); break;
    case "manual-save": {
      const n = Number(document.getElementById("m-count").value);
      const day = document.getElementById("m-date").value;
      if (!(n > 0 && n <= 1000)) { toast("Entre 1 et 1000 pompes"); break; }
      const d = day ? new Date(`${day}T12:00:00`) : new Date();
      const at = E.sameDay(d, new Date()) ? new Date() : d;
      data.sessions.push({ id: S.uuid(), startedAt: at, duration: 0, count: n, source: "manual", isTest: false, programLevel: null,
        programDay: null, isMiniSet: false, setReps: [], repTimes: [], repDurations: [], repAmplitudes: [], repScores: [], repSets: [], mode: "" });
      persist(); overlay = null; render(); toast(`${n} pompes ajoutées`); break;
    }
    case "wk-end": confirmEnd(); break;
    case "wk-finish": finishWorkout(); break;
    case "wk-endset": if (wk?.tracker) { handleEvents(wk.tracker.endSet(now())); updateWorkout(); } break;
    case "wk-skip": if (wk?.tracker) { handleEvents(wk.tracker.skipRest()); updateWorkout(); } break;
    case "wk-undo": undoRep(); break;
    case "end-save": saveEnd(); break;
    case "end-discard": if (confirm("Ne pas enregistrer cette séance ?")) { overlay = null; render(); } break;
    case "month": monthShown = new Date(); overlay = { kind: "month" }; render(); break;
    case "month-prev": monthShown = new Date(monthShown.getFullYear(), monthShown.getMonth() - 1, 1); render(); break;
    case "month-next": monthShown = new Date(monthShown.getFullYear(), monthShown.getMonth() + 1, 1); render(); break;
    case "delete-session":
      if (confirm("Supprimer cette séance ?")) { data.sessions = data.sessions.filter((s) => s.id !== overlay.id); persist(); overlay = null; render(); }
      break;
    case "goal-minus": data.settings.dailyGoal = Math.max(5, goal() - 5); persist(); render(); break;
    case "goal-plus": data.settings.dailyGoal = Math.min(1000, goal() + 5); persist(); render(); break;
    case "pgoal-minus": case "pgoal-plus": {
      const s = { ...data.program };
      const g = Math.max(5, Math.min(500, s.goalReps + (a === "pgoal-plus" ? 5 : -5)));
      if (g !== s.goalReps && (s.taperDue || s.afterTaper)) { if (s.afterTaper) s.nextIsTest = false; s.taperDue = false; s.afterTaper = false; }
      s.goalReps = g; s.completed = s.bestSet >= g;
      data.program = s; persist(); render(); break;
    }
    case "plan": overlay = { kind: "plan" }; render(); window.scrollTo(0, 0); break;
    case "setup": overlay = { kind: "setup", weekdays: [2, 4, 6] }; render(); window.scrollTo(0, 0); break;
    case "setup-save": {
      const g = Number(document.getElementById("s-goal").value);
      const maxText = document.getElementById("s-max").value;
      if (!(g >= 5)) { toast("Objectif d'au moins 5"); break; }
      if (!overlay.weekdays.length) { toast("Choisissez au moins un jour"); break; }
      if (maxText === "") {
        const s = E.start(g, overlay.weekdays, 0, new Date());
        s.nextIsTest = true; s.lastTestMax = null; s.completed = false;
        data.program = s;
      } else data.program = E.start(g, overlay.weekdays, Number(maxText), new Date());
      persist(); overlay = null; tab = "today"; render(); break;
    }
    case "schedule-test": data.program = { ...data.program, nextIsTest: true }; persist(); toast("Test prévu à la prochaine séance"); render(); break;
    case "stop-program": if (confirm("Arrêter le programme ? Vos séances restent enregistrées.")) { data.program = null; persist(); overlay = null; render(); } break;
    case "export": exportBackup(); break;
    case "import": document.getElementById("import-file").click(); break;
    case "erase":
      if (confirm("Effacer toutes les séances, le programme et les réglages de cette page ?")) { data = { sessions: [], settings: {}, program: null }; persist(); render(); }
      break;
  }
});

document.addEventListener("change", (ev) => {
  const el = ev.target;
  if (el.dataset.setting) { data.settings[el.dataset.setting] = el.checked; persist(); return; }
  if (el.id === "import-file" && el.files[0]) importBackup(el.files[0]);
});

// Comptage au toucher : n'importe où sur l'écran de séance, sauf les boutons.
document.addEventListener("pointerdown", (ev) => {
  if (!wk || wk.mode !== "tap") return;
  if (!ev.target.closest("#workout") || ev.target.closest("button")) return;
  ev.preventDefault();
  addRep();
}, { passive: false });

// ---------- Sauvegarde ----------
async function exportBackup() {
  const text = JSON.stringify(S.toBackup(data), null, 2);
  const name = `PushUp-sauvegarde-${new Date().toISOString().slice(0, 10)}.json`;
  const file = new File([text], name, { type: "application/json" });
  if (navigator.canShare?.({ files: [file] })) {
    try { await navigator.share({ files: [file], title: "Sauvegarde PushUp" }); return; } catch (e) { if (e.name === "AbortError") return; }
  }
  const a = document.createElement("a");
  a.href = URL.createObjectURL(file); a.download = name;
  document.body.appendChild(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(a.href), 5000);
}

async function importBackup(file) {
  try {
    const { exportedAt, data: incoming } = S.parseBackup(await file.text());
    const when = exportedAt.toLocaleString("fr-FR", { dateStyle: "long", timeStyle: "short" });
    if (!confirm(`Sauvegarde du ${when} : ${incoming.sessions.length} séances.\n\nRemplacer les ${data.sessions.length} séances et les réglages de cette page ?`)) return;
    data = incoming;
    persist(); render();
    toast(`${incoming.sessions.length} séances importées`);
  } catch (e) {
    console.error(e);
    alert("Ce fichier n'est pas une sauvegarde PushUp.");
  }
}

// ---------- Voix, son, écran allumé ----------
function say(text) {
  if (data.settings.voiceEnabled === false || !("speechSynthesis" in window)) return;
  const u = new SpeechSynthesisUtterance(text);
  u.lang = "fr-FR"; u.rate = 1.1;
  speechSynthesis.cancel();
  speechSynthesis.speak(u);
}

let audio;
function beep() {
  try {
    audio ??= new (window.AudioContext || window.webkitAudioContext)();
    const o = audio.createOscillator(), g = audio.createGain();
    o.frequency.value = 880; g.gain.value = 0.2;
    o.connect(g).connect(audio.destination);
    o.start(); o.stop(audio.currentTime + 0.25);
  } catch { /* pas de son */ }
}

async function requestWakeLock() {
  try { wakeLock = await navigator.wakeLock?.request("screen"); } catch { wakeLock = null; }
}
function releaseWakeLock() { wakeLock?.release?.(); wakeLock = null; }
document.addEventListener("visibilitychange", () => { if (wk && document.visibilityState === "visible") requestWakeLock(); });

// ---------- Caméra (chargée à la demande) ----------
async function startCamera() {
  const box = document.getElementById("wk-camera");
  try {
    const { CameraCounter } = await import("./camera.js");
    const kind = wk.mode === "floor" ? "floor" : "body";
    const calibration = data.settings.calibration?.[kind] ?? null;
    wk.camera = new CameraCounter(box, kind, calibration, (rep) => addRep(rep), (msg) => { if (wk) wk.hint = msg; });
    await wk.camera.start();
  } catch (e) {
    console.error(e);
    toast("Caméra indisponible : comptage par série");
    if (wk) { wk.mode = "series"; wk.camera = null; wk.entry = defaultEntry(); updateWorkout(); }
  }
}
function stopCamera() {
  const cam = wk?.camera;
  if (!cam) return;
  // Amplitude apprise : point de départ de la prochaine séance (même réglage que l'app iPhone).
  const learned = cam.learnedAmplitude?.();
  if (learned) { data.settings.calibration = { ...(data.settings.calibration ?? {}), [cam.kind]: learned }; persist(); }
  cam.stop();
  wk.camera = null;
}

// ---------- Démarrage ----------
render();
navigator.storage?.persist?.();
if ("serviceWorker" in navigator) navigator.serviceWorker.register("./sw.js").catch(() => {});
setInterval(() => { if (!overlay && tab === "today") render(); }, 60_000);
