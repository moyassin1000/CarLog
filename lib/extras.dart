import 'dart:async';
import 'advanced.dart';
import 'commercial.dart';
import 'ad_config.dart';
import 'design.dart';
import 'driver_tools.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

final notifications=FlutterLocalNotificationsPlugin();
bool notificationsReady=false;
bool cloudReady=false;
Future<void> initServices() async {
  try {
    tzdata.initializeTimeZones();
    await notifications.initialize(const InitializationSettings(android:AndroidInitializationSettings('@mipmap/ic_launcher')));
    notificationsReady=true;
  } catch (_) {}
  const url=String.fromEnvironment('SUPABASE_URL');
  const key=String.fromEnvironment('SUPABASE_ANON_KEY');
  if(url.isNotEmpty&&key.isNotEmpty){
    try{await Supabase.initialize(url:url,anonKey:key);cloudReady=true;}catch(_){}
  }
}
Future<void> setupExtras(Database db) async{
  await db.execute('CREATE TABLE IF NOT EXISTS details(vehicle INTEGER NOT NULL REFERENCES vehicles(id) ON DELETE CASCADE, key TEXT NOT NULL, value TEXT NOT NULL, PRIMARY KEY(vehicle,key))');
  await db.execute('CREATE TABLE IF NOT EXISTS documents(id INTEGER PRIMARY KEY AUTOINCREMENT, vehicle INTEGER NOT NULL REFERENCES vehicles(id) ON DELETE CASCADE, name TEXT NOT NULL, path TEXT NOT NULL)');
}
String reminderKey(Map<String,Object?> r) {
  final k=r['kind'] as String;
  if(k=='oil'||k=='insurance')return '${r['vehicle']}:$k';
  return '${r['vehicle']}:$k:${(r['title'] as String).trim().toLowerCase()}';
}
Future<void> syncReminders(Database db,bool ar) async{
  if(!notificationsReady)return;
  try{
    final rows=await db.query('records',orderBy:'day DESC,id DESC');
    final seen=<String>{};
    await notifications.cancelAll();
    final now=DateTime.now();
    for(final r in rows){
      if(!seen.add(reminderKey(r)))continue;
      final date=DateTime.tryParse(r['due'] as String? ?? '');
      if(date==null)continue;
      final id=r['id'] as int;
      for(final lead in [7,1,0]){
        final day=DateTime(date.year,date.month,date.day-lead,9);
        if(day.isBefore(now))continue;
        await notifications.zonedSchedule(id*10+([7,1,0].indexOf(lead)),ar?'تذكير CarLog':'CarLog reminder', (r['title'] as String).isEmpty?(r['kind'] as String):r['title'] as String,
          tz.TZDateTime.from(day,tz.UTC),const NotificationDetails(android:AndroidNotificationDetails('carlog_due','CarLog maintenance',channelDescription:'Maintenance and renewal reminders',importance:Importance.high)),androidScheduleMode:AndroidScheduleMode.inexactAllowWhileIdle);
      }
    }
  }catch(_){}
}

class AdsManager {
  static bool showing=false;
  static DateTime? last;
  static final List<DateTime> history=[];
  static Future<bool> reward() async{
    if(AdConfig.rewarded.isEmpty||!canShowAds||showing||!AdControls.enabled||!AdControls.reward||AdControls.busy)return false;
    AdControls.busy=true;
    showing=true;
    final c=Completer<bool>();bool earned=false;
    try{
      await RewardedAd.load(adUnitId:AdConfig.rewarded,request:const AdRequest(),rewardedAdLoadCallback:RewardedAdLoadCallback(onAdLoaded:(ad){
        ad.fullScreenContentCallback=FullScreenContentCallback(onAdDismissedFullScreenContent:(a){a.dispose();if(!c.isCompleted)c.complete(earned);},onAdFailedToShowFullScreenContent:(a,e){a.dispose();if(!c.isCompleted)c.complete(false);});
        ad.show(onUserEarnedReward:(_,__)=>earned=true);
      },onAdFailedToLoad:(_){if(!c.isCompleted)c.complete(false);}));
      return await c.future;
    }catch(_){return false;}finally{showing=false;AdControls.busy=false;}
  }
}
class ToolsPanel extends StatefulWidget{
  const ToolsPanel({super.key,required this.db,required this.vehicle,required this.ar,required this.records,required this.car,required this.onChanged});
  final Database db;final int vehicle;final bool ar;final List<Map<String,Object?>> records;final Map<String,Object?> car;final Future<void> Function() onChanged;
  @override State<ToolsPanel> createState()=>_ToolsPanelState();
}
class _ToolsPanelState extends State<ToolsPanel>{
  String tr(String a,String e)=>widget.ar?a:e;
  Map<String,String> details={};List<Map<String,Object?>> docs=[];
  bool busy=false;
  @override void initState(){super.initState();load();}
  @override void didUpdateWidget(covariant ToolsPanel old){super.didUpdateWidget(old);if(old.vehicle!=widget.vehicle)load();}
  Future<void> load()async{
    final v=widget.vehicle;
    final d=await widget.db.query('details',where:'vehicle=?',whereArgs:[v]);
    final files=await widget.db.query('documents',where:'vehicle=?',whereArgs:[v]);
    if(mounted&&v==widget.vehicle)setState((){details={for(final r in d)r['key'] as String:r['value'] as String};docs=files;});
  }
  void message(String s){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(s)));}
  Future<void> run(Future<void> Function() fn)async{
    if(busy)return;
    setState(()=>busy=true);
    try{await fn();}catch(_){message(tr('تعذر إتمام العملية','Operation failed'));}finally{if(mounted)setState(()=>busy=false);}
  }
  Future<bool> confirm(String title)async=>await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:Text(title),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:Text(tr('إلغاء','Cancel'))),FilledButton(onPressed:()=>Navigator.pop(c,true),child:Text(tr('تأكيد','Confirm')))]))??false;
  Future<void> fields(String heading,Map<String,String> labels)async{
    final cs={for(final k in labels.keys)k:TextEditingController(text:details[k]??'')};
    final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:Text(heading),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[for(final k in labels.keys)TextField(controller:cs[k],decoration:InputDecoration(labelText:labels[k]))])),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:Text(tr('إلغاء','Cancel'))),FilledButton(onPressed:()=>Navigator.pop(c,true),child:Text(tr('حفظ','Save')))]));
    if(ok==true){
      await widget.db.transaction((tx)async{for(final k in cs.keys){await tx.insert('details',{'vehicle':widget.vehicle,'key':k,'value':cs[k]!.text.trim()},conflictAlgorithm:ConflictAlgorithm.replace);}});
      await load();
    }
    for(final c in cs.values)c.dispose();
  }
  double sum(Iterable<Map<String,Object?>> r)=>r.fold(0.0,(s,x)=>s+(x['cost'] as num).toDouble());
  String csvCell(Object? v){var s=v?.toString()??'';if(s.startsWith('=')||s.startsWith('+')||s.startsWith('-')||s.startsWith('@'))s="'$s";return '"${s.replaceAll('"','""')}"';}
  Future<Map<String,Object?>> snapshot()async=>{'schema':2,'vehicles':await widget.db.query('vehicles'),'records':await widget.db.query('records'),'details':await widget.db.query('details')};
  Future<void> restore(Map<String,dynamic> data)async{
    if(data['schema']!=2||data['vehicles'] is! List||data['records'] is! List||data['details'] is! List)throw const FormatException();
    if(!await confirm(tr('استبدال كل سجلات السيارات الحالية بالنسخة الاحتياطية؟ لن تُحذف ملفات المستندات من القرص لكن ستُفصل عن السيارات.','Replace all current vehicle records with backup? Document files are not included and will be detached.')))return;
    await widget.db.transaction((tx)async{
      await tx.delete('vehicles');
      for(final table in ['vehicles','records','details']){
        for(final item in data[table] as List){await tx.insert(table,Map<String,Object?>.from(item as Map));}
      }
    });
    await widget.onChanged();await load();message(tr('تمت الاستعادة','Restored'));
  }
  Future<void> shareFile(String name,List<int> bytes)async{
    final file=File(p.join((await getTemporaryDirectory()).path,name));
    await file.writeAsBytes(bytes,flush:true);
    await Share.shareXFiles([XFile(file.path)]);
  }
  Future<void> csv()async{
    final lines=['date,type,title,odometer,cost,liters_or_kwh,due,due_odometer,note',for(final r in widget.records)['day','kind','title','odo','cost','liters','due','dueOdo','note'].map((k)=>csvCell(r[k])).join(',')];
    await shareFile('CarLog-report.csv',utf8.encode('\uFEFF${lines.join('\r\n')}'));
  }
  Future<void> pdf()async{
    // Embed an Arabic-compatible system font where available; report stays English-labelled.
    pw.Font? font;
    for(final path in ['/system/fonts/NotoSansArabic-Regular.ttf','/system/fonts/NotoNaskhArabic-Regular.ttf','/system/fonts/NotoSans-Regular.ttf']){
      final file=File(path);if(await file.exists()){font=pw.Font.ttf(ByteData.sublistView(await file.readAsBytes()));break;}
    }
    final doc=pw.Document(theme:font==null?null:pw.ThemeData.withFont(base:font,bold:font));
    String safe(Object? value){final s=value?.toString()??'';return font==null?s.replaceAll(RegExp(r'[^\x20-\x7E]'),'?'):s;}
    doc.addPage(pw.MultiPage(build:(_)=>[pw.Header(level:0,text:'CarLog - Vehicle service history'),pw.Text('Vehicle: ${safe(widget.car['name'])}'),pw.Text('Odometer: ${widget.car['odo']} km'),pw.Text('Total expenses: ${sum(widget.records).toStringAsFixed(2)}'),pw.SizedBox(height:12),pw.TableHelper.fromTextArray(headers:['Date','Type','Description','km','Cost'],data:[for(final r in widget.records)[safe(r['day']),safe(r['kind']),safe(r['title']),safe(r['odo']),safe(r['cost'])]]),pw.SizedBox(height:10),pw.Text('User-entered data; not an independently verified service certificate.')]));
    await shareFile('CarLog-history.pdf',await doc.save());
  }
  Future<void> addDocument()async{
    final result=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:['pdf','jpg','jpeg','png','webp']);
    final item=result?.files.single;if(item?.path==null)return;
    final dir=Directory(p.join((await getApplicationDocumentsDirectory()).path,'carlog-docs'));await dir.create(recursive:true);
    final dest=p.join(dir.path,'${DateTime.now().microsecondsSinceEpoch}-${p.basename(item!.name)}');
    final encrypted='$dest.clvault';
    await Vault.seal(File(item.path!),File(encrypted));
    await widget.db.insert('documents',{'vehicle':widget.vehicle,'name':item.name,'path':encrypted});await load();
  }
  Future<void> deleteDocument(Map<String,Object?> d)async{
    if(!await confirm(tr('حذف المستند؟','Delete document?')))return;
    final file=File(d['path'] as String);if(await file.exists())await file.delete();
    await widget.db.delete('documents',where:'id=?',whereArgs:[d['id']]);await load();
  }
  Future<void> restoreFile()async{
    final r=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:['json']);
    final path=r?.files.single.path;if(path==null)return;
    final file=File(path);if(await file.length()>20*1024*1024)throw const FormatException();
    await restore(Map<String,dynamic>.from(jsonDecode(await file.readAsString()) as Map));
  }
  Future<void> cloud()async{
    if(!cloudReady){message(tr('الخدمة السحابية غير مهيأة في هذا الإصدار','Cloud service not configured for this build'));return;}
    final client=Supabase.instance.client;
    final email=TextEditingController(),password=TextEditingController();
    final choice=await showDialog<String>(context:context,builder:(c)=>AlertDialog(title:Text(tr('الحساب والنسخ السحابي','Account and cloud backup')),content:client.auth.currentUser==null?Column(mainAxisSize:MainAxisSize.min,children:[TextField(controller:email,keyboardType:TextInputType.emailAddress,decoration:const InputDecoration(labelText:'Email')),TextField(controller:password,obscureText:true,decoration:const InputDecoration(labelText:'Password'))]):Text(client.auth.currentUser!.email??''),actions:client.auth.currentUser==null?[TextButton(onPressed:()=>Navigator.pop(c,'google'),child:const Text('Google')),TextButton(onPressed:()=>Navigator.pop(c,'signup'),child:Text(tr('إنشاء حساب','Sign up'))),FilledButton(onPressed:()=>Navigator.pop(c,'login'),child:Text(tr('دخول','Sign in')))]:[TextButton(onPressed:()=>Navigator.pop(c,'logout'),child:Text(tr('خروج','Sign out'))),TextButton(onPressed:()=>Navigator.pop(c,'restore'),child:Text(tr('استعادة','Restore'))),TextButton(onPressed:()=>Navigator.pop(c,'erase'),child:Text(tr('حذف النسخة','Delete backup'))),FilledButton(onPressed:()=>Navigator.pop(c,'upload'),child:Text(tr('رفع نسخة','Upload backup')))]));
    final e=email.text.trim(),pw=password.text;email.dispose();password.dispose();
    if(choice=='google'){await client.auth.signInWithOAuth(OAuthProvider.google,redirectTo:'com.moyassin.carlog://login-callback');return;}
    if(choice=='signup'){await client.auth.signUp(email:e,password:pw);message(tr('راجع بريدك لتأكيد الحساب','Check email to confirm account'));}
    if(choice=='login'){await client.auth.signInWithPassword(email:e,password:pw);message(tr('تم تسجيل الدخول','Signed in'));}
    if(choice=='logout'){await SafeBackup.disable();await client.auth.signOut();}
    final user=client.auth.currentUser;
    if(user==null)return;
    if(choice=='upload')await SafeBackup.disable();
    if(choice=='upload'&&await confirm(tr('رفع بيانات السيارات والسجلات إلى حسابك السحابي؟','Upload your vehicle and record data to your cloud account?'))){await client.from('carlog_backups').upsert({'user_id':user.id,'payload':await snapshot(),'updated_at':DateTime.now().toUtc().toIso8601String()});message(tr('تم رفع النسخة','Uploaded'));}
    if(choice=='restore'){await SafeBackup.disable();final r=await client.from('carlog_backups').select('payload').eq('user_id',user.id).maybeSingle();if(r!=null)await restore(Map<String,dynamic>.from(r['payload'] as Map));else message(tr('لا توجد نسخة','No backup'));}
    if(choice=='erase')await SafeBackup.disable();
    if(choice=='erase'&&await confirm(tr('حذف النسخة السحابية؟','Delete cloud backup?'))){await client.from('carlog_backups').delete().eq('user_id',user.id);}
  }
  Widget option(IconData icon,String a,String e,Future<void> Function() action)=>Padding(padding:const EdgeInsets.symmetric(vertical:2),child:ListTile(shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(12)),leading:Container(width:38,height:38,decoration:BoxDecoration(color:Theme.of(context).colorScheme.secondaryContainer,borderRadius:BorderRadius.circular(10)),child:Icon(icon,size:20,color:Theme.of(context).colorScheme.onSecondaryContainer)),title:Text(tr(a,e),style:const TextStyle(fontWeight:FontWeight.w600)),trailing:const Icon(Icons.chevron_right),onTap:busy?null:()=>run(action)));
  @override Widget build(BuildContext context){
    final now=DateTime.now().toIso8601String().substring(0,7);
    final monthly=widget.records.where((r)=>(r['day'] as String).startsWith(now));
    final budget=double.tryParse(details['budget']??'')??0;
    final groups=<String,double>{};for(final r in monthly){final k=r['kind'] as String;groups[k]=(groups[k]??0)+(r['cost'] as num).toDouble();}
    final total=sum(monthly);
    final fuel=widget.records.where((r)=>r['kind']=='fuel').toList()..sort((a,b)=>(a['odo'] as int).compareTo(b['odo'] as int));
    final km=fuel.length<2?0:(fuel.last['odo'] as int)-(fuel.first['odo'] as int);
    final liters=fuel.skip(1).fold<double>(0,(s,r)=>s+(r['liters'] as num).toDouble());
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(busy)const LinearProgressIndicator(),
      Text(tr('التقارير والأدوات','Reports & tools'),style:Theme.of(context).textTheme.headlineSmall),
      Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(tr('مصروفات الشهر','Monthly expenses')),Text('${total.toStringAsFixed(2)} ${details['currency']??''}',style:Theme.of(context).textTheme.headlineMedium),
        if(budget>0)...[LinearProgressIndicator(value:(total/budget).clamp(0.0,1.0).toDouble(),color:total>budget?Colors.red:null),Text('${tr('الميزانية','Budget')}: $budget')],
        for(final x in groups.entries)...[const SizedBox(height:8),Text('${x.key}: ${x.value.toStringAsFixed(2)}'),LinearProgressIndicator(value:total>0?(x.value/total).clamp(0.0,1.0).toDouble():0)],
        const SizedBox(height:12),Text(tr('استهلاك تقريبي بين التعبئات (يشترط امتلاء الخزان)','Estimated consumption between fills (requires full fills)')),
        Text(km>0&&liters>0?'${(liters/km*100).toStringAsFixed(1)} L/100 km':'—'),
      ]))),
      GroupPanel(title:tr('السيارة والصيانة','Vehicle & service'),subtitle:tr('الملف، الزيت، الإطارات، التأمين','Profile, oil, tires, insurance'),icon:Icons.directions_car,children:[
      option(Icons.tune,'الميزانية والعملة','Budget & currency',()=>fields(tr('الميزانية','Budget'),{'budget':tr('الميزانية الشهرية','Monthly budget'),'currency':tr('العملة','Currency')})),
      option(Icons.directions_car,'بيانات السيارة','Vehicle profile',()=>fields(tr('بيانات السيارة','Vehicle profile'),{'vin':'VIN','year':tr('سنة الصنع','Year'),'engine':tr('المحرك','Engine'),'fuelType':tr('نوع الوقود','Fuel type'),'purchaseDate':tr('تاريخ الشراء','Purchase date'),'purchasePrice':tr('سعر الشراء','Purchase price')})),
      option(Icons.oil_barrel,'مواصفات الزيت','Oil specifications',()=>fields(tr('الزيت','Oil'),{'oilBrand':tr('الماركة','Brand'),'viscosity':tr('اللزوجة','Viscosity'),'oilLiters':tr('الكمية باللتر','Liters'),'oilInterval':tr('فترة التغيير حسب الشركة','Manufacturer interval')})),
      option(Icons.tire_repair,'مواصفات الإطارات','Tire profile',()=>fields(tr('الإطارات','Tires'),{'tireBrand':tr('الماركة','Brand'),'tireSize':tr('المقاس','Size'),'tireDate':tr('تاريخ التركيب','Installation date'),'tirePressure':tr('الضغط الموصى به','Recommended pressure')})),
      option(Icons.battery_charging_full,'مواصفات البطارية','Battery profile',()=>fields(tr('البطارية','Battery'),{'batteryBrand':tr('الماركة','Brand'),'batteryAh':'Ah','batteryDate':tr('تاريخ التركيب','Installation date'),'batteryWarranty':tr('الضمان','Warranty')})),
      option(Icons.shield,'بيانات التأمين','Insurance details',()=>fields(tr('التأمين','Insurance'),{'insurer':tr('شركة التأمين','Company'),'policy':tr('رقم الوثيقة','Policy number'),'insurancePhone':tr('رقم الهاتف','Phone')})),
      option(Icons.store,'مركز الصيانة','Service center',()=>fields(tr('مركز الصيانة','Service center'),{'shop':tr('اسم المركز','Name'),'shopAddress':tr('العنوان','Address'),'shopPhone':tr('الهاتف','Phone')})),
      option(Icons.notifications,'تفعيل إشعارات الصيانة','Enable maintenance notifications',()async{await notifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();await syncReminders(widget.db,widget.ar);message(tr('تم تحديث جدول التنبيهات','Reminder schedule updated'));}),
      ]),
      GroupPanel(title:tr('أدوات السائق','Driver tools'),subtitle:tr('حاسبات، فحص سفر، GPS و OBD','Calculators, checklist, GPS & OBD'),icon:Icons.construction,children:[
      option(Icons.calculate,'حاسبات السيارة','Car calculators',()async{await Navigator.push(context,MaterialPageRoute(builder:(_)=>DriverCalculator(ar:widget.ar)));}),
      option(Icons.checklist,'فحص قبل السفر','Pre-trip checklist',()async{await Navigator.push(context,MaterialPageRoute(builder:(_)=>TravelChecklist(ar:widget.ar,vehicle:widget.vehicle)));}),
      option(Icons.route,'تسجيل رحلة GPS','Record GPS trip',()async{if(await Navigator.push<bool>(context,MaterialPageRoute(builder:(_)=>TripTracker(ar:widget.ar,db:widget.db,vehicle:widget.vehicle)))==true)await widget.onChanged();}),
      option(Icons.bluetooth,'قراءة OBD-II','Read OBD-II',()async{await Navigator.push(context,MaterialPageRoute(builder:(_)=>ObdPage(ar:widget.ar)));}),
      option(Icons.document_scanner,'استخراج نص من فاتورة','Extract invoice text',()async{await scanInvoice(context,widget.ar);}),
      ]),
      GroupPanel(title:tr('الأمان والإعدادات','Security & settings'),subtitle:tr('قفل الجهاز والإعلانات','Device lock & ad settings'),icon:Icons.settings,children:[
      option(Icons.lock,'قفل التطبيق ببصمة أو رمز الجهاز','Device authentication lock',()async{final p=await SharedPreferences.getInstance();if(!await unlock(widget.ar)){message(tr('لم يتم التحقق','Authentication failed'));return;}final v=!(p.getBool('device_lock')??false);await p.setBool('device_lock',v);message(v?tr('تم تفعيل القفل عند فتح التطبيق','Lock enabled on next launch'):tr('تم تعطيل القفل','Lock disabled'));}),
      if(!AdConfig.live)option(Icons.ads_click,'إعدادات الإعلانات التجريبية','Test advertising settings',()async{await showDialog<void>(context:context,builder:(c)=>StatefulBuilder(builder:(c,set)=>AlertDialog(title:Text(tr('إعلانات تجريبية فقط','Test ads only')),content:Column(mainAxisSize:MainAxisSize.min,children:[for(final entry in {'ads_enabled':AdControls.enabled,'ads_native':AdControls.native,'ads_fullscreen':AdControls.fullscreen,'ads_open':AdControls.open,'ads_reward':AdControls.reward}.entries)SwitchListTile(title:Text(entry.key),value:entry.value,onChanged:(v)async{await AdControls.set(entry.key,v);set((){});})]),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('OK'))])));if(mounted)setState((){});await widget.onChanged();}),
      ]),
      GroupPanel(title:tr('المستندات والتقارير','Documents & reports'),subtitle:tr('فواتير، PDF و Excel','Invoices, PDF & Excel'),icon:Icons.folder_open,children:[
      option(Icons.description,'إرفاق فاتورة أو مستند','Attach invoice or document',addDocument),
      for(final d in docs)ListTile(title:Text(d['name'] as String),leading:const Icon(Icons.insert_drive_file),onTap:()=>run(()async{if(!await unlock(widget.ar))return;final source=File(d['path'] as String);if(!await confirm(tr('مشاركة نسخة من المستند خارج التطبيق؟','Share a copy of this document outside the app?')))return;if(source.path.endsWith('.clvault')){final dir=await getTemporaryDirectory();final out=File(p.join(dir.path,p.basename(d['name'] as String)));await out.writeAsBytes(await Vault.open(source),flush:true);try{await Share.shareXFiles([XFile(out.path)]);}finally{if(await out.exists())await out.delete();}}else{await Share.shareXFiles([XFile(source.path)]);}}),trailing:IconButton(icon:const Icon(Icons.delete_outline),onPressed:()=>run(()=>deleteDocument(d)))),
      option(Icons.table_chart,'تصدير CSV (Excel)','Export CSV (Excel)',csv),
      option(Icons.picture_as_pdf,'تصدير تقرير PDF','Export PDF report',pdf),
      if(!AdConfig.live)option(Icons.ondemand_video,'مشاهدة إعلان تجريبي اختياري','Watch optional test reward ad',()async{final ok=await AdsManager.reward();message(ok?tr('اكتمل الإعلان التجريبي','Test reward earned'):tr('لم يكتمل الإعلان','Ad not completed'));}),
      if(AdConfig.live&&AdConfig.rewarded.isNotEmpty)option(Icons.ondemand_video,'تقرير صيانة إضافي بعد إعلان اختياري','Optional rewarded maintenance summary',()async{if(!await confirm(tr('شاهد إعلاناً اختيارياً لفتح ملخص إضافي. التقارير العادية متاحة مجاناً.','Watch an optional ad for a bonus summary. Regular reports remain free.')))return;if(!await AdsManager.reward()){message(tr('لم يكتمل الإعلان','Ad not completed'));return;}if(!mounted)return;final count=widget.records.where((r)=>['maintenance','oil','repair','tires','battery'].contains(r['kind'])).length;await showDialog<void>(context:context,builder:(c)=>AlertDialog(title:Text(tr('ملخص إضافي','Bonus summary')),content:Text('${tr('عدد سجلات الصيانة','Service records')}: $count\n${tr('إجمالي المصاريف المسجلة','Total recorded costs')}: ${sum(widget.records).toStringAsFixed(2)}'),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('OK'))]));}),
      ]),
      GroupPanel(title:tr('الحساب والنسخ الاحتياطي','Account & backup'),subtitle:tr('حفظ واسترجاع البيانات','Save and restore data'),icon:Icons.cloud,children:[
      option(Icons.backup,'نسخة احتياطية محلية للسجلات','Local records backup',()async{await shareFile('CarLog-backup.json',utf8.encode(jsonEncode(await snapshot())));}),
      option(Icons.restore,'استعادة نسخة احتياطية','Restore backup',restoreFile),
      if(cloudReady)option(Icons.cloud,'الحساب والنسخ السحابي','Account and cloud backup',cloud),
      option(Icons.privacy_tip,'خيارات خصوصية الإعلانات','Ad privacy options',()async{final ok=await privacyOptions();message(ok?tr('تم تحديث الخيارات','Options updated'):tr('لا توجد خيارات متاحة حالياً','No options currently available'));}),
      if(cloudReady)option(Icons.sync,'النسخ السحابي التلقائي','Automatic cloud backup',()async{
        final s=await SafeBackup.status();
        if(s!='off'){await SafeBackup.disable();message(tr('تم إيقاف النسخ التلقائي','Auto backup disabled'));return;}
        if(!await confirm(tr('رفع السجلات تلقائياً إلى حسابك؟ يشترط عدم وجود نسخة سحابية سابقة. المستندات غير مشمولة.','Automatically upload records to your account? Requires no existing cloud backup. Attachments excluded.')))return;
        await SafeBackup.enable(widget.db);message(tr('النسخ التلقائي مفعل؛ راجع حالة الاتصال','Auto backup enabled; check connection status'));
      }),
      if(cloudReady)option(Icons.smart_toy,'مساعد الأعطال AI','AI diagnostic assistant',()async{
        final controller=TextEditingController();
        final input=await showDialog<String>(context:context,builder:(c)=>AlertDialog(title:Text(tr('وصف المشكلة','Describe the symptom')),content:Column(mainAxisSize:MainAxisSize.min,children:[Text(tr('سيُرسل النص لخدمة خارجية. لا تدخل بيانات شخصية. ليس تشخيصاً مؤكداً.','Text is sent to an external service. Do not enter personal data. Not a confirmed diagnosis.')),TextField(controller:controller,maxLength:1200,maxLines:4)]),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:Text(tr('إلغاء','Cancel'))),FilledButton(onPressed:()=>Navigator.pop(c,controller.text),child:Text(tr('إرسال','Send')))]));
        controller.dispose();if(input==null||input.trim().isEmpty)return;
        final answer=await diagnosis(input);if(!mounted)return;
        await showDialog<void>(context:context,builder:(c)=>AlertDialog(title:Text(tr('معلومات إرشادية','Advisory information')),content:SingleChildScrollView(child:SelectableText(answer)),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('OK'))]));
      }),
      if(cloudReady)option(Icons.person_remove,'حذف الحساب السحابي','Delete cloud account',()async{
        if(!await confirm(tr('حذف الحساب والنسخة السحابية نهائياً؟ ستبقى سجلات الجهاز المحلية.','Permanently delete your cloud account and backup? Local device records remain.')))return;
        await deleteCloudAccount();message(tr('تم حذف الحساب السحابي','Cloud account deleted'));
      }),
      ]),
      GroupPanel(title:tr('السلامة والمساعدة','Safety & assistance'),subtitle:tr('أرقام مهمة ولمبات التحذير','Contacts & warning lights'),icon:Icons.health_and_safety,children:[
      option(Icons.emergency,'بيانات الطوارئ','Emergency contacts',()=>fields(tr('الطوارئ','Emergency'),{'roadside':tr('رقم المساعدة على الطريق','Roadside assistance'),'emergency':tr('رقم الطوارئ المحلي','Local emergency number')})),
      for(final key in ['roadside','emergency','insurancePhone','shopPhone'])if((details[key]??'').isNotEmpty) ListTile(leading:const Icon(Icons.phone),title:Text(details[key]!),onTap:()=>run(()async{final ok=await launchUrl(Uri(scheme:'tel',path:details[key]));if(!ok)message(tr('تعذر فتح الهاتف','Unable to open dialer'));})),
      option(Icons.medical_information,'دليل لمبات التحذير','Warning light guide',()async{await showDialog<void>(context:context,builder:(c)=>AlertDialog(title:Text(tr('دليل إرشادي','Safety guide')),content:Text(tr('ضغط الزيت الأحمر أو ارتفاع الحرارة: توقف بأمان وأطفئ المحرك. تحذير الفرامل: توقف بأمان واطلب المساعدة. لمبة المحرك الوامضة: تجنب القيادة واطلب التشخيص. راجع دليل السيارة؛ لا يعد هذا تشخيصاً مؤكداً.','Red oil pressure or overheating: stop safely and switch off the engine. Brake warning: stop safely and get help. Flashing check engine: avoid driving and seek diagnosis. Consult your owner manual; this is not a confirmed diagnosis.')),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('OK'))]));}),
      ]),
      option(Icons.privacy_tip,'الخصوصية','Privacy',()async{await showDialog<void>(context:context,builder:(c)=>AlertDialog(title:Text(tr('خصوصية CarLog','CarLog privacy')),content:Text(tr('البيانات محفوظة محلياً. قد يعرض التطبيق إعلانات Google وفق إعدادات الخصوصية. مشاركة التقارير أو رفع النسخة السحابية يتم بطلبك فقط. المرفقات الجديدة مشفرة محلياً، والمرفقات القديمة قد تبقى غير مشفرة. النسخ المحلية تحتوي بيانات شخصية؛ احفظها بأمان.','Records are stored locally. Google ads may be shown according to privacy settings. Sharing reports or uploading cloud backups requires your action. New attachments are encrypted locally; legacy attachments may remain unencrypted. Backups contain personal data; keep them secure.')),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('OK'))]));}),
    ]);
  }
}
