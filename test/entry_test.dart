import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:carlog/advanced.dart';
import 'package:carlog/main.dart';
void main() {
  testWidgets('Entry shows CarLog and opens garage callback', (tester) async {
    SharedPreferences.setMockInitialValues({});
    AdControls.open=false;
    bool entered=false;
    await tester.pumpWidget(MaterialApp(home:Entry(ar:false,onEnter:()=>entered=true)));
    await tester.pumpAndSettle();
    expect(find.text('CarLog'),findsOneWidget);
    await tester.tap(find.text('Get started'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds:100));
    await tester.pump(const Duration(milliseconds:2200));
    await tester.pumpAndSettle();
    expect(entered,true);
  });
}
