import 'dart:convert';

class const JsonRpcMessage({
  final Map<String, dynamic>? error,
  final Object? id,
  final String? method,
  final Map<String, dynamic>? params,
  final Object? result,
}) {
  static String errorResponse({
    required int code,
    required Object? id,
    required String message,
  }) {
    return JsonRpcMessage(
      error: {'code': code, 'message': message},
      id: id,
    ).encode();
  }

  static String notification(String method, [Map<String, dynamic>? params]) {
    return JsonRpcMessage(method: method, params: params).encode();
  }

  static String request({
    required Object id,
    required String method,
    Map<String, dynamic>? params,
  }) {
    return JsonRpcMessage(id: id, method: method, params: params).encode();
  }

  static String response(Object id, Object? result) {
    return JsonRpcMessage(
      id: id,
      result: result ?? const <String, dynamic>{},
    ).encode();
  }

  static JsonRpcMessage? tryParse(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      if (decoded['jsonrpc'] != '2.0') return null;
      return JsonRpcMessage(
        error: decoded['error'] is Map<String, dynamic>
            ? decoded['error'] as Map<String, dynamic>
            : null,
        id: decoded['id'],
        method: decoded['method'] as String?,
        params: decoded['params'] is Map<String, dynamic>
            ? decoded['params'] as Map<String, dynamic>
            : null,
        result: decoded['result'],
      );
    } on FormatException {
      return null;
    }
  }

  bool get isNotification => method != null && id == null;

  bool get isRequest => method != null && id != null;

  bool get isResponse => method == null && id != null;

  String encode() {
    final map = <String, dynamic>{'jsonrpc': '2.0'};
    if (id != null) map['id'] = id;
    if (method != null) map['method'] = method;
    if (params != null) map['params'] = params;
    if (result != null) map['result'] = result;
    if (error != null) map['error'] = error;
    return jsonEncode(map);
  }
}
