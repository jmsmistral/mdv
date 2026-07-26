#!/usr/bin/env node

// Dependency-free smoke test for the bundled browser renderer. It executes the
// real Highlight.js bundle and renderer.js in a small DOM-shaped VM context,
// then verifies that fenced blocks cannot prevent the asynchronous MathJax
// stage and that math-like fence content remains literal.

const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const root = path.resolve(__dirname, "..");
const rendererSource = fs.readFileSync(
  path.join(root, "mdv/WebAssets/renderer.js"),
  "utf8"
);
const highlightSource = fs.readFileSync(
  path.join(root, "mdv/WebAssets/vendor/highlight.min.js"),
  "utf8"
);
const rendererCSS = fs.readFileSync(
  path.join(root, "mdv/WebAssets/renderer.css"),
  "utf8"
);

let typesetCalls = 0;
const messages = [];
let copyButtons = [];
let nextTimerID = 1;
const deferredTimers = new Map();

function makeCopyButton(copyID) {
  const classes = new Set(["mdv-copy-button"]);
  const listeners = new Map();
  const attributes = new Map();
  return {
    dataset: {mdvCopyId: copyID},
    classList: {
      add(...names) {
        names.forEach((name) => classes.add(name));
      },
      remove(...names) {
        names.forEach((name) => classes.delete(name));
      },
      contains(name) {
        return classes.has(name);
      },
    },
    setAttribute(name, value) {
      attributes.set(name, value);
    },
    getAttribute(name) {
      return attributes.get(name);
    },
    addEventListener(name, listener) {
      listeners.set(name, listener);
    },
    dispatch(name) {
      listeners.get(name)?.({
        preventDefault() {},
        stopPropagation() {},
      });
    },
  };
}

const article = {
  classList: {toggle() {}},
  _innerHTML: "",
  get innerHTML() {
    return this._innerHTML;
  },
  set innerHTML(value) {
    this._innerHTML = value;
    copyButtons = Array.from(
      value.matchAll(/data-mdv-copy-id="([^"]+)"/g),
      (match) => makeCopyButton(match[1])
    );
  },
  querySelectorAll(selector) {
    // Returning a code element here intentionally catches the original
    // regression: the old redundant pass called highlightElement on the
    // module wrapper and threw before MathJax could run.
    if (selector === "pre code") return [{}];
    if (selector === ".mdv-copy-button") return copyButtons;
    return [];
  },
};

const style = {setProperty() {}};
const styleSheet = {disabled: false};
const document = {
  body: {dataset: {}},
  documentElement: {style},
  getElementById(id) {
    if (id === "article") return article;
    if (id === "hl-light" || id === "hl-dark") return styleSheet;
    return null;
  },
};

const context = {
  URL,
  clearTimeout(timerID) {
    if (!deferredTimers.delete(timerID)) clearTimeout(timerID);
  },
  console,
  document,
  setTimeout(callback, delay) {
    if (delay === 1400) {
      const timerID = nextTimerID++;
      deferredTimers.set(timerID, callback);
      return timerID;
    }
    return setTimeout(callback, delay);
  },
  IntersectionObserver: class {
    disconnect() {}
    observe() {}
  },
  DOMPurify: {
    sanitize(value) {
      return value;
    },
  },
};
context.window = context;
context.mdvPost = (name, body) => messages.push({name, body});
context.MathJax = {
  startup: {promise: Promise.resolve()},
  texReset() {},
  typesetClear() {},
  async typesetPromise() {
    typesetCalls += 1;
  },
};

context.markdownit = (options) => {
  const instance = {
    options,
    renderer: {rules: {}},
    render(source) {
      const fence = source.match(/^ {0,3}(`{3,}|~{3,})([^\n]*)\n([\s\S]*?)\n\1\s*$/);
      if (fence) {
        return instance.renderer.rules.fence(
          [{info: fence[2].trim(), content: `${fence[3]}\n`}],
          0
        );
      }
      return `<p>${source}</p>`;
    },
  };
  return instance;
};

vm.createContext(context);
vm.runInContext(`${highlightSource}\nglobalThis.__highlightBundle = hljs;`, context);
vm.runInContext(rendererSource, context);

context.mdvRenderer.render({
  blocks: [
    "$$\n\\text{notional} = \\text{price} \\times \\text{quantity}\n$$",
    "```text\n$not_math$\n$$\n\\text{also not math}\n$$\n```",
    "```python\nvalue = price * quantity\nprint(value)\n```",
    "~~~unknown-language\n$still_not_math$\n~~~",
    "```math\nx^2 + y^2 = z^2\n```",
  ],
  markdown: "",
  theme: {
    background: "#ffffff",
    text: "#111111",
    secondaryText: "#555555",
    tertiaryText: "#777777",
    heading: "#111111",
    link: "#1d6fe0",
    strong: "#111111",
    border: "#dddddd",
    divider: "#dddddd",
    blockquoteBar: "#dddddd",
    secondaryBackground: "#f6f8fa",
    accent: "#1d6fe0",
    baseFontSize: 17,
    articleHorizontalPadding: 48,
    articleMaxWidth: 920,
    isDark: false,
  },
  fontScale: 1,
});

async function finish() {
  // Drain the renderer's promise chain, including MathJax startup/typesetting.
  await new Promise((resolve) => setImmediate(resolve));
  await new Promise((resolve) => setImmediate(resolve));

  assert.equal(typesetCalls, 1, "mixed fenced blocks must not prevent MathJax");
  assert.ok(
    messages.some(({name}) => name === "ready"),
    "renderer must complete and post ready"
  );
  assert.equal(
    (article.innerHTML.match(/class="math-display"/g) || []).length,
    2,
    "document math and an explicit math fence should become display math"
  );
  const renderedText = article.innerHTML.replace(/<[^>]+>/g, "");
  assert.match(renderedText, /\$not_math\$/);
  assert.match(renderedText, /\$still_not_math\$/);
  assert.match(article.innerHTML, /class="language-text"/);
  assert.match(article.innerHTML, /class="language-python"/);
  assert.match(
    article.innerHTML,
    /class="hljs-(?:built_in|title|variable|keyword)"/,
    "known-language code should retain syntax highlighting"
  );
  assert.equal(copyButtons.length, 4, "every fenced block must expose a copy button");
  assert.match(article.innerHTML, /class="mdv-copy-icon"/);
  assert.match(article.innerHTML, /class="mdv-copy-check-icon"/);

  copyButtons[0].dispatch("click");
  const copyMessage = messages.find(({name}) => name === "copyText");
  assert.equal(copyMessage?.name, "copyText");
  assert.equal(
    copyMessage?.body?.text,
    "$not_math$\n$$\n\\text{also not math}\n$$\n",
    "copy must use the original, unhighlighted fenced source"
  );
  assert.ok(
    copyButtons[0].classList.contains("mdv-copied"),
    "clicking copy must immediately show the success state"
  );
  assert.equal(copyButtons[0].getAttribute("aria-label"), "Copied");

  const resetCopyState = Array.from(deferredTimers.values())[0];
  assert.equal(typeof resetCopyState, "function");
  resetCopyState();
  assert.ok(
    !copyButtons[0].classList.contains("mdv-copied"),
    "the copied success state must be temporary"
  );
  assert.match(
    rendererCSS,
    /\.mdv-fenced-block:hover \.mdv-copy-button/,
    "the copy control must be revealed on fenced-block hover"
  );
  assert.match(
    rendererCSS,
    /\.mdv-copy-button\.mdv-copied\s*\{[^}]*#3fb950/s,
    "the copied state must use a subtle green cue"
  );

  console.log("✓ renderer handles mixed math/fences and hover-to-copy controls");
}

finish().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
