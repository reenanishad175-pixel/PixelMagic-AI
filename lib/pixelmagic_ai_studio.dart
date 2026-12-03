// ignore_for_file: deprecated_member_use, prefer_interpolation_to_compose_strings, prefer_null_aware_operators, unnecessary_non_null_assertion
import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';
import 'package:image_picker/image_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_player/video_player.dart';
import 'package:ffmpeg_kit_flutter_new_video/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_video/return_code.dart';
import 'local_downloads.dart';
import 'package:gal/gal.dart';
import 'voice_prompt_button.dart';

class _StudioModel {
 final String id,label,provider;
 final List<int> durations;
 final List<String> resolutions;
 const _StudioModel(this.id,this.label,this.provider,this.durations,this.resolutions);
}
final _models=< _StudioModel>[
 _StudioModel('ltx-2.5','LTX 2.5 · Magic Hour','magic_hour',List<int>.generate(60,(i)=>i+1),['480p','720p','1080p']),
 _StudioModel('minimax-h3','MiniMax H3 · Magic Hour','magic_hour',List<int>.generate(30,(i)=>i+1),['480p','720p','1080p']),
 _StudioModel('kling-3.0','Kling 3.0 · Magic Hour','magic_hour',List<int>.generate(13,(i)=>i+3),['720p','1080p','4k']),
 _StudioModel('kling-4.0','Kling 4.0 · Magic Hour (Video Edit)','magic_hour',List<int>.generate(28,(i)=>i+3),['720p','1080p']),
 _StudioModel('seedance-2.0-mini','Seedance 2.0 Mini · Magic Hour','magic_hour',List<int>.generate(12,(i)=>i+4),['480p','720p']),
 _StudioModel('wan-3.0','Wan 3.0 · Magic Hour','magic_hour',List<int>.generate(29,(i)=>i+2),['480p','720p','1080p']),
 _StudioModel('seedance-1.5','Seedance 1.5 · Magic Hour','magic_hour',List<int>.generate(9,(i)=>i+4),['480p','720p','1080p']),
 _StudioModel('veo3.1-lite','Veo 3.1 Lite · Magic Hour','magic_hour',[4,6,8,16,24,32,40,48,56],['720p','1080p']),
 _StudioModel('minimax-h3-max-turbo','MiniMax H3 Max Turbo · fal.ai', 'fal_video',List<int>.generate(15,(i)=>i+1),['480P','768P','1080P']),
 _StudioModel('grok-imagine-video','Grok Imagine Video · fal.ai','fal_video',List<int>.generate(15,(i)=>i+1),['480p','720p']),
 _StudioModel('heygen-video','HeyGen Video · fal.ai','fal_video',List<int>.generate(26,(i)=>i+5),['480p','768p','1080p','2k']),
];

class PixelMagicAiStudio extends StatefulWidget {
 final String initialTask;
 const PixelMagicAiStudio({super.key,this.initialTask='image'});
 @override State<PixelMagicAiStudio> createState()=>_PixelMagicAiStudioState();
}
class _PixelMagicAiStudioState extends State<PixelMagicAiStudio> {
 final prompt=TextEditingController();
 final picker=ImagePicker();
 XFile? photo,videoFile,backgroundVideo;
 late String task;
 String modelId='ltx-2.5',resolution='480p';
 int duration=5;
 bool busy=false,saving=false,includeAudio=true;
 String? error,stage,imageUrl;
 String imageExt='jpg';
 Uint8List? imageBytes;
 VideoPlayerController? player;
 Map<String,dynamic> config={};
 Map<String,dynamic>? videoQuote;
 bool quoteLoading=false;
 String? quoteError;
 _StudioModel get model=>_models.firstWhere((m)=>m.id==modelId);
 bool get audioAvailable => task!='edit_video' && model.provider=='magic_hour';
 bool get useAudio => audioAvailable && includeAudio;
 @override void initState(){super.initState();task=widget.initialTask=='gemini_image'?'image':widget.initialTask;_checkConfig();if(task!='image')_refreshQuote();}
 Future<void> _checkConfig() async {try{final r=await Supabase.instance.client.functions.invoke('pixelmagic-ai',body:{'action':'config_check'});if(mounted&&r.data is Map)setState(()=>config=Map<String,dynamic>.from(r.data));}catch(_){}}
 Future<void> _refreshQuote() async {
  if(task=='image')return;
  setState((){quoteLoading=true;quoteError=null;videoQuote=null;});
  try{
   final raw=task=='edit_video'
    ?await _call({'task':'magic_hour','action':'estimate_edit_quote','video_kind':'edit_video','model':modelId,'duration':duration,'resolution':resolution})
    :await Supabase.instance.client.rpc('quote_video_credit',params:{'p_model_id':modelId,'p_duration_seconds':duration,'p_resolution':resolution,'p_audio':useAudio});
   if(mounted)setState(()=>videoQuote=Map<String,dynamic>.from(raw as Map));
  }catch(e){if(mounted)setState(()=>quoteError=e.toString().replaceFirst('Exception: ',''));}
  finally{if(mounted)setState(()=>quoteLoading=false);}
 }
 Future<Map<String,dynamic>> _call(Map<String,dynamic> b) async {final r=await Supabase.instance.client.functions.invoke('pixelmagic-ai',body:b);if(r.status<200||r.status>=300){final d=r.data;throw Exception(d is Map?(d['error']??'AI request failed').toString():'AI request failed ('+r.status.toString()+')');}if(r.data is! Map)throw Exception('Unexpected AI response.');return Map<String,dynamic>.from(r.data as Map);}
 Future<void> _pickPhoto() async {final f=await picker.pickImage(source:ImageSource.gallery,imageQuality:90);if(f!=null&&mounted)setState(()=>photo=f);}
 Future<void> _pickVideo() async {final f=await picker.pickVideo(source:ImageSource.gallery);if(f!=null&&mounted)setState(()=>videoFile=f);}
 Future<void> _pickBackgroundVideo() async {final f=await picker.pickVideo(source:ImageSource.gallery);if(f!=null&&mounted)setState(()=>backgroundVideo=f);}
 Future<String> _upload(XFile f,String prefix) async {final u=Supabase.instance.client.auth.currentUser;if(u==null)throw Exception('Please sign in again.');final e=f.path.split('.').last.toLowerCase();final ext=RegExp(r'^[a-z0-9]{2,5}$').hasMatch(e)?e:'bin';final path=u.id+'/'+prefix+'_'+DateTime.now().millisecondsSinceEpoch.toString()+'.'+ext;final mime=f.mimeType??(ext=='png'?'image/png':ext=='mp4'?'video/mp4':'application/octet-stream');await Supabase.instance.client.storage.from('photo-to-video-inputs').uploadBinary(path,await f.readAsBytes(),fileOptions:FileOptions(contentType:mime,upsert:false));return await Supabase.instance.client.storage.from('photo-to-video-inputs').createSignedUrl(path,3600);}
 Future<void> _pollFal(String id,String taskName) async {Map<String,dynamic>? s;for(var i=0;i<120;i++){await Future.delayed(const Duration(seconds:3));s=await _call({'task':taskName,'action':'status','request_id':id});final st=(s['status']??'').toString().toUpperCase();if(st=='COMPLETED')break;if(st=='FAILED'||st=='CANCELLED')throw Exception(s['error']?.toString()??'Image editing failed.');if(mounted)setState(()=>stage='Photo edit हो रहा है… '+(i+1).toString()+'/120');}if((s?['status']??'').toString().toUpperCase()!='COMPLETED')throw Exception('Photo edit timed out.');final r=await _call({'task':taskName,'action':'result','request_id':id});final list=r['images'];final url=list is List&&list.isNotEmpty?list.first['url']?.toString():null;if(url==null)throw Exception('Edited image URL नहीं मिला।');if(mounted)setState(()=>imageUrl=url);}
 Future<void> _generate() async {
  if(busy||prompt.text.trim().length<3)return;
  if(task=='photo'&&photo==null){setState(()=>error='पहले photo चुनें।');return;}
  if(task=='edit_video'&&videoFile==null){setState(()=>error='पहले edit करने के लिए video चुनें।');return;}
  setState(() { busy=true; error=null; imageUrl=null; imageBytes=null; stage='Secure request तैयार हो रही है…'; });
  await player?.dispose();player=null;String? requestTask;String? videoCreditReservation;
  try{
   if(task=='image'){
    if(photo==null){setState(()=>stage='Cloudflare FLUX image बना रहा है…');final r=await _call({'task':'cloudflare_image','prompt':prompt.text.trim()});final b=r['image_base64']?.toString()??'';if(b.isEmpty)throw Exception('Cloudflare ने image नहीं लौटाई।');if(mounted)setState(() { imageBytes=base64Decode(b); imageExt=(r['mime_type']?.toString()=='image/png')?'png':'jpg'; });}
    else{setState(()=>stage='Photo upload और edit…');final signed=await _upload(photo!,'edit_photo');final r=await _call({'task':'image_edit','prompt':prompt.text.trim(),'image_url':signed});final id=r['request_id']?.toString();if(id==null)throw Exception('Photo editor ने request ID नहीं लौटाई।');await _pollFal(id,'image_edit');}
    return;
   }
   final isPhoto=task=='photo',isEdit=task=='edit_video';
   String? mediaUrl;
   if(isPhoto||isEdit){setState(()=>stage='Media secure storage में upload हो रहा है…');mediaUrl=await _upload(isPhoto?photo!:videoFile!,isPhoto?'reel_photo':'edit_video');}
   requestTask=model.provider=='magic_hour'?'magic_hour':'fal_video';
   final body=<String,dynamic>{'task':requestTask,'model':modelId,'prompt':prompt.text.trim(),'duration':duration,'resolution':resolution,'video_kind':isPhoto?'photo':isEdit?'edit_video':'text'};
   if(isPhoto)body['image_url']=mediaUrl;if(requestTask=='magic_hour'&&!isEdit)body['audio']=useAudio;if(isEdit){if(model.provider!='magic_hour')throw Exception('Existing video editing के लिए Magic Hour model चुनें।');body['video_url']=mediaUrl;}
   final reserve=isEdit?await _call({'task':'magic_hour','action':'reserve_edit_credit','video_kind':'edit_video','model':modelId,'duration':duration,'resolution':resolution}):await Supabase.instance.client.rpc('reserve_video_credit',params:{'p_model_id':modelId,'p_duration_seconds':duration,'p_resolution':resolution,'p_audio':useAudio});final reserveData=Map<String,dynamic>.from(reserve as Map);videoCreditReservation=reserveData['reservation_id']?.toString();if(videoCreditReservation==null)throw Exception('Video Coin reservation failed.');if(mounted)setState(()=>stage='${reserveData['coins_reserved']} Video Coins reserve हुए · अंतिम कीमत ₹${reserveData['charge_inr']}…');
   final submitted=await _call(body);final id=submitted['request_id']?.toString();if(id==null||id.isEmpty)throw Exception('Provider ने request ID नहीं लौटाई।');
   Map<String,dynamic>? s;
   for(var i=0;i<180;i++){await Future.delayed(const Duration(seconds:4));s=await _call({'task':requestTask,'action':'status','request_id':id,'model':modelId,'video_kind':isPhoto?'photo':isEdit?'edit_video':'text'});final st=(s['status']??'').toString().toUpperCase();if(st=='COMPLETED'||st=='COMPLETE')break;if(st=='FAILED'||st=='ERROR'||st=='CANCELLED')throw Exception(s['error']?.toString()??'Video generation failed.');if(mounted)setState(()=>stage='AI Reel बन रही है… '+(i+1).toString()+'/180');}
   if(!['COMPLETED','COMPLETE'].contains((s?['status']??'').toString().toUpperCase()))throw Exception('Generation timeout. बाद में फिर कोशिश करें।');
   final result=await _call({'task':requestTask,'action':'result','request_id':id,'model':modelId,'video_kind':isPhoto?'photo':isEdit?'edit_video':'text'});
   final url=requestTask=='magic_hour'?result['video_url']?.toString():(result['video'] is Map?result['video']['url']?.toString():null);
   if(url==null||url.isEmpty)throw Exception('Generated video URL नहीं मिला।');
   await Supabase.instance.client.rpc('complete_video_credit',params:{'p_reservation_id':videoCreditReservation});videoCreditReservation=null;
   VideoPlayerController p;
   if(isPhoto&&backgroundVideo!=null){
    setState(()=>stage='Background video के साथ reel compose हो रही है…');
    final temp=await getTemporaryDirectory();
    final stamp=DateTime.now().millisecondsSinceEpoch.toString();
    final generatedPath=temp.path+'/pm_generated_'+stamp+'.mp4';
    final backgroundPath=temp.path+'/pm_background_'+stamp+'.mp4';
    final mergedPath=temp.path+'/pm_reel_'+stamp+'.mp4';
    final request=await HttpClient().getUrl(Uri.parse(url));final response=await request.close();
    if(response.statusCode<200||response.statusCode>=300)throw Exception('Generated reel download failed.');
    await response.pipe(File(generatedPath).openWrite());
    await File(backgroundVideo!.path).copy(backgroundPath);
    final command="-y -i '$backgroundPath' -i '$generatedPath' -filter_complex \"[0:v]scale=1080:1920:force_original_aspect_ratio=increase,crop=1080:1920,setsar=1[bg];[1:v]scale=540:-2[fg];[bg][fg]overlay=(W-w)/2:(H-h)/2:shortest=1[out]\" -map \"[out]\" -map '0:a?' -c:v mpeg4 -q:v 3 -c:a copy -shortest '$mergedPath'";
    final session=await FFmpegKit.execute(command);
    final rc=await session.getReturnCode();
    if(!ReturnCode.isSuccess(rc))throw Exception('Background video composition failed. Try a different background clip.');
    p=VideoPlayerController.file(File(mergedPath));
   }else{p=VideoPlayerController.networkUrl(Uri.parse(url));}
   await p.initialize();if(!mounted){await p.dispose();return;}setState(()=>player=p);
  }catch(e){if(videoCreditReservation!=null){try{await Supabase.instance.client.rpc('refund_video_credit',params:{'p_reservation_id':videoCreditReservation});}catch(_){}}if(mounted)setState(()=>error=e.toString().replaceFirst('Exception: ',''));}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> _save() async {
  if(saving)return;final bytes=imageBytes;final url=imageUrl??(player!=null?player!.dataSource:null);if(bytes==null&&url==null)return;setState(()=>saving=true);
  try{final dir=await getApplicationDocumentsDirectory();final folder=Directory(dir.path+'/PixelMagicDownloads');if(!await folder.exists())await folder.create(recursive:true);final ext=bytes!=null?imageExt:imageUrl!=null?'png':'mp4';final path=folder.path+'/PixelMagic_AI_'+DateTime.now().millisecondsSinceEpoch.toString()+'.'+ext;if(bytes!=null){await File(path).writeAsBytes(bytes,flush:true);}else if(await File(url!).exists()){await File(url!).copy(path);}else{final req=await HttpClient().getUrl(Uri.parse(url!));final res=await req.close();if(res.statusCode<200||res.statusCode>=300)throw Exception('Download failed.');await res.pipe(File(path).openWrite());}await LocalDownloads.registerFile(path,mediaType:(ext=='png'||ext=='jpg')?'image':'video');var ok=false;try{await Gal.requestAccess();if(ext=='png'||ext=='jpg'){await Gal.putImage(path);}else{await Gal.putVideo(path);}ok=true;}catch(_){}if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(ok?'Gallery और PixelMagic Downloads में save हो गया।':'PixelMagic Downloads में save हो गया।')));}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Save failed: '+e.toString())));}finally{if(mounted)setState(()=>saving=false);}
 }
 void _setTask(String v){if(busy)return;setState(() { task=v; error=null; imageUrl=null; imageBytes=null; photo=null; videoFile=null; backgroundVideo=null; player?.dispose(); player=null; if(v=='edit_video'&&!['ltx-2.5','wan-3.0','kling-4.0'].contains(modelId)){modelId='ltx-2.5';duration=5;resolution='480p';} if(v!='edit_video'&&modelId=='kling-4.0'){modelId='ltx-2.5';duration=5;resolution='480p';} });if(v!='image')_refreshQuote();}
 @override void dispose(){prompt.dispose();player?.dispose();super.dispose();}
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('AI Creative Studio')),body:ListView(padding:const EdgeInsets.all(16),children:[
  const Text('Create with AI',style:TextStyle(fontSize:23,fontWeight:FontWeight.bold)),
  const SizedBox(height:6),const Text('Image बनाएं, photo को reel में बदलें या अपने video को AI से edit करें।'),
  const SizedBox(height:16),
  Wrap(spacing:8,runSpacing:8,children:[
   ChoiceChip(avatar:const Icon(Icons.image_outlined,size:18),label:const Text('Generate Image · Text to Image'),selected:task=='image',onSelected:busy?null:(_)=>_setTask('image')),
   ChoiceChip(avatar:const Icon(Icons.movie_outlined,size:18),label:const Text('Text to Reel'),selected:task=='text',onSelected:busy?null:(_)=>_setTask('text')),
   ChoiceChip(avatar:const Icon(Icons.photo_camera_back,size:18),label:const Text('Photo to Reel'),selected:task=='photo',onSelected:busy?null:(_)=>_setTask('photo')),
   ChoiceChip(avatar:const Icon(Icons.video_settings,size:18),label:const Text('Edit Existing Video'),selected:task=='edit_video',onSelected:busy?null:(_)=>_setTask('edit_video')),
  ]),
  if(task=='image')...[
   const SizedBox(height:14),OutlinedButton.icon(onPressed:busy?null:_pickPhoto,icon:const Icon(Icons.add_photo_alternate),label:Text(photo==null?'अपनी photo upload करके edit करें (optional)':'Photo selected · Change')),
   if(photo!=null)ClipRRect(borderRadius:BorderRadius.circular(14),child:Image.file(File(photo!.path),height:200,fit:BoxFit.contain)),
   const Text('Photo upload नहीं करेंगे तो Cloudflare FLUX.1 से नई image बनेगी।',style:TextStyle(fontSize:12,color:Colors.white60)),
  ],
  if(task=='photo'||task=='edit_video')...[
   const SizedBox(height:14),OutlinedButton.icon(onPressed:busy?null:(task=='photo'?_pickPhoto:_pickVideo),icon:Icon(task=='photo'?Icons.add_photo_alternate:Icons.video_file),label:Text(task=='photo'?(photo==null?'Photo चुनें':'Photo selected · Change'):(videoFile==null?'Edit करने के लिए video चुनें':'Video selected · Change'))),
   if(task=='photo'&&photo!=null)ClipRRect(borderRadius:BorderRadius.circular(14),child:Image.file(File(photo!.path),height:200,fit:BoxFit.contain)),
   if(task=='photo')OutlinedButton.icon(onPressed:busy?null:_pickBackgroundVideo,icon:const Icon(Icons.video_library_outlined),label:Text(backgroundVideo==null?'Background video upload (optional)':'Background video selected · Change')),
   if(task=='photo'&&backgroundVideo!=null)Text(backgroundVideo!.name,style:const TextStyle(color:Colors.white70,fontSize:12)),
   if(task=='edit_video'&&videoFile!=null)Text(videoFile!.name,style:const TextStyle(color:Colors.white70)),
  ],
  if(task!='image')...[
   const SizedBox(height:14),const Text('AI Model',style:TextStyle(fontWeight:FontWeight.w700)),
   DropdownButtonFormField<String>(value:modelId,decoration:const InputDecoration(border:OutlineInputBorder(),contentPadding:EdgeInsets.symmetric(horizontal:12,vertical:10)),items:_models.where((m)=>task=='edit_video'?['ltx-2.5','wan-3.0','kling-4.0'].contains(m.id):m.id!='kling-4.0').map((m)=>DropdownMenuItem(value:m.id,child:Text(m.label,overflow:TextOverflow.ellipsis))).toList(),onChanged:busy?null:(v){if(v!=null){setState(() { modelId=v; duration=_models.firstWhere((m)=>m.id==v).durations.contains(duration)?duration:_models.firstWhere((m)=>m.id==v).durations.first; resolution=_models.firstWhere((m)=>m.id==v).resolutions.first; });_refreshQuote();}}),
   const SizedBox(height:10),
   Row(children:[
    const Text('Video duration',style:TextStyle(fontWeight:FontWeight.w600)),
    const Spacer(),
    PopupMenuButton<int>(
     enabled:!busy,
     tooltip:'Choose video duration',
     onSelected:(d){setState(()=>duration=d);_refreshQuote();},
     itemBuilder:(context)=>(task=='edit_video'&&modelId=='wan-3.0'?List<int>.generate(14,(i)=>i+2):task=='edit_video'&&modelId=='kling-4.0'?List<int>.generate(28,(i)=>i+3):task=='edit_video'&&modelId=='ltx-2.5'&&resolution=='1080p'?List<int>.generate(30,(i)=>i+1):model.durations).map((d)=>PopupMenuItem<int>(value:d,child:Text('$d seconds'))).toList(),
     child:Container(
      padding:const EdgeInsets.symmetric(horizontal:14,vertical:9),
      decoration:BoxDecoration(color:const Color(0xFF172638),borderRadius:BorderRadius.circular(12),border:Border.all(color:const Color(0xFF55DCCB).withOpacity(.45))),
      child:Row(mainAxisSize:MainAxisSize.min,children:[Text('$duration sec',style:const TextStyle(fontWeight:FontWeight.w700,color:Color(0xFF55DCCB))),const SizedBox(width:6),const Icon(Icons.keyboard_arrow_down,size:19)]),
     ),
    ),
   ]),
   const SizedBox(height:12),const Text('Resolution',style:TextStyle(fontWeight:FontWeight.w600)),const SizedBox(height:6),
   SegmentedButton<String>(segments:model.resolutions.map((r)=>ButtonSegment(value:r,label:Text(r))).toList(),selected:{resolution},onSelectionChanged:busy?null:(v){setState(() { resolution=v.first; if(task=='edit_video'&&modelId=='ltx-2.5'&&resolution=='1080p'&&duration>30)duration=30; });_refreshQuote();}),
   if(audioAvailable) CheckboxListTile(
    contentPadding:EdgeInsets.zero, dense:true, controlAffinity:ListTileControlAffinity.leading,
    value:includeAudio, onChanged:busy?null:(v){setState(()=>includeAudio=v??false);_refreshQuote();},
    title:const Text('वीडियो में AI ऑडियो भी जोड़ें',style:TextStyle(fontWeight:FontWeight.w600)),
    subtitle:const Text('चालू रहने पर वीडियो में आवाज़ और माहौल की ध्वनि बनेगी।',style:TextStyle(fontSize:11,color:Colors.white60)),
   ),
  ],
  if(task!='image')...[
   const SizedBox(height:10),
   Card(child:Padding(padding:const EdgeInsets.all(12),child:quoteLoading?const Text('अंतिम कीमत निकाली जा रही है…'):videoQuote!=null?Text('अंतिम कीमत: ₹${(videoQuote!['charge_inr'] as num).toStringAsFixed(2)} · ${videoQuote!['coins_required']} Video Coins',style:const TextStyle(fontWeight:FontWeight.w600)):Text(quoteError??'Video pricing unavailable. Generation is blocked until pricing loads.',style:const TextStyle(color:Colors.orangeAccent)))),
  ],
  const SizedBox(height:14),
  Row(crossAxisAlignment:CrossAxisAlignment.end,children:[Expanded(child:TextField(controller:prompt,minLines:3,maxLines:6,maxLength:2000,decoration:InputDecoration(labelText:task=='image'?(photo==null?'Describe the image':'Photo में क्या बदलना है?'):task=='photo'?'Photo में कैसी movement चाहिए?':task=='edit_video'?'Video में क्या बदलना है?':'Describe your reel'))),VoicePromptButton(enabled:!busy,onRecognized:(w){prompt.value=TextEditingValue(text:w,selection:TextSelection.collapsed(offset:w.length));})]),
  const SizedBox(height:10),
  if(config.isNotEmpty)Text('Cloudflare: '+(config['cloudflare']==true?'Ready':'Secret required')+' · Magic Hour: '+(config['magic_hour']==true?'Ready':'Secret required')+' · fal.ai: '+(config['fal']==true?'Ready':'Secret required'),style:const TextStyle(fontSize:11,color:Colors.white54)),
  FilledButton.icon(onPressed:busy||(task!='image'&&(quoteLoading||videoQuote==null))?null:_generate,icon:const Icon(Icons.auto_awesome),label:Text(busy?'Generating…':task=='image'?(photo==null?'Generate Image':'Edit Photo'):task=='photo'?'Generate Photo Reel':task=='edit_video'?'Edit Video with AI':'Generate Reel')),
  if(busy)...[const SizedBox(height:12),const LinearProgressIndicator(),if(stage!=null)Padding(padding:const EdgeInsets.only(top:8),child:Text(stage!))],
  if(error!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(error!,style:const TextStyle(color:Colors.redAccent))),
  if(imageBytes!=null)...[const SizedBox(height:18),ClipRRect(borderRadius:BorderRadius.circular(14),child:Image.memory(imageBytes!,fit:BoxFit.contain)),FilledButton.icon(onPressed:saving?null:_save,icon:const Icon(Icons.download),label:Text(saving?'Saving…':'Download image'))],
  if(imageUrl!=null)...[const SizedBox(height:18),ClipRRect(borderRadius:BorderRadius.circular(14),child:Image.network(imageUrl!,errorBuilder:(_,__,___)=>const Text('Could not load image.'))),FilledButton.icon(onPressed:saving?null:_save,icon:const Icon(Icons.download),label:Text(saving?'Saving…':'Download edited image'))],
  if(player!=null&&player!.value.isInitialized)...[const SizedBox(height:18),AspectRatio(aspectRatio:player!.value.aspectRatio,child:VideoPlayer(player!)),FilledButton.tonalIcon(onPressed:()=>setState(()=>player!.value.isPlaying?player!.pause():player!.play()),icon:Icon(player!.value.isPlaying?Icons.pause:Icons.play_arrow),label:const Text('Play / Pause')),FilledButton.icon(onPressed:saving?null:_save,icon:const Icon(Icons.download),label:Text(saving?'Saving…':'Download video'))],
  const SizedBox(height:18),const Text('Video duration और resolution चुने हुए model की published capabilities के अनुसार हैं।',style:TextStyle(color:Colors.white54,fontSize:11)),
 ]));
}