import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:image_picker/image_picker.dart';
import 'package:runner_mobile/features/runner/data/runner_activity_api.dart';
import 'package:runner_mobile/features/runner/domain/runner_models.dart';
import 'fake_runner_repository.dart';

/// Ảnh PNG 2×2 thay cho ảnh giấy tờ.
final identityPhotoBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAEElEQVR4nGP8zwACTGCSAQANHQEDgslx/wAAAABJRU5ErkJggg==',
);

class PhotoPicker extends ImagePicker {
  final sources = <ImageSource>[];
  bool cancelled = false;

  /// Ảnh Android còn giữ sau khi hệ thống tắt app lúc đang mở máy ảnh.
  XFile? lost;

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    sources.add(source);
    return cancelled ? null : XFile.fromData(identityPhotoBytes);
  }

  @override
  Future<LostDataResponse> retrieveLostData() async => lost == null
      ? LostDataResponse.empty()
      : LostDataResponse(file: lost, type: RetrieveType.image);
}

/// Tính các mục còn thiếu như máy chủ.
class ProfileRepository extends FakeRunnerRepository {
  int saves = 0;

  List<String> get missing => [
    for (final field in [
      'fullName',
      'phone',
      'dateOfBirth',
      'gender',
      'idNumber',
    ])
      if ([null, '', 0].contains(profileData[field])) field,
    if (profileData['hasIdentityPhoto'] != true) 'identityPhoto',
  ];

  @override
  Future<RunnerProfile> profile() async =>
      RunnerProfile({...profileData, 'missingProfileFields': missing});

  @override
  Future<RunnerProfile> updateProfile(Json body) async {
    saves++;
    profileData.addAll(body);
    return profile();
  }
}

class PhotoApi extends RunnerActivityApi {
  final ProfileRepository repository;
  PhotoApi(this.repository) : super(token: 'test');

  final uploads = <(String type, bool guardian)>[];
  int views = 0;

  /// Thông tin đọc được từ mã QR; null khi ảnh không có QR đọc được.
  Json? card;
  Object? failure;
  Completer<void>? gate;

  @override
  Future<Json> uploadIdentityPhoto(
    Uint8List bytes, {
    required String documentType,
    required bool isGuardianDocument,
  }) async {
    uploads.add((documentType, isGuardianDocument));
    await gate?.future;
    if (failure != null) throw failure!;
    repository.profileData.addAll({
      'hasIdentityPhoto': true,
      'identityPhotoUploadedAt': '2026-12-31T02:00:00Z',
      'identityDocumentType': documentType,
      'isGuardianDocument': isGuardianDocument,
    });
    return {
      'documentType': documentType,
      'isGuardianDocument': isGuardianDocument,
      'uploadedAt': '2026-12-31T02:00:00Z',
      'qrDetected': card != null,
      'fields': card,
    };
  }

  @override
  Future<Uint8List> identityPhoto() async {
    views++;
    if (failure != null) throw failure!;
    return identityPhotoBytes;
  }
}
