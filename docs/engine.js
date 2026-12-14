// Moteur du programme et statistiques : portage fidèle de PushUpCore (Program.swift, Stats.swift,
// GuidedSessionTracker.swift). Les règles doivent rester identiques à l'app iPhone, car le même
// état de programme passe de l'une à l'autre par le fichier de sauvegarde.

// ---------- Dates (jour local) ----------
export const DAY = 86_400_000;
export function startOfDay(d) { const x = new Date(d); x.setHours(0, 0, 0, 0); return x; }
export function addDays(d, n) { const x = new Date(d); x.setDate(x.getDate() + n); return startOfDay(x); }
export function sameDay(a, b) { return startOfDay(a).getTime() === startOfDay(b).getTime(); }
/** Calendar.weekday : 1 = dimanche … 7 = samedi. */
export function weekday(d) { return new Date(d).getDay() + 1; }
/** Semaine commençant le lundi (réglage français). */
export function startOfWeek(d) { const s = startOfDay(d); return addDays(s, -((s.getDay() + 6) % 7)); }
export function dayKey(d) { const s = startOfDay(d); return `${s.getFullYear()}-${s.getMonth() + 1}-${s.getDate()}`; }

// ---------- Programme ----------
export const levelCount = 10;
export const sessionsBetweenTests = 6;
export const retestAfterDays = 14;
export const minDaysBetweenSessions = 2;
export const daysBeforeFinalTest = 4;
export const taperRatio = 0.45;
export const taperSets = 3;
export const stepBackFactor = 0.93;
export const clearProgressRatio = 1.2;
export const miniSetRatio = 0.4;
export const miniSetsPerDay = 2;
export const dayPercents = [
  [0.50, 0.60, 0.45, 0.45, 0.70],
  [0.55, 0.65, 0.50, 0.50, 0.80],
  [0.60, 0.70, 0.55, 0.55, 0.90],
];

export function cycleGrowth(m) { return m < 40 ? 0.07 : m < 70 ? 0.05 : 0.04; }

export function startingLevel(max) {
  return 1 + [5, 10, 20, 25, 30, 40, 50, 60, 75].filter((t) => max > t).length;
}

export function typicalMax(level) {
  const typical = [4, 8, 15, 23, 28, 35, 45, 55, 68, 85];
  return typical[Math.min(Math.max(level, 1), levelCount) - 1];
}

export function restSeconds(m) {
  if (m <= 20) return 60;
  return Math.min(120, 60 + 15 * Math.ceil((m - 20) / 15));
}

function plan({ isTest = false, level, day, sets, rest = 0, isMini = false, isTaper = false }) {
  return { isTest, level, day, sets, restSeconds: rest, isMini, isTaper,
    get totalTarget() { return this.sets.reduce((a, s) => a + s.target, 0); } };
}

export function miniPlan(target) {
  return plan({ level: 0, day: 0, sets: [{ target: Math.max(1, target), isMax: false }], isMini: true });
}

export function taperPlan(m, rest) {
  const target = Math.max(1, Math.round(Math.max(m, 1) * taperRatio));
  return plan({ level: startingLevel(m), day: 0, sets: Array.from({ length: taperSets }, () => ({ target, isMax: false })),
    rest, isTaper: true });
}

export function testPlan(level) {
  return plan({ isTest: true, level, day: 0, sets: [{ target: 0, isMax: true }] });
}

export function session(m, day, restBonus = 0) {
  m = Math.max(m, 1);
  const d = Math.min(Math.max(day, 1), 3);
  const percents = dayPercents[d - 1];
  const sets = percents.map((p, i) => ({ target: Math.max(1, Math.round(m * p)), isMax: i === percents.length - 1 }));
  return plan({ level: startingLevel(m), day: d, sets, rest: restSeconds(m) + restBonus });
}

export function miniSet(state) { return miniPlan(Math.round(state.estimatedMax * miniSetRatio)); }

export function plannedSession(s) {
  if (s.nextIsTest) return testPlan(s.level);
  if (s.taperDue) return taperPlan(s.estimatedMax, restSeconds(s.estimatedMax));
  return session(s.estimatedMax, s.day, s.restBonus);
}

export function newState(goalReps, trainingWeekdays, level, startedAt, lastTestMax) {
  return {
    goalReps, trainingWeekdays, level, day: 1, consecutiveFailures: 0, sessionsSinceTest: 0,
    nextIsTest: false, completed: false, startedAt, lastSessionAt: null, lastTestMax,
    bestSet: lastTestMax ?? 0, estimatedMax: Math.max(1, lastTestMax ?? typicalMax(level)),
    consecutiveHard: 0, restBonus: 0, taperDue: false, afterTaper: false,
  };
}

export function start(goalReps, trainingWeekdays, testMax, date) {
  const s = newState(goalReps, trainingWeekdays, startingLevel(testMax), date, testMax);
  s.completed = testMax >= goalReps;
  return s;
}

export function checkInactivity(state, now) {
  if (!state.lastSessionAt || state.completed) return state;
  if (now - state.lastSessionAt > retestAfterDays * DAY) return { ...state, nextIsTest: true };
  return state;
}

export const outcomeMessage = {
  advancedSkip: "Séance réussie haut la main : vous sautez une étape !",
  advanced: "Séance réussie : on passe à la suite.",
  consolidate: "Séance réussie mais difficile : on la refait pour consolider.",
  repeatSession: "Séance presque réussie : on la refait la prochaine fois.",
  steppedBack: "Séance trop dure : on allège un peu pour mieux repartir.",
  tapered: "Séance légère faite : quelques jours de repos complet, puis le test final.",
};
export function messageFor(o) {
  if (o.kind === "tested") return `Test : ${o.max} pompes d'affilée. Séances recalculées sur ce maximum.`;
  if (o.kind === "completed") return `Objectif atteint : ${o.max} pompes d'affilée ! 🎉`;
  if (o.kind === "advanced") return o.skippedDay ? outcomeMessage.advancedSkip : outcomeMessage.advanced;
  return outcomeMessage[o.kind];
}

/** Applique le résultat d'une séance. effort : "easy" | "ok" | "hard" | null. Renvoie [état, issue]. */
export function apply(setReps, effort, state, date) {
  const s = { ...state };
  const p = plannedSession(state);
  s.lastSessionAt = date;
  const best = setReps.length ? Math.max(...setReps) : 0;
  s.bestSet = Math.max(s.bestSet, best);

  if (p.isTest) {
    s.lastTestMax = best;
    s.nextIsTest = false; s.sessionsSinceTest = 0; s.consecutiveFailures = 0;
    s.consecutiveHard = 0; s.restBonus = 0; s.taperDue = false; s.afterTaper = false;
    if (best >= s.goalReps) { s.completed = true; return [s, { kind: "completed", max: best }]; }
    s.estimatedMax = Math.max(1, best);
    s.level = startingLevel(s.estimatedMax);
    s.day = 1;
    return [s, { kind: "tested", max: best, level: s.level }];
  }

  if (setReps.length && best >= s.goalReps) { s.completed = true; return [s, { kind: "completed", max: best }]; }

  if (p.isTaper) {
    s.taperDue = false; s.afterTaper = true; s.nextIsTest = true;
    return [s, { kind: "tapered" }];
  }

  const reps = p.sets.map((_, i) => (i < setReps.length ? setReps[i] : 0));
  const allMet = reps.every((r, i) => r >= p.sets[i].target);
  const bigMiss = reps.some((r, i) => r < 0.8 * p.sets[i].target);
  const lastSet = reps[reps.length - 1] ?? 0;
  const clearProgress = lastSet >= clearProgressRatio * (p.sets[p.sets.length - 1]?.target ?? 0);
  s.sessionsSinceTest += 1;

  let outcome;
  if (allMet) {
    s.consecutiveFailures = 0;
    if (effort === "hard" && !clearProgress) {
      s.consecutiveHard += 1;
      if (s.consecutiveHard >= 2) s.restBonus = Math.min(s.restBonus + 15, 30);
      outcome = { kind: "consolidate" };
    } else {
      s.consecutiveHard = 0; s.restBonus = 0;
      const skip = effort === "easy" && clearProgress;
      advance(s, skip ? 2 : 1);
      outcome = { kind: "advanced", skippedDay: skip };
    }
  } else {
    s.consecutiveHard = effort === "hard" ? s.consecutiveHard + 1 : 0;
    if (bigMiss) s.consecutiveFailures += 1;
    if ((bigMiss && s.consecutiveFailures >= 2) || effort === "hard") {
      stepBack(s); s.consecutiveFailures = 0;
      outcome = { kind: "steppedBack" };
    } else {
      outcome = { kind: "repeatSession" };
    }
  }

  s.estimatedMax = Math.max(s.estimatedMax, lastSet);
  s.level = startingLevel(s.estimatedMax);
  const nextMaxSet = session(s.estimatedMax, s.day).sets.at(-1)?.target ?? 0;
  if (nextMaxSet >= s.goalReps || s.estimatedMax >= s.goalReps) s.taperDue = true;
  else if (s.sessionsSinceTest >= sessionsBetweenTests) s.nextIsTest = true;
  return [s, outcome];
}

function advance(s, steps) {
  for (let i = 0; i < steps; i++) {
    if (s.day < 3) s.day += 1;
    else {
      s.day = 1;
      s.estimatedMax = Math.max(s.estimatedMax + 1, Math.round(s.estimatedMax * (1 + cycleGrowth(s.estimatedMax))));
    }
  }
}

function stepBack(s) {
  if (s.day > 1) s.day -= 1;
  else s.estimatedMax = Math.max(1, Math.round(s.estimatedMax * stepBackFactor));
}

// ---------- Calendrier du programme ----------
export function isTrainingDay(date, weekdays) { return weekdays.length === 0 || weekdays.includes(weekday(date)); }

export function nextTrainingDay(from, weekdays) {
  const start = startOfDay(from);
  for (let i = 0; i < 7; i++) { const d = addDays(start, i); if (isTrainingDay(d, weekdays)) return d; }
  return start;
}

export function requiredGap(s) { return s.afterTaper ? daysBeforeFinalTest : minDaysBetweenSessions; }

export function earliestSessionDay(s) {
  return s.lastSessionAt ? addDays(startOfDay(s.lastSessionAt), requiredGap(s)) : null;
}

export function isSessionDue(s, now) {
  if (s.completed || !isTrainingDay(now, s.trainingWeekdays)) return false;
  const earliest = earliestSessionDay(s);
  return !(earliest && startOfDay(now) < earliest);
}

export function nextSessionDay(s, now) {
  if (isSessionDue(s, now)) return startOfDay(now);
  const tomorrow = addDays(startOfDay(now), 1);
  const earliest = earliestSessionDay(s);
  const from = earliest && earliest > tomorrow ? earliest : tomorrow;
  return nextTrainingDay(from, s.trainingWeekdays);
}

export function isFullRestDay(s) { return s.nextIsTest; }

export function projection(state, now, limit = 150) {
  if (state.completed) return [];
  let s = state;
  const out = [];
  let day = nextSessionDay(state, now);
  while (out.length < limit) {
    const p = plannedSession(s);
    const reps = p.isTest ? [s.estimatedMax] : p.sets.map((x) => x.target);
    const [next, outcome] = apply(reps, p.isTest ? null : "ok", s, day);
    const completes = outcome.kind === "completed";
    out.push({ date: day, plan: p, estimatedMax: s.estimatedMax, isFinalTest: p.isTest && completes });
    if (completes || next.completed) break;
    s = next;
    day = nextSessionDay(s, day);
  }
  return out;
}

// ---------- Statistiques ----------
export const jokerEvery = 7;
export const maxJokers = 2;

/** Map clé de jour → total. */
export function dailyTotals(sessions) {
  const t = new Map();
  for (const s of sessions) if (s.count > 0) { const k = dayKey(s.startedAt); t.set(k, (t.get(k) ?? 0) + s.count); }
  return t;
}

export function streak(sessions, goal, today) {
  goal = Math.max(1, goal);
  const totals = dailyTotals(sessions);
  const todayStart = startOfDay(today);
  const todayDone = (totals.get(dayKey(todayStart)) ?? 0) >= goal;
  const goalDays = sessions.filter((s) => (totals.get(dayKey(s.startedAt)) ?? 0) >= goal).map((s) => startOfDay(s.startedAt));
  if (!goalDays.length) return { current: 0, best: 0, jokers: 0, todayDone, jokerDays: [] };
  let day = new Date(Math.min(...goalDays));
  if (day > todayStart) return { current: 0, best: 0, jokers: 0, todayDone, jokerDays: [] };
  let current = 0, best = 0, jokers = 0, since = 0, jokerDays = [];
  while (day < todayStart) {
    if ((totals.get(dayKey(day)) ?? 0) >= goal) {
      current += 1; since += 1;
      if (since >= jokerEvery) { since = 0; jokers = Math.min(maxJokers, jokers + 1); }
    } else if (jokers > 0) { jokers -= 1; jokerDays.push(day); }
    else { current = 0; since = 0; jokerDays = []; }
    best = Math.max(best, current);
    day = addDays(day, 1);
  }
  if (todayDone) { current += 1; since += 1; if (since >= jokerEvery) jokers = Math.min(maxJokers, jokers + 1); }
  best = Math.max(best, current);
  return { current, best, jokers, todayDone, jokerDays };
}

export function records(sessions) {
  const totals = dailyTotals(sessions);
  let bestDay = null;
  for (const [k, v] of totals) if (!bestDay || v > bestDay.total) bestDay = { key: k, total: v };
  return {
    totalPushUps: sessions.reduce((a, s) => a + s.count, 0),
    sessionCount: sessions.filter((s) => s.count > 0).length,
    bestSession: sessions.reduce((a, s) => Math.max(a, s.count), 0),
    bestSet: sessions.reduce((a, s) => Math.max(a, s.source === "manual" ? 0 : Math.max(0, ...(s.setReps.length ? s.setReps : [s.count]))), 0),
    bestDay,
    activeDays: [...totals.values()].filter((v) => v > 0).length,
  };
}

/** Cases du mois : null avant le 1er (semaine du lundi), puis chaque jour. */
export function monthGrid(date) {
  const first = new Date(date.getFullYear(), date.getMonth(), 1);
  const days = new Date(date.getFullYear(), date.getMonth() + 1, 0).getDate();
  const cells = Array((first.getDay() + 6) % 7).fill(null);
  for (let i = 0; i < days; i++) cells.push(new Date(date.getFullYear(), date.getMonth(), i + 1));
  return cells;
}

// ---------- Séance guidée ----------
export const maxSetIdle = 8;
export const setIdle = 15;

/** Déroulé d'une séance guidée, alimenté par le total de pompes (temps en secondes). */
export class GuidedTracker {
  constructor(p) {
    this.plan = p; this.setIndex = 0; this.setReps = []; this.phase = "counting"; this.restUntil = 0;
    this.currentCount = 0; this.setStartTotal = 0; this.lastTotal = 0; this.lastRepAt = null;
  }
  get currentSet() { return this.plan.sets[this.setIndex] ?? null; }
  get resultReps() { const r = [...this.setReps]; if (this.phase === "counting" && this.currentCount > 0) r.push(this.currentCount); return r; }
  restRemaining(now) { return this.phase === "resting" ? Math.max(0, this.restUntil - now) : null; }

  update(total, now) {
    const newRep = total > this.lastTotal;
    this.lastTotal = total;
    if (this.phase === "counting") {
      this.currentCount = total - this.setStartTotal;
      if (newRep) this.lastRepAt = now;
      const set = this.currentSet;
      if (!set) return [];
      if (!set.isMax && this.currentCount >= set.target) return this.completeSet(now);
      if (this.lastRepAt != null && this.currentCount > 0) {
        const idle = now - this.lastRepAt;
        if (set.isMax && this.currentCount >= Math.max(1, set.target) && idle >= maxSetIdle) return this.completeSet(now);
        if (idle >= setIdle) return this.completeSet(now);
      }
      return [];
    }
    if (this.phase === "resting") return now >= this.restUntil ? this.startNextSet() : [];
    return [];
  }
  endSet(now) { return this.phase === "counting" ? this.completeSet(now) : []; }
  skipRest() { return this.phase === "resting" ? this.startNextSet() : []; }
  completeSet(now) {
    this.setReps.push(this.currentCount);
    const index = this.setIndex;
    if (index >= this.plan.sets.length - 1) {
      this.phase = "finished";
      return [{ type: "setCompleted", index, reps: this.currentCount, isLast: true }, { type: "finished" }];
    }
    this.phase = "resting"; this.restUntil = now + this.plan.restSeconds;
    return [{ type: "setCompleted", index, reps: this.currentCount, isLast: false }];
  }
  startNextSet() {
    this.setIndex += 1; this.setStartTotal = this.lastTotal; this.currentCount = 0; this.lastRepAt = null;
    this.phase = "counting";
    return [{ type: "restOver", nextIndex: this.setIndex }];
  }
}
