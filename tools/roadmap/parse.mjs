// Zero-dependency TOML subset parser and schema validator for docs/roadmap.toml.
import { readFileSync } from 'node:fs';

export const VALID_STAGES = [
  'raw_idea',
  'ideation',
  'architecture',
  'ready',
  'in_progress',
  'beta',
  'shipped',
];

export const STAGE_LABELS = {
  raw_idea: 'Raw Idea',
  ideation: 'Ideation',
  architecture: 'Architecture',
  ready: 'Ready',
  in_progress: 'In Progress',
  beta: 'Beta',
  shipped: 'Shipped',
};

export const CATEGORIES = ['ui', 'architecture', 'backend', 'bugs', 'deployment', 'feature'];

export const CATEGORY_LABELS = {
  ui: 'UI',
  architecture: 'Architecture',
  backend: 'Backend',
  bugs: 'Bugs',
  deployment: 'Deployment',
  feature: 'Feature',
};

const REQUIRED_STRING_FIELDS = ['id', 'title'];
const REQUIRED_ARRAY_FIELDS = ['covers', 'built', 'needed', 'decisions'];
const OPTIONAL_STRING_FIELDS = ['figma', 'notes', 'context'];
const ALLOWED_KEYS = new Set([
  ...REQUIRED_STRING_FIELDS,
  'stage',
  'category',
  ...REQUIRED_ARRAY_FIELDS,
  ...OPTIONAL_STRING_FIELDS,
  'specs',
]);
const ID_RE = /^[a-z0-9]+(?:-[a-z0-9]+)*$/;

// A spec path must be repo-relative and tracked: no absolute or file:// paths, no '..', nothing under bugs/.
export function specPathProblem(p) {
  if (typeof p !== 'string' || p.trim().length === 0) return 'must be a non-empty string';
  if (p.startsWith('/') || /^[A-Za-z]:[\\/]/.test(p) || /^[a-z]+:\/\//i.test(p)) return 'must be repo-relative (no absolute path or URL)';
  if (p.split(/[\\/]/).includes('..')) return "must not contain '..'";
  if (/^(?:\.\/)?bugs\//.test(p)) return 'must not point into bugs/';
  return null;
}

function lineOf(src, pos) {
  let line = 1;
  for (let i = 0; i < pos; i++) if (src[i] === '\n') line++;
  return line;
}

class TomlParser {
  constructor(src) {
    this.src = src.replace(/\r\n/g, '\n');
    this.i = 0;
  }

  err(msg, pos = this.i) {
    return new Error(`TOML parse error at line ${lineOf(this.src, pos)}: ${msg}`);
  }

  eof() {
    return this.i >= this.src.length;
  }

  peek(n = 0) {
    return this.src[this.i + n];
  }

  skipInlineWs() {
    while (!this.eof() && (this.peek() === ' ' || this.peek() === '\t')) this.i++;
  }

  skipWsAndComments() {
    while (!this.eof()) {
      const c = this.peek();
      if (c === ' ' || c === '\t' || c === '\n') {
        this.i++;
      } else if (c === '#') {
        while (!this.eof() && this.peek() !== '\n') this.i++;
      } else {
        break;
      }
    }
  }

  expectEndOfLine() {
    this.skipInlineWs();
    if (this.eof()) return;
    if (this.peek() === '#') {
      while (!this.eof() && this.peek() !== '\n') this.i++;
    }
    if (!this.eof()) {
      if (this.peek() !== '\n') throw this.err(`unexpected character '${this.peek()}'`);
      this.i++;
    }
  }

  parseKey() {
    this.skipInlineWs();
    const c = this.peek();
    if (c === '"' || c === "'") return this.parseSingleLineString(c);
    const start = this.i;
    while (!this.eof() && /[A-Za-z0-9_-]/.test(this.peek())) this.i++;
    if (this.i === start) throw this.err('expected key');
    return this.src.slice(start, this.i);
  }

  parseBasicEscape() {
    if (this.eof()) throw this.err('unterminated escape sequence');
    const c = this.src[this.i++];
    switch (c) {
      case 'b': return '\b';
      case 't': return '\t';
      case 'n': return '\n';
      case 'f': return '\f';
      case 'r': return '\r';
      case '"': return '"';
      case '\\': return '\\';
      case 'u': {
        const hex = this.src.slice(this.i, this.i + 4);
        if (!/^[0-9A-Fa-f]{4}$/.test(hex)) throw this.err(`invalid \\u escape '${hex}'`);
        this.i += 4;
        return String.fromCharCode(parseInt(hex, 16));
      }
      case 'U': {
        const hex = this.src.slice(this.i, this.i + 8);
        if (!/^[0-9A-Fa-f]{8}$/.test(hex)) throw this.err(`invalid \\U escape '${hex}'`);
        this.i += 8;
        return String.fromCodePoint(parseInt(hex, 16));
      }
      default:
        throw this.err(`unknown escape '\\${c}'`);
    }
  }

  parseSingleLineString(quote) {
    const start = this.i;
    this.i++;
    let out = '';
    while (!this.eof()) {
      const c = this.src[this.i++];
      if (c === quote) return out;
      if (c === '\n') throw this.err('unterminated string', start);
      if (quote === '"' && c === '\\') out += this.parseBasicEscape();
      else out += c;
    }
    throw this.err('unterminated string', start);
  }

  parseMultilineString(quote) {
    const start = this.i;
    const delim = quote.repeat(3);
    this.i += 3;
    if (this.peek() === '\n') this.i++;
    let out = '';
    while (!this.eof()) {
      if (this.src.startsWith(delim, this.i)) {
        this.i += 3;
        return out;
      }
      const c = this.src[this.i++];
      if (quote === '"' && c === '\\') {
        if (this.peek() === '\n' || this.peek() === ' ' || this.peek() === '\t') {
          let j = this.i;
          while (j < this.src.length && (this.src[j] === ' ' || this.src[j] === '\t')) j++;
          if (this.src[j] === '\n') {
            this.i = j + 1;
            while (!this.eof() && /\s/.test(this.peek())) this.i++;
            continue;
          }
        }
        out += this.parseBasicEscape();
      } else {
        out += c;
      }
    }
    throw this.err('unterminated multiline string', start);
  }

  parseString() {
    const q = this.peek();
    if (this.src.startsWith(q.repeat(3), this.i)) return this.parseMultilineString(q);
    return this.parseSingleLineString(q);
  }

  parseArray() {
    const start = this.i;
    this.i++; // '['
    const items = [];
    while (true) {
      this.skipWsAndComments();
      if (this.eof()) throw this.err('unterminated array', start);
      if (this.peek() === ']') {
        this.i++;
        return items;
      }
      items.push(this.parseValue());
      this.skipWsAndComments();
      if (this.eof()) throw this.err('unterminated array', start);
      if (this.peek() === ',') {
        this.i++;
        continue;
      }
      if (this.peek() === ']') {
        this.i++;
        return items;
      }
      throw this.err(`expected ',' or ']' in array, found '${this.peek()}'`);
    }
  }

  parseValue() {
    this.skipInlineWs();
    if (this.eof()) throw this.err('expected value');
    const c = this.peek();
    if (c === '"' || c === "'") return this.parseString();
    if (c === '[') return this.parseArray();
    if (this.src.startsWith('true', this.i) && !/[A-Za-z0-9_-]/.test(this.peek(4) || '')) {
      this.i += 4;
      return true;
    }
    if (this.src.startsWith('false', this.i) && !/[A-Za-z0-9_-]/.test(this.peek(5) || '')) {
      this.i += 5;
      return false;
    }
    const numMatch = this.src.slice(this.i).match(/^[+-]?(?:0|[1-9][0-9_]*)(?=$|[\s,#\]])/);
    if (numMatch) {
      this.i += numMatch[0].length;
      return Number(numMatch[0].replace(/_/g, ''));
    }
    throw this.err(`unsupported or invalid value starting at '${this.src.slice(this.i, this.i + 16)}'`);
  }

  parse() {
    const root = {};
    let current = root;
    while (true) {
      this.skipWsAndComments();
      if (this.eof()) break;
      if (this.peek() === '[') {
        const isArrayTable = this.peek(1) === '[';
        this.i += isArrayTable ? 2 : 1;
        const name = this.parseKey();
        this.skipInlineWs();
        if (isArrayTable) {
          if (!this.src.startsWith(']]', this.i)) throw this.err("expected ']]'");
          this.i += 2;
        } else {
          if (this.peek() !== ']') throw this.err("expected ']'");
          this.i++;
        }
        this.expectEndOfLine();
        if (isArrayTable) {
          if (!Array.isArray(root[name])) root[name] = [];
          const tbl = {};
          root[name].push(tbl);
          current = tbl;
        } else {
          if (!root[name] || typeof root[name] !== 'object' || Array.isArray(root[name])) {
            root[name] = {};
          }
          current = root[name];
        }
        continue;
      }
      const key = this.parseKey();
      this.skipInlineWs();
      if (this.peek() !== '=') throw this.err(`expected '=' after key '${key}'`);
      this.i++;
      const value = this.parseValue();
      this.expectEndOfLine();
      if (Object.hasOwn(current, key)) {
        throw this.err(`duplicate key '${key}'`);
      }
      current[key] = value;
    }
    return root;
  }
}

export function parseRoadmapToml(text) {
  return new TomlParser(text).parse();
}

export function validateRoadmap(data) {
  const errors = [];
  if (!data || typeof data !== 'object' || Array.isArray(data)) {
    return { ok: false, errors: ['roadmap root must be a table'] };
  }
  const extraTop = Object.keys(data).filter((k) => k !== 'features');
  if (extraTop.length) {
    errors.push(`unexpected top-level keys: ${extraTop.join(', ')}`);
  }
  if (!Array.isArray(data.features) || data.features.length === 0) {
    errors.push('features must be a non-empty array of [[features]] tables');
    return { ok: false, errors };
  }

  const seenIds = new Set();
  data.features.forEach((f, idx) => {
    const label = typeof f?.id === 'string' && f.id ? `features[${idx}] (${f.id})` : `features[${idx}]`;
    if (!f || typeof f !== 'object' || Array.isArray(f)) {
      errors.push(`${label}: must be a table`);
      return;
    }
    for (const key of Object.keys(f)) {
      if (!ALLOWED_KEYS.has(key)) errors.push(`${label}: unknown key '${key}'`);
    }
    for (const key of REQUIRED_STRING_FIELDS) {
      if (typeof f[key] !== 'string' || f[key].trim().length === 0) {
        errors.push(`${label}: '${key}' must be a non-empty string`);
      }
    }
    if (typeof f.id === 'string' && f.id) {
      if (!ID_RE.test(f.id)) {
        errors.push(`${label}: 'id' must be kebab-case ([a-z0-9-]+)`);
      }
      if (seenIds.has(f.id)) {
        errors.push(`${label}: duplicate id '${f.id}'`);
      }
      seenIds.add(f.id);
    }
    if (!VALID_STAGES.includes(f.stage)) {
      errors.push(`${label}: invalid stage '${f.stage}' (expected one of: ${VALID_STAGES.join(', ')})`);
    }
    if (!CATEGORIES.includes(f.category)) {
      errors.push(`${label}: invalid category '${f.category}' (expected one of: ${CATEGORIES.join(', ')})`);
    }
    for (const key of REQUIRED_ARRAY_FIELDS) {
      if (!Array.isArray(f[key])) {
        errors.push(`${label}: '${key}' must be an array of strings`);
      } else {
        f[key].forEach((item, j) => {
          if (typeof item !== 'string' || item.trim().length === 0) {
            errors.push(`${label}: '${key}[${j}]' must be a non-empty string`);
          }
        });
      }
    }
    for (const key of OPTIONAL_STRING_FIELDS) {
      if (Object.hasOwn(f, key) && typeof f[key] !== 'string') {
        errors.push(`${label}: optional '${key}' must be a string`);
      }
    }
    if (Object.hasOwn(f, 'specs')) {
      if (!Array.isArray(f.specs)) {
        errors.push(`${label}: optional 'specs' must be an array of strings`);
      } else {
        f.specs.forEach((item, j) => {
          const why = specPathProblem(item);
          if (why) errors.push(`${label}: 'specs[${j}]' ${why}`);
        });
      }
    }
  });

  return { ok: errors.length === 0, errors };
}

export function loadRoadmap(filePath = 'docs/roadmap.toml') {
  const raw = readFileSync(filePath, 'utf8');
  const data = parseRoadmapToml(raw);
  const res = validateRoadmap(data);
  if (!res.ok) {
    throw new Error(`Invalid roadmap ${filePath}:\n- ${res.errors.join('\n- ')}`);
  }
  return data;
}
