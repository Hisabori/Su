(() => {
let token=null,session=null,view=null,cursor=null,busy=false,loadedRows=[],serviceLogs=[],requestSummary=null,requestLevel='';
const $=id=>document.getElementById(id),message=text=>{$('message').textContent=text;};
const kindLabels={password_login:'비밀번호 로그인',session_open:'앱 진입'};
const authLabels={admin:'관리자 인증',member:'근로자 인증',public:'공개 엔드포인트',anonymous:'미인증 요청'};
const clientLabels={web:'웹',ios:'iOS',android:'Android',desktop:'데스크톱',cli:'CLI'};
const sourceLabels={operator:'운영자 CLI 고정',admin:'관리자 설정',environment:'환경변수 기본값'};
function pushLog(action,level,summary,ms){
 serviceLogs.unshift({at:new Date().toISOString(),action,level,summary,ms});
 if(serviceLogs.length>100)serviceLogs.length=100;
}
function clear(){token=null;session=null;view=null;cursor=null;loadedRows=[];serviceLogs=[];requestSummary=null;requestLevel='';$('items').replaceChildren();$('route-summary').replaceChildren();$('route-summary').hidden=true;$('request-level-filter').hidden=true;$('list-filter').value='';$('list-controls').hidden=true;$('more').hidden=true;$('storage-status').textContent='';$('password').value='';$('dashboard').hidden=true;$('login').hidden=false;}
async function request(action,data={}){
 const started=Date.now(),controller=new AbortController(),timer=setTimeout(()=>controller.abort(),25000);
 try{
  const response=await fetch('api/community',{method:'POST',cache:'no-store',credentials:'omit',signal:controller.signal,headers:{'Content-Type':'application/json',...(token?{'Authorization':'Bearer '+token,'X-Community-Session':session}:{})},body:JSON.stringify({action,...data})});
  const result=await response.json();
  const ms=Date.now()-started;
  if(!response.ok){
   pushLog(action,'error',`HTTP ${response.status}`,ms);
   if(response.status===401)clear();
   throw Error(typeof result.message==='string'?result.message:'요청을 처리하지 못했습니다.');
  }
  pushLog(action,'info',`정상 (${ms}ms)`,ms);
  return result;
 }catch(e){
  if(e.name==='AbortError')pushLog(action,'warning','응답 시간 초과',Date.now()-started);
  throw e;
 }finally{clearTimeout(timer);}
}
async function run(task){if(busy)return;busy=true;document.querySelectorAll('button').forEach(b=>b.disabled=true);try{await task();}catch(e){message(e.name==='AbortError'?'서버 응답이 지연되었습니다. 다시 확인해 주세요.':e.message);}finally{busy=false;document.querySelectorAll('button').forEach(b=>b.disabled=false);}}
async function refresh(){
 const state=await request('pwa_admin_status');
 $('availability').textContent=state.active?'현재 점검 모드입니다.':'현재 정상 운영 중입니다.';
 const backend=state.storageBackend==='supabase'?'Supabase KV':'Vercel Blob';
 const source=sourceLabels[state.source]||'기본 설정';
 $('storage-status').textContent=`저장소: ${backend} · 점검 제어 기준: ${source}`;
}
$('login-form').addEventListener('submit',event=>{event.preventDefault();run(async()=>{
 const password=$('password').value;$('password').value='';
 const digest=await crypto.subtle.digest('SHA-256',new TextEncoder().encode(password));
 const encoded=Array.from(new Uint8Array(digest),b=>b.toString(16).padStart(2,'0')).join('');
 const result=await request('login',{username:'cesco31',password:encoded,client:'web'});
 if(Number(result.ret)!==1){clear();throw Error('관리자 로그인에 실패했습니다. 계정 상태와 비밀번호를 확인해 주세요.');}
 if(result.community_session_error_code==='SESSION_STORAGE_UNAVAILABLE'){clear();throw Error('계정 인증은 완료됐지만 서버 저장소 오류로 관리 세션을 만들지 못했습니다. 저장소 상태 복구 후 다시 로그인해 주세요.');}
 if(result.pwa_admin!==true||typeof result.community_session!=='string'){clear();throw Error('관리 권한 또는 관리 세션을 확인하지 못했습니다. 관리자에게 문의해 주세요.');}
 token=result.access_token??result.jwt_access_token;session=result.community_session;
 try{await refresh();}catch(e){clear();throw e;}
 $('login').hidden=true;$('dashboard').hidden=false;message('관리자로 로그인했습니다.');
 });});
$('logout').addEventListener('click',()=>{clear();message('관리페이지에서 로그아웃했습니다. 근로자 앱의 로그인은 변경하지 않았습니다.');});
$('refresh-status').addEventListener('click',()=>run(refresh));
for(const [id,active] of [['maintenance-on',true],['maintenance-off',false]])$(id).addEventListener('click',()=>{
 if(!confirm(active?'새 접속을 점검 안내로 전환할까요?':'점검을 종료하고 새 접속을 허용할까요?'))return;
 run(async()=>{await request('pwa_admin_maintenance',{active});await refresh();message('점검 상태를 저장했습니다.');});
});
function text(parent,tag,value,cls){const node=document.createElement(tag);if(cls)node.className=cls;node.textContent=value??'';parent.append(node);return node;}
function action(parent,label,fn){const button=text(parent,'button',label);button.type='button';button.addEventListener('click',()=>run(fn));}
function matchesFilter(row,q){
 if(!q)return true;
 const hay=[row.name,row.user_name,row.user_id,row.kind,row.client,row.platform,row.os,row.browser,row.at,row.title,row.body,row.author,row.id,row.postId,row.reason,row.reporter,row.action,row.level,row.summary,row.method,row.route,row.status,row.error_code,row.trace].filter(v=>v!=null).join(' ').toLowerCase();
 return hay.includes(q);
}
function renderRouteSummary(){
 const box=$('route-summary');
 box.replaceChildren();
 if(view!=='requests'||!requestSummary){box.hidden=true;return;}
 const sb=requestSummary.status_buckets;
 if(sb){
  text(box,'span',`2xx ${sb.ok_2xx??0} · 4xx ${sb.client_4xx??0} · 5xx ${sb.server_5xx??0}${sb.network_err?` · 연결실패 ${sb.network_err}`:''}`,'pill');
 }
 if(requestSummary.p95_duration_ms!=null){
  text(box,'span',`P95 ${requestSummary.p95_duration_ms}ms`,'pill');
 }
 for(const err of (requestSummary.top_errors||[])){
  text(box,'span',`${err.code} ${err.count}건`,'pill');
 }
 const routes=requestSummary.by_route?Object.entries(requestSummary.by_route):[];
 for(const [rt,st] of routes){
  const label=`${rt} ${st.count}건${st.errors>0?` (오류 ${st.errors})`:''}${st.avg_duration_ms!=null?` · 평균 ${st.avg_duration_ms}ms`:''}${st.max_duration_ms!=null&&st.max_duration_ms>(st.avg_duration_ms||0)?` (최대 ${st.max_duration_ms}ms)`:''}`;
  text(box,'span',label,'pill');
 }
 box.hidden=!box.childNodes.length;
}
function syncLevelButtons(){
 document.querySelectorAll('[data-req-level]').forEach(btn=>{
  btn.classList.toggle('secondary',(btn.dataset.reqLevel||'')!==requestLevel);
 });
}
function renderItems(){
 $('items').replaceChildren();
 $('request-level-filter').hidden=view!=='requests';
 syncLevelButtons();
 renderRouteSummary();
 const q=($('list-filter').value||'').trim().toLowerCase();
 const rows=loadedRows.filter(r=>matchesFilter(r,q));
 const summaryTail=view==='requests'&&requestSummary?` · 누적 ${requestSummary.total}건${requestSummary.avg_duration_ms!=null?` · 평균 ${requestSummary.avg_duration_ms}ms`:''}${requestSummary.max_duration_ms!=null?` · 최대 ${requestSummary.max_duration_ms}ms`:''}${requestSummary.slow_requests>0?` · 지연 ${requestSummary.slow_requests}건`:''}`:'';
 $('list-count').textContent=(q?`${rows.length} / ${loadedRows.length}건`:`${loadedRows.length}건`)+summaryTail;
 if(!rows.length){text($('items'),'p',loadedRows.length?'검색 조건과 일치하는 항목이 없습니다.':'표시할 기록이 없습니다.');return;}
 const fragment=document.createDocumentFragment();
 for(const row of rows){
  const card=document.createElement('article');fragment.append(card);
  if(view==='access'){
   const badges=document.createElement('div');card.append(badges);
   if(row.kind)text(badges,'span',kindLabels[row.kind]||row.kind,'pill');
   if(row.user_id!=null)text(badges,'span',`UID ${row.user_id}`,'pill');
   text(card,'strong',row.name??row.user_name??('사용자 '+row.user_id));
   text(card,'p',row.at??'','detail');
   const meta=[row.kind,row.client??row.platform,row.os&&row.os!=='unknown'?row.os:null,row.browser&&row.browser!=='other'?row.browser:null].filter((v,i,a)=>v&&a.indexOf(v)===i);
   text(card,'p',meta.join(' · '));
  }
  if(view==='posts'){
   if(row.pinned||row.hidden||row.hasImage||row.updatedAt){
    const badges=document.createElement('div');card.append(badges);
    if(row.pinned)text(badges,'span','공지','pill');
    if(row.hidden)text(badges,'span','숨김','pill');
    if(row.hasImage)text(badges,'span','사진 첨부','pill');
    if(row.updatedAt)text(badges,'span','수정됨','pill');
   }
   text(card,'h3',row.title);text(card,'p',row.body);text(card,'p',row.author,'detail');
   for(const [label,kind,enabled] of [['숨기기','hide',true],['숨김 해제','hide',false],['공지 고정','pin',true],['고정 해제','pin',false]]){
    action(card,label,async()=>{if(!confirm(label+'를 적용할까요?'))return;await request('pwa_admin_'+kind,{id:row.id,enabled});await load();message(label+' 완료');});
   }
  }
  if(view==='reports'){
   text(card,'strong','게시글 '+row.postId);text(card,'p',row.reason);text(card,'p',row.reporter,'detail');
   action(card,'처리 완료',async()=>{if(!confirm('이 신고를 처리 완료할까요?'))return;await request('pwa_admin_resolve',{key:row.key});await load();});
  }
  if(view==='requests'){
   const badges=document.createElement('div');card.append(badges);
   text(badges,'span',row.level==='error'?'오류':row.level==='warning'?'주의':'정상','pill');
   if(row.method)text(badges,'span',row.method,'pill');
   if(row.status!=null)text(badges,'span',`HTTP ${row.status}`,'pill');
   if(row.slow)text(badges,'span','지연','pill');
   if(row.count>1)text(badges,'span',`${row.count}회`,'pill');
   if(row.auth_mode)text(badges,'span',authLabels[row.auth_mode]||row.auth_mode,'pill');
   if(row.client)text(badges,'span',clientLabels[row.client]||row.client,'pill');
   if(row.error_code)text(badges,'span',row.error_code,'pill');
   text(card,'strong',[row.route,row.action].filter(Boolean).join(' · ')||'서버 요청');
   const timingParts=[];
   if(row.duration_ms!=null){
    if(row.count>1&&row.min_duration_ms!=null&&row.max_duration_ms!=null){
     timingParts.push(`최근 ${row.duration_ms}ms (최소 ${row.min_duration_ms}ms · 평균 ${row.avg_duration_ms??row.duration_ms}ms · 최대 ${row.max_duration_ms}ms)`);
    }else if(row.max_duration_ms!=null&&row.max_duration_ms>row.duration_ms){
     timingParts.push(`${row.duration_ms}ms (최대 ${row.max_duration_ms}ms)`);
    }else{
     timingParts.push(`${row.duration_ms}ms`);
    }
   }
   const windowText=row.count>1&&row.first_at&&row.first_at!==row.at?`${row.first_at} ~ ${row.at}`:row.at;
   text(card,'p',[windowText,...timingParts,row.trace?`trace ${row.trace.slice(0,8)}`:null].filter(Boolean).join(' · '),'detail');
   const details=document.createElement('details');
   text(details,'summary','상세 메타데이터 보기','detail');
   const detailLines=[
    `경로/액션: ${row.method||'POST'} ${row.route||'-'}${row.action?` (${row.action})`:''}`,
    `상태/등급: HTTP ${row.status??'연결 실패'} · ${row.level}${row.slow?' (지연 요청)':''}`,
    `발생 시각: ${row.first_at&&row.first_at!==row.at?`최초 ${row.first_at} → 최근 ${row.at} (${row.count}회 병합)`:`${row.at} (1회)`}`,
    `지연 분석: 최근 ${row.duration_ms??'-'}ms · 최소 ${row.min_duration_ms??'-'}ms · 평균 ${row.avg_duration_ms??'-'}ms · 최대 ${row.max_duration_ms??'-'}ms`,
    `인증/클라이언트: ${authLabels[row.auth_mode]||'미상'} · ${clientLabels[row.client]||'미상'}`,
    ...(row.error_code?[`오류 코드: ${row.error_code}`]:[]),
    ...(row.trace?[`추적 ID: ${row.trace}`]:[]),
   ];
   text(details,'p',detailLines.join('\n'),'detail');
   card.append(details);
  }
  if(view==='logs'){
   const badges=document.createElement('div');card.append(badges);
   text(badges,'span',row.level==='error'?'오류':row.level==='warning'?'주의':'정상','pill');
   text(badges,'span',row.action,'pill');
   text(card,'strong',row.summary);
   text(card,'p',row.at,'detail');
  }
 }
 $('items').append(fragment);
}
function formatListSummary(){
 const q=($('list-filter').value||'').trim().toLowerCase();
 const rows=loadedRows.filter(r=>matchesFilter(r,q));
 const title=$('list-title').textContent||view||'목록';
 const lines=[`[수호천사 PWA 관리 · ${title}]`,$('list-count').textContent];
 for(const r of rows.slice(0,50)){
  if(view==='access')lines.push(`- [${r.at||''}] UID ${r.user_id??'-'} ${r.name??r.user_name??''} (${kindLabels[r.kind]||r.kind||''})`);
  else if(view==='posts')lines.push(`- ${r.id} | ${r.author}: ${r.title}${r.pinned?' [공지]':''}${r.hidden?' [숨김]':''}`);
  else if(view==='reports')lines.push(`- post=${r.postId} | 신고자=${r.reporter} | 사유=${r.reason}`);
  else if(view==='requests')lines.push(`- [${r.at}] ${r.method||''} ${[r.route,r.action].filter(Boolean).join('·')} HTTP ${r.status??'-'} ${r.duration_ms!=null?r.duration_ms+'ms':''}${r.error_code?' ['+r.error_code+']':''}`);
  else if(view==='logs')lines.push(`- [${r.at}] ${r.action}: ${r.summary}`);
 }
 return lines.join('\n');
}
async function load(append=false){
 if(!view)return;
 $('list-controls').hidden=false;
 if(view==='logs'){
  requestSummary=null;
  loadedRows=[...serviceLogs];
  renderItems();
  $('more').hidden=true;
  return;
 }
 const reqFilter=view==='requests'?(requestLevel==='slow'?{slowOnly:true}:requestLevel?{level:requestLevel}:{}):{};
 const payload={...(append&&cursor?{cursor}:{}),...reqFilter};
 const data=await request('pwa_admin_'+view,payload);
 requestSummary=view==='requests'?(data.summary??null):null;
 const incoming=data.records??data.posts??data.reports??[];
 loadedRows=append?[...loadedRows,...incoming]:incoming;
 renderItems();
 cursor=data.cursor??null;$('more').hidden=!cursor;
}
$('list-filter').addEventListener('input',renderItems);
$('refresh-list').addEventListener('click',()=>run(()=>{cursor=null;return load(false);}));
$('copy-list').addEventListener('click',()=>run(async()=>{
 if(!navigator.clipboard?.writeText)throw Error('클립보드 복사를 지원하지 않는 브라우저입니다.');
 await navigator.clipboard.writeText(formatListSummary());
 message('현재 목록 요약을 클립보드에 복사했습니다.');
}));
document.querySelectorAll('[data-req-level]').forEach(btn=>btn.addEventListener('click',()=>run(async()=>{requestLevel=btn.dataset.reqLevel||'';cursor=null;await load(false);})));
document.querySelectorAll('[data-view]').forEach(button=>button.addEventListener('click',()=>run(async()=>{view=button.dataset.view;cursor=null;requestLevel='';$('list-filter').value='';$('list-title').textContent=button.textContent;await load();})));
$('more').addEventListener('click',()=>run(()=>load(true)));
window.addEventListener('pagehide',clear);
})();
