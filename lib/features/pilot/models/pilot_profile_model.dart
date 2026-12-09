import 'package:tototl_app/core/models/rating_summary_model.dart';

class PilotProfileViewData {
  final PilotAccountModel account;
  final PilotProfileModel profile;
  final String profilePhotoUrl;

  const PilotProfileViewData({
    required this.account,
    required this.profile,
    this.profilePhotoUrl = '',
  });

  PilotProfileViewData copyWith({
    PilotAccountModel? account,
    PilotProfileModel? profile,
    String? profilePhotoUrl,
  }) {
    return PilotProfileViewData(
      account: account ?? this.account,
      profile: profile ?? this.profile,
      profilePhotoUrl:
      profilePhotoUrl ?? this.profilePhotoUrl,
    );
  }
}

class PilotAccountModel {
  final int? id;
  final String name;
  final String email;
  final String username;
  final String status;
  final String phone;

  const PilotAccountModel({
    this.id,
    this.name = '',
    this.email = '',
    this.username = '',
    this.status = '',
    this.phone = '',
  });

  factory PilotAccountModel.fromJson(
      Map<String, dynamic> json,
      ) {
    return PilotAccountModel(
      id: _asInt(json['id']),
      name: _asString(json['name']),
      email: _asString(json['email']),
      username: _asString(json['username']),
      status: _asString(json['status']),
      phone: _asString(json['phone']),
    );
  }

  String get displayName {
    final value = name.trim();

    return value.isEmpty
        ? 'Pilot'
        : value;
  }

  String get displayUsername {
    final value = username.trim();

    if (value.isEmpty) {
      return '';
    }

    return value.startsWith('@')
        ? value
        : '@$value';
  }
}

class PilotProfileModel {
  final int? id;
  final int? userId;
  final String bio;
  final int experienceYears;
  final String nationality;
  final DateTime? dateOfBirth;
  final String linkedinUrl;
  final String previousCompany;
  final List<String> languages;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String currentCountry;
  final String currentState;
  final String currentCity;
  final List<PilotWorkRegionModel> workRegions;
  /// Opt-in visibility is controlled by the pilot, defaults to visible.
  final bool directoryVisible;

  /// Phase 4
  ///
  /// The API now embeds the pilot rating summary
  /// in pilot_profile responses.
  final RatingSummaryModel? rating;

  const PilotProfileModel({
    this.id,
    this.userId,
    this.bio = '',
    this.experienceYears = 0,
    this.nationality = '',
    this.dateOfBirth,
    this.linkedinUrl = '',
    this.previousCompany = '',
    this.languages = const [],
    this.createdAt,
    this.updatedAt,
    this.currentCountry = '',
    this.currentState = '',
    this.currentCity = '',
    this.workRegions = const [],
    this.directoryVisible = true,
    this.rating,
  });

  factory PilotProfileModel.fromJson(
      Map<String, dynamic> json,
      ) {
    final languages = <String>[];
    final rawLanguages = json['languages'];

    if (rawLanguages is List) {
      for (final item in rawLanguages) {
        final value =
            item?.toString().trim() ?? '';

        if (value.isNotEmpty) {
          languages.add(value);
        }
      }
    } else if (rawLanguages is String &&
        rawLanguages.trim().isNotEmpty) {
      languages.addAll(
        rawLanguages
            .split(',')
            .map(
              (item) => item.trim(),
        )
            .where(
              (item) => item.isNotEmpty,
        ),
      );
    }

    final workRegions =
    <PilotWorkRegionModel>[];

    final rawWorkRegions =
    json['work_regions'];

    if (rawWorkRegions is List) {
      for (final item in rawWorkRegions) {
        if (item is Map) {
          workRegions.add(
            PilotWorkRegionModel.fromJson(
              Map<String, dynamic>.from(
                item,
              ),
            ),
          );
        }
      }
    }

    return PilotProfileModel(
      id: _asInt(json['id']),
      userId: _asInt(json['user_id']),
      bio: _asString(json['bio']),
      experienceYears:
      _asInt(
        json['experience_years'],
      ) ??
          0,
      nationality:
      _asString(
        json['nationality'],
      ),
      dateOfBirth:
      _asDate(
        json['date_of_birth'],
      ),
      linkedinUrl:
      _asString(
        json['linkedin_url'],
      ),
      previousCompany:
      _asString(
        json['previous_company'],
      ),
      languages: languages,
      createdAt:
      _asDate(
        json['created_at'],
      ),
      updatedAt:
      _asDate(
        json['updated_at'],
      ),
      currentCountry:
      _asString(
        json['current_country'],
      ),
      currentState:
      _asString(
        json['current_state'],
      ),
      currentCity:
      _asString(
        json['current_city'],
      ),
      workRegions: workRegions,
      directoryVisible: json['directory_visible'] != false &&
          json['directory_visible']?.toString().toLowerCase() != 'false' &&
          json['directory_visible']?.toString() != '0',

      // Phase 4:
      // {
      //   "average": "4.50",
      //   "count": 2
      // }
      rating: RatingSummaryModel.tryParse(
        json['rating'],
      ),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'user_id': userId,
      'bio': bio,
      'directory_visible': directoryVisible,
      'experience_years':
      experienceYears,
      'nationality': nationality,
      'date_of_birth':
      dateOfBirth?.toIso8601String(),
      'linkedin_url': linkedinUrl,
      'previous_company':
      previousCompany,
      'languages': languages,
      'created_at':
      createdAt?.toIso8601String(),
      'updated_at':
      updatedAt?.toIso8601String(),
      'current_country':
      currentCountry,
      'current_state':
      currentState,
      'current_city':
      currentCity,
      'work_regions': workRegions
          .map(
            (item) => item.toJson(),
      )
          .toList(),
    };
  }

  String get currentLocationLabel {
    final parts = <String>[
      currentCity,
      currentState,
      currentCountry,
    ]
        .where(
          (item) =>
      item.trim().isNotEmpty,
    )
        .toList();

    return parts.isEmpty
        ? 'Not specified'
        : parts.join(', ');
  }

  // -----------------------------
  // Phase 4 rating helpers
  // -----------------------------

  bool get hasRating =>
      rating?.hasRating ?? false;

  double? get ratingValue =>
      rating?.averageValue;

  String get ratingLabel =>
      rating?.averageLabel ??
          'No ratings yet';

  String get ratingCountLabel =>
      rating?.reviewsCountLabel ??
          'No reviews';

  String get fullRatingLabel =>
      rating?.fullLabel ??
          'No ratings yet';
}

class PilotWorkRegionModel {
  final int? id;
  final int? pilotProfileId;
  final String country;
  final String state;
  final String city;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const PilotWorkRegionModel({
    this.id,
    this.pilotProfileId,
    this.country = '',
    this.state = '',
    this.city = '',
    this.createdAt,
    this.updatedAt,
  });

  factory PilotWorkRegionModel.fromJson(
      Map<String, dynamic> json,
      ) {
    return PilotWorkRegionModel(
      id: _asInt(json['id']),
      pilotProfileId:
      _asInt(
        json['pilot_profile_id'],
      ),
      country:
      _asString(
        json['country'],
      ),
      state:
      _asString(
        json['state'],
      ),
      city:
      _asString(
        json['city'],
      ),
      createdAt:
      _asDate(
        json['created_at'],
      ),
      updatedAt:
      _asDate(
        json['updated_at'],
      ),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'pilot_profile_id':
      pilotProfileId,
      'country': country,
      'state':
      state.isEmpty
          ? null
          : state,
      'city':
      city.isEmpty
          ? null
          : city,
      'created_at':
      createdAt?.toIso8601String(),
      'updated_at':
      updatedAt?.toIso8601String(),
    };
  }

  String get displayLabel {
    final parts =
    <String>[
      city,
      state,
      country,
    ]
        .where(
          (item) =>
      item
          .trim()
          .isNotEmpty,
    )
        .toList();

    return parts.isEmpty
        ? 'Region'
        : parts.join(', ');
  }
}

String _asString(
    dynamic value,
    ) {
  if (value == null) {
    return '';
  }

  return value
      .toString()
      .trim();
}

int? _asInt(
    dynamic value,
    ) {
  if (value == null) {
    return null;
  }

  if (value is int) {
    return value;
  }

  if (value is num) {
    return value.toInt();
  }

  return int.tryParse(
    value.toString(),
  );
}

DateTime? _asDate(
    dynamic value,
    ) {
  if (value == null) {
    return null;
  }

  final text =
  value
      .toString()
      .trim();

  if (text.isEmpty) {
    return null;
  }

  return DateTime.tryParse(
    text,
  );
}