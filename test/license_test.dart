import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/data/models.dart';
import 'package:soledayo_prox/services/license_service.dart';

// Signed by the website's own PHP code (sodium), so this checks the app and the website agree.
const _pk = 'oAnOgxtOflXNn2uPaQh0WnSuPSp9VOGNIDsMYLFaBtE=';
const _lic =
    'eyJ2IjoxLCJraW5kIjoibGljZW5zZSIsImtleSI6IlhQUk8tN0syTS05UUhULTRXUEQiLCJwbGFuIjoicHJvIiwicGxhbl9uYW1lIjoiUHJvIiwic2VhdHMiOjMsImxpY2Vuc2VlIjoiR3JhY2UgQ2hhcGVsIMK3IExhZ29zIiwibWFjaGluZSI6Im0wMTIzNDU2Nzg5YWJjZGVmMDEyMyIsInVwZGF0ZXNfdW50aWwiOiIyMDI3LTEyLTA2IiwiaXNzdWVkIjoxNzk2MDAwMDAwLCJjaGVja19ieSI6MTc5ODU5MjAwMCwidmFsaWRfdW50aWwiOjE4MTE1NTIwMDB9.7yE0c3UYbUTQ4MlGSfFHaum0uLrP1-l-EZz4g_zWcEHWYZnl5BzeHL1X2pN5t3T1o6iw2IxDflEbEOFddqJuCA';
const _trial =
    'eyJ2IjoxLCJraW5kIjoidHJpYWwiLCJtYWNoaW5lIjoibTAxMjM0NTY3ODlhYmNkZWYwMTIzIiwic3RhcnRlZCI6MTc5NjAwMDAwMCwiZXhwaXJlcyI6MTc5ODU5MjAwMCwiaXNzdWVkIjoxNzk2MDAwMDAwfQ.LcCl6xam7tlzgWr69wPPnFBO1XnzvuGknK1oMseYBrxev4xOY01TZujpmZ1jNHR-VfbZ9Sw26tjUweOM4-ddAQ';
const _me = 'm0123456789abcdef0123';

void main() {
  final pk = base64.decode(_pk);

  test('a licence signed by the website is accepted', () {
    final p = LicenseToken.read(_lic, pk);
    expect(p, isNotNull);
    final s = LicenseToken.judge(p, machine: _me, now: 1797000000);
    expect(s.kind, LicenseKind.licensed);
    expect(s.licensee, 'Grace Chapel · Lagos');
    expect(s.planName, 'Pro');
    expect(s.seats, 3);
    expect(s.needsCheck, isFalse);
    expect(s.watermark, '');
  });

  test('a changed licence or another key is refused', () {
    final parts = _lic.split('.');
    final body = utf8.decode(base64Url.decode(base64Url.normalize(parts[0]))).replaceAll('"seats":3', '"seats":30');
    final forged = '${base64Url.encode(utf8.encode(body)).replaceAll('=', '')}.${parts[1]}';
    expect(LicenseToken.read(forged, pk), isNull);
    final other = List<int>.from(pk)..[0] ^= 1;
    expect(LicenseToken.read(_lic, other), isNull);
    expect(LicenseToken.read('nonsense', pk), isNull);
  });

  test('a licence for another computer does not count', () {
    expect(LicenseToken.judge(LicenseToken.read(_lic, pk), machine: 'm-other-computer-000', now: 1797000000).kind, LicenseKind.unlicensed);
  });

  test('offline: check-in due after 30 days, stops after 180', () {
    final p = LicenseToken.read(_lic, pk);
    final due = LicenseToken.judge(p, machine: _me, now: 1800000000);
    expect(due.kind, LicenseKind.licensed);
    expect(due.needsCheck, isTrue);
    expect(LicenseToken.judge(p, machine: _me, now: 1811552001).kind, LicenseKind.unlicensed);
  });

  test('trial days and the end of the trial', () {
    final p = LicenseToken.read(_trial, pk);
    final s = LicenseToken.judge(p, machine: _me, now: 1796000000 + 86400 * 10 + 60);
    expect(s.kind, LicenseKind.trial);
    expect(s.daysLeft, 20);
    expect(s.watermark, 'trial');
    final end = LicenseToken.judge(p, machine: _me, now: 1798592001);
    expect(end.kind, LicenseKind.trialEnded);
    expect(end.watermark, 'expired');
    expect(end.badge, 'Trial ended · Activate');
  });

  test('a licence for the SOLEDAYO X timer does not count in Xpro', () {
    final p = Map<String, dynamic>.from(LicenseToken.read(_lic, pk)!)..['product'] = 'timer';
    expect(LicenseToken.judge(p, machine: _me, now: 1797000000).kind, LicenseKind.unlicensed);
    p['product'] = 'xpro';
    expect(LicenseToken.judge(p, machine: _me, now: 1797000000).kind, LicenseKind.licensed);
  });

  test('versions and the machine id', () {
    expect(LicenseService.isNewer('1.10.0', '1.9.3'), isTrue);
    expect(LicenseService.isNewer('1.0.0', '1.0.0'), isFalse);
    expect(LicenseService.isNewer('0.9', '1.0.0'), isFalse);
    final id = LicenseService.idFor('ABC-123');
    expect(id, LicenseService.idFor('ABC-123'));
    expect(RegExp(r'^[A-Za-z0-9_-]{16,128}$').hasMatch(id), isTrue); // what the website accepts
  });

  test('the mark travels to the output windows', () {
    final s = LiveState.fromJson(const LiveState(watermark: 'expired').toJson());
    expect(s.watermark, 'expired');
  });

  test('licence features: listed ones, or everything when the token has none', () {
    expect(LicenseToken.featuresOf(['core', 'captions']), ['core', 'captions']);
    expect(LicenseToken.featuresOf(null), ['*']);
    expect(LicenseToken.featuresOf(const []), ['*']);
  });
}
