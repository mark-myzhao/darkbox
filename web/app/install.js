// Home-screen app behaviour: offline cache, and a status bar that matches the header.
navigator.serviceWorker?.register('sw.js').catch(console.error);
{
  const themeColor = document.querySelector('meta[name="theme-color"]');
  const sync = () => {
    const sleeve = getComputedStyle(document.body).getPropertyValue('--sleeve').trim();
    if (sleeve) themeColor.content = sleeve;
  };
  new MutationObserver(sync).observe(document.body, { attributes: true, attributeFilter: ['style'] });
}
