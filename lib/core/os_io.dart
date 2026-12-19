import 'dart:ffi' show Abi;
import 'dart:io';

bool get isWindows => Platform.isWindows;
bool get isMacOS => Platform.isMacOS;
bool get isLinux => Platform.isLinux;
bool get isAndroid => Platform.isAndroid;
bool get isIOS => Platform.isIOS;
String get name => Platform.operatingSystem;
Map<String, String> get environment => Platform.environment;
String get hostname => Platform.localHostname;
bool get isArm64 =>
    Abi.current() == Abi.windowsArm64 || Abi.current() == Abi.macosArm64 || Abi.current() == Abi.linuxArm64;
