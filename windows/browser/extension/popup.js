const $=id=>document.getElementById(id);
const [tab]=await chrome.tabs.query({active:true,currentWindow:true});
const prefs=await chrome.storage.local.get({enabled:false,excluded:'',types:'',minMiB:0});
for (const [key,value] of Object.entries(prefs)) {
  const field=$(key), prop=key==='enabled'?'checked':'value';
  field[prop]=value;
  field.onchange=()=>chrome.storage.local.set({[key]:key==='minMiB'?Math.max(0,Number(field.value)||0):field[prop]});
}
$('skip').onclick=async()=>{await chrome.storage.local.set({bypassUntil:Date.now()+300000});$('status').textContent='已暂停接管 5 分钟';};
async function send(url,name,audio) {
  $('status').textContent='正在等待 EAX 确认…';
  const referer=/^https?:/.test(tab.url||'')?new URL(tab.url).origin+'/':'';
  const result=await chrome.runtime.sendMessage({action:'send',url,name,referer,audio});
  $('status').textContent=result?.ok?'已添加到 EAX 下载记录':(result?.error||'接管失败，请检查浏览器连接设置');
  return result?.ok;
}
function button(text,fn){
  const b=document.createElement('button');b.textContent=text;
  b.onclick=async()=>{b.disabled=true;try{await fn();}catch(e){$('status').textContent=e.message;}finally{b.disabled=false;}};return b;
}
const list=(await chrome.runtime.sendMessage({action:'media',tabId:tab.id})) || [];
const previous=await chrome.storage.session.get('lastError');
if(previous.lastError){$('status').textContent=previous.lastError;await chrome.storage.session.remove('lastError');}
if(!list.length)$('media').textContent='在当前标签页播放视频后，再点开这里。';
for(const item of list){
  const row=document.createElement('div');row.className='row';
  const u=new URL(item.url);const label=document.createElement('span');
  label.textContent=(u.pathname.split('/').pop()||u.host).slice(0,64)+' ';row.append(label);
  const isHls=/mpegurl|\.m3u8(\?|$)/i.test(item.type+' '+item.url);
  if(/dash\+xml|\.mpd(\?|$)/i.test(item.type+' '+item.url)){row.append('DASH 清单');}
  else if(isHls){row.append(button('选择清晰度',async()=>{
    const resp=await fetch(item.url,{credentials:'omit',signal:AbortSignal.timeout(8000)});
    if(!resp.ok || !resp.body)throw Error('网站未提供可读取的播放列表');
    const reader=resp.body.getReader(),decoder=new TextDecoder();let size=0,text='';
    try{while(true){const {done,value}=await reader.read();if(done)break;size+=value.length;if(size>1048576)throw Error('播放列表过大');text+=decoder.decode(value,{stream:true});}}finally{await reader.cancel();}
    if(!text.trimStart().startsWith('#EXTM3U') || /^#EXT-X-(SESSION-)?KEY:(?!METHOD=NONE)/m.test(text))throw Error('播放列表无效或受保护');
    const lines=text.trim().split(/\r?\n/);const variants=[];
    for(let i=0;i<lines.length-1;i++){
      const l=lines[i];if(!l.startsWith('#EXT-X-STREAM-INF:'))continue;
      const next=lines[i+1].trim();if(!next||next.startsWith('#'))continue;
      const target=new URL(next,resp.url);if(!/^https?:$/.test(target.protocol))continue;
      const height=/RESOLUTION=\d+x(\d+)/.exec(l)?.[1];
      const audio=/\bAUDIO="([^"]+)"/.exec(l)?.[1];
      const tracks=lines.filter(x=>audio && x.startsWith('#EXT-X-MEDIA:') && x.includes('TYPE=AUDIO') && x.includes('GROUP-ID="'+audio+'"') && x.includes('URI='));
      const track=tracks.find(x=>x.includes('DEFAULT=YES')) || tracks[0];
      const ref=track && /(?:^|,)URI="([^"]+)"/.exec(track)?.[1];
      const audioUrl=ref?new URL(ref,resp.url):null;
      if(audioUrl && !/^https?:$/.test(audioUrl.protocol))continue;
      variants.push({url:target.href,audio:audioUrl?.href,label:height?height+'p':(Math.round(Number(/\bBANDWIDTH=(\d+)/.exec(l)?.[1]||0)/1000)+' kbps')});
    }
    row.replaceChildren(label);
    if(!variants.length && lines.some(l=>l.startsWith('#EXT-X-STREAM-INF:')))throw Error('该清单使用独立音轨，请在 EAX 内置浏览器选择');
    for(const v of variants.length?variants:[{url:item.url,label:'原始画质'}])row.append(button(v.label,()=>send(v.url,'视频-'+v.label+(v.audio?'.mp4':'.m3u8'),v.audio)));
  }));}else row.append(button('下载',()=>send(item.url)));
  $('media').append(row);
}
$('batch').onclick=async()=>{
  try{
    const [{result}]=await chrome.scripting.executeScript({target:{tabId:tab.id},func:()=>Array.from(new Set(Array.from(document.links,a=>a.href).filter(u=>/^https?:\/\//i.test(u)))).slice(0,200)});
    const box=$('links');box.replaceChildren();const chosen=[];
    for(const url of result){const l=document.createElement('label'),c=document.createElement('input');c.type='checkbox';chosen.push({url,c});l.className='row';l.append(c,document.createTextNode(url));box.append(l);}
    box.prepend(button('下载勾选的链接',async()=>{for(const x of chosen.filter(x=>x.c.checked)){if(!await send(x.url))break;x.c.checked=false;}}));
  }catch(e){$('status').textContent=e.message;}
};
