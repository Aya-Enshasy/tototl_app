import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:file_picker/file_picker.dart';
import 'package:tototl_app/core/localization/app_language.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/storage/user_session_storage.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../shared/screens/profile/account_settings_screen.dart';
import '../../../reviews/controllers/review_controller.dart';
import '../../../reviews/screens/reviews_screen.dart';
import '../../../reviews/services/review_service.dart';
import '../../controllers/company_profile_controller.dart';
import '../../models/company_document_model.dart';
import '../../models/company_profile_model.dart';
import '../../services/company_document_service.dart';
import '../../services/company_profile_service.dart';
import 'company_document_viewer_screen.dart';
import 'company_edit_profile_screen.dart';

class CompanyProfileScreen extends StatefulWidget {
  const CompanyProfileScreen({super.key});

  @override
  State<CompanyProfileScreen> createState() => _CompanyProfileScreenState();
}

class _CompanyProfileScreenState extends State<CompanyProfileScreen> {
  static const FlutterSecureStorage _documentStorage =
  FlutterSecureStorage();
  static const String _documentCachePrefix =
      'company_profile_documents_v1_';

  late final CompanyProfileController _controller;
  late final CompanyDocumentService _documentService;
  late final ReviewController _reviewController;

  int? _loadedReviewsProfileId;

  final ImagePicker _imagePicker = ImagePicker();

  CompanyProfileViewData? _data;
  List<CompanyDocumentModel> _documents = const [];

  String? _documentCacheKey;
  String? _errorMessage;

  bool _loading = true;
  bool _refreshing = false;
  bool _uploadingPhoto = false;
  bool _cacheReadScheduled = false;
  bool _documentsCacheLoading = true;
  bool _uploadingDocument = false;

  int? _documentActionId;
  int? _openingDocumentId;

  int _selectedProfileTab = 0;

  @override
  void initState() {
    super.initState();
    final apiClient = ApiClient();

    _controller = CompanyProfileController(
      CompanyProfileService(apiClient),
    );
    _documentService = CompanyDocumentService(apiClient);
    _reviewController = ReviewController(
      ReviewService(apiClient),
    );

    UserSessionStorage.revision.addListener(_onLocalSessionChanged);
    unawaited(_loadProfile());
    unawaited(_loadDocumentCache());
  }

  void _onLocalSessionChanged() {
    if (_cacheReadScheduled) return;
    _cacheReadScheduled = true;
    scheduleMicrotask(() async {
      try {
        final cached = await _controller.loadLocalProfile();
        if (!mounted) return;
        setState(() {
          _data = cached;
          _loading = false;
        });
      } finally {
        _cacheReadScheduled = false;
      }
    });
  }

  @override
  void dispose() {
    UserSessionStorage.revision.removeListener(_onLocalSessionChanged);
    _reviewController.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    final local = await _controller.loadLocalProfile();
    if (!mounted) return;

    if (local != null) {
      setState(() {
        _data = local;
        _loading = false;
        _errorMessage = null;
      });
      unawaited(_loadRatingSummary());
      unawaited(_refreshInBackground());
      return;
    }

    final fresh = await _controller.loadFreshProfile();
    if (!mounted) return;

    setState(() {
      _data = fresh;
      _loading = false;
      _errorMessage =
      fresh == null ? _controller.errorMessage : null;
    });

    if (fresh != null) {
      unawaited(_loadRatingSummary());
    }
  }

  Future<void> _refreshInBackground() async {
    if (_refreshing) return;
    _refreshing = true;

    final fresh = await _controller.refreshSilently();
    if (!mounted) return;

    _refreshing = false;
    if (fresh == null) return;

    setState(() {
      _data = fresh;
      _errorMessage = null;
    });

    unawaited(
      _loadRatingSummary(
        refresh: true,
      ),
    );
  }

  Future<void> _handleRefresh() async {
    final fresh = await _controller.refreshSilently(force: true);
    if (!mounted) return;
    if (fresh != null) {
      setState(() {
        _data = fresh;
        _errorMessage = null;
      });
    }

    await _loadRatingSummary(
      refresh: true,
    );
  }

  Future<void> _loadRatingSummary({
    bool refresh = false,
  }) async {
    final profileId = _data?.profile.id;

    if (profileId == null || profileId <= 0) {
      return;
    }

    if (!refresh &&
        _loadedReviewsProfileId == profileId &&
        _reviewController.data != null) {
      return;
    }

    _loadedReviewsProfileId = profileId;

    await _reviewController.loadCompanyReviews(
      profileId,
      refresh: refresh,
    );

    if (!mounted) {
      return;
    }

    setState(() {});
  }

  Future<void> _openReviews() async {
    final data = _data;
    final profileId = data?.profile.id;

    if (data == null ||
        profileId == null ||
        profileId <= 0) {
      return;
    }

    HapticFeedback.selectionClick();

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReviewsScreen(
          profileId: profileId,
          targetType: ReviewTargetType.company,
          targetName: data.profile.displayCompanyName,
        ),
      ),
    );

    if (!mounted) {
      return;
    }

    await _loadRatingSummary(
      refresh: true,
    );
  }

  Future<void> _openEditProfile() async {
    HapticFeedback.selectionClick();
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => const CompanyEditProfileScreen(),
      ),
    );

    if (!mounted || changed != true) return;

    final local = await _controller.loadLocalProfile();
    if (!mounted) return;
    if (local != null) setState(() => _data = local);
    unawaited(_refreshInBackground());
  }

  Future<void> _openSettings() async {
    HapticFeedback.selectionClick();
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const AccountSettingsScreen(isCompany: true),
      ),
    );

    if (!mounted) return;
    final local = await _controller.loadLocalProfile();
    if (!mounted) return;
    if (local != null) setState(() => _data = local);
    unawaited(_refreshInBackground());
  }

  Future<void> _changeProfilePhoto() async {
    if (_uploadingPhoto) return;
    HapticFeedback.selectionClick();

    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return SafeArea(
          top: false,
          child: Container(
            margin: const EdgeInsets.all(10),
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppColors.cardBorder),
              boxShadow: [
                BoxShadow(
                  color: AppColors.navy.withOpacity(.08),
                  blurRadius: 28,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Align(
                  alignment: Alignment.center,
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.cardBorder,
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(AppLanguage.text('Change Company Photo'),
                  style: TextStyle(
                    color: AppColors.navy,
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 3),
                Text(AppLanguage.text('Use a clear logo or company profile image.'),
                  style: TextStyle(
                    color: AppColors.grey,
                    fontSize: 11.5,
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: _PhotoSourceButton(
                        icon: Icons.camera_alt_outlined,
                        title: AppLanguage.text('Camera'),
                        onTap: () => Navigator.pop(
                          sheetContext,
                          ImageSource.camera,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _PhotoSourceButton(
                        icon: Icons.photo_library_outlined,
                        title: AppLanguage.text('Gallery'),
                        onTap: () => Navigator.pop(
                          sheetContext,
                          ImageSource.gallery,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );

    if (source == null || !mounted) return;

    try {
      final selected = await _imagePicker.pickImage(
        source: source,
        imageQuality: 88,
        maxWidth: 1800,
        maxHeight: 1800,
        requestFullMetadata: false,
      );

      if (selected == null || !mounted) return;

      final oldUrl = _data?.profilePhotoUrl.trim() ?? '';
      if (oldUrl.isNotEmpty) {
        unawaited(CachedNetworkImage.evictFromCache(oldUrl));
      }

      setState(() => _uploadingPhoto = true);

      final updated = await _controller.uploadProfilePhoto(
        filePath: selected.path,
      );

      if (!mounted) return;

      setState(() {
        _uploadingPhoto = false;
        if (updated != null) _data = updated;
      });

      if (updated == null) {
        _showSnack(
          _controller.errorMessage ?? 'Unable to update company photo.',
          isError: true,
        );
        return;
      }

      final newUrl = updated.profilePhotoUrl.trim();
      if (newUrl.isNotEmpty) {
        unawaited(CachedNetworkImage.evictFromCache(newUrl));
      }

      HapticFeedback.mediumImpact();
      _showSnack('Company photo updated.');
    } on PlatformException {
      if (mounted) {
        setState(() => _uploadingPhoto = false);
        _showSnack(
          'Unable to open the image picker. Check app permissions.',
          isError: true,
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _uploadingPhoto = false);
        _showSnack('Unable to update company photo.', isError: true);
      }
    }
  }


  Future<String?> _resolveDocumentCacheKey() async {
    final existing = _documentCacheKey;
    if (existing != null) return existing;

    final userId = await UserSessionStorage.getUserId();
    if (userId == null) return null;

    final key = '$_documentCachePrefix$userId';
    _documentCacheKey = key;
    return key;
  }

  Future<void> _loadDocumentCache() async {
    try {
      final cached = <CompanyDocumentModel>[];
      final key = await _resolveDocumentCacheKey();

      if (key != null) {
        final raw = await _documentStorage.read(key: key);
        if (raw != null && raw.trim().isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            final list = decoded['documents'];
            if (list is List) {
              for (final item in list) {
                if (item is Map) {
                  final document = CompanyDocumentModel.fromJson(
                    Map<String, dynamic>.from(item),
                  );
                  if (document.id > 0) cached.add(document);
                }
              }
            }
          }
        }
      }

      // Future-proof: if /me or another login payload ever includes the official
      // company_documents collection, merge it into the local cache without
      // depending on an undocumented GET endpoint.
      final profile = await UserSessionStorage.getProfile();
      if (profile != null) {
        final candidates = <dynamic>[
          profile['company_documents'],
          profile['documents'],
          profile['media'],
        ];

        for (final candidate in candidates) {
          if (candidate is! List) continue;

          for (final item in candidate) {
            if (item is! Map) continue;

            final map = Map<String, dynamic>.from(item);
            final collection =
                map['collection_name']?.toString().trim().toLowerCase() ?? '';

            if (collection.isNotEmpty && collection != 'company_documents') {
              continue;
            }

            final document = CompanyDocumentModel.fromJson(map);
            if (document.id > 0) {
              final index = cached.indexWhere((e) => e.id == document.id);
              if (index == -1) {
                cached.add(document);
              } else {
                cached[index] = document;
              }
            }
          }
        }
      }

      cached.sort((a, b) {
        final ad = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final bd = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        return bd.compareTo(ad);
      });

      if (!mounted) return;
      setState(() {
        _documents = List<CompanyDocumentModel>.unmodifiable(cached);
        _documentsCacheLoading = false;
      });

      unawaited(_saveDocumentCache());
    } catch (_) {
      if (!mounted) return;
      setState(() => _documentsCacheLoading = false);
    }
  }

  Future<void> _saveDocumentCache() async {
    try {
      final key = await _resolveDocumentCacheKey();
      if (key == null) return;

      await _documentStorage.write(
        key: key,
        value: jsonEncode({
          'version': 1,
          'saved_at': DateTime.now().toIso8601String(),
          'documents': _documents.map((item) => item.toJson()).toList(),
        }),
      );
    } catch (_) {
      // Local cache failure must never block document actions.
    }
  }

  Future<String?> _pickCompanyDocument() async {
    HapticFeedback.selectionClick();

    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowMultiple: false,
      allowedExtensions: const [
        'pdf',
        'jpg',
        'jpeg',
        'png',
        'webp',
      ],
    );

    if (result == null || result.files.isEmpty || !mounted) return null;

    final file = result.files.single;
    final path = file.path?.trim() ?? '';

    if (path.isEmpty) {
      _showSnack(
        'Unable to access the selected document.',
        isError: true,
      );
      return null;
    }

    if (file.size > CompanyDocumentService.maxFileBytes) {
      _showSnack(
        'Company document must be 10 MB or smaller.',
        isError: true,
      );
      return null;
    }

    return path;
  }

  Future<void> _addCompanyDocument() async {
    if (_uploadingDocument || _documentActionId != null) return;

    final path = await _pickCompanyDocument();
    if (path == null || !mounted) return;

    setState(() => _uploadingDocument = true);

    try {
      final uploaded = await _documentService.uploadCompanyDocument(
        filePath: path,
      );

      if (!mounted) return;

      final next = <CompanyDocumentModel>[
        uploaded,
        ..._documents.where((item) => item.id != uploaded.id),
      ];

      setState(() {
        _documents = List<CompanyDocumentModel>.unmodifiable(next);
        _uploadingDocument = false;
      });

      unawaited(_saveDocumentCache());
      HapticFeedback.mediumImpact();
      _showSnack('Company document uploaded.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _uploadingDocument = false);
      _showSnack(e.toString(), isError: true);
    }
  }

  Future<void> _replaceCompanyDocument(
      CompanyDocumentModel existing,
      ) async {
    if (_uploadingDocument || _documentActionId != null) return;

    final path = await _pickCompanyDocument();
    if (path == null || !mounted) return;

    setState(() => _documentActionId = existing.id);

    CompanyDocumentModel? uploaded;

    try {
      // There is no PATCH document endpoint. Replacement is therefore atomic
      // from the user's point of view: upload the new file first, and only then
      // remove the old one.
      uploaded = await _documentService.uploadCompanyDocument(
        filePath: path,
      );

      await _documentService.deleteCompanyDocument(existing.id);

      if (!mounted) return;

      final next = _documents
          .map((item) => item.id == existing.id ? uploaded! : item)
          .where((item) => item.id > 0)
          .toList();

      if (!next.any((item) => item.id == uploaded!.id)) {
        next.insert(0, uploaded!);
      }

      setState(() {
        _documents = List<CompanyDocumentModel>.unmodifiable(next);
        _documentActionId = null;
      });

      unawaited(_saveDocumentCache());
      HapticFeedback.mediumImpact();
      _showSnack('Company document replaced.');
    } catch (e) {
      if (!mounted) return;

      // If the new upload succeeded but deleting the previous file failed, both
      // files exist on the server. Keep both locally so the UI does not lie.
      if (uploaded != null) {
        final next = <CompanyDocumentModel>[
          uploaded,
          ..._documents.where((item) => item.id != uploaded!.id),
        ];

        setState(() {
          _documents = List<CompanyDocumentModel>.unmodifiable(next);
          _documentActionId = null;
        });

        unawaited(_saveDocumentCache());
        _showSnack(
          'New document uploaded, but the previous file could not be removed.',
          isError: true,
        );
        return;
      }

      setState(() => _documentActionId = null);
      _showSnack(e.toString(), isError: true);
    }
  }

  Future<void> _deleteCompanyDocument(
      CompanyDocumentModel document,
      ) async {
    if (_uploadingDocument || _documentActionId != null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          title: Text(AppLanguage.text('Delete document?'),
            style: TextStyle(
              color: AppColors.navy,
              fontSize: 16,
              fontWeight: FontWeight.w900,
            ),
          ),
          content: Text(
            AppLanguage.text('Remove "${document.displayName}" from the company profile?'),
            style: const TextStyle(
              color: AppColors.grey,
              fontSize: 12.5,
              height: 1.45,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(AppLanguage.text('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.red,
              ),
              child: Text(AppLanguage.text('Delete')),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    setState(() => _documentActionId = document.id);

    try {
      await _documentService.deleteCompanyDocument(document.id);

      if (!mounted) return;

      setState(() {
        _documents = List<CompanyDocumentModel>.unmodifiable(
          _documents.where((item) => item.id != document.id),
        );
        _documentActionId = null;
      });

      unawaited(_saveDocumentCache());
      HapticFeedback.mediumImpact();
      _showSnack('Company document deleted.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _documentActionId = null);
      _showSnack(e.toString(), isError: true);
    }
  }

  Future<void> _openCompanyDocument(
      CompanyDocumentModel document,
      ) async {
    if (_openingDocumentId != null || _documentActionId != null) return;

    setState(() => _openingDocumentId = document.id);
    HapticFeedback.selectionClick();

    try {
      final localPath = await _documentService.downloadPrivateDocument(
        mediaId: document.id,
        downloadUrl: document.downloadUrl,
        fileName: document.displayName,
        mimeType: document.mimeType,
      );

      if (!mounted) return;

      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => CompanyDocumentViewerScreen(
            filePath: localPath,
            fileName: document.displayName,
            mimeType: document.mimeType,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      _showSnack(e.toString(), isError: true);
    } finally {
      if (mounted) {
        setState(() => _openingDocumentId = null);
      }
    }
  }

  void _showSnack(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: isError ? Colors.red.shade700 : AppColors.navy,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          margin: const EdgeInsets.all(16),
          content: Text(AppLanguage.text(
            message),
            style: const TextStyle(fontSize: 12.5),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const _CompanyProfileSkeleton();

    if (_data == null) {
      return _ErrorView(
        message: _errorMessage ?? 'Unable to load company profile.',
        onRetry: _loadProfile,
      );
    }

    final data = _data!;
    final profile = data.profile;
    final account = data.account;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: RefreshIndicator(
          color: AppColors.logoTurquoiseDark,
          backgroundColor: Colors.white,
          onRefresh: _handleRefresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            padding: const EdgeInsets.fromLTRB(18, 13, 18, 110),
            children: [
              _TopBar(
                onSettings: _openSettings,
              ),
              const SizedBox(height: 12),
              _ProfileHero(
                account: account,
                profile: profile,
                profilePhotoUrl: data.profilePhotoUrl,
                uploadingPhoto: _uploadingPhoto,
                onPhotoTap: _changeProfilePhoto,
                onEditTap: _openEditProfile,
              ),
              const SizedBox(height: 12),
              _CompanyReviewsCard(
                average: _reviewController.data?.summary.averageValue ??
                    profile.rating?.averageValue,
                count: _reviewController.data?.summary.count ??
                    profile.rating?.count ?? 0,
                loading: _reviewController.isLoading &&
                    _reviewController.data == null && profile.rating == null,
                onTap: _openReviews,
              ),
              const SizedBox(height: 12),
              _ProfileTabs(
                selectedIndex: _selectedProfileTab,
                onChanged: (index) {
                  HapticFeedback.selectionClick();
                  setState(() => _selectedProfileTab = index);
                },
              ),
              const SizedBox(height: 11),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 190),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                child: _profileTabContent(
                  profile: profile,
                  account: account,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _profileTabContent({
    required CompanyProfileModel profile,
    required CompanyAccountModel account,
  }) {
    switch (_selectedProfileTab) {
      case 1:
        return Column(
          key: const ValueKey('regions'),
          children: [
            _OperatingRegionsCard(
              regions: profile.workRegions,
            ),
          ],
        );

      case 2:
        return Column(
          key: const ValueKey('documents'),
          children: [
            _CompanyDocumentsSection(
              documents: _documents,
              loading: _documentsCacheLoading,
              uploading: _uploadingDocument,
              actionDocumentId: _documentActionId,
              openingDocumentId: _openingDocumentId,
              onAdd: _addCompanyDocument,
              onOpen: _openCompanyDocument,
              onReplace: _replaceCompanyDocument,
              onDelete: _deleteCompanyDocument,
            ),
          ],
        );

      case 3:
        return Column(
          key: const ValueKey('account'),
          children: [
            _Section(
              icon: Icons.badge_outlined,
              title: AppLanguage.text('Account'),
              child: Column(
                children: [
                  _InfoRow(
                    icon: Icons.person_outline_rounded,
                    label: AppLanguage.text('Account name'),
                    value: _display(account.name),
                  ),
                  const _SoftDivider(),
                  _InfoRow(
                    icon: Icons.alternate_email_rounded,
                    label: AppLanguage.text('Username'),
                    value: _display(account.displayUsername),
                  ),
                  const _SoftDivider(),
                  _InfoRow(
                    icon: Icons.email_outlined,
                    label: AppLanguage.text('Email'),
                    value: _display(account.email),
                  ),
                  const _SoftDivider(),
                  _InfoRow(
                    icon: Icons.phone_outlined,
                    label: AppLanguage.text('Phone'),
                    value: _display(account.phone),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 43,
              child: OutlinedButton.icon(
                onPressed: _openSettings,
                icon: const Icon(
                  Icons.settings_outlined,
                  size: 15,
                ),
                label: Text(
                  AppLanguage.text('Account Settings'),
                  style: const TextStyle(
                    fontSize: 11.2,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.logoTurquoiseDark,
                  side: BorderSide(
                    color: AppColors.logoTurquoiseDark.withOpacity(.35),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13),
                  ),
                ),
              ),
            ),
          ],
        );

      default:
        return Column(
          key: const ValueKey('overview'),
          children: [
            _Section(
              icon: Icons.description_outlined,
              title: AppLanguage.text('About'),
              child: Text(
                profile.description.trim().isEmpty
                    ? 'No company description added yet.'
                    : profile.description,
                style: const TextStyle(
                  color: AppColors.text,
                  fontSize: 10.8,
                  height: 1.42,
                ),
              ),
            ),
            const SizedBox(height: 10),
            _Section(
              icon: Icons.apartment_rounded,
              title: AppLanguage.text('Company Information'),
              child: Column(
                children: [
                  _InfoRow(
                    icon: Icons.apartment_outlined,
                    label: AppLanguage.text('Industry'),
                    value: _display(profile.industryType),
                  ),
                  const _SoftDivider(),
                  _InfoRow(
                    icon: Icons.location_on_outlined,
                    label: AppLanguage.text('Headquarters'),
                    value: profile.locationLabel,
                  ),
                  const _SoftDivider(),
                  _InfoRow(
                    icon: Icons.language_rounded,
                    label: AppLanguage.text('Website'),
                    value: _display(profile.website),
                    accentValue: true,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            _OperatingRegionsCard(
              regions: profile.workRegions,
            ),
            const SizedBox(height: 10),
            _CompanyDocumentsSection(
              documents: _documents,
              loading: _documentsCacheLoading,
              uploading: _uploadingDocument,
              actionDocumentId: _documentActionId,
              openingDocumentId: _openingDocumentId,
              onAdd: _addCompanyDocument,
              onOpen: _openCompanyDocument,
              onReplace: _replaceCompanyDocument,
              onDelete: _deleteCompanyDocument,
              compact: true,
            ),
          ],
        );
    }
  }

}

class _CompanyReviewsCard extends StatelessWidget {
  const _CompanyReviewsCard({
    required this.average,
    required this.count,
    required this.loading,
    required this.onTap,
  });

  final double? average;
  final int count;
  final bool loading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ratingLabel = average == null
        ? '—'
        : average!.toStringAsFixed(1);

    final reviewsLabel = count == 0
        ? 'No verified reviews yet'
        : count == 1
        ? '1 verified review'
        : '$count verified reviews';

    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: loading ? null : onTap,
        child: Ink(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 15, 14, 15),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFF071C2F),
                Color(0xFF0A4358),
                Color(0xFF0D8A95),
              ],
              stops: [0, .58, 1],
            ),
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF0D8A95).withOpacity(.14),
                blurRadius: 22,
                offset: const Offset(0, 9),
              ),
            ],
          ),
          child: Stack(
            children: [
              Positioned(
                right: -26,
                top: -38,
                child: Container(
                  width: 102,
                  height: 102,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white.withOpacity(.06),
                    ),
                  ),
                ),
              ),
              Positioned(
                right: 34,
                bottom: -52,
                child: Container(
                  width: 98,
                  height: 98,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFFFFC94A).withOpacity(.04),
                  ),
                ),
              ),
              Row(
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(.10),
                      borderRadius: BorderRadius.circular(17),
                      border: Border.all(
                        color: Colors.white.withOpacity(.11),
                      ),
                    ),
                    child: loading
                        ? const Center(
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFFFFC94A),
                        ),
                      ),
                    )
                        : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.star_rounded,
                          color: Color(0xFFFFC94A),
                          size: 22,
                        ),
                        const SizedBox(height: 1),
                        Text(
                          ratingLabel,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            height: 1,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                         Row(
                          children: [
                            Text(AppLanguage.text(
                              'Rating & Reviews'),
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 12.8,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -.1,
                              ),
                            ),
                            SizedBox(width: 5),
                            Icon(
                              Icons.verified_rounded,
                              color: Color(0xFF76E4D5),
                              size: 13.5,
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: List.generate(
                            5,
                                (index) {
                              final value = index + 1;
                              final currentAverage = average ?? 0;
                              final full = currentAverage >= value;
                              final half = !full &&
                                  currentAverage >= value - .5;

                              return Padding(
                                padding: const EdgeInsets.only(right: 2),
                                child: Icon(
                                  full
                                      ? Icons.star_rounded
                                      : half
                                      ? Icons.star_half_rounded
                                      : Icons.star_border_rounded,
                                  size: 15,
                                  color: const Color(0xFFFFC94A),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          loading ? 'Loading rating...' : reviewsLabel,
                          style: TextStyle(
                            color: Colors.white.withOpacity(.66),
                            fontSize: 9.4,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    width: 31,
                    height: 31,
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(.09),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withOpacity(.10),
                      ),
                    ),
                    child: const Icon(
                      Icons.arrow_forward_ios_rounded,
                      size: 12,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.onSettings,
  });

  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            AppLanguage.text('Company Profile'),
            style: const TextStyle(
              color: AppColors.navy,
              fontSize: 16,
              fontWeight: FontWeight.w900,
              letterSpacing: -.25,
            ),
          ),
        ),
        Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(13),
          child: InkWell(
            onTap: onSettings,
            borderRadius: BorderRadius.circular(13),
            child: Container(
              width: 39,
              height: 39,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(13),
                border: Border.all(
                  color: AppColors.cardBorder,
                ),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.navy.withOpacity(.025),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: const Icon(
                Icons.settings_outlined,
                color: AppColors.navy,
                size: 18,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ProfileHero extends StatelessWidget {
  const _ProfileHero({
    required this.account,
    required this.profile,
    required this.profilePhotoUrl,
    required this.uploadingPhoto,
    required this.onPhotoTap,
    required this.onEditTap,
  });

  final CompanyAccountModel account;
  final CompanyProfileModel profile;
  final String profilePhotoUrl;
  final bool uploadingPhoto;
  final VoidCallback onPhotoTap;
  final VoidCallback onEditTap;

  @override
  Widget build(BuildContext context) {
    final verified = account.isVerified;

    return Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _CompanyPhoto(
              url: profilePhotoUrl,
              uploading: uploadingPhoto,
              onTap: onPhotoTap,
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          profile.displayCompanyName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.navy,
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                            height: 1.18,
                            letterSpacing: -.1,
                          ),
                        ),
                      ),
                      if (verified) ...[
                        const SizedBox(width: 5),
                        const Icon(
                          Icons.verified_rounded,
                          color: AppColors.green,
                          size: 16,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 5),
                  _StatusChip(
                    verified: verified,
                    label: verified
                        ? AppLanguage.text('Verified Company')
                        : account.statusLabel,
                  ),
                  const SizedBox(height: 7),
                  Text(
                    _display(profile.industryType),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.grey,
                      fontSize: 10.7,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      const Icon(
                        Icons.location_on_outlined,
                        size: 12.5,
                        color: AppColors.grey,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          profile.locationLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.grey,
                            fontSize: 10.4,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          height: 43,
          child: OutlinedButton.icon(
            onPressed: onEditTap,
            icon: const Icon(
              Icons.edit_outlined,
              size: 15,
            ),
            label: Text(
              AppLanguage.text('Edit Profile'),
              style: const TextStyle(
                fontSize: 11.2,
                fontWeight: FontWeight.w800,
              ),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.logoTurquoiseDark,
              side: BorderSide(
                color: AppColors.logoTurquoiseDark.withOpacity(.5),
              ),
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(13),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _CompanyPhoto extends StatelessWidget {
  const _CompanyPhoto({
    required this.url,
    required this.uploading,
    required this.onTap,
  });

  final String url;
  final bool uploading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cleanUrl = url.trim();

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: uploading ? null : onTap,
            borderRadius: BorderRadius.circular(18),
            child: Container(
              width: 106,
              height: 108,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: AppColors.blueBg,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: AppColors.cardBorder,
                ),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.navy.withOpacity(.06),
                    blurRadius: 14,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (cleanUrl.isNotEmpty)
                    Image(
                      image: CachedNetworkImageProvider(cleanUrl),
                      key: ValueKey(cleanUrl),
                      fit: BoxFit.cover,
                      filterQuality: FilterQuality.medium,
                      gaplessPlayback: true,
                      loadingBuilder: (
                          context,
                          child,
                          progress,
                          ) {
                        if (progress == null) return child;
                        return const _PhotoFallback();
                      },
                      errorBuilder: (_, __, ___) =>
                      const _PhotoFallback(),
                    )
                  else
                    const _PhotoFallback(),

                  if (uploading)
                    Container(
                      color: AppColors.navy.withOpacity(.48),
                      alignment: Alignment.center,
                      child: const SizedBox(
                        width: 23,
                        height: 23,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          color: Colors.white,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          right: -6,
          bottom: -5,
          child: Material(
            color: uploading
                ? AppColors.grey
                : AppColors.logoTurquoiseDark,
            shape: const CircleBorder(),
            elevation: 3,
            shadowColor: AppColors.navy.withOpacity(.18),
            child: InkWell(
              onTap: uploading ? null : onTap,
              customBorder: const CircleBorder(),
              child: const SizedBox(
                width: 34,
                height: 34,
                child: Icon(
                  Icons.camera_alt_rounded,
                  color: Colors.white,
                  size: 16,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PhotoFallback extends StatelessWidget {
  const _PhotoFallback();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Icon(
        Icons.apartment_rounded,
        color: AppColors.logoTurquoiseDark,
        size: 32,
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    required this.verified,
    required this.label,
  });

  final bool verified;
  final String label;

  @override
  Widget build(BuildContext context) {
    final color = verified
        ? AppColors.green
        : const Color(0xFFC38315);

    final background = verified
        ? AppColors.greenBg
        : const Color(0xFFFFF5DF);

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 8,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            verified
                ? Icons.verified_rounded
                : Icons.schedule_rounded,
            color: color,
            size: 11.5,
          ),
          const SizedBox(width: 4),
          Text(AppLanguage.text(
            label),
            style: TextStyle(
              color: color,
              fontSize: 9.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileTabs extends StatelessWidget {
  const _ProfileTabs({
    required this.selectedIndex,
    required this.onChanged,
  });

  final int selectedIndex;
  final ValueChanged<int> onChanged;

  static const _labels = <String>[
    'Overview',
    'Regions',
    'Documents',
    'Account',
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 39,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: AppColors.cardBorder,
        ),
      ),
      child: Row(
        children: List.generate(_labels.length, (index) {
          final selected = selectedIndex == index;

          return Expanded(
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => onChanged(index),
                borderRadius: BorderRadius.circular(12),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selected
                        ? AppColors.logoTurquoise.withOpacity(.12)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    AppLanguage.text(_labels[index]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: selected
                          ? AppColors.logoTurquoiseDark
                          : AppColors.grey,
                      fontSize: 9.8,
                      fontWeight: selected
                          ? FontWeight.w800
                          : FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

class _OperatingRegionsCard extends StatelessWidget {
  const _OperatingRegionsCard({
    required this.regions,
  });

  final List<dynamic> regions;

  @override
  Widget build(BuildContext context) {
    return _Section(
      icon: Icons.location_on_outlined,
      title: AppLanguage.text('Operating Regions'),
      child: regions.isEmpty
          ? Text(
        AppLanguage.text('No operating regions added yet.'),
        style: const TextStyle(
          color: AppColors.grey,
          fontSize: 10.5,
        ),
      )
          : Wrap(
        spacing: 6,
        runSpacing: 6,
        children: regions.map((region) {
          return Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 9,
              vertical: 5,
            ),
            decoration: BoxDecoration(
              color: AppColors.logoTurquoise.withOpacity(.055),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: AppColors.logoTurquoise.withOpacity(.18),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.location_on_outlined,
                  size: 11.5,
                  color: AppColors.logoTurquoiseDark,
                ),
                const SizedBox(width: 4),
                Text(
                  region.displayLabel,
                  style: const TextStyle(
                    color: AppColors.navy,
                    fontSize: 9.4,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _CompanyDocumentsSection extends StatelessWidget {
  const _CompanyDocumentsSection({
    required this.documents,
    required this.loading,
    required this.uploading,
    required this.actionDocumentId,
    required this.openingDocumentId,
    required this.onAdd,
    required this.onOpen,
    required this.onReplace,
    required this.onDelete,
    this.compact = false,
  });

  final List<CompanyDocumentModel> documents;
  final bool loading;
  final bool uploading;
  final int? actionDocumentId;
  final int? openingDocumentId;

  final VoidCallback onAdd;
  final ValueChanged<CompanyDocumentModel> onOpen;
  final ValueChanged<CompanyDocumentModel> onReplace;
  final ValueChanged<CompanyDocumentModel> onDelete;

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final locked =
        uploading ||
            actionDocumentId != null ||
            openingDocumentId != null;

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColors.cardBorder,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.navy.withOpacity(.014),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 29,
                height: 29,
                decoration: BoxDecoration(
                  color: AppColors.logoTurquoise.withOpacity(.08),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: const Icon(
                  Icons.verified_user_outlined,
                  color: AppColors.logoTurquoiseDark,
                  size: 15,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  AppLanguage.text('Company Documents'),
                  style: const TextStyle(
                    color: AppColors.navy,
                    fontSize: 12.2,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: locked ? null : onAdd,
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.logoTurquoiseDark,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 2,
                  ),
                  visualDensity: VisualDensity.compact,
                ),
                icon: uploading
                    ? const SizedBox(
                  width: 13,
                  height: 13,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.8,
                    color: AppColors.logoTurquoiseDark,
                  ),
                )
                    : const Icon(
                  Icons.add_rounded,
                  size: 14,
                ),
                label: Text(
                  AppLanguage.text('Add document'),
                  style: const TextStyle(
                    fontSize: 9.8,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          if (loading)
            const _DocumentShimmerCard()
          else if (documents.isEmpty)
            Row(
              children: [
                const SizedBox(width: 37),
                Expanded(
                  child: Text(
                    AppLanguage.text('No documents yet'),
                    style: const TextStyle(
                      color: AppColors.lightGrey,
                      fontSize: 10,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            )
          else if (compact)
              Column(
                children: documents.take(2).map((document) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: _CompactDocumentRow(
                      document: document,
                      busy: actionDocumentId == document.id,
                      opening: openingDocumentId == document.id,
                      onTap: locked
                          ? null
                          : () => onOpen(document),
                    ),
                  );
                }).toList(),
              )
            else
              ...documents.map(
                    (document) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _CompanyDocumentCard(
                    document: document,
                    busy: actionDocumentId == document.id,
                    opening: openingDocumentId == document.id,
                    locked: locked,
                    onOpen: () => onOpen(document),
                    onReplace: () => onReplace(document),
                    onDelete: () => onDelete(document),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

class _CompactDocumentRow extends StatelessWidget {
  const _CompactDocumentRow({
    required this.document,
    required this.busy,
    required this.opening,
    required this.onTap,
  });

  final CompanyDocumentModel document;
  final bool busy;
  final bool opening;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final accent =
    document.isPdf ? AppColors.red : AppColors.logoTurquoiseDark;

    return Material(
      color: const Color(0xFFF8FAFB),
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(11),
        child: Container(
          padding: const EdgeInsets.fromLTRB(9, 7, 8, 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: AppColors.cardBorder,
            ),
          ),
          child: Row(
            children: [
              Icon(
                document.isPdf
                    ? Icons.picture_as_pdf_outlined
                    : Icons.insert_drive_file_outlined,
                size: 16,
                color: accent,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  document.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.navy,
                    fontSize: 9.8,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (busy || opening)
                const SizedBox(
                  width: 13,
                  height: 13,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.6,
                    color: AppColors.logoTurquoiseDark,
                  ),
                )
              else
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 16,
                  color: AppColors.lightGrey,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CompanyDocumentCard extends StatelessWidget {
  const _CompanyDocumentCard({
    required this.document,
    required this.busy,
    required this.opening,
    required this.locked,
    required this.onOpen,
    required this.onReplace,
    required this.onDelete,
  });

  final CompanyDocumentModel document;
  final bool busy;
  final bool opening;
  final bool locked;
  final VoidCallback onOpen;
  final VoidCallback onReplace;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final accent = document.isPdf ? AppColors.red : AppColors.blue;
    final soft = document.isPdf
        ? AppColors.red.withOpacity(.07)
        : AppColors.blue.withOpacity(.07);

    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: AppColors.bg,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: AppColors.cardBorder,
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: soft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  document.isPdf
                      ? Icons.picture_as_pdf_outlined
                      : document.isImage
                      ? Icons.image_outlined
                      : Icons.description_outlined,
                  color: accent,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      document.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.navy,
                        fontSize: 12.3,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _documentMeta(document),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.grey,
                        fontSize: 10.3,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              if (busy || opening)
                const Padding(
                  padding: EdgeInsets.only(left: 8),
                  child: _SmallBusyMark(),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _DocumentActionButton(
                  label: opening ? 'Opening' : 'View',
                  icon: Icons.visibility_outlined,
                  onTap: locked || opening ? null : onOpen,
                  filled: true,
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: _DocumentActionButton(
                  label: AppLanguage.text('Replace'),
                  icon: Icons.swap_horiz_rounded,
                  onTap: locked ? null : onReplace,
                ),
              ),
              const SizedBox(width: 7),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: locked ? null : onDelete,
                  borderRadius: BorderRadius.circular(11),
                  child: Container(
                    width: 39,
                    height: 37,
                    decoration: BoxDecoration(
                      color: AppColors.red.withOpacity(.055),
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(
                        color: AppColors.red.withOpacity(.16),
                      ),
                    ),
                    child: Icon(
                      Icons.delete_outline_rounded,
                      size: 17,
                      color: locked
                          ? AppColors.lightGrey
                          : AppColors.red,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DocumentActionButton extends StatelessWidget {
  const _DocumentActionButton({
    required this.label,
    required this.icon,
    required this.onTap,
    this.filled = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;

    return Material(
      color: filled
          ? (enabled ? AppColors.blue : AppColors.blue.withOpacity(.35))
          : Colors.white,
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(11),
        child: Container(
          height: 37,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: filled
                  ? Colors.transparent
                  : AppColors.cardBorder,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 15,
                color: filled
                    ? Colors.white
                    : enabled
                    ? AppColors.navy
                    : AppColors.lightGrey,
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(AppLanguage.text(
                  label),
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: filled
                        ? Colors.white
                        : enabled
                        ? AppColors.navy
                        : AppColors.lightGrey,
                    fontSize: 10.7,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyDocuments extends StatelessWidget {
  const _EmptyDocuments({required this.onAdd});

  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(15, 17, 15, 15),
      decoration: BoxDecoration(
        color: AppColors.bg,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Column(
        children: [
          Container(
            width: 45,
            height: 45,
            decoration: BoxDecoration(
              color: AppColors.blueBg,
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.verified_user_outlined,
              color: AppColors.blue,
              size: 21,
            ),
          ),
          const SizedBox(height: 9),
          Text(AppLanguage.text('No company documents yet'),
            style: TextStyle(
              color: AppColors.navy,
              fontSize: 13,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 4),
          Text(AppLanguage.text('Add official records, permits, insurance or business documents.'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppColors.grey,
              fontSize: 10.8,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 11),
          TextButton.icon(
            onPressed: onAdd,
            icon: const Icon(Icons.add_rounded, size: 16),
            label: Text(AppLanguage.text('Add document'),
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DocumentShimmerCard extends StatelessWidget {
  const _DocumentShimmerCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: AppColors.bg,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: const Row(
        children: [
          _Bone(width: 42, height: 42, radius: 12),
          SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Bone(width: 170, height: 11),
                SizedBox(height: 7),
                _Bone(width: 120, height: 9),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SmallBusyMark extends StatefulWidget {
  const _SmallBusyMark({this.light = false});

  final bool light;

  @override
  State<_SmallBusyMark> createState() => _SmallBusyMarkState();
}

class _SmallBusyMarkState extends State<_SmallBusyMark>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
      lowerBound: .35,
      upperBound: 1,
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _pulse,
      child: Icon(
        Icons.hourglass_top_rounded,
        size: 16,
        color: widget.light ? Colors.white : AppColors.blue,
      ),
    );
  }
}

class _UploadPulseIcon extends StatelessWidget {
  const _UploadPulseIcon();

  @override
  Widget build(BuildContext context) {
    return const _SmallBusyMark(light: true);
  }
}

String _documentMeta(CompanyDocumentModel document) {
  final parts = <String>[];

  final type = document.isPdf
      ? 'PDF'
      : document.isImage
      ? 'Image'
      : document.extension.isNotEmpty
      ? document.extension.toUpperCase()
      : 'File';

  parts.add(type);

  if (document.size > 0) {
    parts.add(_formatFileSize(document.size));
  }

  final date = document.createdAt;
  if (date != null) {
    final local = date.toLocal();
    final month = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    parts.add('${local.year}-$month-$day');
  }

  return parts.join(' · ');
}

String _formatFileSize(int bytes) {
  if (bytes < 1024) return '$bytes B';

  final kb = bytes / 1024;
  if (kb < 1024) {
    return '${kb.toStringAsFixed(kb >= 100 ? 0 : 1)} KB';
  }

  final mb = kb / 1024;
  return '${mb.toStringAsFixed(mb >= 10 ? 1 : 2)} MB';
}

class _Section extends StatelessWidget {
  const _Section({
    required this.icon,
    required this.title,
    required this.child,
  });

  final IconData icon;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColors.cardBorder,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.navy.withOpacity(.014),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 29,
                height: 29,
                decoration: BoxDecoration(
                  color: AppColors.logoTurquoise.withOpacity(.08),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(
                  icon,
                  color: AppColors.logoTurquoiseDark,
                  size: 15,
                ),
              ),
              const SizedBox(width: 8),
              Text(AppLanguage.text(
                title),
                style: const TextStyle(
                  color: AppColors.navy,
                  fontSize: 12.2,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    this.accentValue = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool accentValue;

  @override
  Widget build(BuildContext context) {
    final displayValue =
    value.trim().isEmpty ? 'Not specified' : value.trim();

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 22,
            child: Icon(
              icon,
              color: AppColors.logoTurquoiseDark,
              size: 14,
            ),
          ),
          const SizedBox(width: 5),
          SizedBox(
            width: 88,
            child: Text(AppLanguage.text(
              label),
              style: const TextStyle(
                color: AppColors.grey,
                fontSize: 9.8,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              displayValue,
              textAlign: TextAlign.left,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: accentValue
                    ? AppColors.logoTurquoiseDark
                    : AppColors.navy,
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                height: 1.25,
              ),
            ),
          ),
          if (accentValue)
            const Padding(
              padding: EdgeInsets.only(left: 5),
              child: Icon(
                Icons.open_in_new_rounded,
                size: 12.5,
                color: AppColors.logoTurquoiseDark,
              ),
            ),
        ],
      ),
    );
  }
}

class _SoftDivider extends StatelessWidget {
  const _SoftDivider();

  @override
  Widget build(BuildContext context) {
    return const Divider(
      height: 1,
      indent: 27,
      color: AppColors.cardBorder,
    );
  }
}

class _PhotoSourceButton extends StatelessWidget {
  const _PhotoSourceButton({
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.bg,
      borderRadius: BorderRadius.circular(15),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(15),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 15),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: AppColors.cardBorder),
          ),
          child: Column(
            children: [
              Icon(icon, color: AppColors.blue, size: 21),
              const SizedBox(height: 6),
              Text(AppLanguage.text(
                title),
                style: const TextStyle(
                  color: AppColors.navy,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CompanyProfileSkeleton extends StatefulWidget {
  const _CompanyProfileSkeleton();

  @override
  State<_CompanyProfileSkeleton> createState() =>
      _CompanyProfileSkeletonState();
}

class _CompanyProfileSkeletonState extends State<_CompanyProfileSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
      lowerBound: .45,
      upperBound: 1,
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: FadeTransition(
          opacity: _pulse,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 30),
            children: const [
              Row(
                children: [
                  Expanded(
                    child: _Bone(
                      width: 126,
                      height: 16,
                    ),
                  ),
                  _Bone(
                    width: 39,
                    height: 39,
                    radius: 13,
                  ),
                ],
              ),
              SizedBox(height: 14),
              Row(
                children: [
                  _Bone(
                    width: 106,
                    height: 108,
                    radius: 18,
                  ),
                  SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _Bone(width: 150, height: 14),
                        SizedBox(height: 8),
                        _Bone(width: 100, height: 20, radius: 10),
                        SizedBox(height: 9),
                        _Bone(width: 125, height: 10),
                        SizedBox(height: 8),
                        _Bone(width: 150, height: 10),
                      ],
                    ),
                  ),
                ],
              ),
              SizedBox(height: 12),
              _Bone(
                width: double.infinity,
                height: 43,
                radius: 13,
              ),
              SizedBox(height: 12),
              _Bone(
                width: double.infinity,
                height: 39,
                radius: 15,
              ),
              SizedBox(height: 11),
              _Bone(
                width: double.infinity,
                height: 110,
                radius: 16,
              ),
              SizedBox(height: 10),
              _Bone(
                width: double.infinity,
                height: 170,
                radius: 16,
              ),
            ],
          ),
        ),
      ),
    );
  }
}


class _Bone extends StatelessWidget {
  const _Bone({
    required this.width,
    required this.height,
    this.radius = 8,
  });

  final double width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: AppColors.cardBorder.withOpacity(.72),
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});
  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    color: AppColors.blueBg,
                    borderRadius: BorderRadius.circular(17),
                  ),
                  child: const Icon(
                    Icons.cloud_off_rounded,
                    color: AppColors.blue,
                    size: 25,
                  ),
                ),
                const SizedBox(height: 13),
                Text(AppLanguage.text(
                  message),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: AppColors.text,
                    fontSize: 12.5,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: onRetry,
                  child: Text(AppLanguage.text('Try Again'),
                    style: TextStyle(fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _display(String value) {
  final clean = value.trim();
  return clean.isEmpty ? 'Not specified' : clean;
}