'use strict';

const assert = require('node:assert/strict');
const { execFile } = require('node:child_process');
const { once } = require('node:events');
const http = require('node:http');
const test = require('node:test');
const { promisify } = require('node:util');

test('Node HTTPS sends CONNECT to the loopback proxy from its environment', async (t) => {
  const proxy = http.createServer();
  const targets = [];
  proxy.on('connection', (socket) => socket.setTimeout(3000, () => socket.destroy()));
  proxy.on('connect', (request, socket) => {
    targets.push(request.url);
    // Refuse the tunnel before TLS. Never contact the target.
    socket.end('HTTP/1.1 502 Bad Gateway\r\nConnection: close\r\n\r\n');
  });
  proxy.listen(0, '127.0.0.1');
  t.after(() => proxy.close());
  await once(proxy, 'listening');

  // A clean child reads proxy settings at startup. Block DNS even if it bypasses the proxy.
  const client = `
    require('node:https').get('https://probe.invalid/', {
      lookup() { throw new Error('Unexpected DNS lookup'); }
    }).on('error', () => {}); // Expected when the mock refuses CONNECT.
  `;
  await promisify(execFile)(process.execPath, ['-e', client], {
    timeout: 5000,
    env: {
      NODE_USE_ENV_PROXY: '1',
      HTTPS_PROXY: `http://127.0.0.1:${proxy.address().port}`,
    },
  });
  assert.deepEqual(targets, ['probe.invalid:443']);
});
