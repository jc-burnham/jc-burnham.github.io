(() => {
  const d = document, r = d.documentElement.dataset, m = matchMedia;
  const on = (t, e, f) => t.addEventListener(e, f);
  const b = d.querySelector('#theme-toggle');
  if (b) {
    const states = ['auto', 'light', 'dark'];
    const current = () => {
      try {
        const v = localStorage.getItem('theme');
        return v === 'light' || v === 'dark' ? v : 'auto';
      } catch {
        return r.theme === 'light' || r.theme === 'dark' ? r.theme : 'auto';
      }
    };
    const apply = (mode, persist) => {
      if (mode === 'light' || mode === 'dark') {
        r.theme = mode;
        if (persist) { try { localStorage.setItem('theme', mode); } catch {} }
      } else {
        delete r.theme;
        if (persist) { try { localStorage.removeItem('theme'); } catch {} }
      }
      b.textContent = mode;
      b.title = `Color theme: ${mode} (click to cycle auto / light / dark)`;
      b.setAttribute('aria-label', `Color theme: ${mode}`);
    };
    b.hidden = false;
    apply(current(), false);
    on(self, 'storage', e => {
      if (e.key === 'theme') apply(current(), false);
    });
    on(b, 'click', () => {
      const next = states[(states.indexOf(current()) + 1) % states.length];
      apply(next, true);
    });
  }

  const notes = d.querySelectorAll('.has-sidenotes details.footnote');
  if (!notes.length) return;
  const wide = m('(min-width:68rem)'), red = m('(prefers-reduced-motion:reduce)');
  const show = el => {
    const c = el.getBoundingClientRect();
    if (c.top < 16 || c.bottom > innerHeight - 16)
      el.scrollIntoView({ behavior: red.matches ? 'auto' : 'smooth', block: 'nearest' });
  };
  const sync = () => { for (const n of notes) n.open = wide.matches || !!n.dataset.m; };
  on(d, 'click', e => {
    const t = e.target, n = t.closest?.('details.footnote'), w = wide.matches;
    if (!n) return;
    const [a, f] = n.children;
    if (a.contains(t)) {
      if (!w) return void (n.open ? delete n.dataset.m : n.dataset.m = 1);
      e.preventDefault(); n.open = true; show(f);
    } else if (w && t.closest('.footnote-back')) {
      show(a); a.focus({ preventScroll: true });
    }
  });
  sync(); on(wide, 'change', sync);
})();
