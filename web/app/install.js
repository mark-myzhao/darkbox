// Home-screen app behaviour: offline cache, updates, and a status bar that matches the header.
if (navigator.serviceWorker) {
  const { serviceWorker } = navigator;
  const registered = serviceWorker.register('sw.js');
  registered.catch(console.error);

  // A tab can stay open for days, so also look for an update whenever it comes back.
  document.addEventListener('visibilitychange', () => {
    if (!document.hidden) registered.then(registration => registration.update()).catch(() => {});
  });

  // After an update, the page on screen is still the previous version. Replace it at once if nobody
  // has used it and no other window has the library open; otherwise offer to.
  let installed = !!serviceWorker.controller;
  serviceWorker.addEventListener('controllerchange', async () => {
    if (!installed) return installed = true;
    const unused = navigator.userActivation?.hasBeenActive === false;
    if (unused && await Darkbox.ownsLibrary()) location.reload();
    else if (!Darkbox.hasNotice()) Darkbox.showNotice('有新版本', 'reload', 'dismiss');
  });
}
{
  const themeColor = document.querySelector('meta[name="theme-color"]'), header = document.querySelector('.band');
  let shown;
  const sync = () => {
    const sleeve = getComputedStyle(document.body).getPropertyValue('--sleeve').trim();
    const colour = getComputedStyle(header).backgroundColor;
    if (sleeve) themeColor.content = sleeve;
    if (colour === shown) return;
    shown = colour;
    // In an app opened from the Home Screen, iOS 26 colours the status bar like the sticky header. It
    // kept the old colour when only the colour changed, so make it look at the header afresh.
    header.style.position = 'static';
    header.getBoundingClientRect();
    header.style.position = '';
  };
  for (const element of [document.body, document.documentElement])
    new MutationObserver(sync).observe(element, { attributes: true, attributeFilter: ['style', 'data-theme'] });
}
