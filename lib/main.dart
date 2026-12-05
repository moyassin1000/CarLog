import 'dart:math' as math;
import 'extras.dart';
import 'advanced.dart';
import 'commercial.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final db = await openDatabase(p.join(await getDatabasesPath(), 'carlog.db'),
    version: 2, onUpgrade: (db, old, _) async {if(old<2) await setupExtras(db);}, onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
    onCreate: (db, _) async {
      await db.execute('CREATE TABLE vehicles(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, plate TEXT NOT NULL, odo INTEGER NOT NULL)');
      await db.execute('CREATE TABLE records(id INTEGER PRIMARY KEY AUTOINCREMENT, vehicle INTEGER NOT NULL REFERENCES vehicles(id) ON DELETE CASCADE, kind TEXT NOT NULL, title TEXT NOT NULL, day TEXT NOT NULL, odo INTEGER NOT NULL, cost REAL NOT NULL, liters REAL NOT NULL, due TEXT, dueOdo INTEGER, note TEXT NOT NULL)');
      await setupExtras(db);
    });
  await initServices();
  await AdControls.init();
  runApp(CarLog(db: db, prefs: prefs));
  // Test-only ads; initialization must not block local functionality.
  try { await refreshConsent(); if(cloudReady)await AdControls.loadRemote(); if(canShowAds){await MobileAds.instance.initialize(); AdControls.preload(); AdControls.preloadOpen();} } catch (_) {}
}

class CarLog extends StatefulWidget {
  const CarLog({super.key, required this.db, required this.prefs});
  final Database db;
  final SharedPreferences prefs;
  @override State<CarLog> createState() => _CarLogState();
}
class _CarLogState extends State<CarLog> {
  late bool ar = widget.prefs.getBool('ar') ?? true;
  late bool dark = widget.prefs.getBool('dark') ?? true;
  bool entered = false;
  @override Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false, title: 'CarLog',
    locale: Locale(ar ? 'ar' : 'en'),
    supportedLocales: const [Locale('ar'),Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ThemeData(useMaterial3: true, colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff087de0))),
    darkTheme: ThemeData(useMaterial3: true, colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff38aaff), brightness: Brightness.dark), scaffoldBackgroundColor: const Color(0xff101722)),
    themeMode: dark ? ThemeMode.dark : ThemeMode.light,
    home: entered ? Garage(db: widget.db, ar: ar, dark: dark, onLanguage: () {setState(()=>ar=!ar);widget.prefs.setBool('ar',ar);}, onTheme: () {setState(()=>dark=!dark);widget.prefs.setBool('dark',dark);}) : Entry(ar: ar, onEnter: ()=>setState(()=>entered=true)),
  );
}
class Entry extends StatefulWidget {
  const Entry({super.key, required this.ar, required this.onEnter});
  final bool ar; final VoidCallback onEnter;
  @override State<Entry> createState()=>_EntryState();
}
class _EntryState extends State<Entry> with SingleTickerProviderStateMixin {
  late final AnimationController anim = AnimationController(vsync:this,duration:const Duration(milliseconds:2100));
  bool busy=false;
  final icons = const [Icons.build,Icons.oil_barrel,Icons.local_gas_station,Icons.speed,Icons.battery_charging_full,Icons.shield,Icons.tire_repair,Icons.receipt_long];
  @override void initState(){super.initState();anim.forward();}
  @override void dispose(){anim.dispose();super.dispose();}
  Future<void> enter() async {
    if(busy)return;
    setState(()=>busy=true);
    if(!await protectedEntry(widget.ar)){if(mounted)setState(()=>busy=false);return;}
    if(!mounted)return;
    if(MediaQuery.disableAnimationsOf(context)){widget.onEnter();return;}
    await anim.forward(from:0).orCancel.catchError((Object _){});
    if(mounted){await AdControls.showOpening();if(mounted)widget.onEnter();}
  }
  @override Widget build(BuildContext context)=>Scaffold(body:SafeArea(child:Center(child:Column(mainAxisSize:MainAxisSize.min,children:[
    SizedBox(width:300,height:280,child:AnimatedBuilder(animation:anim,builder:(context,_){
      final t=MediaQuery.disableAnimationsOf(context)?1.0:anim.value;
      return Stack(alignment:Alignment.center,children:[
        Container(width:104,height:104,decoration:BoxDecoration(borderRadius:BorderRadius.circular(30),gradient:const LinearGradient(colors:[Color(0xff187de1),Color(0xff183759)]),boxShadow:[BoxShadow(color:Colors.blue.withValues(alpha:.28),blurRadius:32)]),child:const Icon(Icons.directions_car_filled,size:62,color:Colors.white)),
        for(int i=0;i<icons.length;i++) if(t<.96)
          Transform.translate(offset:Offset(math.cos(i*math.pi/4+t*math.pi*1.4)*(110*(1-Curves.easeInOut.transform(t))),math.sin(i*math.pi/4+t*math.pi*1.4)*(110*(1-Curves.easeInOut.transform(t)))),
            child:Opacity(opacity:(1-t*.75).clamp(0.0,1.0).toDouble(),child:Transform.scale(scale:1-t*.65,child:Container(width:48,height:48,decoration:BoxDecoration(color:const Color(0xff204564),borderRadius:BorderRadius.circular(14),border:Border.all(color:Colors.lightBlueAccent)),child:Icon(icons[i],color:Colors.white))))),
      ]);
    })),
    const Text('CarLog',style:TextStyle(fontSize:42,fontWeight:FontWeight.w800,letterSpacing:1)),
    Text(widget.ar?'سيارتك، تحت سيطرتك':'Your car. Your control.'),
    const SizedBox(height:32),
    FilledButton.icon(onPressed:busy?null:enter,icon:const Icon(Icons.arrow_forward),label:Text(busy?(widget.ar?'جارٍ الفتح':'Opening…'):(widget.ar?'ابدأ الاستخدام':'Get started'))),
    const SizedBox(height:12),
    Text(widget.ar?'بدون حساب • البيانات على جهازك':'No account • Your data stays on device'),
  ]))));
}

class Garage extends StatefulWidget {
  const Garage({super.key,required this.db,required this.ar,required this.dark,required this.onLanguage,required this.onTheme});
  final Database db; final bool ar,dark; final VoidCallback onLanguage,onTheme;
  @override State<Garage> createState()=>_GarageState();
}
class _GarageState extends State<Garage> {
  List<Map<String,Object?>> cars=[], records=[];
  String search='';
  int? selected; int tab=0; bool loading=true;
  static const kinds=['maintenance','oil','fuel','expense','insurance','inspection','tires','battery','trip','accident','parking','toll','wash','repair','charging','fine'];
  static const symbols=[Icons.build,Icons.oil_barrel,Icons.local_gas_station,Icons.payments,Icons.shield,Icons.fact_check,Icons.tire_repair,Icons.battery_charging_full,Icons.route,Icons.warning,Icons.local_parking,Icons.toll,Icons.local_car_wash,Icons.handyman,Icons.ev_station,Icons.receipt];
  String tr(String a,String e)=>widget.ar?a:e;
  String kindName(String k)=>widget.ar?{'maintenance':'صيانة','oil':'تغيير الزيت','fuel':'وقود','expense':'مصروف','insurance':'تأمين','inspection':'فحص وترخيص','tires':'إطارات','battery':'بطارية','trip':'رحلة','accident':'حادث','parking':'مواقف','toll':'رسوم طرق','wash':'غسيل','repair':'إصلاح','charging':'شحن كهربائي','fine':'مخالفة'}[k]??k:{'maintenance':'Maintenance','oil':'Oil change','fuel':'Fuel','expense':'Expense','insurance':'Insurance','inspection':'Inspection & registration','tires':'Tires','battery':'Battery','trip':'Trip','accident':'Accident','parking':'Parking','toll':'Tolls','wash':'Car wash','repair':'Repair','charging':'EV charging','fine':'Fine'}[k]??k;
  String day(DateTime d)=>d.toIso8601String().substring(0,10);
  @override void initState(){super.initState();refresh();}
  Future<void> refresh() async {
    final c=await widget.db.query('vehicles',orderBy:'id DESC');
    final id=c.any((x)=>x['id']==selected)?selected:(c.isEmpty?null:c.first['id'] as int);
    final r=id==null?<Map<String,Object?>>[]:await widget.db.query('records',where:'vehicle=?',whereArgs:[id],orderBy:'day DESC,id DESC');
    if(mounted)setState((){cars=c;selected=id;records=r;loading=false;});
    await syncReminders(widget.db,widget.ar);
    final selectedCar=c.where((x)=>x['id']==id).firstOrNull;
    final dueCount=r.where((x){final k=x['dueOdo'] as int?;final d=DateTime.tryParse(x['due'] as String? ?? '');return (k!=null&&k<=((selectedCar?['odo'] as int?)??0))||(d!=null&&!d.isAfter(DateTime.now()));}).length;
    await updateHomeWidget((selectedCar?['odo'] as int?)??0,dueCount);
    if(cloudReady)unawaited(SafeBackup.push(widget.db));
  }
  Map<String,Object?>? get car => cars.where((c)=>c['id']==selected).firstOrNull;
  int get odo => (car?['odo'] as int?)??0;
  void error(Object e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(tr('تعذر حفظ البيانات','Unable to save data'))));}
  Future<void> editCar({bool edit=false}) async {
    final form=GlobalKey<FormState>();
    final name=TextEditingController(text:edit ? (car?['name'] as String?) : null);
    final plate=TextEditingController(text:edit ? (car?['plate'] as String?) : null);
    final km=TextEditingController(text:edit?odo.toString():'0');
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:Text(edit?tr('تعديل السيارة','Edit vehicle'):tr('إضافة سيارة','Add vehicle')),content:Form(key:form,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      TextFormField(controller:name,decoration:InputDecoration(labelText:tr('اسم وموديل السيارة','Vehicle name & model')),validator:(v)=>v==null||v.trim().isEmpty?tr('مطلوب','Required'):null),
      TextFormField(controller:plate,decoration:InputDecoration(labelText:tr('رقم اللوحة (اختياري)','Plate (optional)'))),
      TextFormField(controller:km,keyboardType:TextInputType.number,decoration:InputDecoration(labelText:tr('عداد الكيلومترات','Odometer (km)')),validator:(v){final n=int.tryParse(v??'');return n==null||n<(edit?odo:0)?tr('قراءة غير صالحة','Invalid or decreasing reading'):null;}),
    ]))),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text(tr('إلغاء','Cancel'))),FilledButton(onPressed:(){if(form.currentState!.validate())Navigator.pop(ctx,true);},child:Text(tr('حفظ','Save')))]));
    if(ok==true){try{final data={'name':name.text.trim(),'plate':plate.text.trim(),'odo':int.parse(km.text)};if(edit){await widget.db.update('vehicles',data,where:'id=?',whereArgs:[selected]);}else{selected=await widget.db.insert('vehicles',data);}await refresh();}catch(e){error(e);}}
    name.dispose();plate.dispose();km.dispose();
  }
  Future<void> addRecord(String initial,{Map<String,Object?>? old}) async {
    final vehicle=selected;if(vehicle==null)return;
    final form=GlobalKey<FormState>();
    String kind=old?['kind'] as String? ?? initial;
    DateTime date=DateTime.tryParse(old?['day'] as String? ?? '')??DateTime.now();
    DateTime? due=DateTime.tryParse(old?['due'] as String? ?? '');
    final title=TextEditingController(text:old?['title'] as String? ?? '');
    final cost=TextEditingController(text:old?['cost']?.toString()??'0');
    final km=TextEditingController(text:old?['odo']?.toString()??odo.toString());
    final liters=TextEditingController(text:old?['liters']?.toString()??'0');
    final dueKm=TextEditingController(text:old?['dueOdo']?.toString()??'');
    final note=TextEditingController(text:old?['note'] as String? ?? '');
    String? validNum(String? v,{bool integer=false,bool optional=false}){if(optional&&(v??'').isEmpty)return null;final n=integer?int.tryParse(v??''):double.tryParse(v??'');return n==null||!n.isFinite||n<0?tr('رقم غير صالح','Invalid number'):null;}
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,change)=>AlertDialog(title:Text(old==null?tr('إضافة سجل','Add record'):tr('تعديل السجل','Edit record')),content:Form(key:form,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      DropdownButtonFormField<String>(value:kind,items:kinds.map((k)=>DropdownMenuItem(value:k,child:Text(kindName(k)))).toList(),onChanged:(v)=>change(()=>kind=v!),decoration:InputDecoration(labelText:tr('النوع','Type'))),
      TextFormField(controller:title,decoration:InputDecoration(labelText:tr('العنوان (اختياري)','Title (optional)'))),
      ListTile(contentPadding:EdgeInsets.zero,title:Text(tr('التاريخ','Date')),subtitle:Text(day(date)),trailing:const Icon(Icons.calendar_today),onTap:()async{final d=await showDatePicker(context:ctx,initialDate:date,firstDate:DateTime(1980),lastDate:DateTime.now());if(d!=null)change(()=>date=d);}),
      TextFormField(controller:km,keyboardType:TextInputType.number,validator:(v)=>validNum(v,integer:true),decoration:InputDecoration(labelText:tr('الكيلومترات','Odometer (km)'))),
      TextFormField(controller:cost,keyboardType:const TextInputType.numberWithOptions(decimal:true),validator:(v)=>validNum(v),decoration:InputDecoration(labelText:tr('التكلفة','Cost'))),
      if(kind=='fuel'||kind=='charging')TextFormField(controller:liters,keyboardType:const TextInputType.numberWithOptions(decimal:true),validator:(v)=>validNum(v),decoration:InputDecoration(labelText:kind=='charging'?tr('كيلوواط ساعة','kWh'):tr('اللترات','Liters'))),
      ListTile(contentPadding:EdgeInsets.zero,title:Text(tr('موعد التجديد / الصيانة','Next due date')),subtitle:Text(due==null?tr('غير محدد','Not set'):day(due!)),trailing:IconButton(icon:const Icon(Icons.clear),onPressed:()=>change(()=>due=null)),onTap:()async{final d=await showDatePicker(context:ctx,initialDate:due??DateTime.now(),firstDate:DateTime(1980),lastDate:DateTime(2100));if(d!=null)change(()=>due=d);}),
      TextFormField(controller:dueKm,keyboardType:TextInputType.number,validator:(v){final err=validNum(v,integer:true,optional:true);if(err!=null)return err;final n=int.tryParse(v??'');final current=int.tryParse(km.text);return n!=null&&current!=null&&n<=current?tr('يجب أن يتجاوز العداد المسجل','Must exceed recorded mileage'):null;},decoration:InputDecoration(labelText:tr('عداد الصيانة القادمة (اختياري)','Next due km (optional)'))),
      TextFormField(controller:note,decoration:InputDecoration(labelText:tr('ملاحظات','Notes'))),
    ]))),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text(tr('إلغاء','Cancel'))),FilledButton(onPressed:(){if(form.currentState!.validate())Navigator.pop(ctx,true);},child:Text(tr('حفظ','Save')))])));
    if(ok==true){try{final mileage=int.parse(km.text);final data={'vehicle':vehicle,'kind':kind,'title':title.text.trim(),'day':day(date),'odo':mileage,'cost':double.parse(cost.text),'liters':(kind=='fuel'||kind=='charging')?double.parse(liters.text):0.0,'due':due==null?null:day(due!),'dueOdo':int.tryParse(dueKm.text),'note':note.text.trim()};await widget.db.transaction((txn)async{if(old==null){await txn.insert('records',data);}else{await txn.update('records',data,where:'id=? AND vehicle=?',whereArgs:[old['id'],vehicle]);}await txn.rawUpdate('UPDATE vehicles SET odo=MAX(odo,?) WHERE id=?',[mileage,vehicle]);});await refresh();}catch(e){error(e);}}
    for(final c in [title,cost,km,liters,dueKm,note]){c.dispose();}
  }
  Future<void> remove(Map<String,Object?> row) async{
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:Text(tr('حذف السجل؟','Delete record?')),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text(tr('إلغاء','Cancel'))),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(tr('حذف','Delete')))]));
    if(ok==true){await widget.db.delete('records',where:'id=?',whereArgs:[row['id']]);await refresh();}
  }
  bool overdue(Map<String,Object?> r){final d=DateTime.tryParse(r['due'] as String? ?? '');final k=r['dueOdo'] as int?;return (d!=null&&day(d).compareTo(day(DateTime.now()))<=0)||(k!=null&&odo>=k);}
  double total(Iterable<Map<String,Object?>> rs)=>rs.fold(0.0,(s,r)=>s+(r['cost'] as num).toDouble());
  Widget summary(String title,String value,IconData icon)=>Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Icon(icon,color:Theme.of(context).colorScheme.primary),const SizedBox(height:8),Text(title),Text(value,style:const TextStyle(fontSize:23,fontWeight:FontWeight.bold))])));
  Widget row(Map<String,Object?> r)=>Card(child:ListTile(
    leading:CircleAvatar(child:Icon(symbols[kinds.indexOf(r['kind'] as String)])),
    title:Text((r['title'] as String).isEmpty?kindName(r['kind'] as String):r['title'] as String),
    subtitle:Text([r['day'], '${r['cost']}', if(r['kind']=='fuel'||r['kind']=='charging') '${r['liters']}', '${r['odo']} km',if(r['due']!=null) '${tr('موعد','Due')}: ${r['due']}',if(r['dueOdo']!=null) '${r['dueOdo']} km',if((r['note'] as String).isNotEmpty)r['note']].join(' • ')),
    trailing:PopupMenuButton<String>(onSelected:(v){if(v=='edit'){addRecord(r['kind'] as String,old:r);}else{remove(r);}},itemBuilder:(_)=>[PopupMenuItem(value:'edit',child:Text(tr('تعديل','Edit'))),PopupMenuItem(value:'delete',child:Text(tr('حذف','Delete')))]),
    onTap:()=>addRecord(r['kind'] as String,old:r),
  ));
  @override Widget build(BuildContext context){
    final now=day(DateTime.now()).substring(0,7);
    final month=records.where((r)=>(r['day'] as String).startsWith(now));
    final latest=<String,Map<String,Object?>>{};
    for(final r in records){latest.putIfAbsent(reminderKey(r),()=>r);}
    final due=latest.values.where((r)=>r['due']!=null||r['dueOdo']!=null).toList();
    final filtered=records.where((r)=>tab==1?['maintenance','oil','insurance','inspection','tires','battery','repair'].contains(r['kind']):tab==2?r['kind']=='fuel':tab==3?true:false).where((r)=>search.isEmpty||r.values.join(' ').toLowerCase().contains(search.toLowerCase())).toList();
    return Scaffold(appBar:AppBar(title:const Text('CarLog',style:TextStyle(fontWeight:FontWeight.w800)),actions:[IconButton(tooltip:tr('اللغة','Language'),onPressed:widget.onLanguage,icon:const Icon(Icons.translate)),IconButton(tooltip:tr('المظهر','Theme'),onPressed:widget.onTheme,icon:Icon(widget.dark?Icons.light_mode:Icons.dark_mode))]),
      body:loading?const Center(child:CircularProgressIndicator()):Column(children:[
        if(cars.isNotEmpty)Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:Row(children:[Expanded(child:DropdownButton<int>(isExpanded:true,value:selected,items:cars.map((c)=>DropdownMenuItem(value:c['id'] as int,child:Text(c['name'] as String,overflow:TextOverflow.ellipsis))).toList(),onChanged:(v){selected=v;refresh();})),IconButton(onPressed:()=>editCar(edit:true),icon:const Icon(Icons.edit)),IconButton(onPressed:()=>editCar(),icon:const Icon(Icons.add_circle_outline))])),
        Expanded(child:cars.isEmpty?Center(child:Column(mainAxisSize:MainAxisSize.min,children:[const Icon(Icons.directions_car,size:80),Text(tr('أضف سيارتك الأولى','Add your first vehicle')),const SizedBox(height:16),FilledButton.icon(onPressed:()=>editCar(),icon:const Icon(Icons.add),label:Text(tr('إضافة سيارة','Add vehicle')))])):ListView(padding:const EdgeInsets.all(12),children:[
          if(tab==4)...[ToolsPanel(db:widget.db,vehicle:selected!,ar:widget.ar,records:records,car:car!,onChanged:refresh)]else if(tab==0)...[
            Text(car?['name'] as String? ?? '',style:Theme.of(context).textTheme.headlineSmall),
            Text(car?['plate'] as String? ?? ''),
            Row(children:[Expanded(child:summary(tr('العداد','Odometer'),'$odo km',Icons.speed)),Expanded(child:summary(tr('مصروفات الشهر','Monthly cost'),total(month).toStringAsFixed(2),Icons.account_balance_wallet))]),
            Row(children:[Expanded(child:summary(tr('سجلات الصيانة','Service records'),records.where((r)=>['maintenance','oil'].contains(r['kind'])).length.toString(),Icons.build)),Expanded(child:summary(tr('مواعيد مستحقة','Due items'),due.where(overdue).length.toString(),Icons.notifications_active))]),
            const SizedBox(height:8),Text(tr('المواعيد القادمة','Upcoming reminders'),style:Theme.of(context).textTheme.titleLarge),
            if(due.isEmpty)Text(tr('أضف موعد صيانة أو تجديد','Add a service or renewal due date')),
            for(final r in due)Card(child:ListTile(leading:Icon(overdue(r)?Icons.warning:Icons.event_available,color:overdue(r)?Colors.orange:null),title:Text((r['title'] as String).isEmpty?kindName(r['kind'] as String):r['title'] as String),subtitle:Text([if(r['due']!=null)r['due'],if(r['dueOdo']!=null)'${r['dueOdo']} km'].join(' • ')),trailing:Text(overdue(r)?tr('مستحق','Due'):tr('قادم','Upcoming')))),
          ]else...[
            TextField(onChanged:(v)=>setState(()=>search=v),decoration:InputDecoration(prefixIcon:const Icon(Icons.search),hintText:tr('بحث في السجلات','Search records'))),
            if(tab==3)summary(tr('إجمالي المصروفات','Total expenses'),total(records).toStringAsFixed(2),Icons.payments),
            if(tab==2)summary(tr('إجمالي الوقود (لتر)','Total fuel (L)'),filtered.fold<double>(0,(s,r)=>s+(r['liters'] as num).toDouble()).toStringAsFixed(1),Icons.local_gas_station),
            if(filtered.isEmpty)Padding(padding:const EdgeInsets.all(24),child:Text(tr('لا توجد سجلات بعد','No records yet'),textAlign:TextAlign.center)),
            for(int i=0;i<filtered.length;i++)... [row(filtered[i]),if((i+1)%8==0 && AdControls.enabled && AdControls.native)const InlineNative()],
          ],
        ])),
        if(tab!=4 && cars.isNotEmpty && AdControls.enabled && canShowAds) const TestBanner(),
      ]),
      floatingActionButton:cars.isEmpty||tab==4?null:FloatingActionButton.extended(onPressed:()=>addRecord(tab==2?'fuel':tab==3?'expense':'maintenance'),icon:const Icon(Icons.add),label:Text(tr('إضافة سجل','Add record'))),
      bottomNavigationBar:NavigationBar(selectedIndex:tab,onDestinationSelected:(i){final old=tab;setState((){tab=i;search='';});if(old!=i&&i==0&&cars.isNotEmpty)AdControls.transition();},destinations:[
        NavigationDestination(icon:const Icon(Icons.dashboard),label:tr('الرئيسية','Home')),NavigationDestination(icon:const Icon(Icons.build),label:tr('الصيانة','Service')),NavigationDestination(icon:const Icon(Icons.local_gas_station),label:tr('الوقود','Fuel')),NavigationDestination(icon:const Icon(Icons.payments),label:tr('المصروفات','Expenses')),NavigationDestination(icon:const Icon(Icons.more_horiz),label:tr('المزيد','More')),
      ]));
  }
}

class TestBanner extends StatefulWidget {
  const TestBanner({super.key});
  @override State<TestBanner> createState()=>_TestBannerState();
}
class _TestBannerState extends State<TestBanner> {
  BannerAd? ad; bool ready=false;
  @override void initState(){super.initState();load();}
  Future<void> load() async {
    try{
      await MobileAds.instance.initialize();
      if(!mounted)return;
      final banner=BannerAd(adUnitId:'ca-app-pub-3940256099942544/6300978111',size:AdSize.banner,request:const AdRequest(),listener:BannerAdListener(onAdLoaded:(a){if(mounted)setState(()=>ready=true);},onAdFailedToLoad:(a,e){if(mounted)setState(()=>ready=false);a.dispose();ad=null;}));
      ad=banner;await banner.load();
    }catch(_){}
  }
  @override void dispose(){ad?.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>ready&&ad!=null&&MediaQuery.sizeOf(context).width>=320?SizedBox(width:320,height:50,child:AdWidget(ad:ad!)):const SizedBox.shrink();
}
