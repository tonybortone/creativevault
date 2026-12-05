// The main site of a host, as the Mac app groups websites (docs/spec.md
// section 4). A port of MainSite.swift; keep the lists in step with it.

const ALIASES: Record<string, string> = {
  'twitter.com': 'x.com',
  'youtu.be': 'youtube.com',
  'threads.com': 'threads.net',
};

const COUNTRY_SECOND_LEVELS = new Set(['ac', 'co', 'com', 'edu', 'gov', 'govt', 'net', 'org', 'mil', 'nic', 'gob', 'ltd', 'plc', 'nhs', 'sch', 'police']);

const TWO_PART_SUFFIXES = new Set(
  `co.uk org.uk ac.uk gov.uk me.uk ltd.uk plc.uk net.uk sch.uk nhs.uk
  com.au net.au org.au edu.au gov.au asn.au id.au
  co.nz net.nz org.nz govt.nz ac.nz geek.nz school.nz
  co.jp ne.jp or.jp ac.jp go.jp ad.jp ed.jp gr.jp lg.jp
  com.br net.br org.br gov.br blog.br art.br
  com.mx org.mx gob.mx edu.mx co.in net.in org.in gov.in ac.in firm.in
  co.za org.za gov.za ac.za web.za
  com.cn net.cn org.cn gov.cn edu.cn
  com.tr net.tr org.tr gov.tr edu.tr
  co.kr or.kr go.kr ac.kr ne.kr re.kr
  com.sg edu.sg gov.sg org.sg com.hk org.hk gov.hk edu.hk net.hk
  com.tw org.tw gov.tw edu.tw idv.tw com.ar gob.ar org.ar
  co.il org.il ac.il gov.il com.my org.my gov.my edu.my
  com.ph gov.ph org.ph com.vn gov.vn edu.vn net.vn
  co.id or.id go.id ac.id web.id co.th or.th go.th ac.th in.th
  com.pk com.eg com.sa com.ng com.co com.pe com.ve com.ua co.ke
  gc.ca ab.ca bc.ca mb.ca nb.ca nf.ca nl.ca ns.ca nt.ca nu.ca
  on.ca pe.ca qc.ca sk.ca yk.ca yt.ca gv.at or.at ac.at co.at`.split(/\s+/),
);

function suffixLength(labels: string[]): number {
  if (labels.length < 3) return 1;
  const tld = labels[labels.length - 1]!;
  const second = labels[labels.length - 2]!;
  if (TWO_PART_SUFFIXES.has(`${second}.${tld}`)) return 2;
  return /^[a-z]{2}$/.test(tld) && COUNTRY_SECOND_LEVELS.has(second) ? 2 : 1;
}

export function mainSite(raw: string): string {
  let host = raw.trim().toLowerCase();
  while (host.endsWith('.')) host = host.slice(0, -1);
  if (!host || /[:[\s/]/.test(host)) return raw;
  const labels = host.split('.');
  if (labels.length < 2 || labels.some((l) => !l)) return raw;
  if (labels.length === 4 && labels.every((l) => /^\d+$/.test(l))) return raw;
  const site = labels.slice(-(suffixLength(labels) + 1)).join('.');
  return ALIASES[site] ?? site;
}
