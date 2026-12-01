import 'package:tototl_app/core/constants/drone_capabilities.dart';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'company_contract_service.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/storage/token_storage.dart';

import '../screens/applications/company_applicant_list_item.dart';
import '../models/company_contract_model.dart';
import '../models/company_create_contract_request.dart';
import '../models/company_create_job_request.dart';
import '../models/company_job_application_model.dart';
import '../models/company_job_posting_model.dart';
import '../models/company_update_job_request.dart';

class CompanyJobService {
  final ApiClient apiClient;

  CompanyJobService(this.apiClient);

  String get _jobsBase => ApiEndpoints.companyJobPostings;

  // ==========================================================================
  // MY JOBS
  // GET /company/job-postings
  // ==========================================================================

  Future<List<CompanyJobPostingModel>> getMyJobs() async {
    final token = await _getToken();

    final allJobs = <CompanyJobPostingModel>[];
    var page = 1;
    var lastPage = 1;

    try {
      do {
        final endpoint = '$_jobsBase?per_page=50&page=$page';

        final response = await apiClient.get(
          endpoint,
          options: _authOptions(token),
        );

        if (kDebugMode) debugPrint('[TOTOTL][COMPANY][JOBS] page=$page received');

        final body = _parseBody(response.data);
        _ensureSuccess(
          body,
          fallback: 'Unable to load company jobs.',
        );

        final rawData = body['data'];

        if (rawData is! List) {
          throw const CompanyJobException(
            'Company jobs data is missing.',
          );
        }

        for (final item in rawData) {
          if (item is Map) {
            allJobs.add(
              CompanyJobPostingModel.fromJson(
                Map<String, dynamic>.from(item),
              ),
            );
          }
        }

        final rawMeta = body['meta'];

        if (rawMeta is Map) {
          final meta = Map<String, dynamic>.from(rawMeta);
          lastPage = _asInt(meta['last_page']) ?? page;
        } else {
          lastPage = page;
        }

        page++;
      } while (page <= lastPage);

      return allJobs;
    } on DioException catch (e) {
      throw CompanyJobException(
        _dioErrorMessage(
          e,
          fallback: 'Unable to load company jobs.',
        ),
      );
    }
  }


  // ==========================================================================
  // ALL COMPANY APPLICATIONS
  // GET /company/applicants?status=&per_page=&page=
  // ==========================================================================

  Future<List<CompanyApplicantListItem>> getCompanyApplicants({
    String? status,
    int perPage = 50,
  }) async {
    final token = await _getToken();
    final cleanStatus = status?.trim().toLowerCase() ?? '';
    final safePerPage = perPage.clamp(1, 50).toInt();

    final allApplicants = <CompanyApplicantListItem>[];
    var page = 1;
    var lastPage = 1;

    try {
      do {
        final query = <String>[
          if (cleanStatus.isNotEmpty)
            'status=${Uri.encodeQueryComponent(cleanStatus)}',
          'per_page=$safePerPage',
          'page=$page',
        ].join('&');

        final endpoint = '/company/applicants?$query';

        final response = await apiClient.get(
          endpoint,
          options: _authOptions(token),
        );

        // A paginated response may contain hundreds of personal records.
        // Never serialize the full body to logs on the UI isolate.
        if (kDebugMode) debugPrint('[TOTOTL][COMPANY][APPLICANTS] page=$page received');

        final body = _parseBody(response.data);
        _ensureSuccess(
          body,
          fallback: 'Unable to load company applications.',
        );

        final rawData = body['data'];
        if (rawData is! List) {
          throw const CompanyJobException(
            'Company applications data is missing.',
          );
        }

        for (final item in rawData) {
          if (item is Map) {
            allApplicants.add(
              CompanyApplicantListItem.fromJson(
                Map<String, dynamic>.from(item),
              ),
            );
          }
        }

        final rawMeta = body['meta'];
        if (rawMeta is Map) {
          final meta = Map<String, dynamic>.from(rawMeta);
          lastPage = _asInt(meta['last_page']) ?? page;
        } else {
          lastPage = page;
        }

        page++;
      } while (page <= lastPage);

      return allApplicants;
    } on DioException catch (e) {
      throw CompanyJobException(
        _dioErrorMessage(
          e,
          fallback: 'Unable to load company applications.',
        ),
      );
    }
  }

  // ==========================================================================
  // JOB DETAIL
  // GET /company/job-postings/{id}
  // ==========================================================================

  Future<CompanyJobPostingModel> getJobDetails(int jobId) async {
    final token = await _getToken();

    try {
      final response = await apiClient.get(
        '$_jobsBase/$jobId',
        options: _authOptions(token),
      );

      print('JOB DETAIL RESPONSE [$jobId]: ${response.data}');

      final body = _parseBody(response.data);
      _ensureSuccess(
        body,
        fallback: 'Unable to load job details.',
      );

      final rawData = body['data'];

      if (rawData is! Map) {
        throw const CompanyJobException(
          'Job details data is missing.',
        );
      }

      return CompanyJobPostingModel.fromJson(
        Map<String, dynamic>.from(rawData),
      );
    } on DioException catch (e) {
      throw CompanyJobException(
        _dioErrorMessage(
          e,
          fallback: 'Unable to load job details.',
        ),
      );
    }
  }

  // ==========================================================================
  // APPLICANTS FOR ONE JOB
  // GET /company/job-postings/{id}/applicants
  // ==========================================================================

  Future<List<CompanyJobApplicationModel>> getApplicants(
      int jobId,
      ) async {
    final token = await _getToken();

    try {
      final response = await apiClient.get(
        '$_jobsBase/$jobId/applicants',
        options: _authOptions(token),
      );

      print('JOB APPLICANTS RESPONSE [$jobId]: ${response.data}');

      final body = _parseBody(response.data);
      _ensureSuccess(
        body,
        fallback: 'Unable to load job applicants.',
      );

      final rawData = body['data'];

      if (rawData is! List) {
        throw const CompanyJobException(
          'Applicants data is missing.',
        );
      }

      return rawData
          .whereType<Map>()
          .map(
            (item) => CompanyJobApplicationModel.fromJson(
          Map<String, dynamic>.from(item),
        ),
      )
          .toList();
    } on DioException catch (e) {
      throw CompanyJobException(
        _dioErrorMessage(
          e,
          fallback: 'Unable to load job applicants.',
        ),
      );
    }
  }


  // ==========================================================================
  // COMPANY VIEW OF PILOT PROFILE
  // GET /company/pilots/{pilotProfile}
  // ==========================================================================

  Future<CompanyApplicantPilotModel> getCompanyPilotProfile(
      int pilotProfileId,
      ) async {
    final token = await _getToken();

    try {
      final response = await apiClient.get(
        '/company/pilots/$pilotProfileId',
        options: _authOptions(token),
      );

      print(
        'COMPANY PILOT PROFILE RESPONSE [$pilotProfileId]: ${response.data}',
      );

      final body = _parseBody(response.data);
      _ensureSuccess(
        body,
        fallback: 'Unable to load pilot profile.',
      );

      final rawData = body['data'];
      if (rawData is! Map) {
        throw const CompanyJobException(
          'Pilot profile data is missing.',
        );
      }

      return CompanyApplicantPilotModel.fromJson(
        Map<String, dynamic>.from(rawData),
      );
    } on DioException catch (e) {
      throw CompanyJobException(
        _dioErrorMessage(
          e,
          fallback: 'Unable to load pilot profile.',
        ),
      );
    }
  }

  // ==========================================================================
  // PILOT CREDENTIALS VISIBLE TO COMPANY
  // GET /company/pilots/{pilotProfile}/credentials
  // ==========================================================================

  Future<List<CompanyPilotCredentialModel>> getCompanyPilotCredentials(
      int pilotProfileId,
      ) async {
    final token = await _getToken();

    try {
      final response = await apiClient.get(
        '/company/pilots/$pilotProfileId/credentials',
        options: _authOptions(token),
      );

      print(
        'COMPANY PILOT CREDENTIALS RESPONSE [$pilotProfileId]: '
            '${response.data}',
      );

      final body = _parseBody(response.data);
      _ensureSuccess(
        body,
        fallback: 'Unable to load pilot credentials.',
      );

      final rawData = body['data'];
      if (rawData is! List) {
        throw const CompanyJobException(
          'Pilot credentials data is missing.',
        );
      }

      return rawData
          .whereType<Map>()
          .map(
            (item) => CompanyPilotCredentialModel.fromJson(
          Map<String, dynamic>.from(item),
        ),
      )
          .toList(growable: false);
    } on DioException catch (e) {
      throw CompanyJobException(
        _dioErrorMessage(
          e,
          fallback: 'Unable to load pilot credentials.',
        ),
      );
    }
  }

  // ==========================================================================
  // PILOT DRONES VISIBLE TO COMPANY
  // GET /company/pilots/{pilotProfile}/drones
  // ==========================================================================

  Future<List<CompanyApplicantDroneModel>> getCompanyPilotDrones(
      int pilotProfileId,
      ) async {
    final token = await _getToken();

    try {
      final response = await apiClient.get(
        '/company/pilots/$pilotProfileId/drones',
        options: _authOptions(token),
      );

      if (kDebugMode) debugPrint('[TOTOTL][COMPANY][DRONES] profile=$pilotProfileId received');

      final body = _parseBody(response.data);
      _ensureSuccess(
        body,
        fallback: 'Unable to load pilot drones.',
      );

      final rawData = body['data'];
      if (rawData is! List) {
        throw const CompanyJobException(
          'Pilot drones data is missing.',
        );
      }

      return rawData
          .whereType<Map>()
          .map(
            (item) => CompanyApplicantDroneModel.fromJson(
          Map<String, dynamic>.from(item),
        ),
      )
          .toList(growable: false);
    } on DioException catch (e) {
      throw CompanyJobException(
        _dioErrorMessage(
          e,
          fallback: 'Unable to load pilot drones.',
        ),
      );
    }
  }

  // ==========================================================================
  // PRIVATE CREDENTIAL DOCUMENT
  // GET /media/{media}/download
  // ==========================================================================

  Future<String> downloadCompanyPilotDocument({
    required int mediaId,
    required String downloadUrl,
    required String fileName,
    String mimeType = '',
  }) async {
    final token = await _getToken();
    final cleanUrl = downloadUrl.trim();

    if (cleanUrl.isEmpty && mediaId <= 0) {
      throw const CompanyJobException(
        'Document download link is missing.',
      );
    }

    try {
      dynamic raw;

      if (cleanUrl.startsWith('http://') ||
          cleanUrl.startsWith('https://')) {
        final response = await Dio().get<dynamic>(
          cleanUrl,
          options: Options(
            responseType: ResponseType.bytes,
            followRedirects: true,
            headers: {
              'Accept': '*/*',
              'Authorization': 'Bearer $token',
            },
          ),
        );
        raw = response.data;
      } else {
        final endpoint = cleanUrl.isNotEmpty
            ? cleanUrl
            : '/media/$mediaId/download';

        final response = await apiClient.get(
          endpoint,
          options: Options(
            responseType: ResponseType.bytes,
            followRedirects: true,
            headers: {
              'Accept': '*/*',
              'Authorization': 'Bearer $token',
            },
          ),
        );
        raw = response.data;
      }

      final bytes = _asBytes(raw);
      if (bytes.isEmpty) {
        throw const CompanyJobException(
          'The downloaded document is empty.',
        );
      }

      final directory = Directory(
        '${Directory.systemTemp.path}'
            '${Platform.pathSeparator}tototl_company_private_media',
      );

      if (!await directory.exists()) {
        await directory.create(recursive: true);
      }

      final safeName = _resolvePrivateFileName(
        fileName: fileName,
        mimeType: mimeType,
        mediaId: mediaId,
      );

      final file = File(
        '${directory.path}${Platform.pathSeparator}'
            '${mediaId > 0 ? '${mediaId}_' : ''}$safeName',
      );

      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    } on CompanyJobException {
      rethrow;
    } on DioException catch (e) {
      throw CompanyJobException(
        _dioErrorMessage(
          e,
          fallback: 'Unable to open this document.',
        ),
      );
    } on FileSystemException {
      throw const CompanyJobException(
        'Unable to prepare this document on the device.',
      );
    } catch (_) {
      throw const CompanyJobException(
        'Unable to open this document.',
      );
    }
  }

// ==========================================================================
  // ACCEPT APPLICANT
  // POST /company/job-postings/{jobId}/applicants/{applicationId}/accept
  // ==========================================================================

  Future<CompanyJobApplicationModel> acceptApplicant({
    required int jobId,
    required int applicationId,
  }) async {
    final token = await _getToken();

    final endpoint =
        '$_jobsBase/$jobId/applicants/$applicationId/accept';

    print('================ ACCEPT APPLICANT REQUEST ================');
    print('ACCEPT URL: $endpoint');

    try {
      final response = await apiClient.post(
        endpoint,
        options: _authOptions(token),
      );

      print('ACCEPT APPLICANT STATUS: ${response.statusCode}');
      print('ACCEPT APPLICANT RESPONSE: ${response.data}');

      final body = _parseBody(response.data);

      _ensureSuccess(
        body,
        fallback: 'Unable to accept applicant.',
      );

      final rawData = body['data'];

      if (rawData is! Map) {
        throw const CompanyJobException(
          'Accepted application data is missing.',
        );
      }

      final result =
      CompanyJobApplicationModel.fromJson(
        Map<String, dynamic>.from(rawData),
      );

      print(
        'ACCEPT APPLICANT PARSED: '
            'application=${result.id}, status=${result.status}',
      );
      print('================ ACCEPT APPLICANT SUCCESS ================');

      return result;
    } on DioException catch (e) {
      print('================ ACCEPT APPLICANT ERROR ================');
      print('STATUS: ${e.response?.statusCode}');
      print('RESPONSE: ${e.response?.data}');

      throw CompanyJobException(
        _dioErrorMessage(
          e,
          fallback: 'Unable to accept applicant.',
        ),
      );
    }
  }

  // ==========================================================================
  // REJECT APPLICANT
  // POST /company/job-postings/{jobId}/applicants/{applicationId}/reject
  // reason is OPTIONAL, max 2000 according to the API docs.
  // ==========================================================================

  Future<CompanyJobApplicationModel> rejectApplicant({
    required int jobId,
    required int applicationId,
    String? reason,
  }) async {
    final token = await _getToken();

    final endpoint =
        '$_jobsBase/$jobId/applicants/$applicationId/reject';

    final cleanReason =
        reason?.trim() ?? '';

    if (cleanReason.length > 2000) {
      throw const CompanyJobException(
        'Rejection reason cannot exceed 2000 characters.',
      );
    }

    print('================ REJECT APPLICANT REQUEST ================');
    print('REJECT URL: $endpoint');
    print('REJECT REASON LENGTH: ${cleanReason.length}');

    try {
      final response = await apiClient.post(
        endpoint,
        data: cleanReason.isEmpty
            ? null
            : <String, dynamic>{
          'reason': cleanReason,
        },
        options: cleanReason.isEmpty
            ? _authOptions(token)
            : Options(
          headers: {
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ),
      );

      print('REJECT APPLICANT STATUS: ${response.statusCode}');
      print('REJECT APPLICANT RESPONSE: ${response.data}');

      final body = _parseBody(response.data);

      _ensureSuccess(
        body,
        fallback: 'Unable to reject applicant.',
      );

      final rawData = body['data'];

      if (rawData is! Map) {
        throw const CompanyJobException(
          'Rejected application data is missing.',
        );
      }

      final result =
      CompanyJobApplicationModel.fromJson(
        Map<String, dynamic>.from(rawData),
      );

      print(
        'REJECT APPLICANT PARSED: '
            'application=${result.id}, status=${result.status}',
      );
      print('================ REJECT APPLICANT SUCCESS ================');

      return result;
    } on DioException catch (e) {
      print('================ REJECT APPLICANT ERROR ================');
      print('STATUS: ${e.response?.statusCode}');
      print('RESPONSE: ${e.response?.data}');

      throw CompanyJobException(
        _dioErrorMessage(
          e,
          fallback: 'Unable to reject applicant.',
        ),
      );
    }
  }

  // ==========================================================================
  // CREATE CONTRACT
  // POST /company/job-postings/{jobId}/applicants/{applicationId}/contract
  // Only an Accepted application can be used. Contract starts Pending.
  // ==========================================================================

  Future<CompanyContractModel> createContract({
    required int jobId,
    required int applicationId,
    required CompanyCreateContractRequest request,
  }) async {
    final token = await _getToken();

    final endpoint =
        '$_jobsBase/$jobId/applicants/$applicationId/contract';

    if (kDebugMode) {
      debugPrint('[TOTOTL][CONTRACT][CREATE_START] '
          'job=$jobId application=$applicationId');
    }

    try {
      final response = await apiClient.post(
        endpoint,
        data: request.toJson(),
        options: Options(
          headers: {
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ),
      );


      final body = _parseBody(response.data);

      _ensureSuccess(
        body,
        fallback: 'Unable to create contract.',
      );

      final rawData = body['data'];

      if (rawData is! Map) {
        throw const CompanyJobException(
          'Created contract data is missing.',
        );
      }

      final contract = CompanyContractModel.fromJson(
        Map<String, dynamic>.from(rawData),
      );

      if (kDebugMode) {
        debugPrint('[TOTOTL][CONTRACT][CREATE_OK] '
            'application=$applicationId contract=${contract.id} status=${contract.status}');
      }

      return contract;
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (kDebugMode) {
        debugPrint('[TOTOTL][CONTRACT][CREATE_FAILED] '
            'job=$jobId application=$applicationId http=${status ?? '-'}');
      }
      // The POST may have committed even when its response was lost. On
      // conflict or transient gateway failure, perform ONE authoritative GET.
      // Never replay a non-idempotent create POST automatically.
      if (status == 409 || status == 422 || status == 429 ||
          status == 502 || status == 503 || status == 504 ||
          e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout) {
        try {
          final existing = await CompanyContractService(apiClient)
              .findContractForApplication(applicationId);
          if (existing != null) {
            if (kDebugMode) {
              debugPrint('[TOTOTL][CONTRACT][CREATE_RECOVERED] '
                  'application=$applicationId contract=${existing.id}');
            }
            return existing;
          }
        } catch (_) {
          // The existence check may also be unavailable due to rate limits.
          // Do not report "not created" as a confirmed fact.
          if (status == 502 || status == 503 || status == 504 || status == 429 ||
              e.type == DioExceptionType.connectionTimeout ||
              e.type == DioExceptionType.receiveTimeout) {
            throw const CompanyJobException(
              'Contract creation outcome is uncertain. Check My Contracts before trying again.',
            );
          }
        }
      }
      throw CompanyJobException(
        _dioErrorMessage(e, fallback: 'Unable to create contract.'),
      );
    }
  }

  // ==========================================================================
  // CREATE DRAFT
  // POST /company/job-postings
  // ==========================================================================

  Future<CompanyJobPostingModel> createJob(
      CompanyCreateJobRequest request,
      ) async {
    final token = await _getToken();

    try {
      final formData = FormData();

      void addField(String key, dynamic value) {
        if (value == null) return;

        final text = value.toString().trim();
        if (text.isEmpty) return;

        formData.fields.add(MapEntry(key, text));
      }

      addField('title', request.title);
      addField('description', request.description);
      addField('country', request.country);

      addField('service_category', request.serviceCategory);
      addField('state', request.state);
      addField('city', request.city);
      addField('region', request.region);

      addField(
        'start_date',
        _apiDateTimeForDateOnly(request.startDate),
      );
      addField(
        'end_date',
        _apiDateTimeForDateOnly(request.endDate),
      );

      // ----------------------------------------------------------------------
      // PHASE 4 / LATER JOB FIELDS
      // ----------------------------------------------------------------------

      if (request.hasPartialCoordinates) {
        throw const CompanyJobException(
          'Latitude and longitude must be provided together.',
        );
      }

      if (request.hasCoordinates) {
        final latitude = request.latitude!;
        final longitude = request.longitude!;

        if (latitude < -90 || latitude > 90) {
          throw const CompanyJobException(
            'Latitude must be between -90 and 90.',
          );
        }

        if (longitude < -180 || longitude > 180) {
          throw const CompanyJobException(
            'Longitude must be between -180 and 180.',
          );
        }

        addField(
          'latitude',
          latitude.toStringAsFixed(7),
        );
        addField(
          'longitude',
          longitude.toStringAsFixed(7),
        );
      }

      final proposalDeadline = request.proposalDeadline;

      if (proposalDeadline != null) {
        final proposalDate = DateTime(
          proposalDeadline.year,
          proposalDeadline.month,
          proposalDeadline.day,
        );

        final startDate = DateTime(
          request.startDate.year,
          request.startDate.month,
          request.startDate.day,
        );

        if (proposalDate.isAfter(startDate)) {
          throw const CompanyJobException(
            'Proposal deadline cannot be after the job start date.',
          );
        }

        addField(
          'proposal_deadline',
          _apiDateOnly(proposalDeadline),
        );
      }

      final estimatedDays = request.estimatedDays;

      if (estimatedDays != null) {
        if (estimatedDays < 0.5 || estimatedDays > 365) {
          throw const CompanyJobException(
            'Estimated days must be between 0.5 and 365.',
          );
        }

        addField(
          'estimated_days',
          _decimalText(estimatedDays),
        );
      }

      if (request.deliverables.length > 20) {
        throw const CompanyJobException(
          'You can add up to 20 deliverables.',
        );
      }

      for (var i = 0; i < request.deliverables.length; i++) {
        final deliverable = request.deliverables[i].trim();

        if (deliverable.isEmpty) {
          continue;
        }

        if (deliverable.length > 255) {
          throw const CompanyJobException(
            'Each deliverable must be 255 characters or fewer.',
          );
        }

        addField(
          'deliverables[$i]',
          deliverable,
        );
      }

      addField(
        'clearance_notes',
        request.clearanceNotes,
      );

      addField('payment_type', request.paymentType);

      if (request.paymentType != 'negotiable') {
        final paymentMin = request.paymentMin;
        if (paymentMin == null) {
          throw const CompanyJobException(
            'Minimum payment is required for this payment type.',
          );
        }

        addField('payment_min', paymentMin);
        addField('payment_max', request.paymentMax);
      }

      final cleanCapabilities = DroneCapabilities.canonicalizeAll(request.requiredCapabilities);
      for (var i = 0; i < cleanCapabilities.length; i++) {
        addField('required_capabilities[$i]', cleanCapabilities[i]);
      }

      addField('required_experience', request.requiredExperience);

      for (var i = 0; i < request.requiredCertifications.length; i++) {
        addField(
          'required_certifications[$i]',
          request.requiredCertifications[i],
        );
      }

      addField('drone_size', request.droneSize);

      addField(
        'training_safety_required',
        request.trainingSafetyRequired ? '1' : '0',
      );
      addField(
        'nda_required',
        request.ndaRequired ? '1' : '0',
      );

      addField('requirements_notes', request.requirementsNotes);

      if (request.attachmentPaths.length > 10) {
        throw const CompanyJobException(
          'You can upload up to 10 attachments.',
        );
      }

      for (var i = 0; i < request.attachmentPaths.length; i++) {
        final path = request.attachmentPaths[i];
        final file = File(path);

        if (!await file.exists()) {
          throw CompanyJobException(
            'Attachment not found: $path',
          );
        }

        const maxBytes = 10 * 1024 * 1024;
        final size = await file.length();

        if (size > maxBytes) {
          throw const CompanyJobException(
            'Each attachment must be smaller than 10 MB.',
          );
        }

        final fileName = file.uri.pathSegments.isEmpty
            ? 'attachment_$i'
            : file.uri.pathSegments.last;

        formData.files.add(
          MapEntry(
            'attachments[$i]',
            await MultipartFile.fromFile(
              path,
              filename: fileName,
            ),
          ),
        );
      }

      print(
        'CREATE JOB REQUEST FIELDS: '
            '${formData.fields.map((e) => '${e.key}=${e.value}').toList()}',
      );
      print(
        'CREATE JOB ATTACHMENTS: '
            '${formData.files.map((e) => e.key).toList()}',
      );

      final response = await apiClient.post(
        _jobsBase,
        data: formData,
        options: Options(
          contentType: Headers.multipartFormDataContentType,
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ),
      );

      print('CREATE JOB RESPONSE: ${response.data}');

      final body = _parseBody(response.data);
      _ensureSuccess(
        body,
        fallback: 'Unable to create job posting.',
      );

      final rawData = body['data'];

      if (rawData is! Map) {
        throw const CompanyJobException(
          'Created job data is missing.',
        );
      }

      return CompanyJobPostingModel.fromJson(
        Map<String, dynamic>.from(rawData),
      );
    } on DioException catch (e) {
      throw _exceptionFromDio(
        e,
        fallback: 'Unable to create job posting.',
      );
    }
  }

  // ==========================================================================
  // UPDATE DRAFT
  // PATCH /company/job-postings/{id}
  // ==========================================================================

  Future<CompanyJobPostingModel> updateJob(
      int jobId,
      CompanyUpdateJobRequest request,
      ) async {
    final token = await _getToken();

    try {
      final formData = FormData();

      void addRequired(String key, dynamic value) {
        formData.fields.add(
          MapEntry(key, value.toString().trim()),
        );
      }

      void addNullable(String key, String? value) {
        // Empty strings are intentionally sent for nullable text fields.
        // Laravel's normal ConvertEmptyStringsToNull middleware converts them
        // to null, allowing a company to clear an optional value.
        formData.fields.add(
          MapEntry(key, value?.trim() ?? ''),
        );
      }

      addRequired('title', request.title);
      addNullable('service_category', request.serviceCategory);
      addRequired('description', request.description);
      addRequired('country', request.country);
      addNullable('state', request.state);
      addNullable('city', request.city);
      addNullable('region', request.region);

      addRequired(
        'start_date',
        _apiDateTimeForDateOnly(request.startDate),
      );
      addRequired(
        'end_date',
        _apiDateTimeForDateOnly(request.endDate),
      );

      // ----------------------------------------------------------------------
      // PHASE 4 / LATER JOB FIELDS
      // ----------------------------------------------------------------------

      if (request.hasPartialCoordinates) {
        throw const CompanyJobException(
          'Latitude and longitude must be provided together.',
        );
      }

      if (request.hasCoordinates) {
        final latitude = request.latitude!;
        final longitude = request.longitude!;

        if (latitude < -90 || latitude > 90) {
          throw const CompanyJobException(
            'Latitude must be between -90 and 90.',
          );
        }

        if (longitude < -180 || longitude > 180) {
          throw const CompanyJobException(
            'Longitude must be between -180 and 180.',
          );
        }

        addRequired(
          'latitude',
          latitude.toStringAsFixed(7),
        );
        addRequired(
          'longitude',
          longitude.toStringAsFixed(7),
        );
      }

      final proposalDeadline = request.proposalDeadline;

      if (proposalDeadline == null) {
        addNullable(
          'proposal_deadline',
          null,
        );
      } else {
        final proposalDate = DateTime(
          proposalDeadline.year,
          proposalDeadline.month,
          proposalDeadline.day,
        );

        final startDate = DateTime(
          request.startDate.year,
          request.startDate.month,
          request.startDate.day,
        );

        if (proposalDate.isAfter(startDate)) {
          throw const CompanyJobException(
            'Proposal deadline cannot be after the job start date.',
          );
        }

        addRequired(
          'proposal_deadline',
          _apiDateOnly(proposalDeadline),
        );
      }

      final estimatedDays = request.estimatedDays;

      if (estimatedDays == null) {
        addNullable(
          'estimated_days',
          null,
        );
      } else {
        if (estimatedDays < 0.5 || estimatedDays > 365) {
          throw const CompanyJobException(
            'Estimated days must be between 0.5 and 365.',
          );
        }

        addRequired(
          'estimated_days',
          _decimalText(estimatedDays),
        );
      }

      if (request.deliverables.length > 20) {
        throw const CompanyJobException(
          'You can add up to 20 deliverables.',
        );
      }

      final cleanDeliverables = request.deliverables
          .map((item) => item.trim())
          .where((item) => item.isNotEmpty)
          .toList(growable: false);

      if (cleanDeliverables.isEmpty) {
        addNullable(
          'deliverables',
          null,
        );
      } else {
        for (var i = 0; i < cleanDeliverables.length; i++) {
          final deliverable = cleanDeliverables[i];

          if (deliverable.length > 255) {
            throw const CompanyJobException(
              'Each deliverable must be 255 characters or fewer.',
            );
          }

          addRequired(
            'deliverables[$i]',
            deliverable,
          );
        }
      }

      addNullable(
        'clearance_notes',
        request.clearanceNotes,
      );

      addRequired('payment_type', request.paymentType);

      if (request.paymentType == 'negotiable') {
        addNullable('payment_min', null);
        addNullable('payment_max', null);
      } else {
        addRequired('payment_min', request.paymentMin ?? 0);

        if (request.paymentMax == null) {
          addNullable('payment_max', null);
        } else {
          addRequired('payment_max', request.paymentMax!);
        }
      }

      final cleanCapabilities = DroneCapabilities.canonicalizeAll(request.requiredCapabilities);
      for (var i = 0; i < cleanCapabilities.length; i++) {
        addRequired('required_capabilities[$i]', cleanCapabilities[i]);
      }

      addNullable(
        'required_experience',
        request.requiredExperience,
      );

      for (var i = 0; i < request.requiredCertifications.length; i++) {
        addRequired(
          'required_certifications[$i]',
          request.requiredCertifications[i],
        );
      }

      addNullable('drone_size', request.droneSize);

      addRequired(
        'training_safety_required',
        request.trainingSafetyRequired ? '1' : '0',
      );
      addRequired(
        'nda_required',
        request.ndaRequired ? '1' : '0',
      );

      addNullable(
        'requirements_notes',
        request.requirementsNotes,
      );

      final response = await apiClient.patch(
        '$_jobsBase/$jobId',
        data: formData,
        options: Options(
          contentType: Headers.multipartFormDataContentType,
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ),
      );

      print('UPDATE JOB RESPONSE [$jobId]: ${response.data}');

      final body = _parseBody(response.data);
      _ensureSuccess(
        body,
        fallback: 'Unable to update job posting.',
      );

      final rawData = body['data'];

      if (rawData is! Map) {
        throw const CompanyJobException(
          'Updated job data is missing.',
        );
      }

      return CompanyJobPostingModel.fromJson(
        Map<String, dynamic>.from(rawData),
      );
    } on DioException catch (e) {
      throw CompanyJobException(
        _dioErrorMessage(
          e,
          fallback: 'Unable to update job posting.',
        ),
      );
    }
  }

  // ==========================================================================
  // DELETE DRAFT
  // DELETE /company/job-postings/{id}
  // ==========================================================================

  Future<void> deleteJob(int jobId) async {
    final token = await _getToken();

    try {
      final response = await apiClient.delete(
        '$_jobsBase/$jobId',
        options: _authOptions(token),
      );

      print('DELETE JOB RESPONSE [$jobId]: ${response.data}');

      final body = _parseBody(response.data);
      _ensureSuccess(
        body,
        fallback: 'Unable to delete job posting.',
      );
    } on DioException catch (e) {
      throw CompanyJobException(
        _dioErrorMessage(
          e,
          fallback: 'Unable to delete job posting.',
        ),
      );
    }
  }

  // ==========================================================================
  // PUBLISH DRAFT
  // POST /company/job-postings/{id}/publish
  // ==========================================================================

  Future<CompanyJobPostingModel> publishJob(int jobId) async {
    final token = await _getToken();

    try {
      final response = await apiClient.post(
        '$_jobsBase/$jobId/publish',
        options: _authOptions(token),
      );

      print('PUBLISH JOB RESPONSE [$jobId]: ${response.data}');

      final body = _parseBody(response.data);
      _ensureSuccess(
        body,
        fallback: 'Unable to publish job posting.',
      );

      final rawData = body['data'];

      if (rawData is! Map) {
        throw const CompanyJobException(
          'Published job data is missing.',
        );
      }

      return CompanyJobPostingModel.fromJson(
        Map<String, dynamic>.from(rawData),
      );
    } on DioException catch (e) {
      throw _exceptionFromDio(
        e,
        fallback: 'Unable to publish job posting.',
      );
    }
  }

  // ==========================================================================
  // CLOSE PUBLISHED JOB
  // POST /company/job-postings/{id}/close
  // ==========================================================================

  Future<CompanyJobPostingModel> closeJob(int jobId) async {
    final token = await _getToken();

    try {
      final response = await apiClient.post(
        '$_jobsBase/$jobId/close',
        options: _authOptions(token),
      );

      print('CLOSE JOB RESPONSE [$jobId]: ${response.data}');

      final body = _parseBody(response.data);
      _ensureSuccess(
        body,
        fallback: 'Unable to close job posting.',
      );

      final rawData = body['data'];

      if (rawData is! Map) {
        throw const CompanyJobException(
          'Closed job data is missing.',
        );
      }

      return CompanyJobPostingModel.fromJson(
        Map<String, dynamic>.from(rawData),
      );
    } on DioException catch (e) {
      throw CompanyJobException(
        _dioErrorMessage(
          e,
          fallback: 'Unable to close job posting.',
        ),
      );
    }
  }

  // ==========================================================================
  // CANCEL JOB
  // POST /company/job-postings/{id}/cancel
  // Optional JSON body: {"reason": "..."}, max 2000 chars.
  // ==========================================================================

  Future<CompanyJobPostingModel> cancelJob(
      int jobId, {
        String? reason,
      }) async {
    final token = await _getToken();
    final cleanReason = reason?.trim() ?? '';

    if (cleanReason.length > 2000) {
      throw const CompanyJobException(
        'Cancellation reason cannot exceed 2000 characters.',
      );
    }

    try {
      final response = await apiClient.post(
        '$_jobsBase/$jobId/cancel',
        data: cleanReason.isEmpty
            ? null
            : <String, dynamic>{
          'reason': cleanReason,
        },
        options: cleanReason.isEmpty
            ? _authOptions(token)
            : Options(
          headers: {
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ),
      );

      print('CANCEL JOB RESPONSE [$jobId]: ${response.data}');

      final body = _parseBody(response.data);
      _ensureSuccess(
        body,
        fallback: 'Unable to cancel job posting.',
      );

      final rawData = body['data'];

      if (rawData is! Map) {
        throw const CompanyJobException(
          'Cancelled job data is missing.',
        );
      }

      return CompanyJobPostingModel.fromJson(
        Map<String, dynamic>.from(rawData),
      );
    } on DioException catch (e) {
      throw CompanyJobException(
        _dioErrorMessage(
          e,
          fallback: 'Unable to cancel job posting.',
        ),
      );
    }
  }


  Uint8List _asBytes(dynamic raw) {
    if (raw is Uint8List) return raw;
    if (raw is List<int>) return Uint8List.fromList(raw);

    if (raw is List) {
      try {
        return Uint8List.fromList(
          raw.map((value) => value as int).toList(),
        );
      } catch (_) {
        return Uint8List(0);
      }
    }

    return Uint8List(0);
  }

  String _resolvePrivateFileName({
    required String fileName,
    required String mimeType,
    required int mediaId,
  }) {
    var value = fileName.trim();

    if (value.isEmpty) {
      value = mediaId > 0 ? 'document_$mediaId' : 'document';
    }

    value = value.replaceAll(
      RegExp(r'[\\/:*?"<>|]'),
      '_',
    );

    if (!value.contains('.')) {
      final extension = _extensionFromMime(mimeType);
      if (extension.isNotEmpty) {
        value = '$value.$extension';
      }
    }

    return value;
  }

  String _extensionFromMime(String mimeType) {
    switch (mimeType.trim().toLowerCase()) {
      case 'application/pdf':
        return 'pdf';
      case 'image/png':
        return 'png';
      case 'image/jpeg':
      case 'image/jpg':
        return 'jpg';
      case 'image/webp':
        return 'webp';
      default:
        return '';
    }
  }

  // ==========================================================================
  // TOKEN / HELPERS
  // ==========================================================================

  Future<String> _getToken() async {
    final token = await TokenStorage.getAccessToken();

    if (token == null || token.trim().isEmpty) {
      throw const CompanyJobException(
        'Authentication token not found.',
      );
    }

    return token.trim();
  }

  Options _authOptions(String token) {
    return Options(
      headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer $token',
      },
    );
  }

  /// Converts the date-only value selected by the UI to the exact
  /// ISO-8601 date-time shape used by the web/Postman request.
  ///
  /// Example: 2026-09-12 -> 2026-09-12T00:00:00.000Z
  String _apiDateTimeForDateOnly(DateTime value) {
    return DateTime.utc(
      value.year,
      value.month,
      value.day,
    ).toIso8601String();
  }

  String _apiDateOnly(DateTime value) {
    final year = value.year.toString().padLeft(4, '0');
    final month = value.month.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');

    return '$year-$month-$day';
  }

  String _decimalText(double value) {
    if (value == value.roundToDouble()) {
      return value.toStringAsFixed(1);
    }

    return value
        .toStringAsFixed(2)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  int? _asInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    return int.tryParse(value.toString());
  }

  Map<String, dynamic> _parseBody(dynamic raw) {
    if (raw is! Map) {
      throw const CompanyJobException(
        'Invalid server response.',
      );
    }

    return Map<String, dynamic>.from(raw);
  }

  void _ensureSuccess(
      Map<String, dynamic> body, {
        required String fallback,
      }) {
    if (body['success'] == true) return;

    throw CompanyJobException(
      _messageFromBody(
        body,
        fallback: fallback,
      ),
      code: _errorCodeFromBody(body),
    );
  }

  String? _errorCodeFromBody(Map<String, dynamic> body) {
    final direct = body['error_code']?.toString().trim();
    if (direct != null && direct.isNotEmpty) {
      return direct;
    }

    final errors = body['errors'];
    if (errors is! Map) return null;

    final value = errors['error_code'] ?? errors['code'];

    if (value is List && value.isNotEmpty) {
      final text = value.first.toString().trim();
      return text.isEmpty ? null : text;
    }

    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }

  String _messageFromBody(
      Map<String, dynamic> body, {
        required String fallback,
      }) {
    final errors = body['errors'];

    if (errors is Map) {
      for (final entry in errors.entries) {
        final key = entry.key.toString().trim().toLowerCase();
        if (key == 'error_code' || key == 'code') {
          continue;
        }

        final value = entry.value;

        if (value is List && value.isNotEmpty) {
          final first = value.first.toString().trim();

          if (first.isNotEmpty) {
            return first;
          }
        }

        if (value != null) {
          final text = value.toString().trim();

          if (text.isNotEmpty) {
            return text;
          }
        }
      }
    }

    final message = body['message']?.toString().trim();

    if (message != null && message.isNotEmpty) {
      return message;
    }

    return fallback;
  }

  CompanyJobException _exceptionFromDio(
      DioException error, {
        required String fallback,
      }) {
    return CompanyJobException(
      _dioErrorMessage(
        error,
        fallback: fallback,
      ),
      code: ApiClient.errorCodeFromDio(error),
      statusCode: error.response?.statusCode,
      retryAfterSeconds: ApiClient.retryAfterSecondsFromDio(error),
    );
  }

  String _dioErrorMessage(
      DioException error, {
        required String fallback,
      }) {
    final raw = error.response?.data;

    if (raw is Map) {
      return _messageFromBody(
        Map<String, dynamic>.from(raw),
        fallback: fallback,
      );
    }

    if (error.type == DioExceptionType.connectionTimeout) {
      return 'Connection timed out. Please try again.';
    }

    if (error.type == DioExceptionType.receiveTimeout) {
      return 'Server response timed out. Please try again.';
    }

    if (error.type == DioExceptionType.connectionError) {
      return 'No internet connection.';
    }

    return fallback;
  }
}

class CompanyJobException implements Exception {
  final String message;
  final String? code;
  final int? statusCode;
  final int? retryAfterSeconds;

  const CompanyJobException(
      this.message, {
        this.code,
        this.statusCode,
        this.retryAfterSeconds,
      });

  bool get isSubscriptionLimitReached =>
      code == 'SUBSCRIPTION_LIMIT_REACHED';

  bool get isSubscriptionFeatureUnavailable =>
      code == 'SUBSCRIPTION_FEATURE_UNAVAILABLE';

  bool get isAccountNotVerified =>
      code == 'ACCOUNT_NOT_VERIFIED';

  bool get isInvalidStatusTransition =>
      code == 'INVALID_STATUS_TRANSITION';

  bool get isRateLimited =>
      statusCode == 429;

  @override
  String toString() => message;
}

