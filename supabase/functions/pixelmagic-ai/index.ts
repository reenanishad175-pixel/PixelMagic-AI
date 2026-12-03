import "jsr:@supabase/functions-js/edge-runtime.d.ts";
const cors={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, x-client-info, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS"};
const json=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers:{...cors,"Content-Type":"application/json"}});
const read=async(r:Response)=>{const t=await r.text();try{return t?JSON.parse(t):{};}catch{return {error:t};}};
const mh:Record<string,{d:number[],r:string[]}>={
 "ltx-2.5":{d:Array.from({length:60},(_,i)=>i+1),r:["480p","720p","1080p"]},
 "minimax-h3":{d:Array.from({length:30},(_,i)=>i+1),r:["480p","720p","1080p"]},
 "kling-3.0":{d:Array.from({length:13},(_,i)=>i+3),r:["720p","1080p","4k"]},
 "kling-4.0":{d:Array.from({length:28},(_,i)=>i+3),r:["720p","1080p"]},
 "seedance-2.0-mini":{d:Array.from({length:12},(_,i)=>i+4),r:["480p","720p"]},
 "wan-3.0":{d:Array.from({length:29},(_,i)=>i+2),r:["480p","720p","1080p"]},
 "seedance-1.5":{d:Array.from({length:9},(_,i)=>i+4),r:["480p","720p","1080p"]},
 "veo3.1-lite":{d:[4,6,8,16,24,32,40,48,56],r:["720p","1080p"]}
};
const fal:Record<string,string>={"minimax-h3-max-turbo":"minimax/h3-max-turbo","grok-imagine-video":"xai/grok-imagine-video","heygen-video":"heygen/heygen-video"};
async function mhUpload(key:string,url:string,kind:string){
 const src=await fetch(url);if(!src.ok)throw new Error("Could not read uploaded media.");
 const bytes=new Uint8Array(await src.arrayBuffer());if(!bytes.length||bytes.length>(kind==="video"?150000000:20000000))throw new Error("Uploaded media is empty or too large.");
 const mime=src.headers.get("content-type")|| (kind==="video"?"video/mp4":"image/jpeg");
 const ext=kind==="video"?(mime.includes("quicktime")?"mov":"mp4"):(mime.includes("png")?"png":mime.includes("webp")?"webp":"jpg");
 const u=await fetch("https://api.magichour.ai/v1/files/upload-urls",{method:"POST",headers:{Authorization:"Bearer "+key,"Content-Type":"application/json"},body:JSON.stringify({items:[{type:kind,extension:ext}]})});
 const ud=await read(u);if(!u.ok)throw new Error(ud.message||"Magic Hour upload preparation failed.");
 const item=ud.items&&ud.items[0];if(!item||!item.upload_url||!item.file_path)throw new Error("Magic Hour upload URL missing.");
 const put=await fetch(item.upload_url,{method:"PUT",headers:{"Content-Type":mime},body:bytes});if(!put.ok)throw new Error("Could not upload media to Magic Hour.");
 return item.file_path;
}
Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS")return new Response("ok",{headers:cors});
 if(req.method!=="POST")return json({error:"POST required"},405);
 try{
  const b=await req.json();const task=String(b.task||"");const action=String(b.action||"submit");
  if(action==="config_check")return json({cloudflare:!!(Deno.env.get("CLOUDFLARE_ACCOUNT_ID")&&Deno.env.get("CLOUDFLARE_API_TOKEN")),magic_hour:!!Deno.env.get("MAGIC_HOUR_API_KEY"),fal:!!Deno.env.get("FAL_KEY"),gemini:!!Deno.env.get("GEMINI_API_KEY")});
  if(task==="gemini_chat"){
   const key=Deno.env.get("GEMINI_API_KEY");if(!key)return json({error:"Gemini chat is not configured."},503);
   const prompt=String(b.prompt||"").trim();if(!prompt||prompt.length>8000)return json({error:"Message must be 1–8000 characters."},400);
   const history=Array.isArray(b.history)?b.history.slice(-10):[];const contents=history.filter((m:any)=>m&&(m.role==="user"||m.role==="model")&&typeof m.text==="string").map((m:any)=>({role:m.role,parts:[{text:m.text.slice(0,8000)}]}));contents.push({role:"user",parts:[{text:prompt}]});
   const r=await fetch("https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash-lite:generateContent",{method:"POST",headers:{"Content-Type":"application/json","x-goog-api-key":key},body:JSON.stringify({contents,generationConfig:{temperature:0.6,maxOutputTokens:1024}})});
   const d=await read(r);if(!r.ok)return json({error:d.error?.message||"Gemini chat failed."},r.status);
   const answer=(d.candidates?.[0]?.content?.parts||[]).map((p:any)=>p.text||"").join("").trim();return answer?json({text:answer}):json({error:"Gemini returned an empty response."},502);
  }
  if(task==="cloudflare_image"){
   const account=Deno.env.get("CLOUDFLARE_ACCOUNT_ID"),token=Deno.env.get("CLOUDFLARE_API_TOKEN"),prompt=String(b.prompt||"").trim();
   if(!account||!token)return json({error:"Add CLOUDFLARE_ACCOUNT_ID and CLOUDFLARE_API_TOKEN to Supabase Edge Function Secrets."},503);
   if(prompt.length<3||prompt.length>2048)return json({error:"Image prompt must be 3–2048 characters."},400);
   const r=await fetch("https://api.cloudflare.com/client/v4/accounts/"+account+"/ai/run/@cf/black-forest-labs/flux-1-schnell",{method:"POST",headers:{Authorization:"Bearer "+token,"Content-Type":"application/json"},body:JSON.stringify({prompt})});
   const d=await read(r);if(!r.ok||d.success===false)return json({error:d.errors?.[0]?.message||d.error||"Cloudflare image generation failed."},r.status||502);
   const image=d.result?.image||d.image;if(!image)return json({error:"Cloudflare returned no image."},502);return json({image_base64:image,mime_type:"image/jpeg"});
  }
  if(task==="image_edit"){
   const key=Deno.env.get("FAL_KEY");if(!key)return json({error:"Add FAL_KEY to Supabase Edge Function Secrets for photo editing."},503);
   const prompt=String(b.prompt||"").trim(),endpoint="fal-ai/flux-pro/kontext";
   if(action==="status"||action==="result"){const id=String(b.request_id||"");if(!/^[a-zA-Z0-9_-]{8,128}$/.test(id))return json({error:"Invalid request id."},400);const url=action==="status"?"https://queue.fal.run/"+endpoint+"/requests/"+id+"/status":"https://queue.fal.run/"+endpoint+"/requests/"+id;const r=await fetch(url,{headers:{Authorization:"Key "+key}});return json(await read(r),r.status);}
   if(prompt.length<3||!/^https:\/\//.test(String(b.image_url||"")))return json({error:"Choose a photo and enter an editing prompt."},400);
   const r=await fetch("https://queue.fal.run/"+endpoint,{method:"POST",headers:{Authorization:"Key "+key,"Content-Type":"application/json"},body:JSON.stringify({prompt,image_url:b.image_url})});return json(await read(r),r.status);
  }
  if(task==="magic_hour"){
   const key=Deno.env.get("MAGIC_HOUR_API_KEY");if(!key)return json({error:"Add MAGIC_HOUR_API_KEY to Supabase Edge Function Secrets."},503);
   const model=String(b.model||"ltx-2.5"),cfg=mh[model];if(!cfg)return json({error:"Unsupported Magic Hour model."},400);
   if(action==="estimate_edit_quote"||action==="reserve_edit_credit"){
    if(!["ltx-2.5","wan-3.0","kling-4.0"].includes(model))return json({error:"This model does not support AI video editing."},400);
    const duration=Number(b.duration),resolution=String(b.resolution||"480p");
    if(!Number.isInteger(duration)||duration<1||duration>60)return json({error:"Invalid edit duration."},400);
    if(!cfg.r.includes(resolution))return json({error:"This resolution is not supported by the selected edit model."},400);
    if(model==="wan-3.0"&&duration>15)return json({error:"Wan 3.0 Video Editor supports 2–15 seconds."},400);
    if(model==="kling-4.0"&&(duration<3||duration>30))return json({error:"Kling 4.0 Video Editor supports 3–30 seconds."},400);
    if(model==="ltx-2.5"&&resolution==="1080p"&&duration>30)return json({error:"LTX 2.5 Video Editor supports up to 30 seconds at 1080p."},400);
    const supabaseUrl=Deno.env.get("SUPABASE_URL"),anonKey=Deno.env.get("SUPABASE_ANON_KEY"),serviceKey=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    const authorization=req.headers.get("Authorization")||"";
    if(!supabaseUrl||!anonKey||!serviceKey)return json({error:"Secure edit pricing is not configured on the server."},503);
    if(!/^Bearer\s+\S+$/i.test(authorization))return json({error:"Sign in to get an edit price."},401);
    const authResponse=await fetch(supabaseUrl+"/auth/v1/user",{headers:{apikey:anonKey,Authorization:authorization}});
    const authUser=await read(authResponse);
    if(!authResponse.ok||!authUser.id)return json({error:"Your session expired. Please sign in again."},401);
    const estimateUrl=new URL("https://api.magichour.ai/v1/estimate/video");
    estimateUrl.searchParams.set("tool","ai-video-editor");
    estimateUrl.searchParams.set("start_seconds","0");
    estimateUrl.searchParams.set("end_seconds",String(duration));
    estimateUrl.searchParams.set("model",model);
    estimateUrl.searchParams.set("resolution",resolution);
    const estimateResponse=await fetch(estimateUrl.toString(),{headers:{Authorization:"Bearer "+key,Accept:"application/json"}});
    const estimateData=await read(estimateResponse);
    if(!estimateResponse.ok)return json({error:estimateData.message||estimateData.error||"Magic Hour could not estimate this edit."},estimateResponse.status);
    const providerCredits=Number(estimateData.estimated_credits);
    if(!Number.isSafeInteger(providerCredits)||providerCredits<1)return json({error:"Magic Hour returned an invalid edit estimate."},502);
    const rpcName=action==="reserve_edit_credit"?"reserve_video_edit_credit":"quote_video_edit_credit";
    const rpcResponse=await fetch(supabaseUrl+"/rest/v1/rpc/"+rpcName,{method:"POST",headers:{apikey:serviceKey,Authorization:"Bearer "+serviceKey,"Content-Type":"application/json"},body:JSON.stringify({p_user_id:authUser.id,p_model_id:model,p_duration_seconds:duration,p_resolution:resolution,p_provider_credits:providerCredits})});
    const rpcData=await read(rpcResponse);
    if(!rpcResponse.ok)return json({error:rpcData.message||rpcData.error||"Could not calculate or reserve edit credits."},rpcResponse.status);
    return json(rpcData);
   }
   if(action==="status"||action==="result"){const id=String(b.request_id||"");if(!/^[a-zA-Z0-9_-]{8,128}$/.test(id))return json({error:"Invalid request id."},400);const r=await fetch("https://api.magichour.ai/v1/video-projects/"+id,{headers:{Authorization:"Bearer "+key}});const d=await read(r);if(!r.ok)return json(d,r.status);const s=String(d.status||"").toLowerCase();const file=Array.isArray(d.downloads)?d.downloads.find((x:any)=>x&&x.url):null;return json({status:s==="complete"||s==="completed"?"COMPLETED":s==="failed"||s==="error"?"FAILED":s.toUpperCase(),video_url:file?.url||d.video_url||d.url||null,error:d.error?.message||d.error||null});}
   const duration=Number(b.duration),resolution=String(b.resolution||"480p"),kind=String(b.video_kind||"text"),prompt=String(b.prompt||"").trim();
   if(!cfg.d.includes(duration))return json({error:"Selected duration is not supported by "+model+"."},400);
   if(!cfg.r.includes(resolution))return json({error:"Selected resolution is not supported by "+model+"."},400);
   if(prompt.length<3||prompt.length>2000)return json({error:"Prompt must be 3–2000 characters."},400);
   let endpoint="text-to-video";let assets:any=null;
   if(kind==="photo"){if(!/^https:\/\//.test(String(b.image_url||"")))return json({error:"Upload a photo first."},400);assets={image_file_path:await mhUpload(key,String(b.image_url),"image")};endpoint="image-to-video";}
   if(kind==="edit_video"){if(!["ltx-2.5","wan-3.0","kling-4.0"].includes(model))return json({error:"AI Video Editor supports LTX 2.5, Wan 3.0 and Kling 4.0."},400);if(model==="wan-3.0"&&duration>15)return json({error:"Wan 3.0 Video Editor supports 2–15 seconds."},400);if(model==="kling-4.0"&&duration<3)return json({error:"Kling 4.0 Video Editor supports 3–30 seconds."},400);if(model==="ltx-2.5"&&resolution==="1080p"&&duration>30)return json({error:"LTX 2.5 Video Editor supports up to 30 seconds at 1080p."},400);}
   if(kind==="edit_video"){if(!/^https:\/\//.test(String(b.video_url||"")))return json({error:"Upload a video first."},400);assets={video_file_path:await mhUpload(key,String(b.video_url),"video")};endpoint="ai-video-editor";}
   const payload:any={name:"PixelMagic AI Studio",start_seconds:0,end_seconds:duration,model:model,resolution:resolution,style:{prompt:prompt}};
   if(endpoint==="text-to-video")payload.aspect_ratio="9:16";else payload.assets=assets;
   if(endpoint==="text-to-video"||endpoint==="image-to-video")payload.audio=b.audio===true;
   const r=await fetch("https://api.magichour.ai/v1/"+endpoint,{method:"POST",headers:{Authorization:"Bearer "+key,"Content-Type":"application/json"},body:JSON.stringify(payload)});const d=await read(r);
   if(!r.ok)return json({error:d.message||d.error||"Magic Hour generation failed."},r.status);if(!d.id)return json({error:"Magic Hour returned no project id."},502);return json({request_id:d.id,provider:"magic_hour",credits_charged:d.credits_charged});
  }
  if(task==="fal_video"){
   const key=Deno.env.get("FAL_KEY");if(!key)return json({error:"Add FAL_KEY to Supabase Edge Function Secrets."},503);
   const model=String(b.model||""),root=fal[model];if(!root)return json({error:"Unsupported fal.ai model."},400);
   const kind=String(b.video_kind||"text"),endpoint=root+"/"+(kind==="photo"?"image-to-video":"text-to-video");
   if(action==="status"||action==="result"){const id=String(b.request_id||"");if(!/^[a-zA-Z0-9_-]{8,128}$/.test(id))return json({error:"Invalid request id."},400);const url=action==="status"?"https://queue.fal.run/"+endpoint+"/requests/"+id+"/status":"https://queue.fal.run/"+endpoint+"/requests/"+id;const r=await fetch(url,{headers:{Authorization:"Key "+key}});return json(await read(r),r.status);}
   const prompt=String(b.prompt||"").trim();if(prompt.length<3||prompt.length>2000)return json({error:"Prompt must be 3–2000 characters."},400);
   const duration=Number(b.duration),resolution=String(b.resolution||"");
   if(model==="minimax-h3-max-turbo"&&(duration<1||duration>15||!Number.isInteger(duration)||!["480P","768P","1080P"].includes(resolution)))return json({error:"H3 Max Turbo supports 1–15 seconds and 480P, 768P or 1080P."},400);
   if(model==="grok-imagine-video"&&(duration<1||duration>15||!Number.isInteger(duration)||!["480p","720p"].includes(resolution)))return json({error:"Grok Imagine Video supports 1–15 seconds and 480p or 720p."},400);
   if(model==="heygen-video"&&(duration<5||duration>30||!Number.isInteger(duration)||!["480p","768p","1080p","2k"].includes(resolution)))return json({error:"HeyGen Video supports 5–30 seconds and 480p, 768p, 1080p or 2k."},400);
   const payload:any={prompt:prompt,duration:duration,resolution:resolution,aspect_ratio:"9:16"};
   if(kind==="photo"){if(!/^https:\/\//.test(String(b.image_url||"")))return json({error:"Upload a photo first."},400);payload.image_url=b.image_url;}
   const r=await fetch("https://queue.fal.run/"+endpoint,{method:"POST",headers:{Authorization:"Key "+key,"Content-Type":"application/json"},body:JSON.stringify(payload)});return json(await read(r),r.status);
  }
  return json({error:"Unsupported AI task."},400);
 }catch(e){return json({error:e instanceof Error?e.message:"AI request failed."},500);}
});