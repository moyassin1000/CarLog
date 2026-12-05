import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

double? tripFuelCost(double distance,double consumption,double price){
  if(!distance.isFinite||!consumption.isFinite||!price.isFinite||distance<=0||consumption<=0||price<0)return null;
  final result=distance*consumption*price/100;
  return result.isFinite?result:null;
}
double? fuelEconomy(double distance,double liters){
  if(!distance.isFinite||!liters.isFinite||distance<=0||liters<=0)return null;
  final result=liters*100/distance;return result.isFinite?result:null;
}
double? tirePressure(double value,bool toPsi){
  if(!value.isFinite||value<=0)return null;
  final result=toPsi?value*14.5037738:value/14.5037738;return result.isFinite?result:null;
}
class DriverCalculator extends StatefulWidget{
  const DriverCalculator({super.key,required this.ar});final bool ar;
  @override State<DriverCalculator> createState()=>_DriverCalculatorState();
}
class _DriverCalculatorState extends State<DriverCalculator>{
  int mode=0;
  final fields=List.generate(3,(_)=>TextEditingController());
  String tr(String a,String e)=>widget.ar?a:e;
  double n(int i)=>double.tryParse(fields[i].text.trim().replaceAll(',', '.'))??double.nan;
  @override void dispose(){for(final f in fields)f.dispose();super.dispose();}
  @override Widget build(BuildContext context){
    final values=mode==0?[tr('المسافة (كم)','Distance (km)'),tr('الاستهلاك لتر / 100 كم','Consumption L/100 km'),tr('سعر لتر الوقود','Fuel price per liter')]:mode==1?[tr('المسافة (كم)','Distance (km)'),tr('الوقود المستهلك (لتر)','Fuel used (L)')]:[tr('ضغط الإطار (BAR)','Tire pressure (BAR)')];
    final result=mode==0?tripFuelCost(n(0),n(1),n(2)):mode==1?fuelEconomy(n(0),n(1)):tirePressure(n(0),true);
    return Scaffold(appBar:AppBar(title:Text(tr('حاسبات السيارة','Car calculators'))),body:ListView(padding:const EdgeInsets.all(18),children:[
      Wrap(spacing:8,runSpacing:8,children:[for(int i=0;i<3;i++)ChoiceChip(label:Text([tr('تكلفة الرحلة','Trip cost'),tr('استهلاك الوقود','Fuel economy'),tr('ضغط الإطارات','Tire pressure')][i]),selected:mode==i,onSelected:(_)=>setState((){mode=i;for(final f in fields)f.clear();}))]),
      const SizedBox(height:20),
      for(int i=0;i<values.length;i++)Padding(padding:const EdgeInsets.only(bottom:12),child:TextField(controller:fields[i],keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:InputDecoration(labelText:values[i]),onChanged:(_)=>setState((){}))),
      Card(child:Padding(padding:const EdgeInsets.all(20),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(tr('النتيجة','Result')),Text(result==null?'—':result.toStringAsFixed(2),style:Theme.of(context).textTheme.displaySmall),Text(mode==0?tr('بنفس عملة السعر، بدون رسوم الطرق','In entered currency, excluding tolls'):mode==1?'L / 100 km':'PSI')]))),
      Text(mode==0?tr('أدخل الاستهلاك الفعلي للسيارة للحصول على تقدير.','Enter actual vehicle consumption for an estimate.'):mode==1?tr('للدقة استخدم التعبئة الكاملة مرتين وسجل المسافة واللترات.','For accuracy use two full fills and record distance and liters.'):tr('استخدم ضغط الإطارات الباردة حسب ملصق الشركة وليس رقماً عاماً.','Use the manufacturer cold tire pressure label, not a generic value.')),
      OutlinedButton.icon(onPressed:()=>setState((){for(final f in fields)f.clear();}),icon:const Icon(Icons.refresh),label:Text(tr('إعادة ضبط','Reset'))),
    ]));
  }
}
class TravelChecklist extends StatefulWidget{
  const TravelChecklist({super.key,required this.ar,required this.vehicle});final bool ar;final int vehicle;
  @override State<TravelChecklist> createState()=>_TravelChecklistState();
}
class _TravelChecklistState extends State<TravelChecklist>{
  final checks=<String>{};bool ready=false;
  static const items=[['tires','ضغط وحالة الإطارات والإطار الاحتياطي','Tires, pressure and spare'],['oil','مستوى الزيت وفق دليل السيارة','Oil level per manual'],['coolant','سائل التبريد والمحرك بارد','Coolant with engine cold'],['brakes','الفرامل وأضواء التحذير','Brakes and warning lamps'],['lights','المصابيح والإشارات','Lights and indicators'],['wipers','المساحات وسائل الزجاج','Wipers and washer fluid'],['fuel','الوقود أو شحن البطارية','Fuel or charge'],['papers','الترخيص والتأمين','Registration and insurance'],['kit','مثلث التحذير ومستلزمات الطوارئ','Warning triangle and emergency kit'],['route','الطريق والاستراحات المخططة','Route and planned rest stops']];
  String get key=>'checklist_${widget.vehicle}';
  String tr(String a,String e)=>widget.ar?a:e;
  @override void initState(){super.initState();load();}
  Future<void> load()async{final p=await SharedPreferences.getInstance();if(mounted)setState((){checks.addAll(p.getStringList(key)??[]);ready=true;});}
  Future<void> change(String id,bool v)async{setState((){if(v){checks.add(id);}else{checks.remove(id);}});final p=await SharedPreferences.getInstance();await p.setStringList(key,checks.toList());}
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text(tr('فحص قبل السفر','Pre-trip checklist'))),body:!ready?const Center(child:CircularProgressIndicator()):ListView(padding:const EdgeInsets.all(16),children:[
    Text('${checks.length} / ${items.length}',style:Theme.of(context).textTheme.headlineMedium),LinearProgressIndicator(value:checks.length/items.length),const SizedBox(height:12),
    Text(tr('راجع كل بند فعلياً والسيارة متوقفة. القائمة ليست شهادة سلامة.','Actually inspect each item while parked. This is not a safety certificate.')),
    for(final i in items)Card(child:CheckboxListTile(value:checks.contains(i[0]),onChanged:(v)=>change(i[0],v??false),title:Text(widget.ar?i[1]:i[2]))),
    OutlinedButton.icon(onPressed:()async{setState(()=>checks.clear());final p=await SharedPreferences.getInstance();await p.remove(key);},icon:const Icon(Icons.refresh),label:Text(tr('بدء فحص جديد','Start new checklist'))),
  ]));
}
