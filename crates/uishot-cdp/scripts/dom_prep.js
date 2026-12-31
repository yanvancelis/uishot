// Script canônico de preparação DOM do uishot.
// Substitui a duplicação entre lib/capture.ts e electron/capture-gpu.cjs,
// e salva/restaura estilos inline para não degradar o preview ao vivo.
(() => {
  if (window.__uishot && window.__uishot.__version === 1) return true;

  const HIDE_NEXT_DEV_CSS = `
    nextjs-portal,
    nextjs-portal *,
    [data-next-badge-root],
    [data-nextjs-toast],
    [data-nextjs-dialog-overlay],
    [data-nextjs-dev-overlay],
    [data-nextjs-errors],
    #__next-build-watcher,
    button[aria-label="Open Next.js Dev Tools"],
    button[aria-label="Open issues overlay"],
    button[aria-label="Collapse issues badge"],
    button[aria-label*="Next.js"] {
      display: none !important;
      visibility: hidden !important;
      opacity: 0 !important;
      pointer-events: none !important;
    }
  `;

  const savedStyles = new Map();
  const pinnedNodes = new Set();
  let savedScroll = null;

  function saveStyle(el) {
    if (!el || !(el instanceof HTMLElement)) return;
    if (!savedStyles.has(el)) {
      savedStyles.set(el, el.getAttribute('style'));
    }
  }

  function restoreDom() {
    for (const [el, prevStyle] of savedStyles.entries()) {
      try {
        if (prevStyle === null || prevStyle === undefined) {
          el.removeAttribute('style');
        } else {
          el.setAttribute('style', prevStyle);
        }
      } catch {}
    }
    savedStyles.clear();

    for (const el of pinnedNodes) {
      try {
        delete el.dataset.printPinned;
      } catch {}
    }
    pinnedNodes.clear();

    if (savedScroll) {
      try {
        window.scrollTo(savedScroll.x, savedScroll.y);
      } catch {}
      savedScroll = null;
    }
    return true;
  }

  function preparePage(theme, storageKey) {
    try {
      if (storageKey) localStorage.setItem(storageKey, theme);
    } catch {}
    const root = document.documentElement;
    if (root) {
      root.classList.remove('light', 'dark');
      root.classList.add(theme);
      root.setAttribute('data-theme', theme);
      root.style.colorScheme = theme;

      let style = document.getElementById('dev-prints-hide-next');
      if (!style) {
        style = document.createElement('style');
        style.id = 'dev-prints-hide-next';
        style.textContent = HIDE_NEXT_DEV_CSS;
        root.appendChild(style);
      }
    }
    document
      .querySelectorAll(
        'nextjs-portal,[data-next-badge-root],[data-nextjs-toast],button[aria-label*="Next"],button[aria-label*="issues"]'
      )
      .forEach((el) => {
        try {
          el.remove();
        } catch {}
      });
    return true;
  }

  async function waitFonts(timeoutMs = 5000) {
    if (!document.fonts || !document.fonts.ready) return true;
    await Promise.race([
      document.fonts.ready.catch(() => {}),
      new Promise((resolve) => setTimeout(resolve, timeoutMs)),
    ]);
    return true;
  }

  async function waitImages(timeoutMs = 12000) {
    const started = Date.now();
    while (true) {
      const imgs = [...document.querySelectorAll('img')].filter((img) => {
        const src = img.currentSrc || img.src || '';
        return src.length > 0 && !src.startsWith('data:');
      });
      if (imgs.length === 0) return true;
      const ready = imgs.filter((img) => img.complete && img.naturalWidth >= 8);
      if (ready.length >= Math.min(imgs.length, Math.max(1, Math.ceil(imgs.length * 0.6)))) {
        return true;
      }
      if (Date.now() - started > timeoutMs) return false;
      await new Promise((r) => setTimeout(r, 120));
    }
  }

  async function waitTheme(expected, timeoutMs = 8000) {
    const started = Date.now();
    while (true) {
      const root = document.documentElement;
      const okClass =
        root &&
        (root.classList.contains(expected) || root.getAttribute('data-theme') === expected);
      let lumOk = true;
      if (document.body) {
        const bg = getComputedStyle(document.body).backgroundColor;
        const parts = bg.match(/\d+/g);
        if (parts && parts.length >= 3) {
          const [r, g, b] = parts.map(Number);
          const lum = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255;
          lumOk = expected === 'dark' ? lum < 0.45 : lum > 0.55;
        }
      }
      if (okClass && lumOk) return true;
      if (Date.now() - started > timeoutMs) return false;
      await new Promise((r) => setTimeout(r, 100));
    }
  }

  async function clickOpenSelector(selector, overlaySelector, timeoutMs = 8000) {
    const sel = String(selector || '').trim();
    if (!sel) return false;
    if (document.querySelector(overlaySelector)) return true;

    const el = document.querySelector(sel);
    if (!el) return false;
    if (typeof el.click === 'function') el.click();

    const started = Date.now();
    while (Date.now() - started < timeoutMs) {
      if (document.querySelector(overlaySelector)) return true;
      await new Promise((r) => setTimeout(r, 80));
    }
    return false;
  }

  async function prepareFullPageScroll(overlaySelector) {
    if (!savedScroll) {
      savedScroll = { x: window.scrollX || 0, y: window.scrollY || 0 };
    }
    const pause = (ms) => new Promise((r) => setTimeout(r, ms));
    const inOverlayTree = (el) =>
      Boolean(el.closest(overlaySelector)) ||
      (el.matches && el.matches(overlaySelector)) ||
      Boolean(el.querySelector && el.querySelector(overlaySelector));

    const hasOverlay = Boolean(document.querySelector(overlaySelector));
    const root = document.scrollingElement || document.documentElement;

    if (!hasOverlay && root) {
      const step = Math.max(Math.floor(window.innerHeight * 0.75), 320);
      let y = 0;
      const limit = Math.max(root.scrollHeight, document.body?.scrollHeight || 0, step);
      while (y < limit) {
        window.scrollTo(0, y);
        y += step;
        await pause(45);
      }
      window.scrollTo(0, Math.max(root.scrollHeight, document.body?.scrollHeight || 0));
      await pause(80);
      window.scrollTo(0, 0);
      await pause(50);
    }

    const scrollers = [];
    for (const node of document.querySelectorAll('body *')) {
      if (!(node instanceof HTMLElement)) continue;
      if (inOverlayTree(node)) continue;
      const style = getComputedStyle(node);
      if (!['auto', 'scroll', 'overlay'].includes(style.overflowY)) continue;
      if (node.scrollHeight <= node.clientHeight + 8) continue;
      scrollers.push(node);
    }
    scrollers.sort((a, b) => b.scrollHeight - a.scrollHeight);

    const expand = (el) => {
      saveStyle(el);
      el.style.setProperty('overflow', 'visible', 'important');
      el.style.setProperty('overflow-y', 'visible', 'important');
      el.style.setProperty('overflow-x', 'visible', 'important');
      el.style.setProperty('height', 'auto', 'important');
      el.style.setProperty('max-height', 'none', 'important');
    };

    expand(document.documentElement);
    if (document.body) expand(document.body);
    for (const el of scrollers.slice(0, 12)) expand(el);
    return true;
  }

  function pinOpenOverlays(overlaySelector) {
    const roots = new Set();
    for (const node of document.querySelectorAll(overlaySelector)) {
      if (!(node instanceof HTMLElement)) continue;
      roots.add(node);
      let portal = node;
      while (portal && portal !== document.body) {
        const style = getComputedStyle(portal);
        if (style.position === 'fixed' || style.position === 'sticky') roots.add(portal);
        if (
          portal.hasAttribute('data-slot') &&
          String(portal.getAttribute('data-slot')).includes('portal')
        ) {
          roots.add(portal);
          break;
        }
        portal = portal.parentElement;
      }
      const parent = node.parentElement;
      if (parent instanceof HTMLElement && parent !== document.body) {
        for (const child of parent.children) {
          if (child instanceof HTMLElement) roots.add(child);
        }
      }
    }

    for (const child of document.body?.children || []) {
      if (!(child instanceof HTMLElement)) continue;
      if (getComputedStyle(child).position !== 'fixed') continue;
      if (
        child.matches(overlaySelector) ||
        child.querySelector(overlaySelector) ||
        child.querySelector(
          '[data-slot="sheet-content"], [data-slot="drawer-popup"], [data-slot="dialog-popup"]'
        )
      ) {
        roots.add(child);
      }
    }

    if (roots.size === 0) return 0;

    if (document.body) {
      saveStyle(document.body);
      document.body.style.setProperty('position', 'relative', 'important');
    }
    saveStyle(document.documentElement);

    let bottom = Math.max(
      document.documentElement.scrollHeight,
      document.body?.scrollHeight || 0
    );

    for (const el of roots) {
      const style = getComputedStyle(el);
      if (style.position !== 'fixed' && style.position !== 'sticky') {
        const rect = el.getBoundingClientRect();
        bottom = Math.max(bottom, rect.bottom + window.scrollY);
        continue;
      }
      saveStyle(el);
      pinnedNodes.add(el);
      const rect = el.getBoundingClientRect();
      const top = rect.top + window.scrollY;
      const left = rect.left + window.scrollX;
      el.dataset.printPinned = '1';
      el.style.setProperty('position', 'absolute', 'important');
      el.style.setProperty('top', `${top}px`, 'important');
      el.style.setProperty('left', `${left}px`, 'important');
      el.style.setProperty('width', `${Math.max(rect.width, 1)}px`, 'important');
      el.style.setProperty('height', `${Math.max(rect.height, 1)}px`, 'important');
      el.style.setProperty('right', 'auto', 'important');
      el.style.setProperty('bottom', 'auto', 'important');
      el.style.setProperty('inset', 'auto', 'important');
      el.style.setProperty('transform', 'none', 'important');
      el.style.setProperty('margin', '0', 'important');
      el.style.setProperty('z-index', '2147483646', 'important');
      bottom = Math.max(bottom, top + Math.max(rect.height, 1));
    }

    if (document.body) {
      document.body.style.setProperty('min-height', `${Math.ceil(bottom)}px`, 'important');
    }
    document.documentElement.style.setProperty(
      'min-height',
      `${Math.ceil(bottom)}px`,
      'important'
    );
    return roots.size;
  }

  function pageMetrics() {
    const doc = document.documentElement;
    const body = document.body;
    const width = Math.max(doc?.scrollWidth || 0, body?.scrollWidth || 0, window.innerWidth || 0);
    const height = Math.max(doc?.scrollHeight || 0, body?.scrollHeight || 0, window.innerHeight || 0);
    return { width, height };
  }

  window.__uishot = {
    __version: 1,
    preparePage,
    waitFonts,
    waitImages,
    waitTheme,
    clickOpenSelector,
    prepareFullPageScroll,
    pinOpenOverlays,
    pageMetrics,
    restoreDom,
  };
  return true;
})();
