import {OWNER_BACKEND} from './owner-config.js';
const SESSION='first-canopy-owner-session-v1';
export const FILE_TYPES=new Set(['image/jpeg','image/png','image/webp','image/heic','application/pdf','text/plain','text/csv','application/vnd.openxmlformats-officedocument.wordprocessingml.document']);
export function validFiles(files){if(files.length>3)throw Error('Choose up to 3 files per comment.');for(const f of files){if(!FILE_TYPES.has(f.type))throw Error('Use a photo, PDF, text, CSV or Word document.');if(f.size>5*1024*1024||f.size===0)throw Error('Each file must be between 1 byte and 5 MB.');}return files;}
export class PartnerAPI{
 constructor(config=OWNER_BACKEND){this.url=config.url.replace(/\/$/,'');this.key=config.key;this.session=null;this.refreshing=null;this.epoch=0;try{this.session=JSON.parse(localStorage.getItem(SESSION)||sessionStorage.getItem(SESSION)||'null');if(this.session)this.store(this.session)}catch{this.store(null)}}
 get configured(){return Boolean(this.url&&this.key)}
 store(s){this.session=s;try{if(s)localStorage.setItem(SESSION,JSON.stringify(s));else localStorage.removeItem(SESSION);sessionStorage.removeItem(SESSION)}catch{/* Storage may be unavailable in a restricted browser; keep the current visit usable. */}}
 async request(path,{method='GET',body,auth=true,headers={}}={}){if(!this.configured)throw Error('The private workspace is awaiting its database connection.');if(auth){if(!this.session)throw Error('Please log in.');if(Date.now()/1000>this.session.expires_at-45)await this.refresh();}let r;try{r=await fetch(this.url+path,{method,headers:{apikey:this.key,...(auth?{Authorization:'Bearer '+this.session.access_token}:{}),...(body&&!(body instanceof Blob)?{'Content-Type':'application/json'}:{}),...headers},body:body instanceof Blob?body:body?JSON.stringify(body):undefined,cache:'no-store',credentials:'omit',signal:AbortSignal.timeout(25000)})}catch{throw Error('Connection lost. Your draft is still here—reconnect and try again.')}let data;try{data=await r.json()}catch{data=null}if(!r.ok){if(r.status===401&&auth){this.store(null);throw Error('Your session expired. Please log in again.')}if(data?.message?.includes('changed on another'))throw Error('This topic changed on another device. Refresh it before saving.');throw Object.assign(Error(data?.message||data?.error_description||'The update could not be saved. Please try again.'),{status:r.status})}return data;}
 async login(password){let s;try{s=await this.request('/functions/v1/partner-login',{method:'POST',body:{password},auth:false})}catch(e){if(!this.configured||e.message.startsWith('Connection')||/Too many|temporarily unavailable/.test(e.message))throw e;throw Error('Password not recognised.')}if(!s?.access_token||!s?.refresh_token||!s?.user?.id)throw Error('Sign-in could not be completed.');this.store(s);try{await this.identity()}catch(e){this.store(null);throw e}}
 async refresh(){
  if(!this.refreshing){const renew=async()=>{const epoch=this.epoch;try{
   // Another tab may already have rotated the refresh token while this tab slept.
   try{const saved=JSON.parse(localStorage.getItem(SESSION)||'null');if(!saved)throw Object.assign(Error('Logged out'),{status:401});this.session=saved}catch(e){if(e.status)throw e;}
   if(this.session?.expires_at>Date.now()/1000+45)return;
   const session=await this.request('/auth/v1/token?grant_type=refresh_token',{method:'POST',body:{refresh_token:this.session.refresh_token},auth:false});
   if(epoch!==this.epoch)throw Object.assign(Error('Logged out'),{status:401});this.store(session);
  }catch(e){if(e.status===400||e.status===401||e.status===403){this.store(null);throw Error('Your session expired. Please log in again.')}throw e;}};
  this.refreshing=(globalThis.navigator?.locks?navigator.locks.request(SESSION,renew):renew()).finally(()=>{this.refreshing=null});}
  return this.refreshing;
 }

 async identity(){const rows=await this.request('/rest/v1/partner_profiles?select=id,slot,display_name');const user=await this.request('/auth/v1/user');const me=rows.find(p=>p.id===user.id);if(!me)throw Error('This account does not have partner access.');return {me,people:rows};}
 topics(){return this.request('/rest/v1/partner_topics?select=*&order=updated_at.desc')}
 votes(id){return this.request('/rest/v1/partner_votes?select=*&topic_id=eq.'+encodeURIComponent(id))}
 events(id){return this.request('/rest/v1/partner_events?select=*&topic_id=eq.'+encodeURIComponent(id)+'&order=created_at.asc,id.asc')}
 rpc(name,body){return this.request('/rest/v1/rpc/'+name,{method:'POST',body})}
 async upload(topic,file){validFiles([file]);const extension=({'image/jpeg':'jpg','image/png':'png','image/webp':'webp','image/heic':'heic','application/pdf':'pdf','text/plain':'txt','text/csv':'csv','application/vnd.openxmlformats-officedocument.wordprocessingml.document':'docx'})[file.type];const path=this.session.user.id+'/'+topic+'/'+crypto.randomUUID()+'.'+extension;await this.request('/storage/v1/object/partner-files/'+path,{method:'POST',body:file,headers:{'Content-Type':file.type,'x-upsert':'false'}});return {path,name:file.name.slice(0,180),size:file.size,type:file.type};}
 async fileBlob(file){const path=file.path.split('/').map(encodeURIComponent).join('/');const r=await this.request('/storage/v1/object/sign/partner-files/'+path,{method:'POST',body:{expiresIn:120}});const raw=r.signedURL||r.signedUrl;const url=new URL(raw.startsWith('/object/')?this.url+'/storage/v1'+raw:raw,this.url);if(url.origin!==new URL(this.url).origin)throw Error('Invalid attachment URL.');const response=await fetch(url,{cache:'no-store',credentials:'omit'});if(!response.ok)throw Error('The file could not be loaded.');return new Blob([await response.arrayBuffer()],{type:file.type||'application/octet-stream'});}
 async download(file){const blob=await this.fileBlob(file);const href=URL.createObjectURL(blob),a=document.createElement('a');a.href=href;a.download=file.name.replace(/[\/\\\x00-\x1f]/g,'_');a.click();setTimeout(()=>URL.revokeObjectURL(href),30000);}
 async logout(){const token=this.session?.access_token;this.epoch++;this.store(null);if(token)await fetch(this.url+'/auth/v1/logout',{method:'POST',headers:{apikey:this.key,Authorization:'Bearer '+token},cache:'no-store',credentials:'omit'}).catch(()=>{});}
}
