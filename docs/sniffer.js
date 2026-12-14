// Paste into the Chrome DevTools console on https://ankerdockmanager.anker.com BEFORE connecting.
// Read-only: it logs what the page sends/receives and never sends anything itself.
// ankerMark("text") adds a label, ankerSave() downloads the full dump.
(() => {
  if (window.ankerSave) return console.warn('Sniffer is already running');
  const log = [];
  const t0 = performance.now();
  const hex = (u) => Array.from(u, (b) => b.toString(16).padStart(2, '0')).join(' ');
  const rec = (dir, data, note = '') => {
    let u;
    if (data instanceof ArrayBuffer) u = new Uint8Array(data);
    else if (ArrayBuffer.isView(data)) u = new Uint8Array(data.buffer, data.byteOffset, data.byteLength);
    else return;
    const ms = Math.round(performance.now() - t0);
    log.push(`${ms} ${dir} ${u.length}${note} | ${hex(u)}`); // copied now, buffers get reused
    console.log(`${dir} ${ms}ms ${u.length}B${note} | ${hex(u.subarray(0, 48))}${u.length > 48 ? ' …' : ''}`);
  };
  const wrap = (cls, name, fn) => {
    const orig = cls?.prototype[name];
    if (orig) cls.prototype[name] = function (...args) { return fn.call(this, orig, args); };
  };

  // WebSerial: hooking the stream writer/reader also catches ports that are already open.
  wrap(window.WritableStreamDefaultWriter, 'write', function (orig, a) {
    rec('TX', a[0]);
    return orig.apply(this, a);
  });
  wrap(window.ReadableStreamDefaultReader, 'read', function (orig, a) {
    return orig.apply(this, a).then((r) => (rec('RX', r.value), r));
  });
  wrap(window.SerialPort, 'open', function (orig, a) {
    log.push(`# serial open ${JSON.stringify({ ...a[0], ...this.getInfo() })}`);
    console.log(log.at(-1));
    return orig.apply(this, a);
  });

  // WebHID fallback
  for (const name of ['sendReport', 'sendFeatureReport']) {
    wrap(window.HIDDevice, name, function (orig, a) {
      rec('TX', a[1], ` HID ${name} id=${a[0]}`);
      return orig.apply(this, a);
    });
  }
  wrap(window.HIDDevice, 'open', function (orig, a) {
    this.addEventListener('inputreport', (e) => rec('RX', e.data, ` HID id=${e.reportId}`));
    return orig.apply(this, a);
  });

  window.ankerLog = log;
  window.ankerMark = (text) => { log.push(`# ${text}`); console.log(log.at(-1)); };
  window.ankerSave = () => {
    const a = document.createElement('a');
    a.href = URL.createObjectURL(new Blob([log.join('\n') + '\n']));
    a.download = 'anker-dump.txt';
    a.click();
  };
  console.log('Sniffer active. Now connect the device.');
})();
