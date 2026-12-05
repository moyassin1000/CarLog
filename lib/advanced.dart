import 'dart:async';
import 'commercial.dart';
import 'ad_config.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sqflite/sqflite.dart';
import 'package:url_launcher/url_launcher.dart';

const bridge=MethodChannel('carlog/native');
final localAuth=LocalAuthentication();
Future<bool> unlock(bool ar)async{
  try{return await localAuth.authenticate(localizedReason:ar?'افتح CarLog باستخدام قفل الجهاز':'Unlock CarLog with device authentication',options:const AuthenticationOptions(stickyAuth:true));}catch(_){return false;}
}
Future<bool> protectedEntry(bool ar)async{
  final prefs=await SharedPreferences.getInstance();
  return !(prefs.getBool('device_lock')??false)||await unlock(ar);
}
Future<void> updateHomeWidget(int odo,int due)async{
  try{await bridge.invokeMethod('widget',{'odo':odo,'due':due});}catch(_){}
}
Future<bool> locatePermission()async{
  if(!await Geolocator.isLocationServiceEnabled())return false;
  var p=await Geolocator.checkPermission();
  if(p==LocationPermission.denied)p=await Geolocator.requestPermission();
  return p==LocationPermission.always||p==LocationPermission.whileInUse;
}
class Vault {
  static final storage=const FlutterSecureStorage();
  static final cipher=AesGcm.with256bits();
  static Future<SecretKey> key({required bool create})async{
    final saved=await storage.read(key:'carlog_vault_key_v1');
    if(saved!=null)return SecretKey(base64Decode(saved));
    if(!create)throw StateError('Encryption key unavailable');
    final k=await cipher.newSecretKey();
    await storage.write(key:'carlog_vault_key_v1',value:base64Encode(await k.extractBytes()));
    return k;
  }
  static Future<void> seal(File source,File target)async{
    if(await source.length()>30*1024*1024)throw StateError('Maximum 30 MB');
    final b=await cipher.encrypt(await source.readAsBytes(),secretKey:await key(create:true));
    await target.writeAsBytes(utf8.encode(jsonEncode({'v':1,'n':base64Encode(b.nonce),'m':base64Encode(b.mac.bytes),'c':base64Encode(b.cipherText)})),flush:true);
  }
  static Future<Uint8List> open(File source)async{
    final j=jsonDecode(await source.readAsString()) as Map;
    if(j['v']!=1)throw const FormatException();
    final b=SecretBox(base64Decode(j['c'] as String),nonce:base64Decode(j['n'] as String),mac:Mac(base64Decode(j['m'] as String)));
    return Uint8List.fromList(await cipher.decrypt(b,secretKey:await key(create:false)));
  }
}
class AdControls {
  static bool enabled=true, native=true, fullscreen=true, open=false, reward=true;
  static bool busy=false;
  static Map<String,dynamic>? remote;
  static Future<void> loadRemote()async{remote=await fetchRemoteAds();await init();}
  static int transitions=0;
  static final DateTime sessionStart=DateTime.now();
  static DateTime? last;
  static final history=<DateTime>[];
  static Future<void> init()async{
    final p=await SharedPreferences.getInstance();
    enabled=p.getBool('ads_enabled')??true;native=p.getBool('ads_native')??true;fullscreen=p.getBool('ads_fullscreen')??true;open=p.getBool('ads_open')??false;reward=p.getBool('ads_reward')??true;
    final r=remote;if(r!=null){enabled=enabled&&r['enabled']!=false;native=native&&r['native']!=false;fullscreen=fullscreen&&r['fullscreen']!=false;open=open&&r['app_open']!=false;reward=reward&&r['reward']!=false;}
  }
  static Future<void> set(String key,bool value)async{
    final p=await SharedPreferences.getInstance();await p.setBool(key,value);await init();
  }
  static bool available(){
    final now=DateTime.now();history.removeWhere((d)=>now.difference(d).inMinutes>=60);
    return now.difference(sessionStart).inSeconds>=180&&canShowAds&&enabled&&!busy&&history.length<4&&(last==null||now.difference(last!).inSeconds>=180);
  }
  static void mark(){last=DateTime.now();history.add(last!);}
  static InterstitialAd? cached;
  static bool loading=false;
  static void preload(){
    if(!canShowAds||!enabled||!fullscreen||loading||cached!=null||AdConfig.interstitial.isEmpty)return;
    loading=true;
    InterstitialAd.load(adUnitId:AdConfig.interstitial,request:const AdRequest(),adLoadCallback:InterstitialAdLoadCallback(onAdLoaded:(ad){loading=false;cached=ad;},onAdFailedToLoad:(_){loading=false;}));
  }
  static void transition(){
    transitions++;
    if(!fullscreen||!available()||transitions<5||cached==null){preload();return;}
    transitions=0;final ad=cached!;cached=null;busy=true;
    ad.fullScreenContentCallback=FullScreenContentCallback(onAdShowedFullScreenContent:(_)=>mark(),onAdDismissedFullScreenContent:(a){a.dispose();busy=false;preload();},onAdFailedToShowFullScreenContent:(a,e){a.dispose();busy=false;preload();});
    ad.show();
  }
  static AppOpenAd? opening;
  static bool openLoading=false;
  static DateTime? loadedOpen;
  static void preloadOpen(){
    if(!canShowAds||!enabled||!open||openLoading||opening!=null||AdConfig.appOpen.isEmpty)return;
    openLoading=true;
    AppOpenAd.load(adUnitId:AdConfig.appOpen,request:const AdRequest(),adLoadCallback:AppOpenAdLoadCallback(onAdLoaded:(a){openLoading=false;opening=a;loadedOpen=DateTime.now();},onAdFailedToLoad:(_){openLoading=false;}));
  }
  static Future<void> showOpening()async{
    final p=await SharedPreferences.getInstance();
    final seen=p.getBool('entry_seen')??false;await p.setBool('entry_seen',true);
    if(!seen||!open||!available()||opening==null)return;
    final now=DateTime.now(),lastOpen=p.getInt('last_open_ad')??0;
    if(now.millisecondsSinceEpoch-lastOpen<14400000)return;
    final a=opening!;opening=null;
    if(loadedOpen==null||now.difference(loadedOpen!).inHours>=4){a.dispose();return;}
    final done=Completer<void>();busy=true;
    a.fullScreenContentCallback=FullScreenContentCallback(onAdShowedFullScreenContent:(_){mark();p.setInt('last_open_ad',now.millisecondsSinceEpoch);},onAdDismissedFullScreenContent:(x){x.dispose();busy=false;if(!done.isCompleted)done.complete();},onAdFailedToShowFullScreenContent:(x,e){x.dispose();busy=false;if(!done.isCompleted)done.complete();});
    a.show();await done.future;
  }
}
class InlineNative extends StatefulWidget{
  const InlineNative({super.key});
  @override State<InlineNative> createState()=>_InlineNativeState();
}
class _InlineNativeState extends State<InlineNative>{
  NativeAd? ad;bool ready=false;
  @override void initState(){super.initState();if(!canShowAds||!AdControls.enabled||!AdControls.native||AdConfig.native.isEmpty)return;
    try{ad=NativeAd(adUnitId:AdConfig.native,request:const AdRequest(),nativeTemplateStyle:NativeTemplateStyle(templateType:TemplateType.small),listener:NativeAdListener(onAdLoaded:(_){if(mounted)setState(()=>ready=true);},onAdFailedToLoad:(a,e){a.dispose();ad=null;}));ad!.load();}catch(_){}
  }
  @override void dispose(){ad?.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>ready&&ad!=null&&canShowAds&&AdControls.enabled&&AdControls.native?SizedBox(height:120,child:AdWidget(ad:ad!)):const SizedBox.shrink();
}
class TripTracker extends StatefulWidget{
  const TripTracker({super.key,required this.ar,required this.db,required this.vehicle});
  final bool ar;final Database db;final int vehicle;
  @override State<TripTracker> createState()=>_TripTrackerState();
}
class _TripTrackerState extends State<TripTracker> with WidgetsBindingObserver{
  final points=<Position>[];StreamSubscription<Position>? sub;DateTime? started;double meters=0;bool running=false;
  String t(String a,String e)=>widget.ar?a:e;
  @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);}
  @override void dispose(){WidgetsBinding.instance.removeObserver(this);sub?.cancel();super.dispose();}
  @override void didChangeAppLifecycleState(AppLifecycleState state){if(state==AppLifecycleState.paused&&running)stop();}
  void msg(String s){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(s)));}
  Future<void> start()async{
    if(!await locatePermission()){msg(t('فعّل إذن الموقع','Enable location permission'));return;}
    if(!mounted)return;setState((){running=true;started=DateTime.now();points.clear();meters=0;});
    sub=Geolocator.getPositionStream(locationSettings:const LocationSettings(accuracy:LocationAccuracy.high,distanceFilter:10)).listen((p){
      if(!mounted||!running||p.accuracy>65||points.length>=20000)return;
      if(points.isNotEmpty){final q=points.last;final d=Geolocator.distanceBetween(q.latitude,q.longitude,p.latitude,p.longitude);if(d>1000)return;meters+=d;}
      setState(()=>points.add(p));
    },onError:(_){stop();msg(t('توقف الموقع','Location stopped'));});
  }
  Future<void> stop()async{await sub?.cancel();sub=null;if(mounted)setState(()=>running=false);}
  Future<void> save()async{
    if(running||points.length<2)return;
    final current=await widget.db.query('vehicles',where:'id=?',whereArgs:[widget.vehicle]);
    if(current.isEmpty)return;
    final start=points.first,end=points.last;
    await widget.db.insert('records',{'vehicle':widget.vehicle,'kind':'trip','title':'GPS trip','day':started!.toIso8601String().substring(0,10),'odo':current.first['odo'],'cost':0.0,'liters':0.0,'due':null,'dueOdo':null,'note':'${(meters/1000).toStringAsFixed(2)} km; ${DateTime.now().difference(started!).inMinutes} min; start ${start.latitude},${start.longitude}; end ${end.latitude},${end.longitude}'});
    if(mounted)Navigator.pop(context,true);
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text(t('تسجيل رحلة GPS','GPS trip recorder'))),body:Padding(padding:const EdgeInsets.all(20),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Text(t('التسجيل أثناء بقاء الشاشة مفتوحة فقط. لا تتعامل مع الهاتف أثناء القيادة.','Foreground only. Do not handle the phone while driving.')),
    Text('${(meters/1000).toStringAsFixed(2)} km',style:Theme.of(context).textTheme.displaySmall),
    Text('${points.length} GPS points'),
    if(points.length>1)Expanded(child:CustomPaint(painter:RouteSketch(List.of(points)),child:const SizedBox.expand()))else const Spacer(),
    FilledButton(onPressed:running?stop:start,child:Text(running?t('إيقاف','Stop'):t('بدء تسجيل جديد','Start new trip'))),
    OutlinedButton(onPressed:!running&&points.length>1?save:null,child:Text(t('حفظ الرحلة','Save trip'))),
  ])));
}
class RouteSketch extends CustomPainter{
  RouteSketch(this.points);final List<Position> points;
  @override void paint(Canvas canvas,Size size){
    if(points.length<2)return;
    double minX=points.first.longitude,maxX=minX,minY=points.first.latitude,maxY=minY;
    for(final p in points){if(p.longitude<minX)minX=p.longitude;if(p.longitude>maxX)maxX=p.longitude;if(p.latitude<minY)minY=p.latitude;if(p.latitude>maxY)maxY=p.latitude;}
    final dx=(maxX-minX).clamp(.00001,360).toDouble(),dy=(maxY-minY).clamp(.00001,180).toDouble();
    final path=Path();for(var i=0;i<points.length;i++){final p=points[i];final x=12+(p.longitude-minX)/dx*(size.width-24),y=12+(maxY-p.latitude)/dy*(size.height-24);if(i==0)path.moveTo(x,y);else path.lineTo(x,y);}
    canvas.drawPath(path,Paint()..color=Colors.lightBlue..strokeWidth=3..style=PaintingStyle.stroke);
  }
  @override bool shouldRepaint(covariant RouteSketch old)=>true;
}
Future<void> scanInvoice(BuildContext context,bool ar)async{
  final source=await showDialog<ImageSource>(context:context,builder:(c)=>SimpleDialog(title:Text(ar?'مصدر الصورة':'Image source'),children:[SimpleDialogOption(onPressed:()=>Navigator.pop(c,ImageSource.camera),child:Text(ar?'الكاميرا':'Camera')),SimpleDialogOption(onPressed:()=>Navigator.pop(c,ImageSource.gallery),child:Text(ar?'صورة من الهاتف':'Gallery'))]));
  if(source==null)return;final x=await ImagePicker().pickImage(source:source);if(x==null)return;
  final reader=TextRecognizer(script:TextRecognitionScript.latin);
  try{
    final result=await reader.processImage(InputImage.fromFilePath(x.path));
    if(!context.mounted)return;
    await showDialog<void>(context:context,builder:(c)=>AlertDialog(title:Text(ar?'النص المستخرج (راجع الدقة)':'Recognized text (verify accuracy)'),content:SingleChildScrollView(child:SelectableText(result.text.isEmpty?'—':result.text)),actions:[TextButton(onPressed:(){Clipboard.setData(ClipboardData(text:result.text));Navigator.pop(c);},child:Text(ar?'نسخ النص':'Copy text'))]));
  }finally{await reader.close();}
}
class ObdPage extends StatefulWidget{
  const ObdPage({super.key,required this.ar});final bool ar;
  @override State<ObdPage> createState()=>_ObdPageState();
}
class _ObdPageState extends State<ObdPage>{
  List<Map<String,dynamic>> devices=[];String? address;String result='';bool busy=false;
  String t(String a,String e)=>widget.ar?a:e;
  Future<void> run(Future<void> Function() fn)async{if(busy)return;setState(()=>busy=true);try{await fn();}catch(e){if(mounted)setState(()=>result=t('تعذر الاتصال. تحقق من الاقتران والصلاحيات.','Connection failed. Check pairing and permissions.'));}finally{if(mounted)setState(()=>busy=false);}}
  Future<void> list()async{final r=await bridge.invokeMethod<List<dynamic>>('paired');if(mounted)setState(()=>devices=(r??[]).map((x)=>Map<String,dynamic>.from(x as Map)).toList());}
  Future<void> read()async{final r=await bridge.invokeMethod<String>('obdRead',{'address':address});if(mounted)setState(()=>result=r??'No response');}
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('OBD-II')),body:ListView(padding:const EdgeInsets.all(16),children:[
    Text(t('اقرن محول ELM327 Bluetooth Classic من إعدادات الهاتف أولاً. قراءة فقط. استخدم والسيارة متوقفة بأمان.','Pair a Bluetooth Classic ELM327 adapter in Android settings first. Read-only; use while safely parked.')),
    FilledButton(onPressed:busy?null:()=>run(list),child:Text(t('الأجهزة المقترنة','Paired devices'))),
    for(final d in devices)RadioListTile<String>(value:d['address'] as String,groupValue:address,onChanged:busy?null:(v)=>setState(()=>address=v),title:Text(d['name'] as String),subtitle:Text(d['address'] as String)),
    FilledButton(onPressed:busy||address==null?null:()=>run(read),child:Text(t('قراءة بيانات المحرك والأكواد','Read engine data and codes'))),
    if(busy)const LinearProgressIndicator(),
    SelectableText(result),
    Text(t('القراءات الخام ليست تشخيصاً مؤكداً. لا يدعم BLE أو Wi-Fi.','Raw readings are not a confirmed diagnosis. BLE/Wi-Fi unsupported.')),
  ]));
}
