'use strict';
// Optional live check. A single credential-free HEAD, using the Node default agent.
const { channel } = require('node:diagnostics_channel');
const https = require('node:https');
const { env } = process;
if (env.NODE_USE_ENV_PROXY !== '1' ||
    !/^http:\/\/127\.0\.0\.1:\d{1,5}$/.test(env.HTTPS_PROXY ?? '') ||
    !env.NO_PROXY?.includes('localhost')) {
  console.error('Expected NODE_USE_ENV_PROXY=1, loopback IPv4 HTTPS_PROXY and a localhost exception.');
  process.exit(2);
}
const expectedPort = Number(new URL(env.HTTPS_PROXY).port || 80);
let routed = false;
channel('net.client.socket').subscribe(({ socket }) => {
  socket.once('connect', () => {
    if (socket.remoteAddress === '127.0.0.1' && socket.remotePort === expectedPort) routed = true;
  });
});
const request = https.request('https://codex-cloud-backend.chatgpt.com/', {
  method: 'HEAD',
  // This probe expects a loopback IP. Never resolve the upstream host locally.
  lookup(hostname, options, callback) { callback(new Error('Unexpected DNS lookup')); },
}, (response) => {
  console.log('Local proxy observed:', routed, 'Verified TLS:', response.socket.authorized, 'HTTPS:', response.statusCode);
  if (!routed || !response.socket.authorized) process.exitCode = 1;
  response.resume();
});
request.on('error', (err) => { console.error(err.code || 'HTTPS probe failed'); process.exitCode = 1; });
request.end();
setTimeout(() => request.destroy(new Error('Timeout')), 12000).unref();
