// Build-time verification of generated site output (_site / result).
import fs from 'node:fs';
import path from 'node:path';

const siteDir = path.resolve(process.argv[2] || '_site');

function fail(msg) {
  console.error(`[check-site] FAIL: ${msg}`);
  process.exit(1);
}

if (!fs.existsSync(siteDir)) {
  fail(`Site directory does not exist: ${siteDir}`);
}

// 1. Required routes & assets
const requiredFiles = [
  'index.html',
  'about/index.html',
  'about.html',
  'projects/index.html',
  'projects.html',
  'posts/index.html',
  'CNAME',
  'robots.txt',
  'feed.xml',
  'sitemap.xml',
  'favicon.ico',
  'apple-touch-icon.png',
  'static/style.css',
  'static/theme.js',
  'static/favicon.png',
  'static/favicon.ico',
  'static/apple-touch-icon.png',
  'static/avatar.png',
  'static/fonts/PaperMono-VF.woff2',
  'static/katex/katex.min.css',
  'projects/ctfp/00/index.html',
  'projects/hpfp/00/index.html',
  'projects/lcbb/00/index.html',
  'projects/ofvb/00/index.html',
  'projects/pvim/00/index.html',
  'projects/tecp/00/index.html',
  'projects/tilc/00/index.html',
  'projects/tlph/00/index.html',
  'projects/trpl/00/index.html',
];

for (const rel of requiredFiles) {
  const full = path.join(siteDir, rel);
  if (!fs.existsSync(full) || fs.statSync(full).size === 0) {
    fail(`Missing or empty required output file: ${rel}`);
  }
}

// 2. CNAME check
const cname = fs.readFileSync(path.join(siteDir, 'CNAME'), 'utf8').trim();
if (cname !== 'jcburnham.com') {
  fail(`Expected CNAME to be 'jcburnham.com', got '${cname}'`);
}

// 3. CSS checks: Paper Mono + strict neutral greyscale
const css = fs.readFileSync(path.join(siteDir, 'static/style.css'), 'utf8');
if (!css.includes('Paper Mono') || !css.includes('PaperMono-VF.woff2')) {
  fail('static/style.css does not configure Paper Mono font');
}

const hexRe = /#([0-9a-fA-F]{3,8})\b/g;
let hexMatch;
while ((hexMatch = hexRe.exec(css)) !== null) {
  const h = hexMatch[1].toLowerCase();
  if (h.length === 3) {
    if (!(h[0] === h[1] && h[1] === h[2])) {
      fail(`Non-greyscale color #${h} in static/style.css`);
    }
  } else if (h.length === 6 || h.length === 8) {
    const r = h.slice(0, 2), g = h.slice(2, 4), b = h.slice(4, 6);
    if (!(r === g && g === b)) {
      fail(`Non-greyscale color #${h} in static/style.css`);
    }
  }
}

if (/\b(?:rgb|hsl)a?\(/i.test(css)) {
  fail('Unexpected rgb()/hsl() color in static/style.css');
}

// 4. Walk all generated files for broken internal links and first-name leaks
function walk(dir) {
  let out = [];
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, e.name);
    if (e.isDirectory()) out.push(...walk(p));
    else out.push(p);
  }
  return out;
}

const allFiles = walk(siteDir);
const htmlFiles = allFiles.filter(f => f.endsWith('.html'));
const forbiddenNameRe = /John\s+(?:Chandler\s+|C\.\s+)?Burnham/i;
const attrRe = /\b(?:href|src)="([^"]+)"/g;

for (const file of [...htmlFiles, path.join(siteDir, 'feed.xml'), path.join(siteDir, 'sitemap.xml')]) {
  const rel = path.relative(siteDir, file);
  const content = fs.readFileSync(file, 'utf8');
  if (forbiddenNameRe.test(content)) {
    fail(`Found first-name reference to author in ${rel} (must use 'J.C. Burnham')`);
  }
  if (content.includes('github.com/johnchandlerburnham')) {
    fail(`Found old github.com/johnchandlerburnham URL in ${rel} (must use 'github.com/jc-burnham')`);
  }
  if (!file.endsWith('.html')) continue;
  let m;
  while ((m = attrRe.exec(content)) !== null) {
    const raw = m[1];
    if (
      raw.startsWith('http://') ||
      raw.startsWith('https://') ||
      raw.startsWith('mailto:') ||
      raw.startsWith('#') ||
      raw.startsWith('data:')
    ) {
      continue;
    }
    const clean = decodeURIComponent(raw.split('#')[0].split('?')[0]);
    if (!clean) continue;
    const target = clean.startsWith('/')
      ? path.join(siteDir, clean)
      : path.resolve(path.dirname(file), clean);
    const exists =
      fs.existsSync(target) &&
      (fs.statSync(target).isFile() ||
        (fs.statSync(target).isDirectory() && fs.existsSync(path.join(target, 'index.html'))));
    if (!exists) {
      fail(`Broken internal link in ${rel}: ${raw}`);
    }
  }
}

console.log(`[check-site] OK (${allFiles.length} files, ${htmlFiles.length} HTML pages verified)`);
