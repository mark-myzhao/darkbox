// Home-screen app behaviour: offline cache, updates, and a status bar that matches the header.
if (navigator.serviceWorker) {
  const { serviceWorker } = navigator;
  const registered = serviceWorker.register('sw.js');
  registered.catch(console.error);

  // A tab can stay open for days, so also look for an update whenever it comes back.
  document.addEventListener('visibilitychange', () => {
    if (!document.hidden) registered.then(registration => registration.update()).catch(() => {});
  });

  // The page on screen came from the previous version. Replace it at once if it hasn't been used.
  if (serviceWorker.controller) serviceWorker.addEventListener('controllerchange', () => {
    if (!navigator.userActivation?.hasBeenActive) location.reload();
    else if (!Darkbox.hasNotice()) Darkbox.showNotice('有新版本', 'reload', 'dismiss');
  });
}
{
  const themeColor = document.querySelector('meta[name="theme-color"]');
  const sync = () => {
    const sleeve = getComputedStyle(document.body).getPropertyValue('--sleeve').trim();
    if (sleeve) themeColor.content = sleeve;
  };
  new MutationObserver(sync).observe(document.body, { attributes: true, attributeFilter: ['style'] });
}
