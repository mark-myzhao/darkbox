// Provides the one capability upstream asks its host for: saving a file.
// iPhones get the share sheet (which can save to Photos), everything else a download.
{
  // The share sheet must open from a tap. Rendering can take long enough that the tap no
  // longer counts, so ask for another one.
  const shareAfterTap = file => new Promise((resolve, reject) => {
    const dialog = document.createElement('dialog');
    dialog.className = 'dlg';
    dialog.setAttribute('aria-label', '存到手机');
    dialog.innerHTML = `<div class="pair">
      <button class="btn-line" type="button">取消</button>
      <button class="btn" type="button">存到手机</button>
    </div>`;
    const [cancel, confirm] = dialog.querySelectorAll('button');
    cancel.onclick = dialog.oncancel = () => reject(new DOMException('Cancelled', 'AbortError'));
    confirm.onclick = () => navigator.share({ files: [file] }).then(resolve, reject);
    document.body.append(dialog);
    dialog.showModal();
  }).finally(() => document.querySelector('dialog[aria-label="存到手机"]').remove());

  function download(file) {
    const link = document.createElement('a');
    link.href = URL.createObjectURL(file);
    link.download = file.name;
    document.body.append(link);
    link.click();
    link.remove();
    setTimeout(() => URL.revokeObjectURL(link.href), 60000);
  }

  async function save({ filename, data }) {
    const file = new File([data], filename, { type: data.type });
    if (!Darkbox.IOS || !navigator.canShare?.({ files: [file] })) return download(file);
    try {
      await navigator.share({ files: [file] });
    } catch (error) {
      if (error.name !== 'NotAllowedError') throw error;
      await shareAfterTap(file);
    }
  }

  self.claude = { use: async capability => capability === 'downloads' ? { save } : null };
}
