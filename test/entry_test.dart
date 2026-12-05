import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:carlog/main.dart';
void main() {
  testWidgets('Entry shows CarLog and opens garage callback', (tester) async {
    bool entered=false;
    await tester.pumpWidget(MaterialApp(home:Entry(ar:false,onEnter:()=>entered=true)));
    await tester.pumpAndSettle();
    expect(find.text('CarLog'),findsOneWidget);
    await tester.tap(find.text('Get started'));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(entered,true);
  });
}
