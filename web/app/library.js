// Keeps rolls, photos and adjustments in IndexedDB so they survive closing the app.
//
// Two stores: `state` holds one JSON-like record describing every roll and frame, and
// `data` holds the bytes it refers to by id (originals, previews, statistics).
//
// Rules that protect the user's photos:
//   - Bytes are written before the state that refers to them. If some can't be written, the
//     state is still saved, so that one photo that doesn't fit can't hold back the rest.
//   - A shot is given up only after store() has written the photo developed from it.
//   - Bytes are deleted only by collectGarbage(), and only when the state that was just
//     saved no longer refers to them.
//   - If the saved state can't be opened, nothing is written for the whole session.
{
  const STATE_VERSION = 1;
  const SAVE_INTERVAL = 1000;
  const me = crypto.randomUUID();

  // ── Database access ──────────────────────────────────────────────────────────

  let connection = null;

  const openConnection = () => new Promise((resolve, reject) => {
    const request = indexedDB.open('darkbox', 1);
    request.onupgradeneeded = () => {
      request.result.createObjectStore('state');
      request.result.createObjectStore('data');
    };
    request.onerror = () => reject(request.error);
    request.onsuccess = () => {
      const db = request.result;
      db.onclose = () => { connection = null; };
      db.onversionchange = () => { db.close(); connection = null; };
      resolve(db);
    };
  });

  // Runs `work(stores)` in one transaction and resolves with the result of the request it
  // returns. iOS can drop the connection in the background, so a dead one is reopened once.
  async function transact(mode, work, retry = true) {
    connection ||= await openConnection();
    let transaction;
    try {
      transaction = connection.transaction(['state', 'data'], mode);
    } catch (error) {
      connection = null;
      if (retry) return transact(mode, work, false);
      throw error;
    }
    return new Promise((resolve, reject) => {
      const request = work({
        state: transaction.objectStore('state'),
        data: transaction.objectStore('data'),
        transaction
      });
      transaction.oncomplete = () => resolve(request?.result);
      transaction.onabort = () => reject(transaction.error || new Error('Transaction aborted'));
    });
  }

  // ── References to stored bytes ───────────────────────────────────────────────

  // Stands in for a Blob or statistics object that has not been read back yet.
  class Stored {
    constructor(id) { this.id = id; }
  }

  const ids = new WeakMap();
  const idOf = value => {
    if (value instanceof Stored) return value.id;
    if (!ids.has(value)) ids.set(value, crypto.randomUUID());
    return ids.get(value);
  };

  // Resolves a Stored reference to its value; anything else is returned unchanged.
  async function read(value) {
    if (!(value instanceof Stored)) return value;
    const record = await transact('readonly', ({ data }) => data.get(value.id));
    if (!record) throw new Error(`Missing stored data ${value.id}`);
    const loaded = record.bytes ? new Blob([record.bytes], { type: record.type }) : record;
    ids.set(loaded, value.id);
    return loaded;
  }

  // Blobs are stored as bytes because Safari has a history of losing stored Blobs.
  const toRecord = async value =>
    value instanceof Blob ? { bytes: await value.arrayBuffer(), type: value.type } : value;

  // ── Saving ───────────────────────────────────────────────────────────────────

  let page = null;             // the bridge into upstream's script, see bridge.js
  let writable = false;        // set once the saved state has been opened successfully
  let storedIds = new Set();
  let savedState = '';
  let saveFailed = false;      // a notice about it is showing
  let garbage = false;         // collect after the next successful save
  let binned = 0;              // how many deletions could be taken back at the last save

  const without = (object, ...keys) =>
    Object.fromEntries(Object.entries(object).filter(([key]) => !keys.includes(key)));

  // Describes the whole library as plain data, and lists the values it refers to.
  // Unknown fields are kept, so new upstream settings are saved without changes here.
  function describe() {
    const values = new Map();
    const refer = value => {
      if (!value) return null;
      const id = idOf(value);
      values.set(id, value);
      return id;
    };
    const image = i => ({
      ...without(i, 'original', 'preview', 'texture', 'full', 'lastUsed'),
      original: refer(i.original),
      preview: refer(i.preview)
    });
    const describeRoll = roll => ({
      ...without(roll, 'lastF'),
      shots: roll.shots.map(refer),
      compensations: roll.shots.map(shot => shot.ec || 0),
      lastFrame: page.frames.indexOf(roll.lastF)
    });
    const describeFrame = frame => ({
      ...without(frame, 'tex', 'c', 'blob', '_b'),
      image: image(frame.image),
      stat: refer(frame.stat),
      sim: frame.sim && without(frame.sim, 'lp', 'ln'),
      ref: frame.ref && { ...without(frame.ref, 'tex', 'c', 'g', 'blob', 'url'), image: image(frame.ref.image) }
    });
    const state = {
      version: STATE_VERSION,
      mode: page.mode,
      currentRolls: { negative: page.currentRolls.negative?.id, digital: page.currentRolls.digital?.id },
      settings: page.getSettings(),
      rolls: page.rolls.map(describeRoll),
      frames: page.frames.map(describeFrame),
      bin: page.bin.map(({ at, roll, frames }) => ({ at, roll: describeRoll(roll), frames: frames.map(describeFrame) }))
    };
    return { state, values };
  }

  // Another window that opens the app becomes the owner; this one must then stop writing.
  const whileOwner = work => transact('readwrite', stores => {
    stores.state.get('owner').onsuccess = event => {
      if (event.target.result === me) return work(stores);
      stores.transaction.abort();
      loseOwnership();
    };
  });

  const ownsLibrary = async () => await transact('readonly', stores => stores.state.get('owner')) === me;

  function loseOwnership() {
    writable = false;
    Darkbox.showNotice('已在另一个窗口打开', 'reload');
  }

  async function write(id, value) {
    const record = await toRecord(value);
    await whileOwner(({ data }) => { data.put(record, id); });
    storedIds.add(id);
  }

  async function save() {
    if (!writable || page.busy) return;
    const { state, values } = describe();
    if (state.bin.length < binned) garbage = true;      // emptied, so give the space back
    binned = state.bin.length;
    const json = JSON.stringify(state);
    const unsaved = [...values].filter(([id, value]) => !storedIds.has(id) && !(value instanceof Stored));
    if (json === savedState && !unsaved.length) return;

    let failure = null;
    for (const [id, value] of unsaved) {
      try { await write(id, value); } catch (error) { failure = error; }
      if (!writable) return;
    }
    try {
      await whileOwner(({ state: store }) => { store.put(state, 'library'); });
      if (garbage || failure) await collectGarbage(new Set(values.keys()));
      savedState = json;
    } catch (error) { failure = error; }

    if (!writable) return;
    if (failure) {
      saveFailed = true;
      console.error(failure);
      Darkbox.showNotice(failure.name === 'QuotaExceededError' ? '空间不够，新照片没有存下' : '新照片没有存下，正在重试');
    } else if (saveFailed) {
      saveFailed = false;
      Darkbox.hideNotice();
    }
  }

  async function collectGarbage(inUse) {
    const unused = [...storedIds].filter(id => !inUse.has(id));
    await whileOwner(({ data }) => { for (const id of unused) data.delete(id); });
    for (const id of unused) storedIds.delete(id);
    garbage = false;
  }

  // Saves run one at a time; a call during a save runs again after it.
  let queue = Promise.resolve(), saving = false;
  const flush = () => (queue = queue.then(async () => {
    saving = true;
    try { await save(); } catch (error) { console.error(error); }
    saving = false;
  }));

  // Writes a value ahead of the next save, and rejects if that fails.
  const store = async value => { if (writable) await write(idOf(value), value); };

  // ── Opening ──────────────────────────────────────────────────────────────────

  function restoreImage(image) {
    return { ...image, original: new Stored(image.original), preview: new Stored(image.preview) };
  }

  function restore(state) {
    if (state.version !== STATE_VERSION) throw new Error(`Unknown state version ${state.version}`);
    page.applySettings(state.settings);
    const restoreFrame = frame => ({
      ...frame,
      ...Darkbox.frameFields(restoreImage(frame.image)),
      stat: frame.stat && new Stored(frame.stat),
      ref: frame.ref && { ...frame.ref, ...Darkbox.frameFields(restoreImage(frame.ref.image)) }
    });
    const restoreRoll = ({ lastFrame, compensations = [], ...roll }) => ({
      ...roll,
      shots: roll.shots.map((id, i) => Object.assign(new Stored(id), { ec: compensations[i] || 0 })),
      lastF: page.frames[lastFrame]
    });
    for (const frame of state.frames) page.addFrame(restoreFrame(frame));
    for (const roll of state.rolls) page.addRoll(restoreRoll(roll));
    for (const { at, roll, frames } of state.bin || []) page.addToBin({ at, roll: restoreRoll(roll), frames: frames.map(restoreFrame) });
    page.emptyOldBin();
    for (const mode of ['negative', 'digital']) {
      page.currentRolls[mode] = page.rolls.find(roll => roll.id === state.currentRolls[mode]) || null;
    }
  }

  // Called once by upstream's boot, in place of loading its sample roll.
  Darkbox.open = async bridge => {
    page = bridge;
    let state = null;
    try {
      await transact('readwrite', stores => { stores.state.put(me, 'owner'); });
      state = await transact('readonly', stores => stores.state.get('library'));
      storedIds = new Set(await transact('readonly', ({ data }) => data.getAllKeys()));
      if (state) restore(state);
      writable = true;
      garbage = true;
      navigator.storage?.persist?.();
    } catch (error) {
      console.error(error);
      Darkbox.showNotice('上次的照片没有读出来，现在的改动不会保存', 'reload');
    }
    page.showMode(state?.mode || 'digital');
    page.frames.forEach(Darkbox.paintLater);
    Darkbox.isOpen = true;       // for the tests
  };

  setInterval(() => { if (!saving) flush(); }, SAVE_INTERVAL);
  document.addEventListener('visibilitychange', () => {
    if (document.hidden) flush();
    else page?.resumeCamera();
  });
  addEventListener('pagehide', flush);

  Object.assign(Darkbox, { Stored, read, store, flush, ownsLibrary });
}
