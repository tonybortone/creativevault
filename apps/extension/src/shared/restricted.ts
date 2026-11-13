// Pages Chrome does not let extensions read. The popup shows the
// "This page can't be captured" state for these.

const BLOCKED_PROTOCOLS = new Set([
  'chrome:',
  'chrome-extension:',
  'chrome-search:',
  'chrome-untrusted:',
  'devtools:',
  'edge:',
  'about:',
  'view-source:',
  'data:',
  'blob:',
  'javascript:',
]);

const STORE_HOSTS = new Set(['chromewebstore.google.com', 'microsoftedge.microsoft.com']);

export interface RestrictedInfo {
  title: string;
  detail: string;
}

export function restrictedReason(url: string | undefined, fileAccess = false): RestrictedInfo | null {
  if (!url) return { title: 'This tab has no page yet', detail: 'Open a website first, then try again.' };
  let u: URL;
  try {
    u = new URL(url);
  } catch {
    return { title: 'This page can’t be captured', detail: 'Open a normal website and try again.' };
  }
  if (BLOCKED_PROTOCOLS.has(u.protocol)) {
    return {
      title: 'This page can’t be captured',
      detail: 'Chrome doesn’t let extensions read its own pages, like Settings and the Web Store.',
    };
  }
  if (STORE_HOSTS.has(u.hostname) || (u.hostname === 'chrome.google.com' && u.pathname.startsWith('/webstore'))) {
    return {
      title: 'This page can’t be captured',
      detail: 'Chrome doesn’t let extensions read its own pages, like Settings and the Web Store.',
    };
  }
  if (u.protocol === 'file:' && !fileAccess) {
    return {
      title: 'Files on your Mac need one more step',
      detail: 'Turn on “Allow access to file URLs” for CreativeVault in Chrome’s extension settings.',
    };
  }
  if (/\.pdf($|[?#])/i.test(u.pathname)) {
    return { title: 'PDFs can’t be captured', detail: 'Chrome shows PDFs in its own viewer, which extensions can’t read.' };
  }
  if (u.protocol !== 'http:' && u.protocol !== 'https:' && u.protocol !== 'file:') {
    return { title: 'This page can’t be captured', detail: 'Open a normal website and try again.' };
  }
  return null;
}
