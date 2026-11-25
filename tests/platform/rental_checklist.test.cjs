// Offline controller checks for the actual inline checklist script. This small
// DOM stub does not replace a real-browser visual/accessibility walkthrough.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const html = fs.readFileSync(path.resolve(__dirname, '../../docs/testing/RENTHUB_RENTAL_CHECKLIST.html'), 'utf8');
const script = html.match(/<script>([\s\S]*?)<\/script>/)[1];

function boot({ store = new Map(), storageFailure = false } = {}) {
  const byId = new Map(), created = [], downloads = [], alerts = [];
  class Element {
    constructor(tag, text = '') { this.tag = tag; this.children = []; this.listeners = {}; this._text = text; this.value = ''; this.open = false; this.dataset = {}; created.push(this); }
    set id(value) { this._id = value; byId.set(value, this); }
    get id() { return this._id; }
    set textContent(value) { this._text = value; this.children = []; }
    get textContent() { return this._text + this.children.map(child => child.textContent).join(''); }
    append(...values) { this.children.push(...values); }
    replaceChildren(...values) { this.children = values; }
    setAttribute(key, value) { this[key] = value; }
    addEventListener(name, action) { this.listeners[name] = action; }
    remove() {}
    click() { if (this.download) downloads.push(this); return this.listeners.click?.({ target: this }); }
    async dispatch(name) { return this.listeners[name]?.({ target: this }); }
  }
  for (const match of html.matchAll(/\bid="([^"]+)"/g)) { const node = new Element('initial'); node.id = match[1]; }
  const document = {
    body: new Element('body'), createElement: tag => new Element(tag),
    createTextNode: text => new Element('#text', text), getElementById: id => byId.get(id),
    querySelectorAll: selector => { assert.equal(selector, 'details.group'); return created.filter(node => node.tag === 'details'); },
  };
  const blobs = new Map();
  const localStorage = { getItem: key => { if (storageFailure) throw Error('denied'); return store.get(key) ?? null; }, setItem: (key, value) => { if (storageFailure) throw Error('denied'); store.set(key, value); } };
  const window = { listeners: {}, addEventListener(name, action) { this.listeners[name] = action; }, print() { this.listeners.beforeprint(); assert.ok(document.querySelectorAll('details.group').every(node => node.open)); this.listeners.afterprint(); } };
  let consent = true;
  const context = vm.createContext({ document, localStorage, window, Blob, URL: { createObjectURL: blob => { blobs.set('blob:local', blob); return 'blob:local'; }, revokeObjectURL() {} }, setTimeout() {}, confirm: () => consent, alert: message => alerts.push(message) });
  vm.runInContext(script, context);
  const under = (node, tag) => node.children.flatMap(child => [child, ...under(child, tag)]).filter(child => child.tag === tag);
  return { context, document, byId, created, store, downloads, blobs, alerts, under, setConsent: value => { consent = value; } };
}

test('standalone checklist begins untested and covers all rental branches without network assets', () => {
  const app = boot();
  const cards = app.created.filter(node => node.tag === 'article');
  assert.equal(cards.length, 30);
  assert.equal(new Set(cards.map(card => card.id)).size, cards.length);
  assert.ok(cards.every(card => card.dataset.result === 'Not run'));
  assert.ok(cards.every(card => app.under(card, 'li').length >= 2 && app.under(card, 'li').length <= 3));
  for (const title of ['No handover by the end of pickup day', 'Handover sent but renter has not confirmed', 'Initial overdue reminder', 'Book, deliver and complete a service']) assert.ok(html.includes(title));
  assert.doesNotMatch(html, /<script[^>]+src=|<link[^>]+href=|fetch\(|XMLHttpRequest|innerHTML|chngtw|student\.tarc/);
  assert.match(html, /@media print/);
});

test('results and notes persist; exports reload without auto-passing unrelated cases', async () => {
  const app = boot(), card = app.byId.get('M01');
  const select = app.under(card, 'select')[0], notes = app.under(card, 'textarea')[0];
  select.value = 'Pass'; await select.dispatch('change');
  notes.value = 'Observed on booking B123'; await notes.dispatch('input');
  const reopened = boot({ store: app.store });
  assert.equal(reopened.byId.get('M01').dataset.result, 'Pass');
  assert.equal(reopened.under(reopened.byId.get('M01'), 'textarea')[0].value, notes.value);
  assert.equal(reopened.byId.get('M02').dataset.result, 'Not run');
  app.byId.get('export').click();
  assert.equal(app.downloads[0].download, 'RentHub-rental-results.json');
  const exported = JSON.parse(await app.blobs.get('blob:local').text());
  assert.equal(exported.results.M01.status, 'Pass');
  assert.equal(exported.results.M02, undefined);
});

test('import validation preserves current results on errors and uses text for untrusted notes', async () => {
  const app = boot(), input = app.byId.get('import-file');
  const load = async value => { const text = JSON.stringify(value); input.files = [{ size: text.length, text: async () => text }]; await input.dispatch('change'); };
  await load({ version: 1, meta: {}, results: { M01: { status: 'Blocked', notes: '<img src=x onerror=alert(1)>' } } });
  assert.equal(app.byId.get('M01').dataset.result, 'Blocked');
  assert.equal(app.under(app.byId.get('M01'), 'textarea')[0].value, '<img src=x onerror=alert(1)>');
  await load({ version: 1, results: { UNKNOWN: { status: 'Pass', notes: '' } } });
  assert.equal(app.alerts.length, 1);
  assert.equal(app.byId.get('M01').dataset.result, 'Blocked');
  await load({ version: 1, results: { M01: { status: 'AUTO PASS', notes: '' } } });
  assert.equal(app.alerts.length, 2);
  app.setConsent(false);
  await load({ version: 1, results: { M01: { status: 'Pass', notes: '' } } });
  assert.equal(app.byId.get('M01').dataset.result, 'Blocked');
});

test('storage denial keeps file export usable; print expands branches and restores them', () => {
  const app = boot({ storageFailure: true });
  assert.match(app.byId.get('save-state').textContent, /unavailable/);
  app.byId.get('export').click(); assert.equal(app.downloads.length, 1);
  app.byId.get('print').click();
  assert.ok(app.document.querySelectorAll('details.group').every(node => !node.open));
  app.setConsent(false); app.byId.get('reset').click();
  assert.equal(app.byId.get('M01').dataset.result, 'Not run');
});
