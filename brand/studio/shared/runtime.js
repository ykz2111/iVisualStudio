/* Local-only helpers shared by the playgrounds. No external requests. */
(function () {
  'use strict';
  const MAX_PIXELS = 16000000;
  const MAX_SIDE = 8192;
  const MAX_PROJECT = 8 * 1024 * 1024;
  const XML_NS = 'http://www.w3.org/2000/svg';
  const tags = new Set(('svg g defs title desc metadata path rect circle ellipse line polyline polygon text tspan textPath use symbol clipPath mask pattern linearGradient radialGradient stop filter feBlend feColorMatrix feComponentTransfer feComposite feConvolveMatrix feDiffuseLighting feDisplacementMap feDistantLight feDropShadow feFlood feFuncA feFuncB feFuncG feFuncR feGaussianBlur feImage feMerge feMergeNode feMorphology feOffset fePointLight feSpecularLighting feSpotLight feTile feTurbulence image').split(' '));
  const attrs = new Set(('id xmlns xmlns:xlink version width height viewBox preserveAspectRatio x y x1 y1 x2 y2 cx cy r rx ry d points transform fill fill-rule fill-opacity stroke stroke-width stroke-linecap stroke-linejoin stroke-miterlimit stroke-opacity stroke-dasharray stroke-dashoffset opacity clip-path clip-rule mask filter color font-family font-size font-weight font-style text-anchor dominant-baseline alignment-baseline letter-spacing word-spacing textLength lengthAdjust dx dy rotate startOffset href xlink:href gradientUnits gradientTransform spreadMethod offset stop-color stop-opacity patternUnits patternContentUnits patternTransform clipPathUnits maskUnits maskContentUnits filterUnits primitiveUnits in in2 result mode type values operator k1 k2 k3 k4 stdDeviation flood-color flood-opacity color-interpolation-filters scale xChannelSelector yChannelSelector baseFrequency numOctaves seed stitchTiles radius edgeMode kernelMatrix kernelUnitLength order divisor bias targetX targetY preserveAlpha intercept slope amplitude exponent tableValues lighting-color surfaceScale diffuseConstant specularConstant specularExponent limitingConeAngle azimuth elevation z pointsAtX pointsAtY pointsAtZ role aria-label aria-labelledby aria-describedby focusable xml:space').split(' '));
  const esc = (s) => String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&apos;' }[c]));
  const clone = (value) => JSON.parse(JSON.stringify(value));

  function svgInfo(source, custom = false) {
    if (typeof source !== 'string' || source.length > (custom ? 1000000 : 8000000)) throw new Error('SVG exceeds the supported size.');
    if (/<!DOCTYPE|<!ENTITY|<\?(?!xml\s)/i.test(source)) throw new Error('SVG document types and processing instructions are not supported.');
    const doc = new DOMParser().parseFromString(source, 'image/svg+xml');
    const root = doc.documentElement;
    if (doc.querySelector('parsererror') || root.localName !== 'svg' || root.namespaceURI !== XML_NS) throw new Error('The SVG is not valid XML.');
    const nodes = [root, ...root.querySelectorAll('*')];
    if (nodes.length > 20000) throw new Error('SVG has too many elements.');
    for (const node of nodes) {
      if (node.namespaceURI !== XML_NS || !tags.has(node.localName)) throw new Error('Unsupported SVG element: ' + node.localName);
      for (const attr of node.attributes) {
        const name = attr.name, value = attr.value.trim();
        if (name === 'style') {
          const safe = value.split(';').filter((s) => s.trim()).every((part) => /^\s*(?:mix-blend-mode|isolation|opacity|fill|stroke|font-family|font-size|font-weight|text-anchor|dominant-baseline)\s*:[^{}<>]*$/i.test(part));
          if (!safe || /url\s*\(|@|expression|javascript:/i.test(value)) throw new Error('Unsafe SVG style.');
          continue;
        }
        if (!attrs.has(name) || /^on/i.test(name)) throw new Error('Unsupported SVG attribute: ' + name);
        if (name === 'href' || name === 'xlink:href') {
          const raster = node.localName === 'image' && /^data:image\/(png|jpeg|webp|gif);base64,[A-Za-z0-9+/=\s]+$/.test(value);
          if (!/^#[A-Za-z_][\w:.-]*$/.test(value) && !raster) throw new Error('Only local SVG references and embedded raster images are allowed.');
        }
        if (/url\s*\(/i.test(value) && !/^url\(\s*#[A-Za-z_][\w:.-]*\s*\)$/.test(value)) throw new Error('External SVG resources are not allowed.');
        if (/javascript:|vbscript:|@import|expression\s*\(/i.test(value)) throw new Error('Executable content is not allowed in SVG.');
      }
    }
    const box = (root.getAttribute('viewBox') || '').trim().split(/[\s,]+/).map(Number);
    function dimension(name, fallback) {
      const raw = root.getAttribute(name);
      const value = raw && /^\d+(?:\.\d+)?(?:px)?$/.test(raw) ? parseFloat(raw) : fallback;
      if (!Number.isFinite(value) || value <= 0 || value > 32768) throw new Error('SVG needs finite pixel dimensions or a valid viewBox.');
      return value;
    }
    if (box.length === 4 && (!box.every(Number.isFinite) || box[2] <= 0 || box[3] <= 0)) throw new Error('Invalid SVG viewBox.');
    return { svg: new XMLSerializer().serializeToString(root), width: dimension('width', box.length === 4 ? box[2] : NaN), height: dimension('height', box.length === 4 ? box[3] : NaN) };
  }

  function checkSize(width, height) {
    if (![width, height].every(Number.isFinite) || width < 1 || height < 1 || width > MAX_SIDE || height > MAX_SIDE || width * height > MAX_PIXELS) throw new Error('PNG limit: 16 million pixels and 8192 px per side. Lower the scale or use SVG.');
  }
  function rasterise(source, width, height, signal) {
    return new Promise((resolve, reject) => {
      try { checkSize(width, height); svgInfo(source); } catch (error) { reject(error); return; }
      if (signal && signal.aborted) { reject(new Error('Export cancelled.')); return; }
      const image = new Image(), canvas = document.createElement('canvas');
      const url = URL.createObjectURL(new Blob([source], { type: 'image/svg+xml;charset=utf-8' }));
      let settled = false;
      const finish = (error, blob) => {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        if (signal) signal.removeEventListener('abort', abort);
        image.onload = image.onerror = null;
        URL.revokeObjectURL(url);
        canvas.width = canvas.height = 0;
        error ? reject(error) : resolve(blob);
      };
      const abort = () => finish(new Error('Export cancelled.'));
      const timer = setTimeout(() => finish(new Error('PNG rendering timed out. Use a smaller scale or SVG.')), 15000);
      if (signal) signal.addEventListener('abort', abort, { once: true });
      image.onerror = () => finish(new Error('The artwork could not be decoded. Use SVG instead.'));
      image.onload = () => {
        if (settled) return;
        try {
          canvas.width = Math.round(width); canvas.height = Math.round(height);
          const ctx = canvas.getContext('2d');
          if (!ctx) throw new Error('Not enough memory to create this PNG.');
          ctx.drawImage(image, 0, 0, canvas.width, canvas.height);
          canvas.toBlob((blob) => finish(blob ? null : new Error('PNG encoding failed.'), blob), 'image/png');
        } catch (error) { finish(error); }
      };
      image.src = url;
    });
  }
  function download(blob, filename) {
    const url = URL.createObjectURL(blob), a = document.createElement('a');
    a.href = url; a.download = String(filename).replace(/[\\/\x00-\x1f]/g, '-');
    document.body.append(a); a.click(); a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 30000);
  }
  async function copy(text) {
    try { await navigator.clipboard.writeText(text); return true; } catch (_) {
      let field = document.getElementById('suite-copy-fallback');
      if (!field) {
        field = document.createElement('textarea'); field.id = 'suite-copy-fallback';
        field.className = 'suite-copy-fallback'; field.setAttribute('aria-label', 'Copy this text manually');
        document.body.append(field);
      }
      field.value = text; field.readOnly = true; field.hidden = false; field.focus(); field.select();
      return false;
    }
  }
  function warning(message) {
    let el = document.getElementById('suite-warning');
    if (!el) { el = document.createElement('p'); el.id = 'suite-warning'; el.className = 'suite-warning'; el.setAttribute('role', 'status'); document.body.prepend(el); }
    el.textContent = message;
  }
  function load(key, validate, fallback) {
    let value = null;
    try {
      value = localStorage.getItem(key);
      return value === null ? clone(fallback) : validate(JSON.parse(value));
    } catch (_) {
      if (value !== null) { try { localStorage.setItem(key + '.recovery', value); } catch (_) { /* storage may be full */ } }
      warning('Saved data could not be restored. Use a project backup; a recovery copy is kept when storage allows.');
      return clone(fallback);
    }
  }
  function save(key, value) {
    try { localStorage.setItem(key, JSON.stringify(value)); return true; }
    catch (_) { warning('Browser storage is unavailable or full. Download your project to keep your work.'); return false; }
  }
  async function readProject(file, max = MAX_PROJECT) {
    if (!file || file.size > max) throw new Error('Choose a project JSON smaller than ' + Math.round(max / 1048576) + ' MB.');
    const value = JSON.parse(await file.text());
    if (!value || typeof value !== 'object' || Array.isArray(value)) throw new Error('This is not a project object.');
    return value;
  }
  function project(options) {
    const { id, snapshot, validate, restore } = options;
    const host = document.createElement('section'); host.className = 'suite-project'; host.setAttribute('aria-label', 'Project backup');
    const saveButton = document.createElement('button'), openButton = document.createElement('button'), file = document.createElement('input'), status = document.createElement('p');
    saveButton.type = openButton.type = 'button'; saveButton.textContent = 'Save project'; openButton.textContent = 'Open project';
    file.type = 'file'; file.accept = '.json,application/json'; file.hidden = true;
    status.setAttribute('role', 'status'); status.textContent = 'Stored only in this browser. Download a project backup to transfer it.';
    saveButton.onclick = () => { download(new Blob([JSON.stringify({ app: id, version: 1, data: snapshot() }, null, 2)], { type: 'application/json' }), id + '-project.json'); status.textContent = 'Project download prepared.'; };
    openButton.onclick = () => file.click();
    file.onchange = async () => {
      const chosen = file.files[0]; file.value = ''; if (!chosen) return;
      try {
        const envelope = await readProject(chosen);
        if (envelope.app !== id || envelope.version !== 1) throw new Error('Choose a version 1 project from this tool.');
        const next = validate(envelope.data);
        restore(next);
        status.textContent = 'Project restored.';
      } catch (error) { status.textContent = error.message + ' Your current design was kept.'; }
    };
    host.append(saveButton, openButton, file, status);
    (options.container || document.querySelector('main') || document.body).append(host);
  }
  function formProject({ id, fields, selected, select, choices }) {
    const inputs = fields.map((key) => document.getElementById(key)).filter(Boolean);
    const snapshot = () => ({ selected: selected(), fields: Object.fromEntries(inputs.map((el) => [el.id, el.type === 'checkbox' ? el.checked : el.value])) });
    const validate = (raw) => {
      if (!raw || !choices.includes(raw.selected) || !raw.fields || typeof raw.fields !== 'object') throw new Error('Invalid editor project.');
      const out = { selected: raw.selected, fields: {} };
      for (const el of inputs) {
        const value = raw.fields[el.id];
        if (el.type === 'checkbox') { if (typeof value !== 'boolean') throw new Error('Invalid checkbox value.'); }
        else {
          if (typeof value !== 'string' || value.length > (el.maxLength > 0 ? el.maxLength : 300)) throw new Error('Invalid ' + el.id + '.');
          if (el.tagName === 'SELECT' && ![...el.options].some((option) => option.value === value)) throw new Error('Unsupported ' + el.id + '.');
          if (['number', 'range'].includes(el.type) && (!Number.isFinite(Number(value)) || (el.min && Number(value) < Number(el.min)) || (el.max && Number(value) > Number(el.max)))) throw new Error('Out-of-range ' + el.id + '.');
        }
        out.fields[el.id] = value;
      }
      return out;
    };
    const apply = (next) => {
      select(next.selected);
      for (const el of inputs) { if (el.type === 'checkbox') el.checked = next.fields[el.id]; else el.value = next.fields[el.id]; }
      for (const el of inputs) el.dispatchEvent(new Event('input', { bubbles: true }));
    };
    const key = 'ivs.project.' + id;
    const restored = load(key, validate, null);
    if (restored) apply(restored);
    const persist = () => save(key, snapshot());
    document.addEventListener('input', persist);
    document.addEventListener('click', () => setTimeout(persist, 0));
    window.addEventListener('pagehide', persist);
    project({ id, snapshot, validate, restore(next) { apply(next); persist(); } });
  }
  function zip(entries) {
    if (entries.length > 1000) throw new Error('Too many files in the kit.');
    const encoder = new TextEncoder(), chunks = [], central = [];
    const table = Uint32Array.from({ length: 256 }, (_, n) => {
      let c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1; return c >>> 0;
    });
    let offset = 0;
    for (const entry of entries) {
      if (/^(?:\/|\.)|\\|(?:^|\/)\.\.(?:\/|$)/.test(entry.name)) throw new Error('Invalid kit path.');
      const name = encoder.encode(entry.name), data = typeof entry.data === 'string' ? encoder.encode(entry.data) : entry.data;
      let crc = 0xFFFFFFFF; for (const byte of data) crc = table[(crc ^ byte) & 255] ^ (crc >>> 8); crc = (crc ^ 0xFFFFFFFF) >>> 0;
      const header = new DataView(new ArrayBuffer(30));
      header.setUint32(0, 0x04034b50, true); header.setUint16(4, 20, true); header.setUint16(6, 0x0800, true); header.setUint16(12, 33, true);
      header.setUint32(14, crc, true); header.setUint32(18, data.byteLength, true); header.setUint32(22, data.byteLength, true); header.setUint16(26, name.byteLength, true);
      chunks.push(header, name, data);
      const dir = new DataView(new ArrayBuffer(46));
      dir.setUint32(0, 0x02014b50, true); dir.setUint16(4, 20, true); dir.setUint16(6, 20, true); dir.setUint16(8, 0x0800, true); dir.setUint16(14, 33, true);
      dir.setUint32(16, crc, true); dir.setUint32(20, data.byteLength, true); dir.setUint32(24, data.byteLength, true); dir.setUint16(28, name.byteLength, true); dir.setUint32(42, offset, true);
      central.push(dir, name); offset += 30 + name.byteLength + data.byteLength;
      if (offset > 64 * 1024 * 1024) throw new Error('Kit exceeds 64 MB. Export fewer assets.');
    }
    const end = new DataView(new ArrayBuffer(22));
    end.setUint32(0, 0x06054b50, true); end.setUint16(8, entries.length, true); end.setUint16(10, entries.length, true);
    end.setUint32(12, central.reduce((sum, part) => sum + part.byteLength, 0), true); end.setUint32(16, offset, true);
    return new Blob([...chunks, ...central, end], { type: 'application/zip' });
  }
  const api = { MAX_PIXELS, MAX_SIDE, esc, clone, svgInfo, checkSize, rasterise, download, copy, warning, load, save, readProject, project, formProject, zip };
  window.PlaygroundSuite = Object.freeze(api);
})();
