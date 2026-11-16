// Keeps secrets out of saves. A saved URL or attribute goes into save.json
// and code/index.html, and from there to AI apps through Copy for AI, so
// magic links, signed URLs and tokens must not travel with it.

/** Query parameter names that carry a secret or a signature. */
function secretParam(name: string): boolean {
  const n = name.toLowerCase();
  if (/^x-(amz|goog)-/.test(n)) return true;
  if (/token|secret|passw|signature|session|credential|hmac/.test(n)) return true;
  // Whole words only, so "keyword", "codec" or "statement" stay.
  return /(^|[_.-])(key|apikey|sig|auth|code|state|jwt|expires|otp|pwd|pass|sid|ticket|nonce|email)$/.test(n);
}

/**
 * Drops query parameters that look secret or signed, and a fragment that
 * holds parameters (OAuth puts #access_token=... there). A plain anchor such
 * as #pricing stays. Text that is not an http(s) URL comes back as it was.
 */
export function scrubUrl(value: string): string {
  let url: URL;
  try {
    url = new URL(value);
  } catch {
    return value;
  }
  if (url.protocol !== 'http:' && url.protocol !== 'https:') return value;
  let changed = false;
  for (const name of [...new Set(url.searchParams.keys())]) {
    if (secretParam(name)) {
      url.searchParams.delete(name);
      changed = true;
    }
  }
  if (url.hash.includes('=')) {
    url.hash = '';
    changed = true;
  }
  if (!changed) return value;
  // URL keeps a bare "?" after the last parameter goes; drop it.
  return url.href.replace(/\?(?=#|$)/, '');
}

/** data-* attribute names that hold secrets by name. */
export function secretAttributeName(name: string): boolean {
  return /csrf|xsrf|token|secret|passw|session|auth|api[-_]?key|signature/i.test(name);
}

/** Values that look like a JWT, an email address or a long random key. */
export function secretValue(value: string): boolean {
  const v = value.trim();
  if (!v) return false;
  if (/^eyJ[\w-]{4,}\.[\w-]{4,}\.[\w-]*$/.test(v)) return true;
  if (/^[^\s@]+@[^\s@]+\.[a-z]{2,}$/i.test(v)) return true;
  // 24 or more characters of one unbroken token with letters and digits mixed.
  return v.length >= 24 && /^[A-Za-z0-9+/_=-]+$/.test(v) && /[A-Za-z]/.test(v) && /\d/.test(v) && !/^[a-z]+(-[a-z0-9]+)+$/.test(v);
}

/**
 * Keys and passwords in prompt and code text (save-kinds 1.5.5): OpenAI and
 * Anthropic keys, GitHub, AWS, Slack and Google keys, private key blocks,
 * JWTs, and a quoted value of 12 characters or more set to api_key, apiKey,
 * secret, token, password or passwd. The text on disk stays as written; Copy
 * for AI and drags mask them.
 */
const SECRET_PATTERNS: RegExp[] = [
  /sk-[A-Za-z0-9_-]{20,}/g,
  /ghp_[A-Za-z0-9]{36}/g,
  /github_pat_[A-Za-z0-9_]{20,}/g,
  /AKIA[A-Z0-9]{16}/g,
  /xox[abposr]-[A-Za-z0-9-]{10,}/g,
  /AIza[A-Za-z0-9_-]{35}/g,
  /-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z ]*PRIVATE KEY-----/g,
  /eyJ[A-Za-z0-9_-]{4,}\.[A-Za-z0-9_-]{4,}\.[A-Za-z0-9_-]+/g,
];
const SECRET_ASSIGNMENT = /\b(?:api_key|apiKey|secret|token|password|passwd)\s*[=:]\s*(["'])([^"'\n]{12,})\1/g;

/** Where secrets are in a text, as [start, end) pairs in order, merged where they touch. */
export function secretSpans(text: string): [number, number][] {
  const spans: [number, number][] = [];
  for (const re of SECRET_PATTERNS) for (const m of text.matchAll(re)) spans.push([m.index!, m.index! + m[0].length]);
  for (const m of text.matchAll(SECRET_ASSIGNMENT)) {
    const start = m.index! + m[0].indexOf(m[1]!) + 1;
    spans.push([start, start + m[2]!.length]);
  }
  spans.sort((a, b) => a[0] - b[0]);
  const merged: [number, number][] = [];
  for (const span of spans) {
    const last = merged[merged.length - 1];
    if (last && span[0] <= last[1]) last[1] = Math.max(last[1], span[1]);
    else merged.push([...span]);
  }
  return merged;
}

/** The text with every secret replaced by [secret removed]. */
export function maskSecrets(text: string): string {
  let out = '';
  let at = 0;
  for (const [start, end] of secretSpans(text)) {
    out += `${text.slice(at, start)}[secret removed]`;
    at = end;
  }
  return out + text.slice(at);
}
