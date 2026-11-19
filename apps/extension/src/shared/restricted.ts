// Pages Chrome does not let extensions read. The popup shows the
// "This page can't be captured" state for these.

/** Chrome's own pages: no extension may read them. */
const CHROME_PROTOCOLS = new Set(['chrome:', 'chrome-extension:', 'chrome-search:', 'chrome-untrusted:', 'devtools:', 'edge:']);
/** Tabs that show no website: blank, a page's source, inline data. */
const NO_SITE_PROTOCOLS = new Set(['about:', 'view-source:', 'data:', 'blob:', 'javascript:']);

const STORE_HOSTS = new Set(['chromewebstore.google.com', 'microsoftedge.microsoft.com']);

export interface RestrictedInfo {
  title: string;
  detail: string;
}

const CHROME_PAGE: RestrictedInfo = {
  title: 'One of Chrome’s own pages',
  detail: 'Chrome doesn’t let any extension capture New Tab, Settings or the Web Store.',
};

export function restrictedReason(url: string | undefined, fileAccess = false): RestrictedInfo | null {
  // Without the "tabs" permission Chrome hides the address only on its own pages
  // (New Tab above all): every website the person clicks CreativeVault on is shown.
  if (!url) return CHROME_PAGE;
  let u: URL;
  try {
    u = new URL(url);
  } catch {
    return { title: 'This page can’t be captured', detail: 'Open a normal website and try again.' };
  }
  if (CHROME_PROTOCOLS.has(u.protocol)) return CHROME_PAGE;
  if (NO_SITE_PROTOCOLS.has(u.protocol)) {
    return { title: 'No website in this tab', detail: 'This tab shows no website, so there is nothing to capture yet.' };
  }
  if (STORE_HOSTS.has(u.hostname) || (u.hostname === 'chrome.google.com' && u.pathname.startsWith('/webstore'))) {
    return { title: 'The Chrome Web Store', detail: 'Chrome doesn’t let any extension capture the Web Store.' };
  }
  if (u.protocol === 'file:' && !fileAccess) {
    return {
      title: 'Files on your Mac need one more step',
      detail: 'Turn on “Allow access to file URLs” for CreativeVault in its Chrome settings.',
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
