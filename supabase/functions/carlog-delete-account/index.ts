import {createClient} from 'npm:@supabase/supabase-js@2.49.4';
Deno.serve(async(req)=>{
 const out=(data:unknown,status=200)=>Response.json(data,{status});
 if(req.method!=='POST')return out({error:'method'},405);
 const token=req.headers.get('Authorization')?.replace(/^Bearer /i,'');
 if(!token)return out({error:'unauthorized'},401);
 try{
 const admin=createClient(Deno.env.get('SUPABASE_URL')!,Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,{auth:{persistSession:false,autoRefreshToken:false}});
 const {data,error}=await admin.auth.getUser(token);
 if(error||!data.user)return out({error:'unauthorized'},401);
 const body=await req.json();if(body.confirm!=='DELETE')return out({error:'confirmation'},400);
 // Delete only the authenticated caller; FK cascade removes their carlog_backups.
 const result=await admin.auth.admin.deleteUser(data.user.id);
 if(result.error)return out({error:'delete_failed'},500);
 return out({deleted:true});
 }catch{return out({error:'unavailable'},500);}
});
