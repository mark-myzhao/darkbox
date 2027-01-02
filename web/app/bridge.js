// Inserted by build.mjs into upstream's script, where these names are in scope. This is the
// only place that maps upstream's short internal names to the ones the shell uses.
const bridge = {
  rolls,
  currentRolls: cr,
  get frames() { return F; },
  get mode() { return mode; },
  get exporting() { return busy; },
  // True while upstream is part-way through changing frames, when a save could miss data.
  get busy() { return busy || loads > 0 || $('status').dataset.tone === 'busy'; },
  exportDone: async () => { while (busy) await new Promise(resolve => setTimeout(resolve, 200)); },

  addFrame: push,
  // What was deleted lately: one { at, roll, frames } per deletion.
  bin: BIN,
  get purged() { return purged; },
  addToBin(entry) {
    const { id } = entry.roll;
    const known = rolls.find(roll => roll.id === id) || BIN.find(({ roll }) => roll.id === id)?.roll;
    BIN.push({ ...entry, roll: known || entry.roll });      // a roll is one object, wherever its pictures are
    rid = Math.max(rid, id);
  },
  emptyOldBin: binSweep,
  addRoll(roll) { rolls.push(roll); rid = Math.max(rid, roll.id); },
  // With no frame selected, so that a refresh while the first one loads can't switch rolls.
  // No open roll but an unfinished one means the camera was left: show the door to it again.
  showMode(value) { cur = -1; mode = value; if (roll() || unfinished()) openRoll(roll()); else openLast(); },
  isInOpenRoll: inRoll,

  solve,
  loadSimulation: simLoad,
  paintThumbnail(frame) { thumb(F.indexOf(frame)); draw(); },
  setStatus: msg,
  resumeCamera() {
    if (cam?.getTracks().some(track => track.readyState === 'ended')) { stopCam(); ui(); }
    else if (cam) $('vf').play().catch(() => {});
  },

  getSettings: () => ({ version: 2, B, SIM, DUR, VRES, JRES }),
  applySettings(settings) {
    const { w, ...border } = settings.B;
    Object.assign(B, border);
    Object.assign(B.w, w);
    if (!settings.version && w.full === .8) B.w.full = .9;   // the old default cut off the edge print
    Object.assign(SIM, settings.SIM);
    ({ DUR, VRES, JRES } = settings);
    $('bl').value = B.label;
    E.setInv(B.inv);
    for (const [control, value] of [['iv', B.inv], ['cov', B.cov], ['dur', DUR], ['vres', VRES], ['jres', JRES]]) setSeg(control, value);
  }
};
Darkbox.usePage(bridge);
