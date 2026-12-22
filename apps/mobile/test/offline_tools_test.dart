import 'dart:convert';
import 'dart:io';
import 'package:aeroverse/airport_info_page.dart';
import 'package:aeroverse/cabin_session.dart';
import 'package:aeroverse/file_picker.dart';
import 'package:aeroverse/flight_tracker.dart';
import 'package:aeroverse/local_file_store.dart';
import 'package:aeroverse/offline_pack.dart';
import 'package:aeroverse/weather_page.dart';
import 'package:aeroverse/weather_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _forecast = '''
{
  "current": {
    "time": "2026-12-21T11:15",
    "temperature_2m": 21.4,
    "relative_humidity_2m": 40,
    "apparent_temperature": 20.1,
    "precipitation": 0.0,
    "weather_code": 1,
    "wind_speed_10m": 9.5,
    "wind_direction_10m": 270,
    "surface_pressure": 1012.3,
    "visibility": 12000
  },
  "hourly": {
    "time": ["2026-12-21T11:00", "2026-12-21T12:00", "2026-12-21T13:00"],
    "temperature_2m": [21.0, null, 22.5],
    "weather_code": [1, 1, 2],
    "precipitation": [0.0, 0.0, 0.2],
    "wind_speed_10m": [9.0, 8.0, null]
  }
}
''';

http.Client _offline() => MockClient((_) async => throw const SocketException('offline'));

void main() {
  late Directory dir;
  late LocalFileStore store;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('aeroverse-offline-tools');
    store = LocalFileStore(dir: dir);
  });

  tearDown(() {
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
  });

  test('weather downloads, saves encrypted, and is shown offline with its saved time', () async {
    final delhi = WeatherService.presets['Delhi']!;
    final online = WeatherService(
      client: MockClient((request) async {
        expect(request.url.host, 'api.open-meteo.com');
        expect(request.url.queryParameters['hourly'], contains('temperature_2m'));
        return http.Response(_forecast, 200);
      }),
      store: store,
      clock: () => DateTime.utc(2026, 12, 21, 5, 45),
    );
    final fresh = await online.load(delhi);
    expect(fresh.fromCache, isFalse);
    expect(fresh.weather!.temperature, 21.4);
    expect(fresh.weather!.weatherLabel, 'Mainly clear');
    expect(fresh.hourly.length, 2, reason: 'the hour without a temperature is skipped');
    expect(fresh.hourly.last.windSpeed, isNull);

    final bytes = File('${dir.path}${Platform.pathSeparator}${WeatherService.cacheName(delhi)}').readAsBytesSync();
    expect(String.fromCharCodes(bytes), isNot(contains('New Delhi')));

    final offline = WeatherService(client: _offline(), store: store);
    final saved = await offline.load(delhi);
    expect(saved.fromCache, isTrue);
    expect(saved.weather!.temperature, 21.4);
    expect(saved.hourly.length, 2);
    expect(saved.note, startsWith('Offline or no connection. Showing the weather saved on 2026-12-21'));

    final mumbai = await offline.load(WeatherService.presets['Mumbai']!);
    expect(mumbai.weather, isNull);
    expect(mumbai.note, 'Offline or no connection. No saved weather is available for Mumbai.');
  });

  test('missing weather fields stay missing instead of becoming zero', () async {
    final service = WeatherService(
      client: MockClient((_) async => http.Response(
            jsonEncode(<String, Object>{
              'current': <String, Object>{'temperature_2m': 18.0},
            }),
            200,
          )),
      store: store,
    );
    final report = await service.load(WeatherService.presets['London']!);
    expect(report.weather!.temperature, 18.0);
    expect(report.weather!.humidity, isNull);
    expect(report.weather!.pressure, isNull);
    expect(report.weather!.weatherCode, isNull);
    expect(report.weather!.weatherLabel, 'Conditions not reported');

    final missingTemperature = WeatherService(
      client: MockClient((_) async => http.Response('{"current": {}}', 200)),
      store: store,
    );
    final none = await missingTemperature.load(WeatherService.presets['Tokyo']!);
    expect(none.weather, isNull);
    expect(none.note, contains('no current temperature'));
  });

  test('city search encodes the query and returns every match', () async {
    Uri? seen;
    final service = WeatherService(
      client: MockClient((request) async {
        seen = request.url;
        return http.Response(
          jsonEncode(<String, Object>{
            'results': <Object>[
              <String, Object>{'name': 'Springfield', 'country': 'United States', 'latitude': 39.8, 'longitude': -89.6, 'timezone': 'America/Chicago'},
              <String, Object>{'name': 'Springfield', 'country': 'United Kingdom', 'latitude': 51.0, 'longitude': 0.1},
            ],
          }),
          200,
        );
      }),
      store: store,
    );
    final cities = await service.searchCity('Spring field & co');
    expect(seen!.queryParameters['name'], 'Spring field & co');
    expect(cities.map((city) => city.label), <String>['Springfield, United States', 'Springfield, United Kingdom']);
  });

  testWidgets('weather page shows saved weather when offline', (tester) async {
    final delhi = WeatherService.presets['Delhi']!;
    await tester.runAsync(() async {
      final online = WeatherService(client: MockClient((_) async => http.Response(_forecast, 200)), store: store);
      await online.load(delhi);
    });
    await tester.pumpWidget(MaterialApp(home: WeatherPage(service: WeatherService(client: _offline(), store: store))));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    expect(find.text('21.4 C'), findsOneWidget);
    expect(find.textContaining('Showing the weather saved on'), findsOneWidget);
  });

  testWidgets('airport page keeps the last METAR for offline use', (tester) async {
    final online = MockClient((request) async {
      expect(request.url.queryParameters['ids'], 'VIDP');
      return http.Response('[{"rawOb":"METAR VIDP 210600Z 29005KT 3000 HZ"}]', 200);
    });
    await tester.pumpWidget(MaterialApp(home: AirportInfoPage(client: online, store: store)));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    expect(find.text('METAR VIDP 210600Z 29005KT 3000 HZ'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(MaterialApp(home: AirportInfoPage(client: _offline(), store: store)));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    expect(find.text('METAR VIDP 210600Z 29005KT 3000 HZ'), findsOneWidget);
    expect(find.textContaining('Offline or no connection. Showing the METAR saved on'), findsOneWidget);

    final bytes = File('${dir.path}${Platform.pathSeparator}metar-vidp.avs').readAsBytesSync();
    expect(String.fromCharCodes(bytes), isNot(contains('VIDP')));
  });

  test('flight states keep unreported values empty and failed refresh marks old flights', () async {
    final state = List<dynamic>.filled(17, null);
    state[0] = 'abc123';
    state[5] = 77.1;
    state[6] = 28.5;
    final flight = FlightState.fromJson(state)!;
    expect(flight.altitude, isNull);
    expect(flight.velocity, isNull);
    expect(flight.heading, isNull);
    expect(flight.altitudeFeet, 'Not reported');
    expect(flight.headingLabel, '');

    var fail = false;
    final sky = OpenSkyService(
      client: MockClient((_) async {
        if (fail) {
          throw const SocketException('offline');
        }
        return http.Response(jsonEncode(<String, Object>{'states': <Object>[state]}), 200);
      }),
    );
    await sky.fetchFlightsNearby(lat: 28.5, lon: 77.1);
    expect(sky.flights.length, 1);
    fail = true;
    await sky.fetchFlightsNearby(lat: 28.5, lon: 77.1);
    expect(sky.stale, isTrue);
    expect(sky.status, contains('They are no longer current.'));

    await sky.fetchFlightsNearby(lat: 19.1, lon: 72.9);
    expect(sky.flights, isEmpty, reason: 'flights from another area are not shown');
    expect(sky.status, 'Offline or no connection.');
  });

  test('picked pack file goes through pack validation and picked attachment is added to chat', () {
    final session = CabinSession(storeDir: dir);
    session.loadPickedPack('broken.pack', Uint8List.fromList(utf8.encode('not a pack')));
    expect(session.packStatus, startsWith('Pack file rejected.'));
    expect(File('${dir.path}${Platform.pathSeparator}incoming.pack').readAsStringSync(), 'not a pack');

    session.loadPickedPack('empty.pack', Uint8List(0));
    expect(session.packStatus, startsWith('Pack file rejected.'));
    expect(maxPackFileBytes, 16 * 1024 * 1024);

    final chat = session.createChat('cabin_desk', 'direct')!.id;
    session.attachPickedFile(chat, 'seat.txt', Uint8List.fromList(utf8.encode('window seat note')));
    final message = session.chats.byId(chat)!.messages.last;
    expect(message.text, 'window seat note');
    expect(message.attachmentName, 'seat.txt');

    session.attachPickedFile(chat, 'photo.bin', Uint8List.fromList(<int>[0xff, 0xfe, 0x00, 0x01]));
    expect(session.chats.status, 'Attachment file was rejected. Choose a text file.');
    expect(session.chats.byId(chat)!.messages.length, 1);
  });

  test('file picker result parsing covers selection, cancel, and size limit', () async {
    const channel = MethodChannel('test/files');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    Object? reply;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'pickFile');
      expect((call.arguments as Map)['maxBytes'], 100);
      return reply;
    });
    reply = <String, Object>{'name': 'notes.txt', 'bytes': Uint8List.fromList(<int>[1, 2, 3])};
    final picked = await pickDeviceFile(maxBytes: 100, channel: channel);
    expect(picked!.name, 'notes.txt');
    expect(picked.bytes, <int>[1, 2, 3]);

    reply = <String, Object>{'cancelled': true};
    expect(await pickDeviceFile(maxBytes: 100, channel: channel), isNull);

    reply = <String, Object>{'tooLarge': true, 'name': 'big.pack', 'limit': 100};
    await expectLater(pickDeviceFile(maxBytes: 100, channel: channel), throwsA(isA<PickedFileTooLarge>()));
    messenger.setMockMethodCallHandler(channel, null);
  });
}
