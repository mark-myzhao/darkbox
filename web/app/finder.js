// Shows in the finder exactly what a shot will keep, at every focal length. Safari can leave a
// live <video> at the size it had before the phone was turned, so each frame is drawn on a canvas.
{
  const MAX_PIXEL_RATIO = 2;
  let running = false;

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
    let shown = '';
    const draw = () => {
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
      if (!kept || !width) return;
      const { fw, fh } = kept, frame = `${currentTime} ${fw} ${fh}`;
      if (frame === shown) return;                        // the camera is slower than the screen
      shown = frame;
      context.drawImage(video, (videoWidth - fw) / 2, (videoHeight - fh) / 2, fw, fh, 0, 0, width, height);
    };
    draw();
  };
}
