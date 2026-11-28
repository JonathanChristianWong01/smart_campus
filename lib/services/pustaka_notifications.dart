import 'dart:io';
import 'package:flutter/services.dart';

class PustakaNotifications {
  static const _channel = MethodChannel('pustaka_notifications');
  Future<bool> enabled() async =>
      Platform.isAndroid &&
          (await _channel.invokeMethod<bool>('enabled') ?? false);
  Future<bool> request() async =>
      Platform.isAndroid &&
          (await _channel.invokeMethod<bool>('request') ?? false);
  Future<void> disable() async {
    if (Platform.isAndroid) {
      await _channel.invokeMethod<void>('disable');
    }
  }

  Future<void> sync(List<Map<String, int>> plans) async {
    if (Platform.isAndroid) {
      await _channel.invokeMethod<void>('sync', {'plans': plans});
    }
  }
}
