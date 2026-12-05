import 'package:flutter_test/flutter_test.dart';
import 'package:carlog/driver_tools.dart';
void main(){
 test('trip cost',(){expect(tripFuelCost(200,7.5,15),225);expect(tripFuelCost(0,7.5,15),isNull);});
 test('fuel economy',(){expect(fuelEconomy(500,40),8);expect(fuelEconomy(0,40),isNull);});
 test('pressure conversion',(){expect(tirePressure(2.2,true),closeTo(31.9083,.001));expect(tirePressure(-1,true),isNull);});
}
