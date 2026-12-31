// Account routing happens only on the server. Supabase Auth still verifies passwords.
const origins=new Set(['https://anthonyrlane.github.io','https://firstcanopyrental.com','https://www.firstcanopyrental.com','http://127.0.0.1:4196']);
const ownerEmails=['anthony@owners.firstcanopyrental.com','joseph@owners.firstcanopyrental.com'];
export function createPasswordLoginHandler({url,anonKey,serviceKey,fetcher=fetch}){
 return async function(request){
  const origin=request.headers.get('origin');
  const headers={'Content-Type':'application/json','Cache-Control':'no-store','Vary':'Origin',...(origin&&origins.has(origin)?{'Access-Control-Allow-Origin':origin}:{})};
  const reply=(status,message,extra={})=>new Response(JSON.stringify(typeof message==='string'?{message}:message),{status,headers:{...headers,...extra}});
  if(origin&&!origins.has(origin))return reply(403,'Sign-in is unavailable from this site.');
  if(request.method==='OPTIONS')return new Response(null,{status:204,headers:{...headers,'Access-Control-Allow-Methods':'POST, OPTIONS','Access-Control-Allow-Headers':'apikey, authorization, content-type, x-client-info','Access-Control-Max-Age':'600'}});
  if(request.method!=='POST')return reply(405,'Use the sign-in form.');
  if(!url||!anonKey||!serviceKey)return reply(503,'Sign-in is temporarily unavailable.');
  let payload;
  try{
   const reader=request.body?.getReader();if(!reader)return reply(400,'Enter your password.');
   const chunks=[];let size=0;
   while(true){const {done,value}=await reader.read();if(done)break;size+=value.length;if(size>2048){await reader.cancel();return reply(413,'Invalid sign-in request.')}chunks.push(value)}
   const bytes=new Uint8Array(size);let offset=0;for(const chunk of chunks){bytes.set(chunk,offset);offset+=chunk.length}
   payload=JSON.parse(new TextDecoder().decode(bytes));
  }catch{return reply(400,'Enter your password.')}
  const password=payload?.password;
  if(typeof password!=='string'||password.length<8||password.length>256)return reply(401,'Password not recognised.');
  try{
   const ip=request.headers.get('cf-connecting-ip')||request.headers.get('x-forwarded-for')?.split(',').at(-1)?.trim()||'unknown';
   const digest=await crypto.subtle.digest('SHA-256',new TextEncoder().encode(serviceKey+'|'+ip));
   const bucket=Array.from(new Uint8Array(digest),b=>b.toString(16).padStart(2,'0')).join('');
   const guard=await fetcher(url+'/rest/v1/rpc/partner_take_login_attempt',{method:'POST',headers:{apikey:serviceKey,Authorization:'Bearer '+serviceKey,'Content-Type':'application/json'},body:JSON.stringify({p_client:bucket}),signal:AbortSignal.timeout(10000)});
   if(!guard.ok)return reply(503,'Sign-in is temporarily unavailable.');
   if(await guard.json()!==true)return reply(429,'Too many attempts. Please wait 10 minutes and try again.',{'Retry-After':'600'});
   const attempts=await Promise.all(ownerEmails.map(async email=>{
    const response=await fetcher(url+'/auth/v1/token?grant_type=password',{method:'POST',headers:{apikey:anonKey,'Content-Type':'application/json'},body:JSON.stringify({email,password}),signal:AbortSignal.timeout(12000)});
    return {status:response.status,data:await response.json()};
   }));
   const matches=attempts.filter(a=>a.status===200&&a.data?.access_token&&a.data?.refresh_token&&a.data?.user?.id);
   if(matches.length!==1){if(attempts.some(a=>a.status===429))return reply(429,'Too many attempts. Please wait and try again.',{'Retry-After':'600'});return reply(401,'Password not recognised.')}
   const session=matches[0].data;
   const membership=await fetcher(url+'/rest/v1/partner_profiles?select=id',{headers:{apikey:anonKey,Authorization:'Bearer '+session.access_token},signal:AbortSignal.timeout(10000)});
   if(!membership.ok||!(await membership.json()).some(p=>p.id===session.user.id))return reply(401,'Password not recognised.');
   return reply(200,session);
  }catch{return reply(503,'Sign-in is temporarily unavailable. Please try again.')}
 };
}
