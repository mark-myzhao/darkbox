// Shared namespace, plus one persistent notice for states the user has to know about
// (nothing is being saved, some shots didn't develop). Upstream's own status line is
// transient and hidden while shooting, so it can't carry these.
self.Darkbox = {};
{
  const element = document.createElement('div');
  element.className = 'dbx-notice';
  element.setAttribute('role', 'alert');
  element.hidden = true;
  document.body.append(element);

  // `button` is null, 'reload' or 'dismiss'.
  Darkbox.showNotice = (text, button = null) => {
    element.textContent = text;
    if (button) {
      const control = document.createElement('button');
      control.type = 'button';
      control.className = 'btn-line';
      control.textContent = button === 'reload' ? '重新载入' : '知道了';
      control.onclick = button === 'reload' ? () => location.reload() : Darkbox.hideNotice;
      element.append(control);
    }
    element.hidden = false;
  };
  Darkbox.hideNotice = () => { element.hidden = true; };
}
