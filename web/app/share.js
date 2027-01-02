// Provides what upstream asks its host for: saving files, and how much space the library takes.
// iPhones get the share sheet (which can save to Photos), everything else a download.
{
  // The share sheet must open from a tap. Rendering can take long enough that the tap no
  // longer counts, so ask for another one.
  const shareAfterTap = files => {
    const dialog = document.createElement('dialog');
    dialog.className = 'dlg';
    dialog.setAttribute('aria-label', '存到手机');
    dialog.innerHTML = `<div class="pair">
      <button class="btn-line" type="button">取消</button>
      <button class="btn" type="button">存到手机</button>
    </div>`;
    const [cancel, confirm] = dialog.querySelectorAll('button');
    document.body.append(dialog);
    dialog.showModal();
    return new Promise((resolve, reject) => {
      cancel.onclick = dialog.oncancel = () => reject(new DOMException('Cancelled', 'AbortError'));
      confirm.onclick = () => navigator.share({ files }).then(resolve, reject);
    }).finally(() => dialog.remove());
  };

  function download(file) {
    const link = document.createElement('a');
    link.href = URL.createObjectURL(file);
    link.download = file.name;
    document.body.append(link);
    link.click();
    link.remove();
    setTimeout(() => URL.revokeObjectURL(link.href), 60000);
  }

  async function saveAll(items) {
    const files = items.map(({ filename, data }) => new File([data], filename, { type: data.type }));
    if (!Darkbox.IOS || !navigator.canShare?.({ files })) return files.forEach(download);
    try {
      await navigator.share({ files });
    } catch (error) {
      if (error.name !== 'NotAllowedError') throw error;
      await shareAfterTap(files);
    }
  }
  const save = item => saveAll([item]);

  const bytes = async () => (await navigator.storage.estimate()).usage;
  const capabilities = { downloads: { save, saveAll }, usage: { bytes } };
  self.claude = { use: async name => capabilities[name] || null };
}
