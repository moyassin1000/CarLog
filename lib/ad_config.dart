import 'package:flutter/foundation.dart';

/// Live advertising is allowed only in an explicitly configured release build.
/// Public CI produces debug APKs and always uses the official Google test IDs.
class AdConfig {
  static const bool requested=bool.fromEnvironment('CARLOG_LIVE_ADS',defaultValue:false);
  static const String appId=String.fromEnvironment('ADMOB_APP_ID');
  static const String _banner=String.fromEnvironment('ADMOB_BANNER_ID');
  static const String _native=String.fromEnvironment('ADMOB_NATIVE_ID');
  static const String _interstitial=String.fromEnvironment('ADMOB_INTERSTITIAL_ID');
  static const String _rewarded=String.fromEnvironment('ADMOB_REWARDED_ID');
  static const String _appOpen=String.fromEnvironment('ADMOB_APP_OPEN_ID');
  static bool get live=>kReleaseMode&&requested;
  static bool get validAppId=>RegExp(r'^ca-app-pub-[0-9]{16}~[0-9]{10}$').hasMatch(appId)&&!appId.startsWith('ca-app-pub-3940256099942544');
  static String unit(String real,String test){
    if(!live)return test;
    if(!validAppId||!RegExp(r'^ca-app-pub-[0-9]{16}/[0-9]{10}$').hasMatch(real)||real.startsWith('ca-app-pub-3940256099942544')||real.split('/').first!=appId.split('~').first)return '';
    return real;
  }
  static String get banner=>unit(_banner,'ca-app-pub-3940256099942544/6300978111');
  static String get native=>unit(_native,'ca-app-pub-3940256099942544/2247696110');
  static String get interstitial=>unit(_interstitial,'ca-app-pub-3940256099942544/1033173712');
  static String get rewarded=>unit(_rewarded,'ca-app-pub-3940256099942544/5224354917');
  static String get appOpen=>unit(_appOpen,'ca-app-pub-3940256099942544/9257395921');
}
