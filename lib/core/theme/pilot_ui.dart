import 'package:flutter/material.dart';

import 'app_theme.dart';

/// Calm, consistent surfaces for all BusinessPilot pages.
class PilotCard extends StatelessWidget {
  const PilotCard({super.key,required this.child,this.padding=20,this.background});
  final Widget child;
  final double padding;
  final Color? background;
  @override
  Widget build(BuildContext context) => Container(
    width:double.infinity,
    padding:EdgeInsets.all(padding),
    decoration:BoxDecoration(
      color:background??Colors.white,
      borderRadius:BorderRadius.circular(20),
      border:Border.all(color:AppColors.border),
      boxShadow: const [
        BoxShadow(color:Color(0x07162B2E),blurRadius:24,offset:Offset(0,8)),
      ],
    ),
    child:Material(
      type:MaterialType.transparency,
      child:child,
    ),
  );
}

class PilotSectionTitle extends StatelessWidget {
  const PilotSectionTitle(this.title,{super.key,this.subtitle,this.icon});
  final String title;
  final String? subtitle;
  final IconData? icon;
  @override
  Widget build(BuildContext context)=>Row(
    crossAxisAlignment:CrossAxisAlignment.start,
    children:[
      if(icon!=null)...[
        Container(
          padding:const EdgeInsets.all(10),
          decoration:BoxDecoration(color:AppColors.softBlue,
            borderRadius:BorderRadius.circular(12)),
          child:Icon(icon,color:AppColors.blue,size:20),
        ),
        const SizedBox(width:12),
      ],
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(title,style:Theme.of(context).textTheme.titleLarge),
        if(subtitle!=null)...[
          const SizedBox(height:4),
          Text(subtitle!,style:Theme.of(context).textTheme.bodySmall),
        ],
      ])),
    ],
  );
}

class PilotNotice extends StatelessWidget {
  const PilotNotice(this.message,{super.key,this.isError=false,this.icon});
  final String message;
  final bool isError;
  final IconData? icon;
  @override
  Widget build(BuildContext context)=>Container(
    width:double.infinity,
    padding:const EdgeInsets.symmetric(horizontal:14,vertical:12),
    decoration:BoxDecoration(
      color:isError?const Color(0xFFFFF3F0):AppColors.softBlue,
      borderRadius:BorderRadius.circular(14),
      border:Border.all(color:isError?const Color(0xFFF1D4CF):AppColors.border),
    ),
    child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Icon(icon??(isError?Icons.info_outline_rounded:Icons.check_circle_outline_rounded),
        size:19,color:isError?AppColors.danger:AppColors.blue),
      const SizedBox(width:10),
      Expanded(child:Text(message,style:TextStyle(
        color:isError?AppColors.danger:AppColors.navy,
        height:1.45,fontSize:13.5))),
    ]),
  );
}

class PilotMetric extends StatelessWidget {
  const PilotMetric({super.key,required this.label,required this.value,this.note,this.icon});
  final String label;
  final String value;
  final String? note;
  final IconData? icon;
  @override
  Widget build(BuildContext context)=>PilotCard(
    padding:18,
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[
        Expanded(child:Text(label,style:Theme.of(context).textTheme.bodySmall)),
        if(icon!=null) Icon(icon,size:17,color:AppColors.gold),
      ]),
      const SizedBox(height:8),
      Text(value,style:Theme.of(context).textTheme.headlineSmall),
      if(note!=null)...[
        const SizedBox(height:6),
        Text(note!,style:Theme.of(context).textTheme.bodySmall),
      ],
    ]),
  );
}
