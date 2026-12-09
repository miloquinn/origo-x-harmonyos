(function (root) {
  'use strict';

  const text = (value) => value == null ? '' : String(value);
  const own = (value, key) => Object.prototype.hasOwnProperty.call(value, key);

  function controlType(value) {
    const type = text(value).trim().toLowerCase();
    return type === 'text' ? 'input' : type;
  }

  // Controls carry the value currently submitted to the form. Static JSON
  // declarations only store defaults, so values from java.put/inputs are
  // merged here before the native sheet renders or an action runs.
  function controls(entries, values) {
    const result = [];
    for (const entry of entries) {
      if (!entry || typeof entry !== 'object' || Array.isArray(entry)) continue;
      const type = controlType(entry.type);
      if (!/^(?:select|input|button)$/.test(type)) continue;
      const title = text(entry.title).trim();
      if (!title) continue;
      const options = Array.isArray(entry.chars) ? entry.chars.filter((option) => typeof option === 'string') : [];
      const submitted = own(values, title) ? text(values[title]) : '';
      const declared = own(entry, 'default') ? text(entry.default) : '';
      const value = type === 'select'
        ? (submitted && options.indexOf(submitted) >= 0 ? submitted : declared)
        : (type === 'input' && submitted ? submitted : declared);
      result.push(Object.assign({}, entry, { value }));
    }
    return result;
  }

  function catalog(definition, values, evaluate) {
    const raw = text(definition.exploreUrl || '').trim();
    if (!raw) return { kinds: [], controls: [] };
    let value = raw;
    if (/^<js>/i.test(raw) || /^@js:/i.test(raw)) {
      value = text(evaluate(raw, '', definition.bookSourceUrl || '', false)).trim();
    }
    let decoded = null;
    if (value.startsWith('[') || value.startsWith('{')) {
      try { decoded = JSON.parse(value); } catch (_) { decoded = null; }
    }
    if (Array.isArray(decoded)) {
      return { kinds: decoded, controls: controls(decoded, values) };
    }
    if (decoded && typeof decoded === 'object') {
      const kinds = Object.keys(decoded).map((title) => {
        const target = decoded[title];
        const kindUrl = target != null && (typeof target === 'string' || typeof target === 'number') ? text(target) : '';
        return { title, url: kindUrl };
      });
      return { kinds, controls: [] };
    }
    const kinds = value.split(/(?:&&|\n)+/).map((part) => {
      const separator = part.indexOf('::');
      return separator < 0 ? { title: part.trim(), url: '' }
        : { title: part.slice(0, separator).trim(), url: part.slice(separator + 2).trim() };
    });
    return { kinds, controls: [] };
  }

  function create(options) {
    const definition = options.definition;
    const input = options.input;
    const values = options.values;
    const messages = options.messages;
    const evaluate = options.evaluate;
    const requests = [];
    const requestKeys = new Set();

    function push(request) {
      const signature = JSON.stringify(request);
      if (requestKeys.has(signature)) return false;
      requestKeys.add(signature);
      requests.push(request);
      return true;
    }

    function kinds() {
      const value = catalog(definition, values, evaluate);
      const result = { kinds: value.kinds, messages: messages.slice() };
      if (value.controls.length) result.controls = value.controls;
      return result;
    }

    function action() {
      const declaredAction = text(input.action).trim();
      if (!declaredAction) throw new Error('Discovery action is required.');
      const title = text(input.title).trim();
      const type = controlType(input.type);
      const value = text(input.value);
      const declared = catalog(definition, values, evaluate).controls.find((entry) => text(entry.title) === title &&
        controlType(entry.type) === type && text(entry.action).trim() === declaredAction);
      if (!declared) throw new Error('This discovery control is no longer available.');
      const options = Array.isArray(declared.chars) ? declared.chars.filter((option) => typeof option === 'string') : [];
      if (type === 'select' && value && options.indexOf(value) < 0) {
        throw new Error('Choose an available discovery option.');
      }
      // The current control value is both the action result and the map entry
      // scripts read through java.get/infoMap before java.put changes it.
      values[title] = value;
      const program = /^(?:@js:|<js>)/i.test(declaredAction) ? declaredAction : '@js:' + declaredAction;
      evaluate(program, value, definition.bookSourceUrl || '', false);
      const rebuilt = catalog(definition, values, evaluate);
      return { kinds: rebuilt.kinds, controls: rebuilt.controls, requests: requests.slice(), messages: messages.slice() };
    }

    return { push, kinds, action };
  }

  root.LegadoExplore = Object.freeze({ create });
})(globalThis);
