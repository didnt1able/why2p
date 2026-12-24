import 'dart:convert';

const minWebPasswordChars = 8;
const maxWebPasswordBytes = 72;

String? validateNewPassword(String password, String confirm) {
  if (password.trim().isEmpty) return 'Enter a password';
  if (password.runes.length < minWebPasswordChars) {
    return 'Password must be at least 8 characters';
  }
  if (utf8.encode(password).length > maxWebPasswordBytes) {
    return 'Password is too long';
  }
  if (password != confirm) return 'Passwords do not match';
  return null;
}
