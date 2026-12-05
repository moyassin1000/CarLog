import 'package:flutter/material.dart';
ThemeData carlogTheme(bool dark){
  final scheme=ColorScheme.fromSeed(seedColor:const Color(0xff167de3),brightness:dark?Brightness.dark:Brightness.light);
  final shape=RoundedRectangleBorder(borderRadius:BorderRadius.circular(16));
  return ThemeData(useMaterial3:true,colorScheme:scheme,scaffoldBackgroundColor:dark?const Color(0xff101722):const Color(0xfff3f6fb),
    appBarTheme:AppBarTheme(backgroundColor:dark?const Color(0xff101722):const Color(0xfff3f6fb),elevation:0,centerTitle:false),
    cardTheme:CardThemeData(elevation:0,margin:const EdgeInsets.symmetric(vertical:5,horizontal:0),shape:shape,color:scheme.surface),
    inputDecorationTheme:InputDecorationTheme(filled:true,fillColor:scheme.surfaceContainerLow,border:OutlineInputBorder(borderRadius:BorderRadius.circular(13),borderSide:BorderSide(color:scheme.outlineVariant)),contentPadding:const EdgeInsets.symmetric(horizontal:14,vertical:14)),
    filledButtonTheme:FilledButtonThemeData(style:FilledButton.styleFrom(minimumSize:const Size(48,48),shape:shape)),
    outlinedButtonTheme:OutlinedButtonThemeData(style:OutlinedButton.styleFrom(minimumSize:const Size(48,48),shape:shape)),
    navigationBarTheme:NavigationBarThemeData(height:72,indicatorColor:scheme.primaryContainer,labelBehavior:NavigationDestinationLabelBehavior.alwaysShow),
    floatingActionButtonTheme:FloatingActionButtonThemeData(shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(18))),
  );
}
class ActionTile extends StatelessWidget{
  const ActionTile({super.key,required this.icon,required this.title,required this.onTap,required this.color});
  final IconData icon;final String title;final VoidCallback onTap;final Color color;
  @override Widget build(BuildContext context){
    final scheme=Theme.of(context).colorScheme;
    return Material(color:scheme.surface,borderRadius:BorderRadius.circular(16),child:InkWell(borderRadius:BorderRadius.circular(16),onTap:onTap,child:Padding(padding:const EdgeInsets.all(10),child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
      Container(width:42,height:42,decoration:BoxDecoration(color:color.withValues(alpha:.16),borderRadius:BorderRadius.circular(13)),child:Icon(icon,color:color,size:24)),
      const SizedBox(height:7),Text(title,textAlign:TextAlign.center,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12,fontWeight:FontWeight.w700)),
    ]))));
  }
}
class GroupPanel extends StatelessWidget{
  const GroupPanel({super.key,required this.title,required this.subtitle,required this.icon,required this.children});
  final String title,subtitle;final IconData icon;final List<Widget> children;
  @override Widget build(BuildContext context)=>Card(child:ExpansionTile(key:PageStorageKey(title),shape:const RoundedRectangleBorder(side:BorderSide.none),collapsedShape:const RoundedRectangleBorder(side:BorderSide.none),leading:Container(width:42,height:42,decoration:BoxDecoration(color:Theme.of(context).colorScheme.primaryContainer,borderRadius:BorderRadius.circular(12)),child:Icon(icon,color:Theme.of(context).colorScheme.onPrimaryContainer)),title:Text(title,style:const TextStyle(fontWeight:FontWeight.w700)),subtitle:Text(subtitle,maxLines:2,overflow:TextOverflow.ellipsis),childrenPadding:const EdgeInsets.fromLTRB(8,0,8,8),children:children));
}
