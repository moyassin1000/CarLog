import 'dart:async';
import 'ad_config.dart';
import 'dart:convert';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// Never change to production until actual ad identifiers and privacy messages are configured.
bool get testAdsOnly=>!AdConfig.live;
bool canShowAds=false;
Future<void> refreshConsent()async{
  final done=Completer<void>();
  Future<void> finish()async{
    try{canShowAds=testAdsOnly||(AdConfig.validAppId&&await ConsentInformation.instance.canRequestAds());}catch(_){canShowAds=testAdsOnly;}
    if(!done.isCompleted)done.complete();
  }
  if(testAdsOnly){canShowAds=true;return;}
  try{
    ConsentInformation.instance.requestConsentInfoUpdate(ConsentRequestParameters(),(){
      ConsentForm.loadAndShowConsentFormIfRequired((_)=>finish());
    },(_)=>finish());
    await done.future.timeout(const Duration(seconds:15));
  }catch(_){}
}
Future<bool> privacyOptions()async{
  final c=Completer<bool>();
  try{
    ConsentForm.showPrivacyOptionsForm((error)async{
      try{canShowAds=testAdsOnly||(AdConfig.validAppId&&await ConsentInformation.instance.canRequestAds());}catch(_){}
      if(!c.isCompleted)c.complete(error==null);
    });
    return await c.future.timeout(const Duration(seconds:15),onTimeout:()=>false);
  }catch(_){return false;}
}
class SafeBackup{
  static bool busy=false;
  static Future<Map<String,Object?>> snapshot(Database db)async=>db.transaction((tx)async=>{'schema':2,'vehicles':await tx.query('vehicles',orderBy:'id'),'records':await tx.query('records',orderBy:'id'),'details':await tx.query('details',orderBy:'vehicle,key')});
  static Future<void> enable(Database db)async{
    final c=Supabase.instance.client,u=c.auth.currentUser;
    if(u==null)throw StateError('Sign in first');
    final remote=await c.from('carlog_backups').select('updated_at,payload').eq('user_id',u.id).maybeSingle();
    if(remote!=null)throw StateError('Existing backup: resolve manually before enabling automatic backup');
    final p=await SharedPreferences.getInstance();
    await p.setString('auto_owner',u.id);await p.setString('auto_rev','');await p.setBool('auto_enabled',true);
    await push(db);
  }
  static Future<void> disable()async{final p=await SharedPreferences.getInstance();await p.setBool('auto_enabled',false);}
  static Future<void> push(Database db)async{
    if(busy)return;busy=true;
    try{
      final p=await SharedPreferences.getInstance();if(!(p.getBool('auto_enabled')??false))return;
      final c=Supabase.instance.client,u=c.auth.currentUser;
      if(u==null||p.getString('auto_owner')!=u.id)return;
      final data=await snapshot(db);if(c.auth.currentUser?.id!=u.id)return;
      final rev=p.getString('auto_rev')??'',next=DateTime.now().toUtc().toIso8601String(),encoded=jsonEncode(data);
      if(p.getString('auto_last_payload')==encoded&&rev.isNotEmpty)return;
      if(rev.isEmpty){await c.from('carlog_backups').insert({'user_id':u.id,'payload':data,'updated_at':next});}
      else{
        final row=await c.from('carlog_backups').update({'payload':data,'updated_at':next}).eq('user_id',u.id).eq('updated_at',rev).select('updated_at').maybeSingle();
        if(row==null){await disable();await p.setString('auto_status','conflict');return;}
      }
      await p.setString('auto_rev',next);await p.setString('auto_last_payload',encoded);await p.setString('auto_status','ok');
    }catch(_){final p=await SharedPreferences.getInstance();await p.setString('auto_status','retry_or_conflict');}
    finally{busy=false;}
  }
  static Future<String> status()async{final p=await SharedPreferences.getInstance();return (p.getBool('auto_enabled')??false)?(p.getString('auto_status')??'enabled'):'off';}
}
Future<String> diagnosis(String symptom)async{
  if(symptom.trim().isEmpty||symptom.length>1200)throw const FormatException();
  final client=Supabase.instance.client;if(client.auth.currentUser==null)throw StateError('Sign in first');
  final r=await client.functions.invoke('carlog-diagnose',body:{'symptom':symptom.trim()});
  final data=r.data;
  if(r.status!=200||data is! Map||data['answer'] is! String)throw StateError('Diagnostic service unavailable');
  return data['answer'] as String;
}
Future<void> deleteCloudAccount()async{
  final c=Supabase.instance.client;
  final r=await c.functions.invoke('carlog-delete-account',body:{'confirm':'DELETE'});
  if(r.status!=200||r.data is! Map||r.data['deleted']!=true)throw StateError('Deletion failed');
  await SafeBackup.disable();await c.auth.signOut();
}
Future<Map<String,dynamic>?> fetchRemoteAds()async{
  try{return await Supabase.instance.client.from('carlog_ad_settings').select('enabled,native,fullscreen,app_open,reward').eq('id',1).maybeSingle();}catch(_){return null;}
}
