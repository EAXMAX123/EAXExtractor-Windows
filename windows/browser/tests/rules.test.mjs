import test from 'node:test';
import assert from 'node:assert/strict';
import { eligible, handoff, downloadName } from '../extension/rules.js';

const item={id:11,url:'https://files.example.org/big.zip',filename:'C:\\Downloads\\big.zip',state:'in_progress',danger:'safe',totalBytes:2048000};
const seen={publicGet:true,time:Date.now()};
test('only observed public GET files pass user rules',()=>{
  const prefs={enabled:true,types:'zip',minMiB:1};
  assert.ok(eligible(item,seen,prefs));
  for(const p of [{enabled:false},{excluded:'example.org'},{types:'mp4'},{minMiB:4},{bypassUntil:Date.now()+10000}]) assert.equal(eligible(item,seen,{...prefs,...p}),false);
  for(const i of [{incognito:true},{state:'complete'},{danger:'dangerous'},{byExtensionId:'other'}])assert.equal(eligible({...item,...i},seen,prefs),false);
  assert.equal(eligible(item,{...seen,publicGet:false},prefs),false);
});
for(const result of ['ok','rejected','offline']){
  test('handoff '+result,async()=>{
    let paused=false,state='in_progress';const calls=[];
    const downloads={pause:async()=>{paused=true;calls.push('pause');},search:async()=>[{paused,state}],cancel:async()=>{state='interrupted';calls.push('cancel');},resume:async()=>{paused=false;calls.push('resume');}};
    const send=async m=>{assert.equal(m.name,'big.zip');calls.push('send');if(result==='offline')throw Error('offline');return {ok:result==='ok'};};
    await handoff(item,send,downloads).catch(()=>{});
    assert.deepEqual(calls,['pause','send',result==='ok'?'cancel':'resume']);
  });
}

test('suggested name is available before Chromium assigns a download path',()=>{
  const pending={...item,filename:'',url:'https://example.org/asset?id=12'};
  assert.equal(downloadName(pending,"attachment; filename*=UTF-8''%E8%A7%86%E9%A2%91.mp4"),'视频.mp4');
  assert.equal(downloadName(pending,'attachment; filename="sample.zip"'),'sample.zip');
  assert.equal(downloadName({...item,filename:''}),'big.zip');
});
