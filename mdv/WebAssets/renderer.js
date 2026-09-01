(() => {
  const article = document.getElementById('article');
  // The bundled Highlight.js build is an ES-module-style wrapper whose
  // browser global exposes the actual API as `hljs.default`. Keep compatibility
  // with conventional builds that expose the API directly, but resolve it once
  // here so a fenced block can never abort the later MathJax pass merely
  // because the bundle shape changed.
  const highlightJS = [
    window.hljs?.default,
    window.hljs?.HighlightJS,
    window.hljs
  ].find((candidate) => (
    typeof candidate?.highlight === 'function'
    && typeof candidate?.highlightAuto === 'function'
    && typeof candidate?.getLanguage === 'function'
  )) || null;
  const md = window.markdownit({
    html: true,
    linkify: true,
    typographer: false,
    breaks: false,
    highlight(code, lang) {
      if (!highlightJS) return escapeHTML(code);
      const language = (lang || '').trim().split(/\s+/)[0].toLowerCase();
      try {
        if (language && highlightJS.getLanguage(language)) {
          return highlightJS.highlight(code, {language}).value;
        }
        return highlightJS.highlightAuto(code).value;
      } catch {
        return escapeHTML(code);
      }
    }
  });

  let currentPayload = null;
  let currentMatches = [];
  let currentQuery = '';
  let currentMatchIndex = 0;
  let observer = null;
  let lastTopBlock = -1;
  let renderGeneration = 0;
  let mathTypesetQueue = Promise.resolve();
  let renderInProgress = false;
  let mermaidRenderPromise = Promise.resolve();
  let pendingFindScroll = false;
  let lastRenderFindScrollNonce = null;
  let nextFencedBlockID = 0;
  const fencedBlockContents = new Map();
  const copyResetTimers = new WeakMap();

  md.renderer.rules.fence = (tokens, idx) => {
    const token = tokens[idx];
    const info = (token.info || '').trim().split(/\s+/)[0].toLowerCase();
    let rendered;
    if (info === 'math' || info === 'tex' || info === 'latex') {
      rendered = mathHTML(token.content, true);
    } else if (info === 'mermaid') {
      rendered = `<pre class="mermaid">${escapeHTML(token.content)}</pre>`;
    } else {
      const langClass = info ? ` class="language-${escapeAttribute(info)}"` : '';
      const highlighted = md.options.highlight(token.content, info);
      rendered = `<pre><code${langClass}>${highlighted}</code></pre>`;
    }
    return fencedBlockHTML(rendered, token.content);
  };

  md.renderer.rules.image = (tokens, idx, options, env, self) => {
    const token = tokens[idx];
    const srcIndex = token.attrIndex('src');
    const rawSrc = srcIndex >= 0 ? token.attrs[srcIndex][1] : '';
    const alt = token.content || '';
    const titleIndex = token.attrIndex('title');
    const title = titleIndex >= 0 ? token.attrs[titleIndex][1] : '';
    const resolved = resolveImageSource(rawSrc);
    if (resolved.blocked) {
      return `<span class="mdv-remote-blocked" data-src="${escapeAttribute(rawSrc)}">Remote image blocked</span>`;
    }
    if (!resolved.src) {
      return `<span class="mdv-missing-image">Image unavailable</span>`;
    }
    const titleAttr = title ? ` title="${escapeAttribute(title)}"` : '';
    return `<img src="${escapeAttribute(resolved.src)}" alt="${escapeAttribute(alt)}"${titleAttr} decoding="async">`;
  };

  function render(payload) {
    const generation = ++renderGeneration;
    finishPDFExport();
    renderInProgress = true;
    currentPayload = payload;
    const renderFindQuery = typeof payload.findQuery === 'string' ? payload.findQuery : currentQuery;
    const renderFindIndex = Number.isFinite(Number(payload.currentMatchIndex))
      ? Number(payload.currentMatchIndex)
      : currentMatchIndex;
    const renderFindNonce = Number.isFinite(Number(payload.findScrollNonce))
      ? Number(payload.findScrollNonce)
      : null;
    applyTheme(payload.theme || {});
    article.classList.toggle('align-left', !payload.theme?.articleMaxWidth);
    clearMathState();
    fencedBlockContents.clear();
    nextFencedBlockID = 0;
    lastTopBlock = -1;
    article.innerHTML = renderBlocks(payload.blocks || splitBlocks(payload.markdown || ''));

    article.querySelectorAll('h1,h2,h3,h4,h5,h6').forEach((heading) => {
      if (!heading.id) heading.id = githubSlug(heading.textContent || '');
    });

    article.querySelectorAll('a[href]').forEach((link) => {
      link.addEventListener('click', (event) => {
        event.preventDefault();
        post('link', {href: link.getAttribute('href') || ''});
      });
    });

    article.querySelectorAll('img').forEach((image) => {
      image.addEventListener('click', () => {
        post('image', {
          src: image.getAttribute('src') || '',
          alt: image.getAttribute('alt') || ''
        });
      });
    });

    attachFencedBlockCopyButtons();
    const currentMermaidRender = renderMermaid();
    mermaidRenderPromise = currentMermaidRender;
    typesetMath(generation).then(async (completed) => {
      await currentMermaidRender;
      if (generation !== renderGeneration) return;
      if (!completed) {
        renderInProgress = false;
        return;
      }
      observeBlocks();
      const deferredFindScroll = pendingFindScroll;
      const finalFindQuery = deferredFindScroll && currentQuery ? currentQuery : renderFindQuery;
      const finalFindIndex = deferredFindScroll && currentQuery ? currentMatchIndex : renderFindIndex;
      const shouldScrollFind = deferredFindScroll
        || Boolean(finalFindQuery && renderFindNonce !== lastRenderFindScrollNonce);
      pendingFindScroll = false;
      renderInProgress = false;
      lastRenderFindScrollNonce = renderFindNonce;
      applyFind(finalFindQuery || '', finalFindIndex, shouldScrollFind);
      post('ready', {});
    });
  }

  function renderBlocks(blocks) {
    return blocks.map((block, index) => {
      const protectedBlock = protectMath(block);
      let html = md.render(protectedBlock.text);
      html = DOMPurify.sanitize(html, {
        ADD_TAGS: ['mjx-container', 'svg', 'path', 'g', 'defs', 'use', 'rect', 'line', 'polyline', 'polygon', 'circle', 'ellipse'],
        ADD_ATTR: ['target', 'viewBox', 'preserveAspectRatio', 'd', 'x', 'y', 'x1', 'x2', 'y1', 'y2', 'cx', 'cy', 'r', 'rx', 'ry', 'fill', 'stroke', 'stroke-width', 'transform', 'href', 'xmlns', 'decoding'],
        ALLOWED_URI_REGEXP: /^(?:(?:https?|mailto|tel|data|mdv-file):|[^a-z]|[a-z+.\-]+(?:[^a-z+.\-:]|$))/i
      });
      html = restoreMath(html, protectedBlock.math);
      return `<section class="mdv-block" id="block-${index}" data-block-index="${index}">${html}</section>`;
    }).join('\n');
  }

  function fencedBlockHTML(rendered, content) {
    const copyID = String(nextFencedBlockID++);
    fencedBlockContents.set(copyID, content);
    return `
      <div class="mdv-fenced-block">
        <button
          type="button"
          class="mdv-copy-button"
          data-mdv-copy-id="${copyID}"
          aria-label="Copy fenced block"
          title="Copy"
        >
          <svg class="mdv-copy-icon" viewBox="0 0 16 16" aria-hidden="true">
            <rect x="5.25" y="1.75" width="8.5" height="8.5" rx="1.5"></rect>
            <path d="M10.75 10.25v2A1.75 1.75 0 0 1 9 14H3.75A1.75 1.75 0 0 1 2 12.25V7a1.75 1.75 0 0 1 1.75-1.75h1.5"></path>
          </svg>
          <svg class="mdv-copy-check-icon" viewBox="0 0 16 16" aria-hidden="true">
            <path d="m3 8.25 3.15 3.15L13 4.6"></path>
          </svg>
        </button>
        ${rendered}
      </div>
    `;
  }

  function attachFencedBlockCopyButtons() {
    article.querySelectorAll('.mdv-copy-button').forEach((button) => {
      button.addEventListener('click', (event) => {
        event.preventDefault();
        event.stopPropagation();
        const content = fencedBlockContents.get(button.dataset.mdvCopyId);
        if (typeof content !== 'string') return;

        post('copyText', {text: content});
        const existingTimer = copyResetTimers.get(button);
        if (existingTimer) clearTimeout(existingTimer);
        button.classList.add('mdv-copied');
        button.setAttribute('aria-label', 'Copied');
        button.setAttribute('title', 'Copied');
        const timer = setTimeout(() => {
          button.classList.remove('mdv-copied');
          button.setAttribute('aria-label', 'Copy fenced block');
          button.setAttribute('title', 'Copy');
          copyResetTimers.delete(button);
        }, 1400);
        copyResetTimers.set(button, timer);
      });
    });
  }

  function protectMath(source) {
    // Fenced content is literal Markdown input. Math/TeX/LaTeX fences are
    // handled deliberately by the markdown-it fence renderer above; every
    // other language must preserve dollar signs and TeX-looking text exactly.
    // Running the prose tokenizer through a code fence would turn examples
    // such as `$value$` into math placeholders before markdown-it can protect
    // them as code.
    if (/^ {0,3}(?:`{3,}|~{3,})/.test(source)) {
      return {text: source, math: []};
    }

    const math = [];
    const tokenFor = (tex, display) => {
      const token = `@@MDV_MATH_${math.length}@@`;
      math.push({token, tex, display});
      return token;
    };

    let text = source;
    text = text.replace(/^\s*\$\$\s*\n([\s\S]*?)\n\s*\$\$\s*$/g, (_, tex) => tokenFor(tex.trim(), true));
    text = text.replace(/^\s*\\\[\s*\n?([\s\S]*?)\n?\s*\\\]\s*$/g, (_, tex) => tokenFor(tex.trim(), true));
    text = text.replace(/\$`([\s\S]*?)`\$/g, (_, tex) => tokenFor(tex, false));
    text = text.replace(/\\\(([\s\S]*?)\\\)/g, (_, tex) => tokenFor(tex, false));
    text = text.replace(/\$\$([^\n]+?)\$\$/g, (_, tex) => tokenFor(tex, false));
    text = replaceInlineDollarMath(text, tokenFor);
    return {text, math};
  }

  function replaceInlineDollarMath(text, tokenFor) {
    let result = '';
    for (let i = 0; i < text.length; i += 1) {
      const ch = text[i];
      if (ch !== '$' || text[i - 1] === '\\' || text[i + 1] === '$' || text[i + 1] === ' ') {
        result += ch;
        continue;
      }
      let j = i + 1;
      let found = -1;
      while (j < text.length) {
        if (text[j] === '\n') break;
        if (text[j] === '$' && text[j - 1] !== '\\' && text[j - 1] !== ' ') {
          found = j;
          break;
        }
        j += 1;
      }
      if (found > i + 1) {
        result += tokenFor(text.slice(i + 1, found), false);
        i = found;
      } else {
        result += ch;
      }
    }
    return result;
  }

  function restoreMath(html, math) {
    let out = html;
    for (const item of math) {
      out = out.split(item.token).join(mathHTML(item.tex, item.display));
    }
    return out;
  }

  function mathHTML(tex, display) {
    const escaped = escapeHTML(tex.trim());
    if (display) {
      return `<div class="math-display">\\[${escaped}\\]</div>`;
    }
    return `<span class="math-inline">\\(${escaped}\\)</span>`;
  }

  function clearMathState() {
    try {
      window.MathJax?.typesetClear?.([article]);
    } catch (error) {
      console.warn('MathJax clear failed', error);
    }
  }

  async function typesetMath(generation) {
    mathTypesetQueue = mathTypesetQueue
      .catch(() => {})
      .then(() => typesetMathNow(generation));
    return mathTypesetQueue;
  }

  async function typesetMathNow(generation) {
    try {
      const mathJax = await waitForMathJax();
      if (!mathJax) {
        post('renderError', {message: 'MathJax did not become ready before timeout'});
        return false;
      }
      if (generation !== renderGeneration) return false;
      mathJax.texReset?.();
      mathJax.typesetClear?.([article]);
      if (mathJax.typesetPromise) {
        await mathJax.typesetPromise([article]);
      } else if (mathJax.typeset) {
        mathJax.typeset([article]);
      }
      return true;
    } catch (error) {
      console.error('MathJax typeset failed', error);
      post('renderError', {
        message: error && error.message ? error.message : String(error || 'MathJax typeset failed')
      });
      return false;
    }
  }

  async function waitForMathJax() {
    for (let attempt = 0; attempt < 200; attempt += 1) {
      const mathJax = window.MathJax;
      if (mathJax?.startup?.promise) {
        await mathJax.startup.promise;
      }
      if (mathJax?.typesetPromise || mathJax?.typeset) {
        return mathJax;
      }
      await new Promise((resolve) => setTimeout(resolve, 50));
    }
    return null;
  }

  async function renderMermaid() {
    if (!window.mermaid) return;
    try {
      window.mermaid.initialize({
        startOnLoad: false,
        securityLevel: 'strict',
        theme: currentPayload?.theme?.isDark ? 'dark' : 'default'
      });
      await window.mermaid.run({querySelector: '.mermaid'});
    } catch (error) {
      console.error('Mermaid render failed', error);
    }
  }

  function applyTheme(theme) {
    const root = document.documentElement;
    const fontScale = Number(currentPayload?.fontScale || 1);
    root.style.setProperty('--mdv-bg', theme.background || '#ffffff');
    root.style.setProperty('--mdv-text', theme.text || '#111111');
    root.style.setProperty('--mdv-secondary', theme.secondaryText || '#666666');
    root.style.setProperty('--mdv-tertiary', theme.tertiaryText || '#888888');
    root.style.setProperty('--mdv-heading', theme.heading || '#000000');
    root.style.setProperty('--mdv-link', theme.link || '#1d6fe0');
    root.style.setProperty('--mdv-strong', theme.strong || theme.text || '#111111');
    root.style.setProperty('--mdv-border', theme.border || '#dddddd');
    root.style.setProperty('--mdv-divider', theme.divider || '#dddddd');
    root.style.setProperty('--mdv-blockquote-bar', theme.blockquoteBar || theme.divider || '#dddddd');
    root.style.setProperty('--mdv-code-bg', theme.secondaryBackground || '#f6f8fa');
    root.style.setProperty('--mdv-accent', theme.accent || '#1d6fe0');
    root.style.setProperty('--mdv-body-font', theme.bodyFontFamily || '-apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif');
    root.style.setProperty('--mdv-font-size', `${Math.round((theme.baseFontSize || 17) * fontScale)}px`);
    root.style.setProperty('--mdv-article-padding', `${theme.articleHorizontalPadding || 48}px`);
    root.style.setProperty('--mdv-article-max', theme.articleMaxWidth ? `${theme.articleMaxWidth}px` : '100%');
    document.body.dataset.theme = theme.isDark ? 'dark' : 'light';
    document.getElementById('hl-light').disabled = !!theme.isDark;
    document.getElementById('hl-dark').disabled = !theme.isDark;
  }

  function updateTheme(theme) {
    if (currentPayload) currentPayload.theme = theme;
    applyTheme(theme || {});
  }

  async function preparePDFExport() {
    const generation = renderGeneration;
    if (renderInProgress) {
      return {ok: false, error: 'The page is still rendering'};
    }

    try {
      await mermaidRenderPromise;
      if (document.fonts?.ready) await document.fonts.ready;
      await waitForPendingImages(10000);
      if (generation !== renderGeneration || renderInProgress) {
        return {ok: false, error: 'The active page changed during PDF preparation'};
      }

      document.body.classList.add('mdv-exporting');
      await waitForExportLayout();
      if (generation !== renderGeneration || renderInProgress) {
        finishPDFExport();
        return {ok: false, error: 'The active page changed during PDF preparation'};
      }

      const root = document.documentElement;
      const body = document.body;
      const width = Math.ceil(Math.max(
        Number(root.clientWidth) || 0,
        Number(body.clientWidth) || 0
      ));
      const height = Math.ceil(Math.max(
        Number(root.clientHeight) || 0,
        Number(root.scrollHeight) || 0,
        Number(body.clientHeight) || 0,
        Number(body.scrollHeight) || 0
      ));
      if (!Number.isFinite(width) || !Number.isFinite(height) || width <= 0 || height <= 0) {
        finishPDFExport();
        return {ok: false, error: 'The rendered page has an invalid size'};
      }
      return {ok: true, width, height};
    } catch (error) {
      finishPDFExport();
      return {
        ok: false,
        error: error && error.message ? error.message : String(error || 'PDF preparation failed')
      };
    }
  }

  function finishPDFExport() {
    document.body.classList.remove('mdv-exporting');
  }

  async function waitForPendingImages(timeoutMilliseconds) {
    const pendingImages = Array.from(article.querySelectorAll('img'))
      .filter((image) => !image.complete);
    if (pendingImages.length === 0) return;

    const settled = Promise.allSettled(pendingImages.map((image) => new Promise((resolve) => {
      image.addEventListener('load', resolve, {once: true});
      image.addEventListener('error', resolve, {once: true});
    })));
    let timeout;
    const timedOut = new Promise((resolve) => {
      timeout = setTimeout(resolve, timeoutMilliseconds);
    });
    await Promise.race([settled, timedOut]);
    clearTimeout(timeout);
  }

  function waitForExportLayout() {
    return new Promise((resolve) => {
      if (typeof window.requestAnimationFrame === 'function') {
        window.requestAnimationFrame(() => window.requestAnimationFrame(resolve));
      } else {
        setTimeout(resolve, 0);
      }
    });
  }

  function observeBlocks() {
    if (observer) observer.disconnect();
    const visible = new Map();
    observer = new IntersectionObserver((entries) => {
      for (const entry of entries) {
        const index = Number(entry.target.dataset.blockIndex);
        if (entry.isIntersecting) {
          visible.set(index, entry.boundingClientRect.top);
        } else {
          visible.delete(index);
        }
      }
      let best = -1;
      let top = Number.POSITIVE_INFINITY;
      for (const [index, y] of visible.entries()) {
        if (y >= -8 && y < top) {
          best = index;
          top = y;
        }
      }
      if (best >= 0 && best !== lastTopBlock) {
        lastTopBlock = best;
        post('topBlock', {index: best});
      }
    }, {root: null, threshold: [0, 0.05, 0.25, 0.5, 1]});
    article.querySelectorAll('.mdv-block').forEach((block) => observer.observe(block));
  }

  function scrollToBlock(index) {
    const target = document.getElementById(`block-${index}`);
    if (target) target.scrollIntoView({block: 'start', behavior: 'smooth'});
  }

  function scrollToFragment(fragment) {
    const id = githubSlug(fragment.replace(/^#/, ''));
    const target = document.getElementById(id);
    if (target) target.scrollIntoView({block: 'start', behavior: 'smooth'});
  }

  function applyFind(query, selectedIndex = 0, shouldScroll = true) {
    if (shouldScroll && renderInProgress) {
      pendingFindScroll = true;
    }
    currentQuery = query || '';
    currentMatchIndex = selectedIndex || 0;
    clearFind();
    if (!currentQuery) {
      currentMatches = [];
      post('matches', {blocks: []});
      return;
    }

    const blocks = Array.from(article.querySelectorAll('.mdv-block'));
    const matches = [];
    for (const block of blocks) {
      const walker = document.createTreeWalker(block, NodeFilter.SHOW_TEXT, {
        acceptNode(node) {
          if (!node.nodeValue || !node.nodeValue.toLowerCase().includes(currentQuery.toLowerCase())) {
            return NodeFilter.FILTER_REJECT;
          }
          if (node.parentElement?.closest('script,style,mjx-container')) {
            return NodeFilter.FILTER_REJECT;
          }
          return NodeFilter.FILTER_ACCEPT;
        }
      });
      const textNodes = [];
      while (walker.nextNode()) textNodes.push(walker.currentNode);
      let blockHasMatch = false;
      for (const node of textNodes) {
        blockHasMatch = highlightTextNode(node, currentQuery) || blockHasMatch;
      }
      if (blockHasMatch) {
        const blockIndex = Number(block.dataset.blockIndex);
        const count = block.querySelectorAll('mark.mdv-mark').length;
        for (let i = 0; i < count; i += 1) matches.push(blockIndex);
      }
    }
    currentMatches = matches;
    post('matches', {blocks: matches});
    selectFindMatch(currentMatchIndex, shouldScroll && !renderInProgress);
  }

  function clearFind() {
    article.querySelectorAll('mark.mdv-mark').forEach((mark) => {
      const text = document.createTextNode(mark.textContent || '');
      mark.replaceWith(text);
      text.parentNode?.normalize();
    });
    article.querySelectorAll('.mdv-find-hit,.mdv-find-current').forEach((block) => {
      block.classList.remove('mdv-find-hit', 'mdv-find-current');
    });
  }

  function highlightTextNode(node, query) {
    const text = node.nodeValue || '';
    const lower = text.toLowerCase();
    const needle = query.toLowerCase();
    let start = 0;
    let found = false;
    const fragment = document.createDocumentFragment();
    while (true) {
      const index = lower.indexOf(needle, start);
      if (index < 0) break;
      found = true;
      if (index > start) fragment.appendChild(document.createTextNode(text.slice(start, index)));
      const mark = document.createElement('mark');
      mark.className = 'mdv-mark';
      mark.textContent = text.slice(index, index + query.length);
      fragment.appendChild(mark);
      start = index + query.length;
    }
    if (!found) return false;
    if (start < text.length) fragment.appendChild(document.createTextNode(text.slice(start)));
    node.replaceWith(fragment);
    return true;
  }

  function selectFindMatch(index, shouldScroll = true) {
    article.querySelectorAll('.mdv-mark-current').forEach((mark) => mark.classList.remove('mdv-mark-current'));
    article.querySelectorAll('.mdv-find-current').forEach((block) => block.classList.remove('mdv-find-current'));
    article.querySelectorAll('.mdv-find-hit').forEach((block) => block.classList.remove('mdv-find-hit'));
    const marks = Array.from(article.querySelectorAll('mark.mdv-mark'));
    const mark = marks[index] || marks[0];
    article.querySelectorAll('.mdv-block:has(mark.mdv-mark)').forEach((block) => block.classList.add('mdv-find-hit'));
    if (mark) {
      mark.classList.add('mdv-mark-current');
      const block = mark.closest('.mdv-block');
      block?.classList.add('mdv-find-current');
      if (shouldScroll) mark.scrollIntoView({block: 'center', behavior: 'smooth'});
    }
  }

  function resolveImageSource(src) {
    if (!src) return {src: ''};
    if (/^data:/i.test(src)) return {src};
    if (/^https?:/i.test(src)) {
      return currentPayload?.loadRemoteImages ? {src} : {blocked: true};
    }
    try {
      const base = `file://${ensureTrailingSlash(currentPayload?.documentDir || '')}`;
      const fileURL = new URL(src, base);
      return {src: `mdv-file://${fileURL.pathname}`};
    } catch {
      return {src: ''};
    }
  }

  function splitBlocks(markdown) {
    return markdown.split(/\n{2,}/).filter((block) => block.trim().length > 0);
  }

  function ensureTrailingSlash(path) {
    if (!path) return '/';
    return path.endsWith('/') ? path : `${path}/`;
  }

  function githubSlug(value) {
    return (value || '')
      .trim()
      .toLowerCase()
      .replace(/[^\p{L}\p{N}\s_-]/gu, '')
      .replace(/\s+/g, '-');
  }

  function escapeHTML(value) {
    return String(value)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;');
  }

  function escapeAttribute(value) {
    return escapeHTML(value).replace(/"/g, '&quot;');
  }

  function post(name, body) {
    if (window.mdvPost) {
      window.mdvPost(name, body);
    } else {
      window.webkit?.messageHandlers?.mdv?.postMessage({name, body});
    }
  }

  window.mdvRenderer = {
    render,
    updateTheme,
    applyFind,
    selectFindMatch,
    scrollToBlock,
    scrollToFragment,
    preparePDFExport,
    finishPDFExport
  };

  post('loaded', {});
})();
