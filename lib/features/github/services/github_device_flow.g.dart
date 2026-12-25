// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'github_device_flow.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

GitHubDeviceCode _$GitHubDeviceCodeFromJson(Map<String, dynamic> json) =>
    GitHubDeviceCode(
      deviceCode: json['device_code'] as String,
      userCode: json['user_code'] as String,
      verificationUri: json['verification_uri'] as String,
      interval: json['interval'] == null
          ? 5
          : NumToIntConverter.read(json['interval']) ?? 5,
      expiresIn: json['expires_in'] == null
          ? 900
          : NumToIntConverter.read(json['expires_in']) ?? 900,
    );

GitHubUser _$GitHubUserFromJson(Map<String, dynamic> json) => GitHubUser(
  login: json['login'] as String? ?? '',
  name: _readUserName(json, 'name') as String,
  email: json['email'] as String? ?? '',
  avatarUrl: json['avatar_url'] as String? ?? '',
);

_UserEmailJson _$UserEmailJsonFromJson(Map<String, dynamic> json) =>
    _UserEmailJson(email: json['email'] as String?);
