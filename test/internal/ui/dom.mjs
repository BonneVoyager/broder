// Minimal DOM for deterministic page-state tests. Native WKWebView tests verify
// real document loading, CSP and the bridge; this fixture does not replace them.
export class Element extends EventTarget {
  constructor(tag, document) {
    super(); this.tagName = tag.toUpperCase(); this.ownerDocument = document;
    this.children = []; this.attributes = new Map(); this._text = ''; this.value = '';
    this.hidden = false; this.disabled = false; this.checked = false;
  }
  set textContent(value) { this._text = String(value); this.children = []; }
  get textContent() { return this._text + this.children.map(child => child.textContent).join(''); }
  get options() { return this.children; }
  append(...children) { for (const child of children) { child.parentElement = this; this.children.push(child); } }
  insertBefore(child, before) {
    child.remove();
    child.parentElement = this;
    const index = before ? this.children.indexOf(before) : this.children.length;
    this.children.splice(index, 0, child);
  }
  replaceChildren(...children) { this.children = []; this._text = ''; this.append(...children); }
  remove() { if (this.parentElement) this.parentElement.children = this.parentElement.children.filter(child => child !== this); }
  replaceWith(other) { const parent = this.parentElement; if (!parent) return; other.parentElement = parent; parent.children = parent.children.map(child => child === this ? other : child); }
  select() {}
  setAttribute(name, value) { this.attributes.set(name, String(value)); }
  getAttribute(name) { return this.attributes.get(name); }
  removeAttribute(name) { this.attributes.delete(name); }
  contains(target) { return this === target || this.children.some(child => child.contains(target)); }
  closest(tag) { return this.tagName === tag.toUpperCase() ? this : this.parentElement?.closest(tag); }
  querySelector(tag) { return this.children.find(child => child.tagName === tag.toUpperCase()) || this.children.map(child => child.querySelector(tag)).find(Boolean); }
  focus() { this.ownerDocument.activeElement = this; }
  click({ shiftKey = false } = {}) {
    if (this.disabled) return;
    if (this.type === 'checkbox') this.checked = !this.checked;
    const event = new Event('click');
    Object.defineProperty(event, 'shiftKey', { value: shiftKey });
    this.dispatchEvent(event);
  }
}
export class Document extends EventTarget {
  constructor(html) {
    super(); this.ids = new Map(); this.activeElement = null; this.visibilityState = 'visible';
    for (const match of html.matchAll(/<([a-z][a-z0-9]*)\b[^>]*\bid="([^"]+)"[^>]*>/g)) {
      const element = new Element(match[1], this);
      element.id = match[2]; element.hidden = /\bhidden\b/.test(match[0]);
      element.disabled = /\bdisabled\b/.test(match[0]);
      for (const attribute of match[0].matchAll(/([a-z][a-z0-9-]*)="([^"]*)"/g)) element.setAttribute(attribute[1], attribute[2]);
      this.ids.set(match[2], element);
    }
  }
  getElementById(id) { return this.ids.get(id); }
  createElement(tag) { return new Element(tag, this); }
}
