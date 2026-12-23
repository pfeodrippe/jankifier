// An asciicast (Emacs driven in a pty) to mp4, deterministically: the player seeked to each moment the screen changed and screenshotted, each frame
// held until the next change. (Real-time capture of the playing player dropped its last frames.)
const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');
const { chromium } = require('playwright-core');

(async () => {
  const [cast_, name] = process.argv.slice(2);
  const castPath = path.resolve(cast_);
  const W = 768, H = 864, scale = 1.25;
  const tail = 4;
  const lines = fs.readFileSync(castPath, 'utf8').trim().split('\n');
  const header = JSON.parse(lines[0]);
  const events = lines.slice(1).map((line) => JSON.parse(line));
  const cast = [JSON.stringify({ ...header, idle_time_limit: undefined })].concat(events.map((e) => JSON.stringify(e))).join('\n') + '\n';
  // Moments a frame is taken at: the LAST change of each 30th of a second. (The first one of a
  // group loses what follows it within the group until the next change: a file opened a few ms
  // after its keys' echo would not be shown for as long as it stays.)
  const moments = [0];
  let group = -1;
  for (const [t] of events) {
    const g = Math.floor(t * 30);
    if (g === group) moments[moments.length - 1] = t;
    else if (t > moments[moments.length - 1]) { moments.push(t); group = g; }
  }
  const page = path.join(path.dirname(castPath), name + '.html');
  fs.writeFileSync(page, `<!doctype html><html><head><meta charset="utf-8">
<link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/asciinema-player@3.8.0/dist/bundle/asciinema-player.css">
<style>html,body{margin:0;background:#1d1f21;height:100%;overflow:hidden}
#player{padding:10px 8px;height:calc(100vh - 20px)} .ap-overlay,.ap-control-bar{display:none!important}</style></head><body><div id="player"></div>
<script src="https://cdn.jsdelivr.net/npm/asciinema-player@3.8.0/dist/bundle/asciinema-player.min.js"></script>
<script>
window.player = AsciinemaPlayer.create({data: ${JSON.stringify(cast)}}, document.getElementById('player'),
  {cols: ${header.width}, rows: ${header.height}, autoPlay: false, fit: 'both', preload: true,
   theme: 'monokai', controls: false, terminalFontFamily: 'Menlo, monospace'});
</script></body></html>`);
  const frames = path.join(path.dirname(castPath), name + '-frames');
  fs.rmSync(frames, { recursive: true, force: true });
  fs.mkdirSync(frames);
  const browser = await chromium.launch({ channel: 'chrome' });  // The Chrome that is installed, a profile of its own.
  const tab = await browser.newPage({ viewport: { width: W, height: H }, deviceScaleFactor: scale });
  await tab.goto('file://' + page);
  await tab.waitForFunction(() => window.player);
  await tab.waitForTimeout(2000);
  const list = [];
  for (let i = 0; i < moments.length; i++) {
    await tab.evaluate((t) => window.player.seek(t + 0.0005), moments[i]);
    await tab.evaluate(() => new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(done))));
    const file = path.join(frames, String(i).padStart(6, '0') + '.png');
    await tab.screenshot({ path: file });
    const next = i + 1 < moments.length ? moments[i + 1] : moments[i] + tail;
    list.push(`file '${file}'`, `duration ${(next - moments[i]).toFixed(4)}`);
  }
  list.push(`file '${path.join(frames, String(moments.length - 1).padStart(6, '0') + '.png')}'`);
  await browser.close();
  const listFile = path.join(path.dirname(castPath), name + '.txt');
  fs.writeFileSync(listFile, list.join('\n') + '\n');
  const mp4 = path.join(path.dirname(castPath), name + '.mp4');
  execFileSync('ffmpeg', ['-y', '-loglevel', 'error', '-f', 'concat', '-safe', '0', '-i', listFile,
    '-vf', `scale=${Math.round(W * scale / 2) * 2}:${Math.round(H * scale / 2) * 2}:flags=lanczos,format=yuv420p`,
    '-r', '30', '-c:v', 'libx264', '-preset', 'medium', '-crf', '18', '-movflags', '+faststart', mp4]);
  console.log(mp4, moments.length, 'frames', (moments[moments.length - 1] + tail).toFixed(1), 's');
})();
