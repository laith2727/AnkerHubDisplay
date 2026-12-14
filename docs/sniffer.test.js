// node docs/sniffer.test.js
const assert = require('node:assert');
const fs = require('node:fs');

globalThis.window = globalThis;
eval(fs.readFileSync(`${__dirname}/sniffer.js`, 'utf8'));

(async () => {
  const sent = [];
  // writer obtained and used through the hooked prototype; data must pass through unchanged
  const writer = new WritableStream({ write: (c) => { sent.push(c); } }).getWriter();
  const buf = new Uint8Array([0xaa, 0x01, 0xff]);
  await writer.write(buf);
  buf.fill(0); // the log must not change afterwards
  const reader = new ReadableStream({ start: (c) => { c.enqueue(new Uint8Array([0x55])); c.close(); } }).getReader();
  assert.deepStrictEqual((await reader.read()).value, new Uint8Array([0x55]));
  assert.strictEqual((await reader.read()).done, true);

  assert.strictEqual(sent[0], buf);
  assert.strictEqual(ankerLog.length, 2);
  assert.match(ankerLog[0], /TX 3 \| aa 01 ff$/);
  assert.match(ankerLog[1], /RX 1 \| 55$/);
  process.stdout.write('sniffer ok\n');
})();
