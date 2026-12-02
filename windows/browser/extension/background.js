import {eligible,handoff} from './rules.js';
const native = data => chrome.runtime.sendNativeMessage('com.eaxmax.extractor',data);
const filter={urls:['http://*/*','https://*/*']};
const requests=new Map(), files=new Map(), media=new Map();
function bounded(map,key,value,max) {
  map.delete(key); map.set(key,value);
  if(map.size>max) map.delete(map.keys().next().value);
}
chrome.webRequest.onBeforeSendHeaders.addListener(e=>{
  const privateRequest=e.requestHeaders.some(h=>/^(authorization|cookie|proxy-authorization|x-api-key|x-auth-token)$/i.test(h.name));
  bounded(requests,e.requestId,e.method==='GET' && !privateRequest,4096);
},filter,['requestHeaders','extraHeaders']);
chrome.webRequest.onHeadersReceived.addListener(e=>{
  if(e.statusCode<200 || e.statusCode>=300 || e.incognito) return;
  const type=e.responseHeaders.find(h=>h.name.toLowerCase()==='content-type')?.value || '';
  const publicGet=requests.get(e.requestId)===true && !/text\/html/i.test(type);
  const disposition=e.responseHeaders.find(h=>h.name.toLowerCase()==='content-disposition')?.value || '';
  bounded(files,e.url,{publicGet,disposition,time:Date.now()},1024);
  if(e.tabId<0 || e.method!=='GET' || !/^(video|audio)\/|mpegurl|dash\+xml/i.test(type) &&
      !/\.(mp4|webm|m3u8|mpd|m4a|mp3)([?#]|$)/i.test(e.url)) return;
  const list=media.get(e.tabId) || [];
  if(!list.some(m=>m.url===e.url)) {
    list.push({url:e.url,type:type.split(';')[0]}); bounded(media,e.tabId,list.slice(-100),64);chrome.storage.session.set({['media-'+e.tabId]:list.slice(-100)}).catch(()=>{});
    chrome.action.setBadgeText({tabId:e.tabId,text:String(Math.min(list.length,100))}).catch(()=>{});
  }
},filter,['responseHeaders']);
chrome.tabs.onUpdated.addListener((id,change)=>{if(change.status==='loading'){media.delete(id);chrome.storage.session.remove('media-'+id);chrome.action.setBadgeText({tabId:id,text:''}).catch(()=>{});}});
chrome.tabs.onRemoved.addListener(id=>{media.delete(id);chrome.storage.session.remove('media-'+id);});
chrome.downloads.onCreated.addListener(async item=>{
  try{
    const prefs=await chrome.storage.local.get({enabled:false,excluded:'',types:'',minMiB:0,bypassUntil:0});
    const observed=files.get(item.finalUrl || item.url);
    if(eligible(item,observed,prefs)) await handoff(item,native,chrome.downloads,observed.disposition);
  }catch{/* Chromium retains or resumes the download when the host is unavailable. */}
});
chrome.runtime.onInstalled.addListener(()=>chrome.contextMenus.create({id:'eax',title:'用 EAX提取器下载链接',contexts:['link'],targetUrlPatterns:filter.urls}));
chrome.contextMenus.onClicked.addListener(async(info,tab)=>{
  if(info.menuItemId==='eax'){
    try {
      const r=await native({url:info.linkUrl,name:basename(info.linkUrl)});
      if(!r?.ok)throw Error(r?.error || '无法添加任务');
    }catch(e){await chrome.storage.session.set({lastError:String(e.message)});if(tab?.id)chrome.action.setBadgeText({tabId:tab.id,text:'!'});}
  }
});
function basename(url){try{return decodeURIComponent(new URL(url).pathname.split('/').pop() || 'download');}catch{return 'download';}}
chrome.runtime.onMessage.addListener((m,s,reply)=>{
  if (s.id!==chrome.runtime.id || s.url?.split('?')[0]!==chrome.runtime.getURL('popup.html')) return;
  if(m.action==='media'){const key='media-'+m.tabId;chrome.storage.session.get(key).then(v=>reply(media.get(m.tabId)||v[key]||[]),()=>reply([]));return true;}
  if(m.action==='send'){
    native({url:m.url,name:m.name||basename(m.url),referer:m.referer||'',audio:m.audio||''})
      .then(reply,e=>reply({ok:false,error:e.message}));
    return true;
  }
});
