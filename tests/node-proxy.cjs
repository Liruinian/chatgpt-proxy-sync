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

test('explicit HTTPS agent honors system exceptions and still proxies the cloud host', async (t) => {
  const proxy = http.createServer();
  const tunnels = [];
  proxy.on('connect', (req, socket) => {
    tunnels.push(req.url);
    socket.end('HTTP/1.1 502 Bad Gateway\r\nConnection: close\r\n\r\n');
  });
  proxy.listen(0, '127.0.0.1');
  t.after(() => proxy.close());
  await once(proxy, 'listening');

  // All direct paths terminate locally before TLS. The DNS stub only resolves
  // the expected internal hostname. No network access beyond loopback.
  const direct = require('node:net').createServer(socket => socket.destroy());
  let count = 0;
  direct.on('connection', () => count++);
  direct.listen(0, '127.0.0.1');
  t.after(() => direct.close());
  await once(direct, 'listening');

  const client = `
    const https = require('node:https');
    const agent = new https.Agent({ proxyEnv: process.env });
    function lookup(host, options, cb) {
      if (host !== 'printer.internal.invalid') throw new Error('Unexpected lookup: ' + host);
      if (options.all) cb(null, [{address: '127.0.0.1', family: 4}]);
      else cb(null, '127.0.0.1', 4);
    }
    for (const url of ['https://cloud.invalid/', 'https://printer.internal.invalid:${direct.address().port}/',
                       'https://127.0.0.1:${direct.address().port}/']) {
      https.get(url, { agent, lookup }).on('error', () => {});
    }
  `;
  await promisify(execFile)(process.execPath, ['-e', client], {
    timeout: 5000,
    env: {
      NODE_USE_ENV_PROXY: '1',
      https_proxy: `http://127.0.0.1:${proxy.address().port}`,
      no_proxy: '*.internal.invalid,127.0.0.0/8,127.0.0.0-127.255.255.255',
    },
  });
  assert.equal(count, 2);
  assert.deepEqual(tunnels, ['cloud.invalid:443']);
});
