// Shows in the finder exactly what a shot will keep, at every focal length; only for a moment after
// the focal length changes the view is still closing in on it. Safari can leave a
// live <video> at the size it had before the phone was turned, so each frame is drawn on a canvas.
{
  const MAX_PIXEL_RATIO = 2;
  const ZOOM_SPEED = 14;            // per second; the view closes in on a new focal length like a zoom ring
  const calm = matchMedia('(prefers-reduced-motion: reduce)');
  let running = false;

  // The next step from the crop on screen to the one a shot keeps.
  const zoomTowards = (kept, view, seconds) => {
    const turned = view && Math.abs(view.fw / view.fh - kept.fw / kept.fh) > .01;
    if (!view || turned || calm.matches || Math.abs(kept.fw - view.fw) < 2) return kept;
    const part = 1 - Math.exp(-ZOOM_SPEED * seconds);
    return { fw: view.fw + (kept.fw - view.fw) * part, fh: view.fh + (kept.fh - view.fh) * part };
  };

  // `crop` returns the part of the picture to show, centred, as { fw, fh } in camera pixels,
  // or nothing when no roll is open.
  Darkbox.runFinder = (video, crop) => {
    const canvas = document.getElementById('dbx-finder') || document.createElement('canvas');
    if (!canvas.id) {
      canvas.id = 'dbx-finder';
      video.after(canvas);
    }
    if (running) return;
    running = true;
    const context = canvas.getContext('2d');
    let shown = '', view = null, last = 0;
    const draw = (now = performance.now()) => {
      running = !!video.srcObject;
      const ratio = Math.min(devicePixelRatio, MAX_PIXEL_RATIO);
      const width = Math.round(canvas.clientWidth * ratio), height = Math.round(canvas.clientHeight * ratio);
      if (canvas.width !== width || canvas.height !== height) {
        Object.assign(canvas, { width, height });          // also clears it
        shown = '';
      }
      if (!running) return context.clearRect(0, 0, width, height);
      requestAnimationFrame(draw);
      const { videoWidth, videoHeight, currentTime } = video;
      const kept = videoWidth && crop(videoWidth, videoHeight);
      const seconds = (now - last) / 1000;
      last = now;
      if (!kept || !width) return;
      view = zoomTowards(kept, view, seconds);
      const { fw, fh } = view, frame = `${currentTime} ${fw} ${fh}`;
      if (frame === shown) return;                        // the camera is slower than the screen
      shown = frame;
      context.drawImage(video, (videoWidth - fw) / 2, (videoHeight - fh) / 2, fw, fh, 0, 0, width, height);
    };
    draw();
  };
}
