(function (root) {
  'use strict';

  function create(options) {
    const definition = options.definition || {};
    const input = options.input || {};
    const state = options.state;
    const messages = options.messages || [];
    const browserOpens = options.browserOpens || [];
    const evaluate = options.evaluate;
    const unwrapJs = options.unwrapJs;
    const clone = options.clone;
    const text = options.text;
    const javaMap = options.javaMap || ((seed) => Object.assign({}, seed || {}));

    function loginScript() {
      const source = unwrapJs(definition.loginUrl);
      if (source != null) return source;
      const raw = text(definition.loginUrl).trim();
      return /^https?:\/\//i.test(raw) ? '' : raw;
    }

    function fields() {
      let value = definition.loginUi;
      if (value == null) value = [];
      if (typeof value === 'string') {
        const raw = value.trim();
        if (!raw) value = [];
        else {
          try {
            value = JSON.parse(raw);
          } catch (_) {
            const body = unwrapJs(raw) == null ? raw : unwrapJs(raw);
            const prefix = loginScript();
            const outcome = evaluate('@js:' + (prefix ? prefix + '\n' : '') + body,
              javaMap(state.loginInfo), definition.bookSourceUrl, false, true);
            value = outcome.completion === undefined ? outcome.result : outcome.completion;
          }
        }
      }
      return { controls: clone(Array.isArray(value) ? value : []), values: clone(state.loginInfo) };
    }

    function action() {
      const requested = text(input.actionScript).trim();
      const script = loginScript();
      if (!requested && !script.trim()) throw new Error('这个书源没有定义登录脚本。');
      if (/^https?:\/\//i.test(requested)) {
        throw new Error('这个登录操作需要在浏览器中完成，当前版本暂不支持。');
      }
      // Flutter invokes the source's login() when the form has no explicit
      // action button; keep that path instead of rejecting a valid save.
      const program = script + '\n' + (requested || "if (typeof login === 'function') login();");
      const outcome = evaluate('@js:' + program, javaMap(input.loginInfo || {}),
        definition.bookSourceUrl, false, true);
      const value = { messages: messages.slice(), hasLoginHeader: state.loginHeader.trim() !== '' };
      if (browserOpens.length) {
        value.openUrl = text(browserOpens[0].url);
        if (browserOpens[0].title) value.openTitle = text(browserOpens[0].title);
      }
      if (typeof outcome.completion === 'boolean' || typeof outcome.completion === 'number') value.result = outcome.completion;
      return value;
    }

    return { fields, action };
  }

  root.LegadoLogin = { create };
})(typeof globalThis !== 'undefined' ? globalThis : this);
