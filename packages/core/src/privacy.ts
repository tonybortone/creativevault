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
