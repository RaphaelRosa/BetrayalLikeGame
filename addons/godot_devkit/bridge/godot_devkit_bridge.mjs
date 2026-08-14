#!/usr/bin/env node
// stdio<->HTTP bridge for the godot_devkit MCP server — Node twin of
// godot_devkit_bridge.py, and the default on this machine (Windows ships a
// `python` alias that is a Store stub; Node is already required by the Ninho
// KB scripts). Same contract as the Python bridge:
//
//   - line-delimited JSON-RPC 2.0 on stdin/stdout, one compact message/line
//   - each message POSTed to the devkit endpoint (stateless, MCP 2026-07-28:
//     no session id, no DELETE on shutdown)
//   - transport headers synthesized from the body: a message whose
//     params._meta names a protocolVersion is modern and gets
//     MCP-Protocol-Version / Mcp-Method / Mcp-Name; a legacy message
//     (initialize era) goes without a version header and the dual-era server
//     answers legacy semantics
//   - game offline => structured -32001 error; first request retries briefly
//     (cold start), later ones fail fast
//
// Node 18+ (global fetch). Zero dependencies.

import readline from 'node:readline';

const ENDPOINT = process.env.GODOT_DEVKIT_MCP_URL || 'http://127.0.0.1:3981/mcp';
const TIMEOUT_MS = Number(process.env.GODOT_DEVKIT_MCP_TIMEOUT || '60') * 1000;
const COLD_START_MS = Number(process.env.GODOT_DEVKIT_MCP_COLD_START || '5') * 1000;
const COLD_START_INTERVAL_MS = 500;

let firstRequestDone = false;

function log(msg) {
  try { process.stderr.write(`[godot-devkit-bridge] ${msg}\n`); } catch { /* ignore */ }
}

function headersFor(parsed) {
  const headers = { 'Content-Type': 'application/json', Accept: 'application/json' };
  if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) return headers;
  const meta = (parsed.params && typeof parsed.params === 'object' && parsed.params._meta) || {};
  const version = meta['io.modelcontextprotocol/protocolVersion'];
  if (version) {
    headers['MCP-Protocol-Version'] = String(version);
    headers['Mcp-Method'] = String(parsed.method || '');
    if (parsed.method === 'tools/call' && parsed.params?.name) {
      headers['Mcp-Name'] = String(parsed.params.name);
    }
  }
  return headers;
}

async function post(payload, headers) {
  try {
    const resp = await fetch(ENDPOINT, {
      method: 'POST', headers, body: payload,
      signal: AbortSignal.timeout(TIMEOUT_MS),
    });
    return { status: resp.status, body: await resp.text(), transportError: null };
  } catch (e) {
    return { status: 0, body: '', transportError: String(e?.cause?.code || e?.message || e) };
  }
}

async function postWithColdStart(payload, headers) {
  if (firstRequestDone) return post(payload, headers);
  const deadline = Date.now() + COLD_START_MS;
  let last = { status: 0, body: '', transportError: 'no attempt' };
  for (;;) {
    last = await post(payload, headers);
    if (last.status !== 0 || last.transportError === null) break;
    if (Date.now() >= deadline) break;
    await new Promise((r) => setTimeout(r, COLD_START_INTERVAL_MS));
  }
  firstRequestDone = true;
  return last;
}

const isNotification = (m) => m && typeof m === 'object' && !Array.isArray(m) && (m.id === undefined || m.id === null);
const allNotifications = (p) => (Array.isArray(p) ? p.every(isNotification) : isNotification(p));

function extractId(parsed) {
  if (Array.isArray(parsed)) return parsed.find((m) => m && typeof m === 'object' && 'id' in m)?.id ?? null;
  return parsed && typeof parsed === 'object' ? parsed.id ?? null : null;
}

const jsonrpcError = (id, code, message) => JSON.stringify({ jsonrpc: '2.0', id, error: { code, message } });

async function handleLine(line) {
  let parsed;
  try { parsed = JSON.parse(line); } catch { return jsonrpcError(null, -32700, 'Parse error'); }

  const { status, body, transportError } = await postWithColdStart(line, headersFor(parsed));

  if (status === 0) {
    if (allNotifications(parsed)) return null;
    return jsonrpcError(extractId(parsed), -32001,
      `godot-devkit not reachable at ${ENDPOINT}. Launch the game with --devkit `
      + `(e.g. $GODOT --path . -- --devkit) and retry. (transport: ${transportError})`);
  }
  if (allNotifications(parsed) && !body.trim()) return null;

  try { return JSON.stringify(JSON.parse(body)); } catch { return body.replace(/\r/g, '').replace(/\n/g, ' '); }
}

log(`bridge starting, endpoint=${ENDPOINT}`);
const rl = readline.createInterface({ input: process.stdin, crlfDelay: Infinity });
let queue = Promise.resolve();
rl.on('line', (raw) => {
  const line = raw.trim();
  if (!line) return;
  // Serialize responses so stdout stays one-message-per-line in order.
  queue = queue.then(async () => {
    const response = await handleLine(line);
    if (response !== null) process.stdout.write(response + '\n');
  });
});
rl.on('close', () => { queue.then(() => log('bridge shutting down')); });
