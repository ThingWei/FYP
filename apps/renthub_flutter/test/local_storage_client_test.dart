import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:renthub_flutter/core/network/api_client.dart';

void main() {
  test(
      'USB API photo requests carry authentication and never expose a disk path',
      () async {
    final requests = <http.Request>[];
    final api = ApiClient('http://127.0.0.1:3000/api/v1',
        tokenProvider: () async => 'fixture-token',
        downloadClient: MockClient((request) async {
          requests.add(request);
          return http.Response.bytes([1, 2, 3], 200);
        }));
    await api.downloadBytes('/api/v1/uploads/public/UPL-LOCAL/content');
    expect(requests.single.url.toString(),
        'http://127.0.0.1:3000/api/v1/uploads/public/UPL-LOCAL/content');
    expect(requests.single.headers['authorization'], 'Bearer fixture-token');
  });

  test(
      'local mode blocks direct legacy Supabase URLs before contacting the provider',
      () async {
    var downloads = 0, healthChecks = 0;
    final api = ApiClient('http://127.0.0.1:3000/api/v1',
        tokenProvider: () async => 'PRIVATE',
        client: MockClient((request) async {
          healthChecks++;
          return http.Response(
              jsonEncode({
                'success': true,
                'data': {
                  'storage': {
                    'provider': 'local',
                    'remoteReadsEnabled': false,
                    'remoteHost': 'custom.storage.test'
                  }
                }
              }),
              200);
        }),
        downloadClient: MockClient((request) async {
          downloads++;
          return http.Response('', 200);
        }));
    for (final url in [
      'https://project.supabase.co/storage/v1/object/public/photos/a.jpg',
      'https://custom.storage.test/storage/v1/object/public/photos/a.jpg'
    ]) {
      await expectLater(
          api.downloadBytes(url),
          throwsA(isA<ApiException>()
              .having((e) => e.code, 'code', 'REMOTE_STORAGE_PAUSED')));
    }
    expect(downloads, 0);
    expect(healthChecks, 1);
  });

  test(
      'restored cloud mode permits remote reads without sending app credentials',
      () async {
    final calls = <http.Request>[];
    final api = ApiClient('http://127.0.0.1:3000/api/v1',
        tokenProvider: () async => 'PRIVATE',
        client: MockClient((request) async => http.Response(
            jsonEncode({
              'data': {
                'storage': {'provider': 'supabase', 'remoteReadsEnabled': true}
              }
            }),
            200)),
        downloadClient: MockClient((request) async {
          calls.add(request);
          return http.Response.bytes([1], 200);
        }));
    await api.downloadBytes(
        'https://project.supabase.co/storage/v1/object/public/photos/a.jpg');
    expect(calls.single.headers.containsKey('authorization'), false);
  });

  test('unavailable storage settings never enable a cloud request', () async {
    var downloads = 0;
    final api = ApiClient('http://127.0.0.1:3000/api/v1',
        client: MockClient((_) async => throw http.ClientException('offline')),
        downloadClient: MockClient((_) async {
      downloads++;
      return http.Response.bytes([1], 200);
    }));
    await expectLater(
        api.downloadBytes(
            'https://project.supabase.co/storage/v1/object/public/a.jpg'),
        throwsA(isA<ApiException>()
            .having((e) => e.code, 'code', 'REMOTE_STORAGE_PAUSED')));
    expect(downloads, 0);
  });
}
