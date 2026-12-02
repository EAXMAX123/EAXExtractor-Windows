export function downloadName(item, disposition = '') {
  if (item.filename) return item.filename.split(/[\\/]/).pop();
  const extended = /(?:^|;)\s*filename\*=UTF-8''([^;]+)/i.exec(disposition);
  if (extended) { try { return decodeURIComponent(extended[1].trim()); } catch {} }
  const plain=/(?:^|;)\s*filename=(?:"([^"]+)"|([^;]+))/i.exec(disposition);
  if (plain) return (plain[1] || plain[2]).trim();
  const leaf=new URL(item.finalUrl || item.url).pathname.split('/').pop();
  try {return decodeURIComponent(leaf || 'download');}catch{return leaf || 'download';}
}

export function eligible(item, request, prefs) {
  if (!prefs.enabled || !request || !request.publicGet || item.incognito || item.byExtensionId ||
      item.state !== 'in_progress' || item.paused || (item.danger && item.danger !== 'safe')) return false;
  if (Date.now()-request.time > 60000 || prefs.bypassUntil > Date.now()) return false;
  const url=new URL(item.finalUrl || item.url);
  if (!['http:', 'https:'].includes(url.protocol) || url.username || url.password) return false;
  const domains=(prefs.excluded || '').toLowerCase().split(/[\s,，]+/).filter(Boolean);
  if (domains.some(d => url.hostname===d || url.hostname.endsWith('.'+d))) return false;
  const types=(prefs.types || '').toLowerCase().split(/[\s,，]+/).filter(Boolean);
  const filename=downloadName(item,request.disposition);
  if (types.length && !types.some(t => filename.toLowerCase().endsWith('.'+t.replace(/^\./,'')))) return false;
  return !(prefs.minMiB>0 && item.totalBytes < prefs.minMiB*1048576);
}

export async function handoff(item, send, downloads, disposition) {
  await downloads.pause(item.id);
  try {
    const [current]=await downloads.search({id:item.id});
    if (!current?.paused || current.state!=='in_progress') return false;
    const reply=await send({url:item.finalUrl || item.url,name:downloadName(item,disposition)});
    if (reply?.ok) { await downloads.cancel(item.id); return true; }
    return false;
  } finally {
    const [current]=await downloads.search({id:item.id});
    if (current?.paused && current.state==='in_progress') await downloads.resume(item.id);
  }
}
