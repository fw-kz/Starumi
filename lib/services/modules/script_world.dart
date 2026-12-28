/// What a script finds around it. The names, and what each of them gives back,
/// are those of the app Sora, for which most modules are written.
///
/// It is a function that gets the way to the app, `tell`, and returns the one
/// that the app calls. Only words go either way.
const scriptWorld = r'''
(function (tell) {
  'use strict';

  const waiting = new Map();
  const timers = new Map();
  let last = 0;

  const isObject = (value) => typeof value === 'object' && value !== null;

  const written = (value) => {
    if (typeof value === 'string') return value;
    if (value instanceof Error) return value.message || value.name;
    try {
      return JSON.stringify(value) ?? String(value);
    } catch {
      return String(value);
    }
  };

  // A script may put something of its own in the place of each of these.
  const offer = (name, value) => Object.defineProperty(globalThis, name, {
    value, writable: true, configurable: true, enumerable: false,
  });

  // --- What it says

  const say = (level) => (...parts) => {
    tell('log', level, parts.map(written).join(' '));
  };
  offer('console', {
    log: say('info'),
    info: say('info'),
    debug: say('info'),
    warn: say('warning'),
    error: say('error'),
  });
  offer('log', say('info'));

  // --- Time

  const later = (repeats) => (work, delay, ...rest) => {
    const id = ++last;
    const pause = String(Math.max(repeats ? 10 : 0, Number(delay) || 0));
    timers.set(id, { work, rest, repeats, pause });
    tell('wait', String(id), pause);
    return id;
  };
  const never = (id) => {
    if (timers.delete(id)) tell('stop', String(id));
  };
  offer('setTimeout', later(false));
  offer('setInterval', later(true));
  offer('clearTimeout', never);
  offer('clearInterval', never);

  // --- Base64, of the UTF-8 of a text. Null for what isn't Base64.

  offer('btoa', (text) => tell('encode', String(text)));
  offer('atob', (text) => tell('decode', String(text)) ?? null);

  // --- Asking a site

  // Headers are found however their names are written.
  const headersFrom = (all) => {
    const find = (name) => {
      const wanted = String(name).toLowerCase();
      const key = Object.keys(all).find((key) => key.toLowerCase() === wanted);
      return key === undefined ? undefined : all[key];
    };
    return new Proxy(all, {
      get: (_, name) => {
        if (typeof name !== 'string' || name in all) return all[name];
        if (name === 'get') return (other) => find(other) ?? null;
        if (name === 'has') return (other) => find(other) !== undefined;
        return find(name);
      },
    });
  };

  const bytesOf = (id, body) => {
    // As they came, for as long as the app still has them.
    const letters = tell('bytes', String(id)) ??
        unescape(encodeURIComponent(body));
    return Uint8Array.from(letters, (letter) => letter.charCodeAt(0));
  };

  const describe = (target, { id, status, url, headers, body }) =>
      Object.assign(target, {
        status,
        ok: status >= 200 && status < 300,
        url,
        headers: headersFrom(headers),
        _data: body,
        text: async () => body,
        json: async () => JSON.parse(body),
        bytes: async () => bytesOf(id, body),
        arrayBuffer: async () => bytesOf(id, body).buffer,
      });
  const asAnswer = (answer) => describe({}, answer);
  // For Sora this is the text itself, and for browsers an answer. It can be
  // used as either.
  const asText = (answer) => describe(new String(answer.body), answer);

  const bodyOf = (body) => {
    if (body === undefined || body === null) return { body: null };
    const isPlain = Array.isArray(body) ||
        isObject(body) && Object.getPrototypeOf(body) === Object.prototype;
    return isPlain
        ? { body: JSON.stringify(body), isJson: true }
        : { body: String(body) };
  };

  const ask = (address, options, as) => new Promise((resolve, reject) => {
    const id = ++last;
    const { headers, method, body, redirect, encoding } = options ?? {};
    const sent = {};
    for (const [name, value] of Object.entries(headers ?? {})) {
      if (value !== undefined && value !== null) sent[name] = String(value);
    }
    waiting.set(id, { resolve, reject, as });
    tell('ask', String(id), JSON.stringify({
      address: String(address),
      method: String(method || 'GET').toUpperCase(),
      headers: sent,
      ...bodyOf(body),
      follows: redirect !== false && redirect !== 'manual',
      encoding: encoding ? String(encoding) : null,
    }));
  });

  // Whether everything was handed over at once, and not only the headers.
  const isAllAtOnce = (value) => isObject(value) &&
      (isObject(value.headers) || typeof value.method === 'string' ||
          'body' in value);

  offer('fetchv2', (address, headers, method, body, redirect, encoding) =>
      ask(address, isAllAtOnce(headers)
          ? headers
          : { headers, method, body, redirect, encoding }, asAnswer));
  offer('soraFetch', (address, options) =>
      ask(address, isAllAtOnce(options) ? options : { headers: options },
          asAnswer));
  offer('fetch', (address, options) =>
      ask(address, isAllAtOnce(options) ? options : { headers: options },
          asText));

  // Other apps open the site in a hidden browser for these. Whoever asks for
  // one of them is told, and so are the people who use the module.
  for (const name of ['networkFetch', 'networkFetchSimple']) {
    offer(name, async () => {
      tell('lacks', name);
      throw new Error(`Starumi has no ${name}`);
    });
  }

  // --- What the app calls

  // What is made with const or class isn't part of globalThis.
  const named = (name) => (0, eval)(
      `typeof ${name} === 'function' ? ${name} : undefined`);

  const heard = {
    about(call, names) {
      const found = {};
      for (const name of names.split(' ')) {
        const work = named(name);
        if (work) found[name] = work.constructor.name;
      }
      tell('done', call, JSON.stringify(found));
    },
    call(call, name, words) {
      Promise.resolve()
          .then(() => named(name)(...JSON.parse(words)))
          .then(
            (result) => tell('done', call, written(result ?? null)),
            (error) => tell('failed', call, written(error),
                String(error?.line ?? '')));
    },
    answer(id, status, url, headers, body) {
      const asked = waiting.get(Number(id));
      waiting.delete(Number(id));
      asked?.resolve(asked.as({
        id, status: Number(status), url, headers: JSON.parse(headers), body,
      }));
    },
    refuse(id, reason) {
      const asked = waiting.get(Number(id));
      waiting.delete(Number(id));
      asked?.reject(new Error(reason));
    },
    ring(id) {
      const timer = timers.get(Number(id));
      if (!timer) return;
      if (timer.repeats) tell('wait', id, timer.pause);
      else timers.delete(Number(id));
      try {
        timer.work(...timer.rest);
      } catch (error) {
        // Nobody waits for it, and the others have nothing to do with it.
        say('error')(error);
      }
    },
  };
  return (what, ...words) => heard[what](...words);
})
''';
