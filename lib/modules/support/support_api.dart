import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../brancardage/brancardage_api.dart';

class SupportApi {
  SupportApi(this.token, {http.Client? client})
    : _client = client ?? http.Client();

  final String? token;
  final http.Client _client;

  Future<Map<String, dynamic>> call(
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
  }) async {
    final response = await _request(
      path,
      accept: 'application/json',
      body: body,
      query: query,
    );
    try {
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is! Map<String, dynamic>) {
        throw const FormatException();
      }
      return data;
    } on FormatException {
      throw const SupportFailure('Le support a renvoyé une réponse illisible.');
    }
  }

  Future<Uint8List> image(String path, {Map<String, dynamic>? body}) async {
    final response = await _request(path, accept: 'image/png', body: body);
    if (response.headers['content-type']?.split(';').first != 'image/png' ||
        response.bodyBytes.isEmpty) {
      throw const SupportFailure('L’image est indisponible.');
    }
    return response.bodyBytes;
  }

  Future<http.Response> _request(
    String path, {
    required String accept,
    Map<String, dynamic>? body,
    Map<String, String>? query,
  }) async {
    final uri = Uri.parse(
      '${BrancardageApi.base}/api/$path',
    ).replace(queryParameters: query);
    final headers = {
      'Accept': accept,
      if (token?.isNotEmpty == true) 'Authorization': 'Bearer $token',
      if (body != null) 'Content-Type': 'application/json',
    };

    try {
      final response =
          await (body == null
                  ? _client.get(uri, headers: headers)
                  : _client.post(uri, headers: headers, body: jsonEncode(body)))
              .timeout(
                Duration(
                  seconds: path == 'support/attachments/stage' ? 45 : 15,
                ),
              );
      if (response.statusCode >= 400) {
        Object? data;
        try {
          data = jsonDecode(utf8.decode(response.bodyBytes));
        } on FormatException {
          // A proxy or the HTTP body limit can return a plain-text refusal.
        }
        final message = data is Map ? data['error'] : null;
        throw SupportFailure(
          message is String
              ? message
              : response.statusCode == 413
              ? 'Le contenu envoyé dépasse la taille autorisée.'
              : 'Cette opération a été refusée.',
          status: response.statusCode,
        );
      }
      return response;
    } on TimeoutException {
      throw const SupportFailure(
        'Le support ne répond pas. Réessayez dans quelques instants.',
      );
    } on http.ClientException {
      throw const SupportFailure(
        'Le support est momentanément inaccessible. Vérifiez votre connexion.',
      );
    } on FormatException {
      throw const SupportFailure('Le support a renvoyé une réponse illisible.');
    }
  }

  void close() => _client.close();
}

class SupportFailure implements Exception {
  const SupportFailure(this.message, {this.status});

  final String message;
  final int? status;

  @override
  String toString() => message;
}
