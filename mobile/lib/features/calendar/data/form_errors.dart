import '../../../core/api/api_exception.dart';

/// What to tell the user when saving a form failed.
///
/// A `400` with field errors names the first field in Spanish through
/// [fieldMessage] (the API writes those in English); a `409` shows the API's
/// Spanish `detail`; anything else falls back to [userErrorMessage].
String formErrorMessage(
  Object error,
  String Function(String field) fieldMessage,
) {
  if (error is ApiException && error.statusCode == 400) {
    final fields = error.validationErrors?.keys;
    if (fields != null && fields.isNotEmpty) {
      return fieldMessage(_contractName(fields.first));
    }
  }
  return userErrorMessage(error);
}

/// ProblemDetails may name a field in PascalCase or with a path
/// (`days[0].shiftTypeId`); the forms know them by contract name.
String _contractName(String key) {
  final last = key.split('.').last.replaceAll(RegExp(r'\[\d+\]'), '');
  if (last.isEmpty) return key;
  return last[0].toLowerCase() + last.substring(1);
}
