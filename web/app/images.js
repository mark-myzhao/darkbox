// Wraps upstream's NegEngine so a phone can hold many rolls.
//
// Upstream keeps a full-size canvas and texture per photo (about 100 MB for a phone photo).
// Here each photo is an `image` record: the original file, a small JPEG preview, and a
// texture made from the preview that can be dropped and rebuilt. The full-size texture
// exists only during an export.
{
  const TOUCH_MAC = /Mac/.test(navigator.platform) && navigator.maxTouchPoints > 1;
  const IOS = /iP(hone|ad|od)/.test(navigator.userAgent) || TOUCH_MAC;
  const screenPixels = Math.min(screen.width, screen.height) * Math.min(devicePixelRatio, 2);
  const PREVIEW_SIZE = Math.min(2048, Math.max(1280, screenPixels));
  const TEXTURE_BUDGET = (IOS ? 160 : 640) * 2 ** 20;

  let engine = null, gl = null, page = null;
  const live = new Set();      // images that currently have a preview texture
  let clock = 0;

  // ── Previews ─────────────────────────────────────────────────────────────────

  async function decode(blob) {
    const picture = new Image(), url = URL.createObjectURL(blob);
    picture.src = url;
    try {
      await picture.decode();
      return picture;
    } finally {
      setTimeout(() => URL.revokeObjectURL(url), 1000);
    }
  }

  function drawScaled(source, width, height) {
    const canvas = document.createElement('canvas');
    canvas.width = width;
    canvas.height = height;
    const context = canvas.getContext('2d');
    context.imageSmoothingQuality = 'high';
    context.drawImage(source, 0, 0, width, height);
    return canvas;
  }

  // iOS returns canvas memory only when the canvas is emptied, not when it is collected.
  const release = canvas => { if (canvas) canvas.width = canvas.height = 0; };

  function attachTexture(image, source) {
    if (image.texture) detachTexture(image);
    gl.activeTexture(gl.TEXTURE0);
    image.texture = gl.createTexture();
    gl.bindTexture(gl.TEXTURE_2D, image.texture);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, source);
    for (const filter of [gl.TEXTURE_MIN_FILTER, gl.TEXTURE_MAG_FILTER]) gl.texParameteri(gl.TEXTURE_2D, filter, gl.LINEAR);
    for (const wrap of [gl.TEXTURE_WRAP_S, gl.TEXTURE_WRAP_T]) gl.texParameteri(gl.TEXTURE_2D, wrap, gl.CLAMP_TO_EDGE);
    image.lastUsed = ++clock;
    live.add(image);
    dropOldTextures();
  }

  function detachTexture(image) {
    gl.deleteTexture(image.texture);
    image.texture = null;
    live.delete(image);
  }

  function dropOldTextures() {
    let bytes = 0;
    for (const image of [...live].sort((a, b) => b.lastUsed - a.lastUsed)) {
      bytes += image.previewWidth * image.previewHeight * 4;
      if (bytes > TEXTURE_BUDGET) detachTexture(image);
    }
  }

  // Upstream's eyedropper reads pixels from `frame.c`, normally the full-size canvas.
  // This has the same shape but reads the matching area of the preview texture.
  const pixelReader = image => ({
    getContext: () => ({
      getImageData(x, y, width, height) {
        const scaleX = image.previewWidth / image.width, scaleY = image.previewHeight / image.height;
        const w = Math.max(1, Math.round(width * scaleX)), h = Math.max(1, Math.round(height * scaleY));
        const left = Math.min(Math.floor(x * scaleX), image.previewWidth - w);
        const top = Math.min(Math.floor(y * scaleY), image.previewHeight - h);
        const data = new Uint8Array(w * h * 4), framebuffer = gl.createFramebuffer();
        gl.bindFramebuffer(gl.FRAMEBUFFER, framebuffer);
        gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, image.texture, 0);
        gl.readPixels(left, top, w, h, gl.RGBA, gl.UNSIGNED_BYTE, data);
        gl.bindFramebuffer(gl.FRAMEBUFFER, null);
        gl.deleteFramebuffer(framebuffer);
        return { data };
      }
    })
  });

  // The fields upstream expects on a frame or its paired positive, backed by an image record.
  const frameFields = image => ({ image, blob: image.original, tex: null, c: pixelReader(image) });

  // Upstream caps pictures at this size.
  const maxSize = () => Math.min(4096, gl.getParameter(gl.MAX_TEXTURE_SIZE));

  function setSize(image, width, height) {
    const scale = Math.min(1, PREVIEW_SIZE / Math.max(width, height));
    Object.assign(image, {
      width, height,
      previewWidth: Math.max(1, Math.round(width * scale)),
      previewHeight: Math.max(1, Math.round(height * scale))
    });
  }

  async function makePreview(image, source) {
    const canvas = drawScaled(source, image.previewWidth, image.previewHeight);
    const preview = await new Promise(resolve => canvas.toBlob(resolve, 'image/jpeg', .95));
    if (preview) attachTexture(image, canvas);
    release(canvas);
    if (!preview) throw new Error('Out of canvas memory');
    image.preview = preview;
  }

  // Digital photos need no analysis, so upstream's loader only ever sees the small preview.
  async function loadPhoto(image) {
    const picture = await decode(await Darkbox.read(image.original));
    const { naturalWidth: width, naturalHeight: height } = picture;
    const scale = Math.min(1, maxSize() / Math.max(width, height));
    setSize(image, Math.round(width * scale), Math.round(height * scale));
    await makePreview(image, picture);
    picture.src = '';                            // lets go of the full-size pixels right away
    const loaded = await engine.loadPhoto(image.preview);
    gl.deleteTexture(loaded.tex);
    release(loaded.c);
    return { ...loaded, W: image.width, H: image.height };
  }

  // Runs upstream's loader on the original file, then swaps its full-size canvas and texture
  // for a preview.
  async function loadOriginal(image) {
    if (image.loader === 'loadPhoto') return loadPhoto(image);
    const file = await Darkbox.read(image.original);
    const loaded = await engine[image.loader](file);
    gl.deleteTexture(loaded.tex);
    setSize(image, loaded.W, loaded.H);
    try {
      await makePreview(image, loaded.c || await decode(file));
    } finally {
      release(loaded.c);
    }
    return loaded;
  }

  async function loadPreview(image) {
    let picture;
    try {
      picture = await decode(await Darkbox.read(image.preview));
    } catch (error) {
      console.error(error);
      return void await loadOriginal(image);
    }
    const canvas = drawScaled(picture, image.previewWidth, image.previewHeight);
    attachTexture(image, canvas);
    release(canvas);
  }

  // Replaces one of upstream's loaders. `original` may be a file or a stored reference to one.
  const loadWith = loader => async original => {
    const image = { loader, original };
    const loaded = await loadOriginal(image);
    return { ...loaded, ...frameFields(image) };
  };

  // ── Engine wrapper ───────────────────────────────────────────────────────────

  const imagesOf = frame => frame.ref ? [frame.image, frame.ref.image] : [frame.image];
  const isReady = frame => imagesOf(frame).every(image => image.texture) && (!frame.sim || !!frame.sim.lp);
  const deleteFull = image => { gl.deleteTexture(image.full || null); image.full = null; };

  const createEngine = self.NegEngine;
  self.NegEngine = canvas => {
    engine = createEngine(canvas);
    if (!engine.ok) return engine;
    gl = canvas.getContext('webgl');
    canvas.addEventListener('webglcontextlost', recoverContext);
    const free = image => { deleteFull(image); detachTexture(image); };
    return {
      ...engine,
      load: loadWith('load'),
      loadPhoto: loadWith('loadPhoto'),
      loadRef: loadWith('loadRef'),
      draw(frame, ...rest) {
        for (const target of frame.ref ? [frame, frame.ref] : [frame]) {
          target.tex = target.image.full || target.image.texture;
          target.image.lastUsed = ++clock;
        }
        engine.draw(frame, ...rest);
      },
      free(frame) { unpainted.delete(frame); imagesOf(frame).forEach(free); if (frame._b) gl.deleteTexture(frame._b.tex); },
      freeRef(frame) { if (frame.ref) free(frame.ref.image); },
      // Statistics of a roll that hasn't been opened yet are still on disk. Its frames keep
      // the solution they were saved with.
      fit(stats, slopes) {
        const loaded = stats.filter(stat => !(stat instanceof Darkbox.Stored));
        return loaded.length ? engine.fit(loaded, slopes) : { s: null };
      },
      solve(frame, slopes) { if (!(frame.stat instanceof Darkbox.Stored)) engine.solve(frame, slopes); }
    };
  };

  // iOS may discard the WebGL context in the background. Reloading restores everything from
  // the library; if that happened moments ago, ask instead of looping.
  async function recoverContext() {
    await Promise.race([Darkbox.flush(), new Promise(resolve => setTimeout(resolve, 5000))]);
    const justReloaded = Date.now() - Number(sessionStorage.getItem('reloadedAt')) < 30000;
    if (justReloaded) return Darkbox.showNotice('画面丢失了', 'reload');
    sessionStorage.setItem('reloadedAt', Date.now());
    location.reload();
  }

  // ── Frames on demand ─────────────────────────────────────────────────────────

  async function prepare(frame) {
    for (const image of imagesOf(frame)) if (!image.texture) await loadPreview(image);
    if (frame.ref) frame.ref.url ||= URL.createObjectURL(await Darkbox.read(frame.ref.image.preview));
    if (frame.sim && !frame.sim.lp) await page.loadSimulation(frame);
  }

  // Frames of a negative roll are balanced together, so their statistics load together.
  // A frame whose statistics can't be read keeps its saved solution, like an unopened roll.
  const unreadableStats = new WeakSet();
  const needsStats = frame => frame.stat instanceof Darkbox.Stored && !unreadableStats.has(frame);
  const hasStats = frame => !page.frames.some(other => other.roll === frame.roll && needsStats(other));
  async function loadStats(rollId) {
    for (const frame of page.frames.filter(other => other.roll === rollId && needsStats(other))) {
      try {
        frame.stat = await Darkbox.read(frame.stat);
      } catch (error) {
        console.error(error);
        unreadableStats.add(frame);
      }
    }
    page.solve();
  }

  async function prepareToSelect(frame) {
    if (!hasStats(frame)) await loadStats(frame.roll);
    await prepare(frame);
  }

  // Gate in front of upstream's sel(): true when the frame can be shown now, otherwise
  // prepares it and calls `retry`, unless another frame was selected meanwhile.
  let selection = 0;
  const unreadable = new WeakSet();
  Darkbox.canSelect = (frame, retry) => {
    if (page.exporting) return false;
    const turn = ++selection;
    if (unreadable.delete(frame)) return true;   // select it anyway, so it can be removed
    if (isReady(frame) && hasStats(frame)) { paintThumbnails(); return true; }
    page.setStatus('正在载入', 'loading');
    prepareToSelect(frame).then(() => {
      if (turn === selection && page.isInOpenRoll(frame)) retry();
    }).catch(error => {
      console.error(error);
      if (turn !== selection || !page.isInOpenRoll(frame)) return;
      unreadable.add(frame);
      retry();
      page.setStatus('这张读不出来', 'warn');
    });
    return false;
  };

  // Gate in front of upstream's thumb(): frames that aren't ready are painted in the
  // background, one at a time, while their roll is open.
  const unpainted = new Set();
  let painting = false;
  const paintLater = frame => { unpainted.add(frame); paintThumbnails(); };
  Darkbox.canPaintThumbnail = frame => {
    if (isReady(frame)) return true;
    paintLater(frame);
    return false;
  };
  async function paintThumbnails() {
    if (painting) return;
    painting = true;
    await null;                                  // let upstream finish switching rolls first
    const next = () => [...unpainted].find(page.isInOpenRoll);
    for (let frame = next(); frame; frame = next()) {
      unpainted.delete(frame);
      try {
        await prepare(frame);
        if (page.exporting) await page.exportDone();
        if (page.frames.includes(frame)) page.paintThumbnail(frame);
      } catch (error) { console.error(error); }
    }
    painting = false;
  }

  // Loads full-size textures for an export or the large view; the returned function drops them
  // again. Only one user at a time, which also bounds the memory: others wait for their turn, and
  // get nothing if `stillWanted` says no by then.
  let fullSizeFree = Promise.resolve();
  async function useFullSize(frame, stillWanted = () => true) {
    const images = imagesOf(frame).filter(image => image.previewWidth < image.width);
    const turn = fullSizeFree;
    let endTurn;
    fullSizeFree = new Promise(resolve => { endTurn = resolve; });
    const drop = () => { images.forEach(deleteFull); endTurn(); };
    await turn;
    if (!stillWanted()) return drop();
    try {
      for (const image of images) {
        const loaded = await engine[image.loader](await Darkbox.read(image.original));
        release(loaded.c);
        image.full = loaded.tex;
      }
    } catch (error) {
      drop();
      throw error;
    }
    return drop;
  }

  Object.assign(Darkbox, { IOS, isReady, frameFields, prepare, prepareToSelect, paintLater, useFullSize, usePage: bridge => { page = bridge; } });
}
