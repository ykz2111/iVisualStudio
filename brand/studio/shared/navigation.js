(function () {
  'use strict';
  const root = new URL('../../../', document.currentScript.src);
  const pages = [
    ['Surface kit', 'brand/studio/surface-kit.html'], ['SVG bones', 'brand/studio/svg-bones.html'],
    ['Forge 2', 'brand/studio/forge2.html'], ['Asset forge', 'brand/studio/asset-forge.html'],
    ['Bench v5', 'brand/studio/playground-v5.html'], ['Bench v4 · photos', 'brand/studio/playground-v4.html'],
    ['Bench v2', 'brand/studio/playground-v2.html'], ['Visual asset studio', 'brand/studio/playground.html'],
    ['Connections', 'brand/buttons/playground.html'], ['Extended connections', 'brand/buttons/playground-claude.html'],
    ['Groove Labs', 'groove-labs-brand-studio.html'], ['Mobile studio + Workbench', 'ide-mobile-studio.html'],
    ['Design references', 'brand/design-system-samples.html']
  ];
  document.addEventListener('DOMContentLoaded', () => {
    const details = document.createElement('details'); details.className = 'suite-nav';
    const summary = document.createElement('summary');
    summary.innerHTML = '<svg viewBox="0 0 1024 1024" aria-hidden="true"><rect width="1024" height="1024" rx="192" fill="#0A0F18"/><path fill="#F4F9FD" fill-rule="evenodd" d="M256 128H768V896H256Z M320 192V832H704V192Z"/><rect x="128" y="384" width="128" height="320" fill="#14F1D9"/><rect x="128" y="192" width="128" height="128" fill="#34D399"/><path d="M384 384L768 640V320H832V704L384 448Z" fill="#38BDF8"/><path d="M384 640L768 320H832L448 704Z" fill="#14F1D9"/></svg><span>iVisualStudio · All playgrounds</span>';
    const nav = document.createElement('nav'); nav.setAttribute('aria-label', 'Playground suite');
    for (const [label, path] of pages) {
      const a = document.createElement('a'); a.textContent = label; a.href = new URL(path, root).href;
      if (new URL(a.href).pathname === location.pathname) a.setAttribute('aria-current', 'page');
      nav.append(a);
    }
    const note = document.createElement('p'); note.textContent = 'Local-only. No uploads, accounts or AI service. Save projects before clearing browser data.';
    details.append(summary, nav, note);
    const skip = document.querySelector('body > a.skip');
    if (skip) skip.after(details); else document.body.prepend(details);
    document.addEventListener('click', (event) => {
      const button = event.target.closest('button[id*="reset"], button#reset');
      if (button && !window.confirm('Reset this design? Save a project backup first if you want to keep it.')) { event.preventDefault(); event.stopImmediatePropagation(); }
    }, true);
    // Keep global chrome from covering focused fields above fixed export bars.
    document.addEventListener('focusin', (event) => {
      const rect = event.target.getBoundingClientRect && event.target.getBoundingClientRect();
      const dock = document.querySelector('.dock');
      if (rect && dock && rect.bottom > dock.getBoundingClientRect().top) event.target.scrollIntoView({ block: 'center' });
    });
  });
})();
