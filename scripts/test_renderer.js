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

let typesetCalls = 0;
const messages = [];

const article = {
  classList: {toggle() {}},
  innerHTML: "",
  querySelectorAll(selector) {
    // Returning a code element here intentionally catches the original
    // regression: the old redundant pass called highlightElement on the
    // module wrapper and threw before MathJax could run.
    if (selector === "pre code") return [{}];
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
  clearTimeout,
  console,
  document,
  setTimeout,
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
    1,
    "only document math—not fence contents—should become display math"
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

  console.log("✓ renderer handles display math with text, Python, and unknown fences");
}

finish().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
