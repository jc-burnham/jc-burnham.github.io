// Build-time rendering only. This file and its JS dependencies are not published.
const fs = require('node:fs');
const path = require('node:path');
const katexDir = path.resolve('.lake/packages/verso/vendored-js/katex');
const katex = require(path.join(katexDir, 'katex.min.js'));
const hljs = require('./vendor/highlight.min.js');
global.hljs = hljs;
require('./vendor/hljs-haskell.min.js');
require('./vendor/hljs-ocaml.min.js');
require('./vendor/hljs-nix.min.js');
require('./vendor/hljs-vim.min.js');
delete global.hljs;

const attr = (node, name) => node.attrs.find(a => a.name === name)?.value;
const text = node => typeof node === 'string' ? node
  : Array.isArray(node) ? node.map(text).join('')
  : node.raw !== undefined ? node.raw : text(node.content);
const setAttr = (node, name, value) => {
  node.attrs = node.attrs.filter(a => a.name !== name).concat({ name, value });
};

function render(node) {
  if (Array.isArray(node)) return node.map(render);
  if (typeof node !== 'object' || node.raw !== undefined) return node;
  const classes = (attr(node, 'class') || '').split(/\s+/).filter(Boolean);
  if (node.tag === 'code' && classes.includes('math')) {
    const display = classes.includes('display');
    const source = text(node.content);
    node.tag = 'span';
    node.content = { raw: katex.renderToString(source, {
      displayMode: display, output: 'htmlAndMathml', throwOnError: true,
      trust: false, strict: 'warn'
    }) };
    if (display) {
      setAttr(node, 'tabindex', '0');
      setAttr(node, 'role', 'group');
      setAttr(node, 'aria-label', 'Equation');
    }
    return node;
  }
  if (node.tag === 'code') {
    const language = classes.find(c => c.startsWith('language-'))?.slice(9);
    if (language && language !== 'text' && language !== 'plaintext') {
      if (hljs.getLanguage(language)) {
        node.content = { raw: hljs.highlight(text(node.content), { language, ignoreIllegals: false }).value };
        setAttr(node, 'class', [...classes, 'hljs'].join(' '));
        return node;
      }
    }
  }
  node.content = render(node.content);
  return node;
}

try {
  if (process.argv[2] === '--assets') {
    const destination = path.join(process.argv[3], 'static', 'katex');
    fs.mkdirSync(destination, { recursive: true });
    fs.copyFileSync(path.join(katexDir, 'katex.min.css'), path.join(destination, 'katex.min.css'));
    fs.cpSync(path.join(katexDir, 'fonts'), path.join(destination, 'fonts'), { recursive: true });
    const leanData = path.join(process.argv[3], '-verso-data');
    if (fs.existsSync(path.join(leanData, 'tippy.js'))) {
      fs.copyFileSync(path.resolve('.lake/packages/verso/vendored-js/marked/marked.umd.min.js'), path.join(leanData, 'marked.js'));
    }
  } else {
    process.stdout.write(JSON.stringify(render(JSON.parse(fs.readFileSync(0, 'utf8')))));
  }
} catch (error) {
  console.error(error.stack);
  process.exitCode = 1;
}
