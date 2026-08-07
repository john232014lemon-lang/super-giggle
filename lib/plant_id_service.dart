import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;

import 'plant_result.dart';

/// Thin client for [Plant.id API v3](https://plant.id/docs).
///
/// API key is read from `.env` (`PLANT_ID_API_KEY`), with an optional
/// `--dart-define=PLANT_ID_API_KEY=...` override.
class PlantIdService {
  PlantIdService({
    String? apiKey,
    http.Client? client,
  })  : apiKey = apiKey ?? _resolveApiKey(),
        _client = client ?? http.Client();

  static const _endpoint = 'https://api.plant.id/v3/identification';

  final String apiKey;
  final http.Client _client;

  static String _resolveApiKey() {
    const fromDefine = String.fromEnvironment(
      'PLANT_ID_API_KEY',
      defaultValue: '',
    );
    if (fromDefine.isNotEmpty) return fromDefine;

    final fromEnv = dotenv.env['PLANT_ID_API_KEY']?.trim() ?? '';
    if (fromEnv.isNotEmpty && fromEnv != 'your_api_key_here') {
      return fromEnv;
    }
    return '';
  }

  /// Identifies a plant from raw image bytes (JPEG/PNG from the camera).
  Future<List<PlantResult>> identify(
    Uint8List imageBytes, {
    int maxSuggestions = 3,
  }) async {
    if (apiKey.isEmpty) {
      throw const PlantIdException(
        'Missing Plant.id API key. Add PLANT_ID_API_KEY to your .env file.',
      );
    }

    final uri = Uri.parse(_endpoint).replace(
      queryParameters: const {
        'details': 'common_names,url',
      },
    );

    final response = await _client.post(
      uri,
      headers: {
        'Content-Type': 'application/json',
        'Api-Key': apiKey,
      },
      body: jsonEncode({
        'images': [base64Encode(imageBytes)],
      }),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw PlantIdException(
        'Plant.id request failed (${response.statusCode}): ${response.body}',
      );
    }

    final payload = jsonDecode(response.body) as Map<String, dynamic>;
    final result = payload['result'] as Map<String, dynamic>?;
    if (result == null) {
      throw const PlantIdException('Unexpected Plant.id response: missing result');
    }

    final isPlant = result['is_plant'] as Map<String, dynamic>?;
    if (isPlant != null && isPlant['binary'] == false) {
      throw const PlantIdException(
        'No plant detected in this photo. Try a closer shot of a leaf or flower.',
      );
    }

    final classification = result['classification'] as Map<String, dynamic>?;
    final suggestions = classification?['suggestions'] as List<dynamic>? ?? [];
    if (suggestions.isEmpty) {
      throw const PlantIdException('Plant.id returned no species suggestions.');
    }

    return suggestions.take(maxSuggestions).map((raw) {
      final suggestion = raw as Map<String, dynamic>;
      final scientificName = suggestion['name'] as String? ?? 'Unknown';
      final details = suggestion['details'] as Map<String, dynamic>? ?? {};
      final commonNames = details['common_names'] as List<dynamic>? ?? [];
      final commonName = commonNames.isNotEmpty
          ? commonNames.first.toString()
          : scientificName;
      final probability = (suggestion['probability'] as num?)?.toDouble() ?? 0;

      return PlantResult(
        commonName: commonName,
        scientificName: scientificName,
        confidence: probability * 100,
      );
    }).toList();
  }

  void dispose() => _client.close();
}

class PlantIdException implements Exception {
  const PlantIdException(this.message);

  final String message;

  @override
  String toString() => message;
}
