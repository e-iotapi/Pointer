// A minimal stand-in for the Figma plugin API, only what lib.js touches.
// Where it guesses at real behaviour, the guess is noted in the report.
export function makeFigma({ variables = [], styles = [] } = {}) {
  let seq = 0;
  const loaded = new Set();
  const KEEP = ['fills', 'strokes', 'boundVariables', 'topLeftRadius', 'topRightRadius', 'bottomRightRadius', 'bottomLeftRadius', 'layoutMode', 'itemSpacing', 'paddingTop', 'paddingRight', 'paddingBottom', 'paddingLeft', 'effects', 'strokeWeight', 'clipsContent', 'primaryAxisAlignItems', 'counterAxisAlignItems'];
  const instances = [];
  class N {
    constructor(type) {
      Object.assign(this, { id: `${++seq}:${seq}`, type, name: type, _c: [], parent: null, _pd: {}, fills: [], strokes: [], effects: [], layoutMode: 'NONE', x: 0, y: 0, width: 100, height: 100, boundVariables: {}, description: '', topLeftRadius: 0, topRightRadius: 0, bottomRightRadius: 0, bottomLeftRadius: 0, strokeWeight: 1, clipsContent: false });
      this.defs = {}; this.componentProperties = {};
    }
    // Figma refuses HUG on a frame without auto layout
    set layoutSizingHorizontal(v) { if (v === 'HUG' && this.type === 'FRAME' && this.layoutMode === 'NONE') throw new Error('HUG needs auto layout'); this._lsh = v; }
    get layoutSizingHorizontal() { return this._lsh; }
    set layoutSizingVertical(v) { if (v === 'HUG' && this.type === 'FRAME' && this.layoutMode === 'NONE') throw new Error('HUG needs auto layout'); this._lsv = v; }
    get layoutSizingVertical() { return this._lsv; }
    // Figma: switching truncation on resets maxLines to 1 (set it first, then maxLines)
    set textTruncation(v) { this._tt = v; if (v === 'ENDING') this._ml = 1; }
    get textTruncation() { return this._tt; }
    set maxLines(v) { this._ml = v; }
    get maxLines() { return this._ml; }
    get children() { if (this.type === 'PAGE' && !loaded.has(this)) throw new Error('page not loaded: ' + this.name); return this._c; }
    appendChild(c) {
      // Figma refuses to move a slot out of an instance
      if (c.type === 'SLOT') for (let p = c.parent; p; p = p.parent) if (p.type === 'INSTANCE') throw new Error('cannot move a slot that lives inside an instance');
      c.parent?.children.splice(c.parent.children.indexOf(c), 1); this.children.push(c); c.parent = this; }
    // hidden plugin data, as in Figma: an unset key reads ''
    setSharedPluginData(ns, k, v) { this._pd[ns + '/' + k] = v; }
    getSharedPluginData(ns, k) { return this._pd[ns + '/' + k] ?? ''; }
    remove() { this.parent?.children.splice(this.parent.children.indexOf(this), 1); this.parent = null; this.removed = true; }
    findAll(cb) { return this.children.flatMap((c) => [...(cb(c) ? [c] : []), ...c.findAll(cb)]); }
    findAllWithCriteria({ types }) { return this.findAll((n) => types.includes(n.type)); }
    findOne(cb) { return this.findAll(cb)[0] || null; }
    resizeWithoutConstraints(w, h) { this.resize(w, h); }
    resize(w, h) { this.width = w; this.height = h; }
    setBoundVariable(f, v) { if (v) this.boundVariables[f] = { id: v.id }; else delete this.boundVariables[f]; }
    async setTextStyleIdAsync(id) { this.textStyleId = id; }
    async getMainComponentAsync() { return this.mainComponent; }
    async getInstancesAsync() { return instances.filter((i) => i.mainComponent === this); }
    // the layout is not computed here: positions are x,y, sizes are what was set (the real file decides sizes)
    get absoluteBoundingBox() { const p = this.parent && this.parent.type !== 'PAGE' ? this.parent.absoluteBoundingBox : { x: 0, y: 0 }; return { x: p.x + this.x, y: p.y + this.y, width: this.width, height: this.height }; }
    setRangeFontName(a, b, f) { (this.ranges ||= []).push(['font', a, b, f]); }
    setRangeFontSize(a, b, v) { (this.ranges ||= []).push(['size', a, b, v]); }
    setRangeFills(a, b, v) { (this.ranges ||= []).push(['fills', a, b, v]); }
    get componentPropertyDefinitions() { return this.defs; }
    addComponentProperty(name, type, defaultValue) { const k = `${name}#${++seq}`; this.defs[k] = { type, defaultValue }; return k; }
    swapComponent(c) { this.mainComponent = c; for (const k of KEEP) if (c[k] !== undefined) this[k] = structuredClone(c[k]); } // Figma: a swap drops the overrides of the layout
    createSlot() { this.defs['Slot#' + ++seq] = { type: 'SLOT' }; return new N('SLOT'); }
    createInstance() {
      const i = new N('INSTANCE'); i.mainComponent = this;
      for (const k of KEEP) if (this[k] !== undefined) i[k] = structuredClone(this[k]);
      const defs = this.parent?.type === 'COMPONENT_SET' ? this.parent.defs : this.defs;
      for (const k of Object.keys(defs).reverse()) i.componentProperties[k] = { type: defs[k].type, value: defs[k].defaultValue };
      const copy = (n, to) => {
        if (n.type === 'INSTANCE') { const c = n.mainComponent.createInstance(); to.appendChild(c); c.name = n.name; for (const k in n.componentProperties) c.componentProperties[k] = { ...n.componentProperties[k] }; return; }
        const c = new N(n.type); Object.assign(c, { name: n.name, characters: n.characters, componentPropertyReferences: n.componentPropertyReferences }); for (const k of KEEP) if (n[k] !== undefined) c[k] = structuredClone(n[k]); to.appendChild(c); n.children.forEach((k) => copy(k, c)); };
      this.children.forEach((k) => copy(k, i));
      instances.push(i); return i;
    }
    setProperties(map) {
      for (const k in map) {
        this.componentProperties[k].value = map[k];
        const tn = this.findOne((n) => n.componentPropertyReferences?.characters === k);
        if (tn) tn.characters = map[k];
      }
    }
  }
  const pages = ['00 Guide', '01 Foundations', '02 Components', '03 Screens', '05 Design', '06 Notes'].map((n) => { const p = new N('PAGE'); p.name = n; return p; });
  const root = { children: pages };
  const vars = variables.map((n) => ({ id: `V:${n}`, name: n, variableCollectionId: 'c1', valuesByMode: { m: { r: 0.5, g: 0.5, b: 0.5, a: 1 } }, resolveForConsumer: () => ({ value: { r: 0.5, g: 0.5, b: 0.5, a: 1 } }) }));
  loaded.add(pages[0]);
  const figma = {
    root, currentPage: pages[0], loaded, images: new Set(),
    getImageByHash(h) { return figma.images.has(h) ? { hash: h } : null; }, instances, loadedFonts: [],
    async setCurrentPageAsync(p) { loaded.add(p); figma.currentPage = p; },
    createFrame: () => mk('FRAME'), createText: () => mk('TEXT'), createRectangle: () => mk('RECTANGLE'),
    createComponent: () => mk('COMPONENT'), createSection: () => mk('SECTION'),
    combineAsVariants(comps, parent) { if (new Set(comps).size !== comps.length) throw new Error('duplicate component in combineAsVariants'); const s = new N('COMPONENT_SET'); parent.appendChild(s); comps.forEach((c) => s.appendChild(c)); return s; },
    async loadFontAsync(f) { if (!['Montserrat', 'Inter'].includes(f.family) || f.style === 'SemiBold' && f.family === 'Inter') throw new Error('no font ' + f.family); figma.loadedFonts.push(f); },
    async getLocalTextStylesAsync() { return styles; },
    async getNodeByIdAsync(id) { return pages.filter((p) => loaded.has(p)).flatMap((p) => p.findAll((n) => n.id === id))[0] || null; },
    variables: {
      async getLocalVariablesAsync() { return vars; },
      async getLocalVariableCollectionsAsync() { return [{ id: 'c1', defaultModeId: 'm' }]; },
      setBoundVariableForPaint: (p, f, v) => ({ ...p, boundVariables: { [f]: { id: v.id } } }),
    },
  };
  function mk(type) { const n = new N(type); figma.currentPage.appendChild(n); return n; }
  figma.page = (prefix) => pages.find((p) => p.name.startsWith(prefix));
  return figma;
}
