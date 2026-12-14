// Données de la version web : même forme que le fichier de sauvegarde de l'app iPhone
// (PushUpBackup), gardées dans le stockage local du navigateur.

const KEY = "pushup.web.v1";
export const DEFAULT_GOAL = 50;

/** Date → ISO 8601 sans millisecondes (format lu par l'app iPhone). */
export function iso(d) { return new Date(d).toISOString().replace(/\.\d{3}Z$/, "Z"); }
const date = (v) => (v == null ? null : new Date(v));

function programFromJSON(p) {
  if (!p) return null;
  return { ...p, startedAt: date(p.startedAt), lastSessionAt: date(p.lastSessionAt), lastTestMax: p.lastTestMax ?? null };
}
function programToJSON(p) {
  if (!p) return undefined;
  const o = { ...p, startedAt: iso(p.startedAt) };
  if (p.lastSessionAt) o.lastSessionAt = iso(p.lastSessionAt); else delete o.lastSessionAt;
  if (p.lastTestMax == null) delete o.lastTestMax;
  return o;
}

function sessionFromJSON(s) {
  return {
    id: s.id, startedAt: new Date(s.startedAt), duration: s.duration ?? 0, count: s.count ?? 0,
    source: s.source ?? "manual", isTest: !!s.isTest, programLevel: s.programLevel ?? null,
    programDay: s.programDay ?? null, isMiniSet: !!s.isMiniSet, setReps: s.setReps ?? [],
    repTimes: s.repTimes ?? [], repDurations: s.repDurations ?? [], repAmplitudes: s.repAmplitudes ?? [],
    repScores: s.repScores ?? [], repSets: s.repSets ?? [], mode: s.mode ?? "",
  };
}
function sessionToJSON(s) {
  const o = { ...s, startedAt: iso(s.startedAt) };
  if (o.programLevel == null) delete o.programLevel;
  if (o.programDay == null) delete o.programDay;
  return o;
}

function fromBackup(b) {
  const settings = { ...(b.settings ?? {}) };
  const program = programFromJSON(settings.program);
  delete settings.program;
  return { sessions: (b.sessions ?? []).map(sessionFromJSON), settings, program };
}

export function toBackup(data) {
  const settings = { ...data.settings };
  const program = programToJSON(data.program);
  if (program) settings.program = program;
  return {
    app: "PushUp", version: 1, exportedAt: iso(new Date()),
    sessions: [...data.sessions].sort((a, b) => a.startedAt - b.startedAt).map(sessionToJSON),
    settings,
  };
}

export function load() {
  try {
    const raw = localStorage.getItem(KEY);
    if (raw) return fromBackup(JSON.parse(raw));
  } catch (e) { console.error(e); }
  return { sessions: [], settings: {}, program: null };
}

export function save(data) {
  localStorage.setItem(KEY, JSON.stringify(toBackup(data)));
}

/** Lit un fichier de sauvegarde ; lève une erreur s'il n'en est pas un. */
export function parseBackup(text) {
  const b = JSON.parse(text);
  if (b.app !== "PushUp" || !Array.isArray(b.sessions)) throw new Error("not a backup");
  return { exportedAt: new Date(b.exportedAt), data: fromBackup(b) };
}

export function uuid() {
  return (crypto.randomUUID ? crypto.randomUUID() : "xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx".replace(/[xy]/g, (c) => {
    const r = (Math.random() * 16) | 0; return (c === "x" ? r : (r & 3) | 8).toString(16);
  })).toUpperCase();
}
