const {createHash}=require('node:crypto');
const hash=s=>createHash('sha256').update(s).digest('hex');
function validateImage(image,fail){
 if(image==null)return null;
 if(!image||!['image/jpeg','image/png'].includes(image.mime)||typeof image.data!=='string'||image.data.length>699052||! /^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$/.test(image.data))fail(400,'사진은 512KB 이내의 JPG·PNG 파일을 사용해 주세요.');
 const bytes=Buffer.from(image.data,'base64');
 const valid=image.mime==='image/jpeg'?bytes[0]===255&&bytes[1]===216&&bytes[2]===255:bytes.subarray(0,8).equals(Buffer.from([137,80,78,71,13,10,26,10]));
 if(!valid||bytes.length<12||bytes.length>524288)fail(400,'사진 파일을 확인해 주세요.');
 return {mime:image.mime,data:bytes.toString('base64')};
}
function createFeatures({blob,read,write,postPath,publicPost,fail,now,adminIds=[]}){
 const admin=s=>adminIds.includes(s.userId);
 const prefix=id=>`community/activity/${hash(id)}/`;
 const marker=(kind,id)=>`community/${kind}/${hash(id)}.json`;
 const cursor=value=>{if(value!=null&&(typeof value!=='string'||value.length>2048))fail(400,'목록 위치를 확인해 주세요.');return value?{cursor:value}:{};};
 async function readChunked(paths,size=10){
  const rows=[];
  for(let i=0;i<paths.length;i+=size)rows.push(...await Promise.all(paths.slice(i,i+size).map(p=>read(p))));
  return rows;
 }
 async function listSet(listPrefix){
  const r=await blob.list({prefix:listPrefix,limit:1000});
  return r.hasMore?null:new Set(r.blobs.map(b=>b.pathname));
 }
 async function latestRevisions(kind){
  const base=`community/revisions/${kind}/`;
  const r=await blob.list({prefix:base,limit:1000});
  if(r.hasMore)return null;
  const latest=new Map();
  for(const pathname of r.blobs.map(b=>b.pathname).sort()){
   const rest=pathname.slice(base.length),slash=rest.indexOf('/');
   if(slash<=0)continue;
   const key=rest.slice(0,slash);
   if(!latest.has(key))latest.set(key,pathname);
  }
  return latest;
 }
 async function once(path,value){try{await write(path,value);}catch(e){if(!await read(path))throw e;}}
 async function revision(kind,id,revMap){
  if(revMap){const latest=revMap.get(hash(id));return latest?await read(latest):null;}
  const r=await blob.list({prefix:`community/revisions/${kind}/${hash(id)}/`,limit:1});
  if(!r.blobs.length)return null;
  const sorted=r.blobs.map(b=>b.pathname).sort();
  return await read(sorted[0]);
 }
 async function revised(kind,p,parent='',revMap=null){return {...p,...await revision(kind,parent+p.id,revMap)};}
 async function visibleState(id,s){
  const [raw,isHidden]=await Promise.all([read(postPath(id)),read(marker('hidden',id)).then(Boolean)]);
  if(!raw||(!admin(s)&&isHidden))fail(404,'삭제되었거나 볼 수 없는 글입니다.');
  const post=await revised('posts',raw);
  return {post,isHidden};
 }
 async function visible(id,s){return (await visibleState(id,s)).post;}
 async function decorate(p,s,{hiddenSet=null,pinnedSet=null,revMap=null}={}){
  if(!admin(s)){
   const hiddenPath=marker('hidden',p.id);
   const isHidden=hiddenSet?hiddenSet.has(hiddenPath):!!await read(hiddenPath);
   if(isHidden)return null;
  }
  const pinPath=marker('pins',p.id);
  const [updated,pinned]=await Promise.all([
   revised('posts',p,'',revMap),
   pinnedSet?Promise.resolve(pinnedSet.has(pinPath)):read(pinPath).then(Boolean),
  ]);
  return {...publicPost(updated,s.userId),pinned};
 }
 async function buildList(posts,s,{includeNotices=true}={}){
  if(!posts.length&&!includeNotices)return [];
  const pinsList=await blob.list({prefix:'community/pins/',limit:100});
  if(!posts.length&&!pinsList.blobs.length)return [];
  const [hiddenSet,revMap]=await Promise.all([
   admin(s)?Promise.resolve(null):listSet('community/hidden/'),
   latestRevisions('posts'),
  ]);
  const pinnedSet=pinsList.hasMore?null:new Set(pinsList.blobs.map(b=>b.pathname));
  const opts={hiddenSet,pinnedSet,revMap};
  const decorated=[];
  for(let i=0;i<posts.length;i+=10){
   decorated.push(...(await Promise.all(posts.slice(i,i+10).map(p=>decorate(p,s,opts)))).filter(Boolean));
  }
  if(!includeNotices||!pinsList.blobs.length)return decorated;
  const byHash=new Map(decorated.map(p=>[hash(p.id),p]));
  const pinBlobs=pinsList.blobs.slice(0,10);
  const missingPinPaths=[];
  for(const b of pinBlobs){
   const key=b.pathname.slice('community/pins/'.length,-5);
   if(!byHash.has(key))missingPinPaths.push(b.pathname);
  }
  const extraByHash=new Map();
  if(missingPinPaths.length){
   const marks=(await readChunked(missingPinPaths)).filter(Boolean);
   const rawPinned=(await readChunked(marks.map(m=>postPath(m.postId)))).filter(Boolean);
   const decPinned=(await Promise.all(rawPinned.map(p=>decorate(p,s,opts)))).filter(Boolean);
   for(const p of decPinned)extraByHash.set(hash(p.id),p);
  }
  const pinned=[];
  for(const b of pinBlobs){
   const key=b.pathname.slice('community/pins/'.length,-5);
   const found=byHash.get(key)||extraByHash.get(key);
   if(found)pinned.push(found);
  }
  const pinnedIds=new Set(pinned.map(n=>n.id));
  return [...pinned,...decorated.filter(p=>!pinnedIds.has(p.id))];
 }
 async function buildAdminPosts(posts,s){
  if(!posts.length)return [];
  const [pinsList,hiddenSet,revMap]=await Promise.all([
   blob.list({prefix:'community/pins/',limit:100}),
   listSet('community/hidden/'),
   latestRevisions('posts'),
  ]);
  const pinnedSet=pinsList.hasMore?null:new Set(pinsList.blobs.map(b=>b.pathname));
  const decorated=[];
  for(let i=0;i<posts.length;i+=10){
   const batch=await Promise.all(posts.slice(i,i+10).map(async p=>{
    const hiddenPath=marker('hidden',p.id),pinPath=marker('pins',p.id);
    const [updated,pinned,hidden]=await Promise.all([
     revised('posts',p,'',revMap),
     pinnedSet?Promise.resolve(pinnedSet.has(pinPath)):read(pinPath).then(Boolean),
     hiddenSet?Promise.resolve(hiddenSet.has(hiddenPath)):read(hiddenPath).then(Boolean),
    ]);
    return {...publicPost(updated,s.userId),pinned,hidden};
   }));
   decorated.push(...batch);
  }
  return decorated;
 }
 async function notices(s){return buildList([],s,{includeNotices:true});}
 async function reactions(id,s){
  const r=await blob.list({prefix:prefix(id)+'likes/',limit:1000});
  const ownPath=prefix(id)+`likes/${s.userId}.json`;
  const liked=r.hasMore?!!await read(ownPath):r.blobs.some(x=>x.pathname===ownPath);
  return {likes:r.blobs.length,likesMore:!!r.hasMore,liked};
 }
 async function handle(b,s){
  if(b.action==='detail'||b.action==='comments'){
   const {post,isHidden}=await visibleState(b.id,s);
   const [pinned,r,react]=await Promise.all([
    read(marker('pins',b.id)).then(Boolean),
    blob.list({prefix:prefix(b.id)+'comments/',limit:20,...cursor(b.cursor)}),
    reactions(b.id,s),
   ]);
   const rawComments=(await readChunked(r.blobs.map(x=>x.pathname))).filter(Boolean);
   const commentRevMap=rawComments.length?await latestRevisions('comments'):null;
   const comments=[];
   for(let i=0;i<rawComments.length;i+=10){
    const batch=await Promise.all(rawComments.slice(i,i+10).map(c=>revised('comments',c,b.id+'/',commentRevMap)));
    for(const c of batch)comments.push({id:c.id,body:c.body,author:c.author,createdAt:c.createdAt,updatedAt:c.updatedAt??null,mine:c.ownerId===s.userId});
   }
   return {status:200,data:{post:{...publicPost(post,s.userId),pinned,image:post.image??null,hidden:admin(s)&&isHidden},comments,cursor:r.hasMore?r.cursor:null,...react,isAdmin:admin(s)}};
  }
  if(b.action==='edit'||b.action==='comment_edit'){
   const p=await visible(b.id,s);
   let original=p,kind='posts';
   if(b.action==='comment_edit'){
    original=await read(prefix(b.id)+'comments/'+postPath(b.commentId).split('/').pop());kind='comments';
    if(!original)fail(404,'삭제된 댓글입니다.');
   }
   if(original.ownerId!==s.userId)fail(403,'내가 작성한 내용만 수정할 수 있습니다.');
   const path=`community/revisions/${kind}/${hash((kind==='comments'?b.id+'/':'')+original.id)}/${postPath(b.mutationId).split('/').pop()}`;
   if(await read(path))return {status:200,data:{saved:true}};
   if(Math.abs(now()-Number(b.mutationId.slice(0,13)))>600000)fail(400,'기기 시간을 확인한 뒤 수정 화면을 다시 열어 주세요.');
   if(typeof b.body!=='string'||!b.body.trim()||b.body.trim().length>(kind==='posts'?2000:500))fail(400,'내용의 글자 수를 확인해 주세요.');
   if(kind==='posts'&&(typeof b.title!=='string'||!b.title.trim()||b.title.trim().length>80))fail(400,'제목은 80자 이내로 입력해 주세요.');
   await once(path,{body:b.body.trim(),...(kind==='posts'?{title:b.title.trim()}:{}),updatedAt:now()});
   return {status:200,data:{saved:true}};
  }
  if(b.action==='like'){
   await visible(b.id,s);if(typeof b.liked!=='boolean')fail(400,'좋아요 상태를 확인해 주세요.');
   const path=prefix(b.id)+`likes/${s.userId}.json`;
   if(b.liked)await once(path,{userId:s.userId});else await blob.del(path);
   return {status:200,data:await reactions(b.id,s)};
  }
  if(b.action==='comment_create'){
   const leaf=postPath(b.commentId).split('/').pop(),path=prefix(b.id)+'comments/'+leaf;
   await visible(b.id,s);
   const prior=await read(path);if(prior){if(prior.ownerId!==s.userId)fail(409,'댓글 번호가 중복되었습니다.');return {status:200,data:{saved:true}};}
   if(Math.abs(now()-Number(b.commentId.slice(0,13)))>600000||typeof b.body!=='string'||!b.body.trim()||b.body.trim().length>500)fail(400,'댓글은 500자 이내로 입력하고 기기 시간을 확인해 주세요.');
   try {
    await write(path,{id:b.commentId,body:b.body.trim(),ownerId:s.userId,author:s.name,createdAt:now()});
   }catch(e){
    const stored=await read(path);
    if(!stored)throw e;
    if(stored.ownerId!==s.userId)fail(409,'댓글 번호가 중복되었습니다.');
    return {status:200,data:{saved:true}};
   }
   return {status:201,data:{saved:true}};
  }
  if(b.action==='comment_delete'){
   await visible(b.id,s);const path=prefix(b.id)+'comments/'+postPath(b.commentId).split('/').pop(),c=await read(path);
   if(c&&c.ownerId!==s.userId&&!admin(s))fail(403,'내 댓글만 삭제할 수 있습니다.');
   await blob.del(path);return {status:200,data:{deleted:true}};
  }
  if(b.action==='report'){
   await visible(b.id,s);
   if(typeof b.reason!=='string'||!b.reason.trim()||b.reason.length>500)fail(400,'신고 사유를 500자 이내로 입력해 주세요.');
   await once(`community/reports/${hash(b.id)}-${s.userId}.json`,{postId:b.id,reporter:s.name,reason:b.reason.trim(),createdAt:now()});
   return {status:201,data:{reported:true}};
  }
  if(['pin','hide','reports','report_resolve'].includes(b.action)){
   if(!admin(s))fail(403,'관리자만 사용할 수 있습니다.');
   if(b.action==='reports'){
    const r=await blob.list({prefix:'community/reports/',limit:20,...cursor(b.cursor)});
    const reports=(await Promise.all(r.blobs.map(async x=>{const value=await read(x.pathname);if(!value)return null;return {...value,key:x.pathname.split('/').pop()};}))).filter(Boolean);
    return {status:200,data:{reports,cursor:r.hasMore?r.cursor:null}};
   }
   if(b.action==='report_resolve'){
    if(typeof b.key!=='string'||! /^[a-f0-9]{64}-[1-9]\d*\.json$/.test(b.key))fail(400,'신고 번호를 확인해 주세요.');
    await blob.del('community/reports/'+b.key);return {status:200,data:{resolved:true}};
   }
   await visible(b.id,s);if(typeof b.enabled!=='boolean')fail(400,'변경할 상태를 확인해 주세요.');
   const path=marker(b.action==='pin'?'pins':'hidden',b.id);
   if(b.enabled)await once(path,{postId:b.id,by:s.userId,at:now()});else await blob.del(path);
   return {status:200,data:{saved:true}};
  }
  return null;
 }
 return {handle,decorate,buildList,buildAdminPosts,notices,admin};
}
module.exports={createFeatures,validateImage};
