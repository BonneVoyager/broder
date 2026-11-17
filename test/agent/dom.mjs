// The few DOM calls the Markdown renderer makes, with an HTML serializer so
// tests can assert on structure. Real rendering is covered by the WebKit tests.
const escape = text => text.replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]);

class Text {
  constructor(data) { this.data = String(data); }
  get textContent() { return this.data; }
  get html() { return escape(this.data); }
}
class Element {
  constructor(tag) { this.tagName = tag.toUpperCase(); this.childNodes = []; this.attributes = new Map(); }
  append(...nodes) { this.childNodes.push(...nodes.map(node => typeof node === 'string' ? new Text(node) : node)); }
  setAttribute(name, value) { this.attributes.set(name, String(value)); }
  getAttribute(name) { return this.attributes.get(name) ?? null; }
  set className(value) { this.setAttribute('class', value); }
  get className() { return this.getAttribute('class') ?? ''; }
  set textContent(value) { this.childNodes = [new Text(value)]; }
  get textContent() { return this.childNodes.map(node => node.textContent).join(''); }
  get html() {
    const tag = this.tagName.toLowerCase();
    const attributes = [...this.attributes].map(([name, value]) => ` ${name}="${escape(value)}"`).join('');
    return ['br', 'hr', 'img'].includes(tag) ? `<${tag}${attributes}>` : `<${tag}${attributes}>${this.childNodes.map(node => node.html).join('')}</${tag}>`;
  }
}
export const document = {
  createElement: tag => new Element(tag),
  createTextNode: data => new Text(data),
};
export const html = nodes => nodes.map(node => node.html).join('');
