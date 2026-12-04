// CSS tokens as Chrome reads them (CSS Syntax Level 3, section 4), each with where it starts and
// ends in the text, so the text can be copied back unchanged around the few tokens that are
// rewritten. Names, strings and addresses come decoded: escapes resolved, as the browser uses them.

export type CssTokenType =
  | 'whitespace'
  | 'comment'
  | 'string'
  | 'bad-string'
  | 'url'
  | 'bad-url'
  | 'function'
  | 'ident'
  | 'at-keyword'
  | 'hash'
  | 'number'
  | 'delim'
  | 'cdo'
  | 'cdc'
  | '('
  | ')'
  | '['
  | ']'
  | '{'
  | '}'
  | ','
  | ':'
  | ';';

export interface CssToken {
  type: CssTokenType;
  start: number;
  end: number;
  /** Decoded: the name of an ident, function, at-keyword or hash, the text of a string, the address of a url. */
  value: string;
  /** A string or url the end of the text closed, with no quote or ")" of its own. */
  open?: boolean;
}

const isNewline = (c: string | undefined) => c === '\n' || c === '\r' || c === '\f';
const isSpace = (c: string | undefined) => c === ' ' || c === '\t' || isNewline(c);
const isHex = (c: string | undefined) => !!c && /[0-9a-fA-F]/.test(c);
const isDigit = (c: string | undefined) => !!c && c >= '0' && c <= '9';
/** A letter, _, or anything past ASCII (a NUL reads as U+FFFD, which is past ASCII too). */
const isNameStart = (c: string | undefined) => !!c && (/[a-zA-Z_]/.test(c) || c.charCodeAt(0) >= 0x80 || c === '\0');
const isName = (c: string | undefined) => isNameStart(c) || isDigit(c) || c === '-';
/** A code point an unquoted address may not hold (a NUL reads as U+FFFD, which it may). */
const nonPrintable = (c: string) => /[\u0001-\u0008\u000b\u000e-\u001f\u007f]/.test(c);

export function tokenizeCss(css: string): CssToken[] {
  const tokens: CssToken[] = [];
  let p = 0;

  /** The length of the line break at i: CR LF is one. */
  const newlineLength = (i: number) => (css[i] === '\r' && css[i + 1] === '\n' ? 2 : 1);
  /** A backslash that starts an escape (not one before a line break). */
  const validEscape = (i: number) => css[i] === '\\' && !isNewline(css[i + 1]);
  const startsIdent = (i: number) => {
    if (css[i] === '-') return isNameStart(css[i + 1]) || css[i + 1] === '-' || validEscape(i + 1);
    if (isNameStart(css[i])) return true;
    return validEscape(i);
  };
  const startsNumber = (i: number) => {
    const c = css[i];
    if (c === '+' || c === '-') return isDigit(css[i + 1]) || (css[i + 1] === '.' && isDigit(css[i + 2]));
    if (c === '.') return isDigit(css[i + 1]);
    return isDigit(c);
  };
  /** The escape after the backslash at p (p moves past it); its code point. */
  const consumeEscape = (): string => {
    p++; // the backslash
    if (p >= css.length) return '�';
    if (isHex(css[p])) {
      let hex = '';
      while (hex.length < 6 && isHex(css[p])) hex += css[p++];
      if (isSpace(css[p])) p += newlineLength(p);
      const cp = parseInt(hex, 16);
      return cp === 0 || (cp >= 0xd800 && cp <= 0xdfff) || cp > 0x10ffff ? '�' : String.fromCodePoint(cp);
    }
    const cp = css.codePointAt(p)!;
    const ch = String.fromCodePoint(cp);
    p += ch.length;
    return ch === '\0' ? '�' : ch;
  };
  const consumeName = (): string => {
    let name = '';
    for (;;) {
      if (isName(css[p])) name += css[p++] === '\0' ? '�' : css[p - 1];
      else if (validEscape(p)) name += consumeEscape();
      else return name;
    }
  };
  const consumeNumber = () => {
    if (css[p] === '+' || css[p] === '-') p++;
    while (isDigit(css[p])) p++;
    if (css[p] === '.' && isDigit(css[p + 1])) {
      p++;
      while (isDigit(css[p])) p++;
    }
    if ((css[p] === 'e' || css[p] === 'E') && (isDigit(css[p + 1]) || ((css[p + 1] === '+' || css[p + 1] === '-') && isDigit(css[p + 2])))) {
      p += 2;
      while (isDigit(css[p])) p++;
    }
  };
  /** The rest of a broken url, up to its ")" (an escaped one aside). */
  const consumeBadUrlRemnants = () => {
    while (p < css.length) {
      if (css[p] === ')') {
        p++;
        return;
      }
      if (validEscape(p)) consumeEscape();
      else p++;
    }
  };
  /** An unquoted url, after "url(". */
  const consumeUrl = (start: number): CssToken => {
    let value = '';
    while (isSpace(css[p])) p++;
    for (;;) {
      const c = css[p];
      if (c === undefined) return { type: 'url', start, end: p, value, open: true };
      if (c === ')') return { type: 'url', start, end: ++p, value };
      if (isSpace(c)) {
        while (isSpace(css[p])) p++;
        if (css[p] === ')' || p >= css.length) continue;
        consumeBadUrlRemnants();
        return { type: 'bad-url', start, end: p, value: '' };
      }
      if (c === '\0') {
        value += '\uFFFD';
        p++;
        continue;
      }
      if (c === '"' || c === "'" || c === '(' || nonPrintable(c)) {
        consumeBadUrlRemnants();
        return { type: 'bad-url', start, end: p, value: '' };
      }
      if (c === '\\') {
        if (validEscape(p)) {
          value += consumeEscape();
          continue;
        }
        consumeBadUrlRemnants();
        return { type: 'bad-url', start, end: p, value: '' };
      }
      value += c;
      p++;
    }
  };
  const consumeString = (start: number): CssToken => {
    const quote = css[p++];
    let value = '';
    for (;;) {
      const c = css[p];
      // The end of the text closes a string as its quote does.
      if (c === undefined) return { type: 'string', start, end: p, value, open: true };
      if (c === quote) return { type: 'string', start, end: ++p, value };
      // A line break leaves it unclosed and unused; the break itself is not part of it.
      if (isNewline(c)) return { type: 'bad-string', start, end: p, value: '' };
      if (c === '\\') {
        if (p + 1 >= css.length) p++;
        else if (isNewline(css[p + 1])) p += 1 + newlineLength(p + 1);
        else value += consumeEscape();
        continue;
      }
      value += c === '\0' ? '�' : c;
      p++;
    }
  };
  const consumeIdentLike = (start: number): CssToken => {
    const name = consumeName();
    if (name.toLowerCase() === 'url' && css[p] === '(') {
      p++;
      // A quote after the bracket (and spaces) makes it a url() function holding a string.
      let q = p;
      while (isSpace(css[q])) q++;
      if (css[q] === '"' || css[q] === "'") return { type: 'function', start, end: p, value: name };
      return consumeUrl(start);
    }
    if (css[p] === '(') return { type: 'function', start, end: ++p, value: name };
    return { type: 'ident', start, end: p, value: name };
  };
  const consumeNumeric = (start: number): CssToken => {
    consumeNumber();
    if (startsIdent(p)) consumeName();
    else if (css[p] === '%') p++;
    return { type: 'number', start, end: p, value: '' };
  };

  while (p < css.length) {
    const start = p;
    const c = css[p]!;
    let token: CssToken;
    if (c === '/' && css[p + 1] === '*') {
      const close = css.indexOf('*/', p + 2);
      p = close < 0 ? css.length : close + 2;
      token = { type: 'comment', start, end: p, value: '' };
    } else if (isSpace(c)) {
      while (isSpace(css[p])) p++;
      token = { type: 'whitespace', start, end: p, value: '' };
    } else if (c === '"' || c === "'") {
      token = consumeString(start);
    } else if (c === '#') {
      p++;
      if (isName(css[p]) || validEscape(p)) token = { type: 'hash', start, end: start, value: consumeName() };
      else token = { type: 'delim', start, end: p, value: c };
      token.end = p;
    } else if (c === '(' || c === ')' || c === '[' || c === ']' || c === '{' || c === '}' || c === ',' || c === ':' || c === ';') {
      p++;
      token = { type: c, start, end: p, value: c };
    } else if (c === '+' || c === '.') {
      if (startsNumber(p)) token = consumeNumeric(start);
      else token = { type: 'delim', start, end: ++p, value: c };
    } else if (c === '-') {
      if (startsNumber(p)) token = consumeNumeric(start);
      else if (css.startsWith('-->', p)) token = { type: 'cdc', start, end: (p += 3), value: '' };
      else if (startsIdent(p)) token = consumeIdentLike(start);
      else token = { type: 'delim', start, end: ++p, value: c };
    } else if (c === '<' && css.startsWith('<!--', p)) {
      token = { type: 'cdo', start, end: (p += 4), value: '' };
    } else if (c === '@') {
      p++;
      if (startsIdent(p)) token = { type: 'at-keyword', start, end: start, value: consumeName() };
      else token = { type: 'delim', start, end: p, value: c };
      token.end = p;
    } else if (c === '\\') {
      if (validEscape(p)) token = consumeIdentLike(start);
      else token = { type: 'delim', start, end: ++p, value: c };
    } else if (isDigit(c)) {
      token = consumeNumeric(start);
    } else if (isNameStart(c)) {
      token = consumeIdentLike(start);
    } else {
      const ch = String.fromCodePoint(css.codePointAt(p)!);
      p += ch.length;
      token = { type: 'delim', start, end: p, value: ch };
    }
    // Every token takes at least one character, so the loop always ends.
    if (p <= start) token.end = p = start + 1;
    tokens.push(token);
  }
  return tokens;
}
