import 'dart:convert';

import 'package:http/http.dart' as http;

import 'local_file_store.dart';

double? _num(Object? value) => value is num ? value.toDouble() : null;

class WeatherData {
  final double temperature;
  final double? feelsLike;
  final int? humidity;
  final double? windSpeed;
  final int? windDirection;
  final int? weatherCode;
  final double? precipitation;
  final double? visibility;
  final double? pressure;
  final String cityName;
  final double latitude;
  final double longitude;
  final String observedAt;

  WeatherData({
    required this.temperature,
    required this.feelsLike,
    required this.humidity,
    required this.windSpeed,
    required this.windDirection,
    required this.weatherCode,
    required this.precipitation,
    required this.visibility,
    required this.pressure,
    required this.cityName,
    required this.latitude,
    required this.longitude,
    this.observedAt = '',
  });

  String get weatherLabel => weatherCodeLabel(weatherCode);

  String get windDirectionLabel => windDirection == null ? '' : compassLabel(windDirection!);

  Map<String, Object?> toJson() => <String, Object?>{
        'temperature': temperature,
        'feelsLike': feelsLike,
        'humidity': humidity,
        'windSpeed': windSpeed,
        'windDirection': windDirection,
        'weatherCode': weatherCode,
        'precipitation': precipitation,
        'visibility': visibility,
        'pressure': pressure,
        'cityName': cityName,
        'latitude': latitude,
        'longitude': longitude,
        'observedAt': observedAt,
      };

  static WeatherData? fromJson(Object? json) {
    if (json is! Map) {
      return null;
    }
    final temperature = _num(json['temperature']);
    final cityName = json['cityName'];
    final latitude = _num(json['latitude']);
    final longitude = _num(json['longitude']);
    if (temperature == null || cityName is! String || latitude == null || longitude == null) {
      return null;
    }
    final humidity = json['humidity'];
    final windDirection = json['windDirection'];
    final weatherCode = json['weatherCode'];
    return WeatherData(
      temperature: temperature,
      feelsLike: _num(json['feelsLike']),
      humidity: humidity is num ? humidity.toInt() : null,
      windSpeed: _num(json['windSpeed']),
      windDirection: windDirection is num ? windDirection.toInt() : null,
      weatherCode: weatherCode is num ? weatherCode.toInt() : null,
      precipitation: _num(json['precipitation']),
      visibility: _num(json['visibility']),
      pressure: _num(json['pressure']),
      cityName: cityName,
      latitude: latitude,
      longitude: longitude,
      observedAt: json['observedAt'] is String ? json['observedAt'] as String : '',
    );
  }
}

String weatherCodeLabel(int? code) {
  switch (code) {
    case null:
      return 'Conditions not reported';
    case 0:
      return 'Clear sky';
    case 1:
      return 'Mainly clear';
    case 2:
      return 'Partly cloudy';
    case 3:
      return 'Overcast';
    case 45:
    case 48:
      return 'Foggy';
    case 51:
    case 53:
    case 55:
      return 'Drizzle';
    case 56:
    case 57:
      return 'Freezing drizzle';
    case 61:
    case 63:
    case 65:
      return 'Rain';
    case 66:
    case 67:
      return 'Freezing rain';
    case 71:
    case 73:
    case 75:
      return 'Snowfall';
    case 77:
      return 'Snow grains';
    case 80:
    case 81:
    case 82:
      return 'Rain showers';
    case 85:
    case 86:
      return 'Snow showers';
    case 95:
      return 'Thunderstorm';
    case 96:
    case 99:
      return 'Thunderstorm with hail';
    default:
      return 'Unknown';
  }
}

String compassLabel(num degrees) {
  const labels = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
  final index = ((degrees + 22.5) / 45).floor() % 8;
  return labels[index < 0 ? index + 8 : index];
}

class HourlyForecast {
  final DateTime time;
  final double temperature;
  final int? weatherCode;
  final double? precipitation;
  final double? windSpeed;

  HourlyForecast({
    required this.time,
    required this.temperature,
    required this.weatherCode,
    required this.precipitation,
    required this.windSpeed,
  });

  String get weatherLabel => weatherCodeLabel(weatherCode);

  Map<String, Object?> toJson() => <String, Object?>{
        'time': time.toIso8601String(),
        'temperature': temperature,
        'weatherCode': weatherCode,
        'precipitation': precipitation,
        'windSpeed': windSpeed,
      };

  static HourlyForecast? fromJson(Object? json) {
    if (json is! Map) {
      return null;
    }
    final time = json['time'] is String ? DateTime.tryParse(json['time'] as String) : null;
    final temperature = _num(json['temperature']);
    if (time == null || temperature == null) {
      return null;
    }
    final code = json['weatherCode'];
    return HourlyForecast(
      time: time,
      temperature: temperature,
      weatherCode: code is num ? code.toInt() : null,
      precipitation: _num(json['precipitation']),
      windSpeed: _num(json['windSpeed']),
    );
  }
}

class CityLocation {
  final String name;
  final String country;
  final double latitude;
  final double longitude;
  final String timezone;

  CityLocation({
    required this.name,
    required this.country,
    required this.latitude,
    required this.longitude,
    required this.timezone,
  });

  String get label => country.isEmpty ? name : '$name, $country';
}

/// Weather for one city, either downloaded now or read from the encrypted cache.
class WeatherReport {
  WeatherReport({
    required this.weather,
    required this.hourly,
    required this.fromCache,
    required this.savedAt,
    required this.note,
  });

  final WeatherData? weather;
  final List<HourlyForecast> hourly;
  final bool fromCache;
  final DateTime? savedAt;
  final String note;
}

class WeatherService {
  WeatherService({http.Client? client, LocalFileStore? store, DateTime Function()? clock})
      : _client = client ?? http.Client(),
        _store = store ?? LocalFileStore(),
        _clock = clock ?? DateTime.now;

  static const _geoHost = 'geocoding-api.open-meteo.com';
  static const _weatherHost = 'api.open-meteo.com';

  final http.Client _client;
  final LocalFileStore _store;
  final DateTime Function() _clock;

  static final Map<String, CityLocation> presets = {
    'Delhi': CityLocation(name: 'New Delhi', country: 'India', latitude: 28.6139, longitude: 77.2090, timezone: 'Asia/Kolkata'),
    'Mumbai': CityLocation(name: 'Mumbai', country: 'India', latitude: 19.0760, longitude: 72.8777, timezone: 'Asia/Kolkata'),
    'Bangalore': CityLocation(name: 'Bangalore', country: 'India', latitude: 12.9716, longitude: 77.5946, timezone: 'Asia/Kolkata'),
    'Chennai': CityLocation(name: 'Chennai', country: 'India', latitude: 13.0827, longitude: 80.2707, timezone: 'Asia/Kolkata'),
    'Kolkata': CityLocation(name: 'Kolkata', country: 'India', latitude: 22.5726, longitude: 88.3639, timezone: 'Asia/Kolkata'),
    'Hyderabad': CityLocation(name: 'Hyderabad', country: 'India', latitude: 17.3850, longitude: 78.4867, timezone: 'Asia/Kolkata'),
    'London': CityLocation(name: 'London', country: 'UK', latitude: 51.5074, longitude: -0.1278, timezone: 'Europe/London'),
    'New York': CityLocation(name: 'New York', country: 'USA', latitude: 40.7128, longitude: -74.0060, timezone: 'America/New_York'),
    'Dubai': CityLocation(name: 'Dubai', country: 'UAE', latitude: 25.2048, longitude: 55.2708, timezone: 'Asia/Dubai'),
    'Singapore': CityLocation(name: 'Singapore', country: 'Singapore', latitude: 1.3521, longitude: 103.8198, timezone: 'Asia/Singapore'),
    'Tokyo': CityLocation(name: 'Tokyo', country: 'Japan', latitude: 35.6762, longitude: 139.6503, timezone: 'Asia/Tokyo'),
  };

  String status = '';

  static String cacheName(CityLocation city) {
    final lat = city.latitude.toStringAsFixed(4).replaceAll('-', 'm').replaceAll('.', '_');
    final lon = city.longitude.toStringAsFixed(4).replaceAll('-', 'm').replaceAll('.', '_');
    return 'weather-${lat}_$lon.avs';
  }

  Future<List<CityLocation>> searchCity(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      status = 'Enter a city name.';
      return [];
    }
    try {
      final uri = Uri.https(_geoHost, '/v1/search', <String, String>{
        'name': trimmed,
        'count': '5',
        'language': 'en',
        'format': 'json',
      });
      final response = await _client.get(uri).timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) {
        status = 'Search failed (${response.statusCode}).';
        return [];
      }
      final data = json.decode(response.body);
      final results = data is Map ? data['results'] as List<dynamic>? : null;
      if (results == null || results.isEmpty) {
        status = 'No cities found for "$trimmed".';
        return [];
      }
      final cities = <CityLocation>[];
      for (final r in results) {
        if (r is! Map) {
          continue;
        }
        final latitude = _num(r['latitude']);
        final longitude = _num(r['longitude']);
        final name = r['name'];
        if (latitude == null || longitude == null || name is! String || name.isEmpty) {
          continue;
        }
        cities.add(CityLocation(
          name: name,
          country: (r['country'] as String?) ?? '',
          latitude: latitude,
          longitude: longitude,
          timezone: (r['timezone'] as String?) ?? 'UTC',
        ));
      }
      status = cities.isEmpty ? 'No cities found for "$trimmed".' : '';
      return cities;
    } catch (_) {
      status = 'City search needs a connection. Choose one of the listed cities to see its saved weather.';
      return [];
    }
  }

  WeatherData? _parseCurrent(Object? current, CityLocation city) {
    if (current is! Map) {
      return null;
    }
    final temperature = _num(current['temperature_2m']);
    if (temperature == null) {
      return null;
    }
    final humidity = current['relative_humidity_2m'];
    final windDirection = current['wind_direction_10m'];
    final code = current['weather_code'];
    return WeatherData(
      temperature: temperature,
      feelsLike: _num(current['apparent_temperature']),
      humidity: humidity is num ? humidity.toInt() : null,
      windSpeed: _num(current['wind_speed_10m']),
      windDirection: windDirection is num ? windDirection.toInt() : null,
      weatherCode: code is num ? code.toInt() : null,
      precipitation: _num(current['precipitation']),
      visibility: _num(current['visibility']),
      pressure: _num(current['surface_pressure']),
      cityName: city.name,
      latitude: city.latitude,
      longitude: city.longitude,
      observedAt: current['time'] is String ? current['time'] as String : '',
    );
  }

  List<HourlyForecast> _parseHourly(Object? hourly) {
    if (hourly is! Map) {
      return [];
    }
    final times = hourly['time'];
    final temps = hourly['temperature_2m'];
    if (times is! List || temps is! List) {
      return [];
    }
    final codes = hourly['weather_code'];
    final precip = hourly['precipitation'];
    final winds = hourly['wind_speed_10m'];
    Object? at(Object? list, int i) => list is List && i < list.length ? list[i] : null;
    final results = <HourlyForecast>[];
    for (var i = 0; i < times.length; i++) {
      final parsed = HourlyForecast.fromJson(<String, Object?>{
        'time': times[i],
        'temperature': at(temps, i),
        'weatherCode': at(codes, i),
        'precipitation': at(precip, i),
        'windSpeed': at(winds, i),
      });
      if (parsed != null) {
        results.add(parsed);
      }
    }
    return results;
  }

  Future<WeatherReport> load(CityLocation city) async {
    String failure;
    try {
      final uri = Uri.https(_weatherHost, '/v1/forecast', <String, String>{
        'latitude': '${city.latitude}',
        'longitude': '${city.longitude}',
        'current': 'temperature_2m,relative_humidity_2m,apparent_temperature,'
            'precipitation,weather_code,wind_speed_10m,wind_direction_10m,'
            'surface_pressure,visibility',
        'hourly': 'temperature_2m,weather_code,precipitation,wind_speed_10m',
        'forecast_days': '1',
        'timezone': 'auto',
      });
      final response = await _client.get(uri).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) {
        failure = 'Weather update failed (${response.statusCode}).';
      } else {
        final data = json.decode(response.body);
        final weather = data is Map ? _parseCurrent(data['current'], city) : null;
        if (weather == null) {
          failure = 'The weather service returned no current temperature.';
        } else {
          final hourly = _parseHourly(data['hourly']);
          final savedAt = _clock().toUtc();
          try {
            _store.write(cacheName(city), 'weather', <String, Object?>{
              'saved': savedAt.toIso8601String(),
              'current': weather.toJson(),
              'hourly': hourly.map((item) => item.toJson()).toList(),
            });
          } catch (_) {
            // The downloaded weather is still shown if it cannot be saved.
          }
          final observed = weather.observedAt.isEmpty ? '' : ' Observation time ${weather.observedAt.replaceFirst('T', ' ')} local.';
          return WeatherReport(
            weather: weather,
            hourly: hourly,
            fromCache: false,
            savedAt: savedAt,
            note: 'Weather from Open-Meteo.$observed',
          );
        }
      }
    } catch (_) {
      failure = 'Offline or no connection.';
    }
    return _cached(city, failure);
  }

  WeatherReport _cached(CityLocation city, String failure) {
    try {
      final saved = _store.read(cacheName(city), 'weather');
      if (saved is Map) {
        final weather = WeatherData.fromJson(saved['current']);
        if (weather != null) {
          final hourlyJson = saved['hourly'];
          final hourly = hourlyJson is List
              ? hourlyJson.map(HourlyForecast.fromJson).whereType<HourlyForecast>().toList()
              : <HourlyForecast>[];
          final savedAt = saved['saved'] is String ? DateTime.tryParse(saved['saved'] as String)?.toLocal() : null;
          final when = savedAt == null ? '' : ' saved on ${formatSavedTime(savedAt)}';
          return WeatherReport(
            weather: weather,
            hourly: hourly,
            fromCache: true,
            savedAt: savedAt,
            note: '$failure Showing the weather$when for ${city.name}.',
          );
        }
      }
    } catch (_) {
      // A damaged cache is treated as unavailable.
    }
    return WeatherReport(
      weather: null,
      hourly: const <HourlyForecast>[],
      fromCache: false,
      savedAt: null,
      note: '$failure No saved weather is available for ${city.name}.',
    );
  }
}

String formatSavedTime(DateTime time) {
  final local = time.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} at ${two(local.hour)}:${two(local.minute)}';
}
