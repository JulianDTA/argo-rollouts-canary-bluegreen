// Captura de pantalla real de una página con Edge sin ventana (protocolo CDP).
//   node scripts/captura.mjs <url> <salida.png> [segundos de espera] [ancho] [alto]
import { spawn } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const [url, salida, espera = '6', ancho = '1100', alto = '860'] = process.argv.slice(2);
const edge = process.env.EDGE ?? 'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe';
const perfil = mkdtempSync(join(tmpdir(), 'captura-'));
const puerto = 9400 + Math.floor(Math.random() * 500);
const dormir = ms => new Promise(r => setTimeout(r, ms));

const proceso = spawn(edge, ['--headless=new', '--disable-gpu', '--no-first-run', '--hide-scrollbars',
  `--remote-debugging-port=${puerto}`, `--user-data-dir=${perfil}`, 'about:blank'], { stdio: 'ignore' });
try {
  let pagina;
  for (let i = 0; i < 60 && !pagina; i++) {
    await dormir(500);
    try {
      const lista = await (await fetch(`http://127.0.0.1:${puerto}/json`)).json();
      pagina = lista.find(p => p.type === 'page');
    } catch { /* Edge todavía está arrancando */ }
  }
  if (!pagina) throw new Error('Edge no ha arrancado');

  const ws = new WebSocket(pagina.webSocketDebuggerUrl);
  await new Promise((ok, mal) => { ws.onopen = ok; ws.onerror = mal; });
  let id = 0; const pendientes = new Map();
  ws.onmessage = ({ data }) => { const m = JSON.parse(data); pendientes.get(m.id)?.(m); pendientes.delete(m.id); };
  const cdp = (method, params = {}) => new Promise((ok, mal) => {
    pendientes.set(++id, m => m.error ? mal(new Error(m.error.message)) : ok(m.result));
    ws.send(JSON.stringify({ id, method, params }));
  });

  await cdp('Emulation.setDeviceMetricsOverride',
    { width: +ancho, height: +alto, deviceScaleFactor: 1.5, mobile: false });
  const { errorText } = await cdp('Page.navigate', { url });
  if (errorText) throw new Error(`${url}: ${errorText}`);
  const evaluar = async expression => (await cdp('Runtime.evaluate', { expression, returnByValue: true })).result.value;
  for (let i = 0; i < 60 && await evaluar('document.readyState') !== 'complete'; i++) await dormir(500);
  await dormir(+espera * 1000);
  const { cssContentSize } = await cdp('Page.getLayoutMetrics');
  const clip = { x: 0, y: 0, width: +ancho, height: Math.max(alto === 'auto' ? 0 : +alto, Math.ceil(cssContentSize.height)), scale: 1 };
  const { data } = await cdp('Page.captureScreenshot', { format: 'png', clip, captureBeyondViewport: true });
  writeFileSync(salida, Buffer.from(data, 'base64'));
  await cdp('Browser.close').catch(() => {});
} finally {
  proceso.kill();
  await dormir(500);
  try { rmSync(perfil, { recursive: true, force: true, maxRetries: 5 }); } catch { /* perfil temporal */ }
}
