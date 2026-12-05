import {createClient} from 'npm:@supabase/supabase-js@2.49.4';
Deno.serve(async(req)=>{
 const out=(data:unknown,status=200)=>Response.json(data,{status});
 if(req.method!=='POST')return out({error:'method'},405);
 const token=req.headers.get('Authorization')?.replace(/^Bearer /i,'');if(!token)return out({error:'unauthorized'},401);
 try{
 const client=createClient(Deno.env.get('SUPABASE_URL')!,Deno.env.get('SUPABASE_ANON_KEY')!,{auth:{persistSession:false,autoRefreshToken:false}});
 const {data,error}=await client.auth.getUser(token);if(error||!data.user)return out({error:'unauthorized'},401);
 // Disabled by default; do not enable until quotas, rate limits and privacy policy are configured.
 if(Deno.env.get('CARLOG_AI_ENABLED')!=='true')return out({error:'disabled'},503);
 const key=Deno.env.get('CARLOG_AI_KEY'),url=Deno.env.get('CARLOG_AI_URL'),model=Deno.env.get('CARLOG_AI_MODEL');
 if(!key||!url||!model||!url.startsWith('https://'))return out({error:'unconfigured'},503);
 const body=await req.json(),symptom=body.symptom;
 if(typeof symptom!=='string'||symptom.trim().length<3||symptom.length>1200)return out({error:'invalid'},400);
 const response=await fetch(url,{method:'POST',headers:{'Authorization':'Bearer '+key,'Content-Type':'application/json'},body:JSON.stringify({model,messages:[{role:'system',content:'Provide cautious automotive information, not definitive diagnoses. Respond in the user language. If severe safety issue, advise safe stopping and professional assistance. Never instruct bypassing safety systems. Keep concise.'},{role:'user',content:symptom}],max_tokens:400}),signal:AbortSignal.timeout(15000)});
 if(!response.ok)return out({error:'provider_failed'},502);
 const j=await response.json(),answer=j.choices?.[0]?.message?.content;
 if(typeof answer!=='string')return out({error:'provider_response'},502);
 return out({answer:answer.slice(0,6000)});
 }catch{return out({error:'unavailable'},500);}
});
