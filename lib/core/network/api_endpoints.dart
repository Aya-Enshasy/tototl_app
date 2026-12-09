class ApiEndpoints {
  ApiEndpoints._();

  // Base URL
  static const String baseUrl =
      'https://tototl.abdullahdheir.dev/api/v1';

  // CHAT - server-authoritative messages (REST + Pusher, November 30 2026)
  static const String chatConversations = '/messages/conversations';
  static String chatMessages(int contractId) => '/contracts/$contractId/messages';
  static String chatReceipt(int contractId) => '/contracts/$contractId/messages/receipts';
  static String chatMessage(int contractId, int messageId) =>
      '/contracts/$contractId/messages/$messageId';
  static String chatMedia(int contractId, int messageId) =>
      '/contracts/$contractId/messages/$messageId/media';
  static const String chatBroadcastAuth = '/broadcasting/auth';

  // ==========================================================================
  // AUTH
  // ==========================================================================

  static const String login = '/auth/login';
  static const String pilotRegister = '/auth/register/pilot';
  static const String companyRegister = '/auth/register/company';
  static const String logout = '/auth/logout';
  static const String me = '/me';

  // Phase 4+ legal identity (separate from account approval).
  static const String legalIdentity = '/legal-identity';
  static const String adminPendingLegalIdentities = '/admin/legal-identities/pending';
  static String adminLegalIdentity(int id) => '/admin/legal-identities/$id';
  static String verifyAdminLegalIdentity(int id) => '/admin/legal-identities/$id/verify';
  static String rejectAdminLegalIdentity(int id) => '/admin/legal-identities/$id/reject';


  static const String pilotProfile = '/pilot/profile';
  static const String editPilotProfile = '/pilot/profile';
  static const String profileDocuments = '/profile/documents';
  static const String companyProfile = '/company/profile';

  static const String fcmTokenRefresh = '/fcm-token/refresh';

  // ==========================================================================
  // PASSWORD
  // ==========================================================================

  static const String forgotPassword =
      '/auth/password/forgot';

  // ==========================================================================
  // DRONES
  // ==========================================================================

  static const String drones = '/drones';

  /// GET    /drones/{id}
  /// PATCH  /drones/{id}
  /// DELETE /drones/{id}
  static String drone(int droneId) {
    return '/drones/$droneId';
  }

  // ==========================================================================
  // COMPANY JOBS
  // ==========================================================================

  /// GET  /company/job-postings
  /// POST /company/job-postings
  static const String companyJobPostings =
      '/company/job-postings';

  /// POST /company/job-postings/{id}/publish
  static String publishCompanyJob(int jobId) {
    return '/company/job-postings/$jobId/publish';
  }

  // ==========================================================================
  // CONTRACTS - PILOT
  // ==========================================================================

  /// GET /contracts
  static const String contracts = '/contracts';

  /// GET /contracts/{contract}
  static String contract(int contractId) {
    return '/contracts/$contractId';
  }

  /// POST /contracts/{contract}/accept
  static String acceptContract(int contractId) {
    return '/contracts/$contractId/accept';
  }

  /// POST /contracts/{contract}/reject
  static String rejectContract(int contractId) {
    return '/contracts/$contractId/reject';
  }

  /// POST /contracts/{contract}/start-work
  static String startContractWork(int contractId) {
    return '/contracts/$contractId/start-work';
  }

  /// GET /contracts/{contract}/location
  static String contractLocation(int contractId) {
    return '/contracts/$contractId/location';
  }

  /// GET  /contracts/{contract}/submissions
  /// POST /contracts/{contract}/submissions
  static String contractSubmissions(int contractId) {
    return '/contracts/$contractId/submissions';
  }

  /// GET /contracts/{contract}/submissions/{submission}
  static String contractSubmission(
      int contractId,
      int submissionId,
      ) {
    return '/contracts/$contractId/submissions/$submissionId';
  }

  /// POST /contracts/{contract}/reviews
  static String contractReview(int contractId) {
    return '/contracts/$contractId/reviews';
  }

  // ==========================================================================
  // PILOT WALLET & WITHDRAWALS (API November 2026)
  // ==========================================================================
  static const String pilotWallet = '/pilot/wallet';
  static const String pilotWalletTransactions = '/pilot/wallet/transactions';
  static const String pilotWithdrawals = '/pilot/wallet/withdrawals';
  static const String pilotWithdrawalMethods = '/pilot/wallet/withdrawal-methods';
  static const String pilotPayoutAccounts = '/pilot/payout-accounts';
  static String cancelPilotWithdrawal(int id) =>
      '/pilot/wallet/withdrawals/$id/cancel';
  static String pilotPayoutAccount(int id) => '/pilot/payout-accounts/$id';

  // Admin financial withdrawal queue; decisions are always server-side.
  static const String adminWalletWithdrawals = '/admin/wallet/withdrawals';
  static String adminWalletWithdrawal(int id) => '/admin/wallet/withdrawals/$id';
  static String approveAdminWithdrawal(int id) => '/admin/wallet/withdrawals/$id/approve';
  static String rejectAdminWithdrawal(int id) => '/admin/wallet/withdrawals/$id/reject';
  static String paidAdminWithdrawal(int id) => '/admin/wallet/withdrawals/$id/mark-paid';
  static String reverseAdminWithdrawal(int id) => '/admin/wallet/withdrawals/$id/reverse';

  // Admin financial reconciliation and configuration (API changelog 10–14).
  static String adminFinancePayment(int id) => '/admin/payments/$id';
  static String adminFinanceContract(int id) => '/admin/contracts/$id';
  static String adminContractLedger(int id) => '/admin/contracts/$id/ledger';
  static String adminContractDispute(int id) => '/admin/contracts/$id/dispute';
  static String adminResolveDispute(int id) => '/admin/contracts/$id/dispute/resolve';
  static String adminContractAdjudications(int id) => '/admin/contracts/$id/adjudications';
  static String adminExecuteAdjudication(int id) => '/admin/adjudications/$id/execute';
  static String adminReleaseAdjudication(int id) => '/admin/adjudications/$id/release';
  static String adminPaymentClawback(int id) => '/admin/payments/$id/clawback';
  static String adminPaymentRefund(int id) => '/admin/payments/$id/refund';
  static String adminRefundSubscription(int id) => '/admin/subscriptions/$id/refund';
  static const String adminWithdrawalMethods = '/admin/withdrawal-methods';
  static const String adminWithdrawalMethodTypes = '/admin/withdrawal-methods/types';
  static const String adminWithdrawalMethodCountries = '/admin/withdrawal-methods/countries';
  static String adminWithdrawalMethod(int id) => '/admin/withdrawal-methods/$id';
  static String adminDeactivateWithdrawalMethod(int id) => '/admin/withdrawal-methods/$id/deactivate';
  static const String adminPaymentProviders = '/admin/payment-providers';
  static String adminDeactivatePaymentProvider(int id) => '/admin/payment-providers/$id/deactivate';
  static const String adminFeePolicies = '/admin/fee-policies';
  static String adminPaymentProvider(int id) => '/admin/payment-providers/$id';
  static String adminFeePolicy(int id) => '/admin/fee-policies/$id';
  static String adminFeePolicyVersions(int id) => '/admin/fee-policies/$id/versions';
  static String adminActivateFeePolicy(int id) => '/admin/fee-policies/$id/activate';
  static String adminDeactivateFeePolicy(int id) => '/admin/fee-policies/$id/deactivate';

  // Platform administration (document (6).json, December 2026).
  static const String adminStatistics = '/admin/statistics';
  static const String adminAllJobPostings = '/admin/job-postings';
  static const String adminAllApplications = '/admin/applications';
  static const String adminAllReviews = '/admin/reviews';
  static String adminHideReview(int id) => '/admin/reviews/$id/hide';
  static String adminUnhideReview(int id) => '/admin/reviews/$id/unhide';
  static const String adminSubscriptionPlans = '/admin/subscription-plans';
  static String adminSubscriptionPlan(int id) => '/admin/subscription-plans/$id';
  static String adminSyncSubscriptionPlan(int id) => '/admin/subscription-plans/$id/sync';

  // ==========================================================================
  // COMPANY CONTRACTS
  // ==========================================================================

  /// GET /company/contracts
  static const String companyContracts =
      '/company/contracts';

  /// GET /company/contracts/{contract}
  static String companyContract(int contractId) {
    return '/company/contracts/$contractId';
  }

  /// POST /company/contracts/{contract}/fund
  // Phase 4+: quote -> fund(method: redirect) -> Stripe -> authoritative status.
  static String quoteCompanyContract(int id) => '/company/contracts/$id/quote';
  static String collectCompanyContract(int id) => '/company/contracts/$id/collect';
  static String collectionStatus(int id, int attempt) => '/company/contracts/$id/collect/$attempt';
  static String collectionAttempts(int id) => '/company/contracts/$id/collect';

  static String fundCompanyContract(int contractId) {
    return '/company/contracts/$contractId/fund';
  }

  /// POST /company/contracts/{contract}/cancel
  static String cancelCompanyContract(int contractId) {
    return '/company/contracts/$contractId/cancel';
  }

  /// POST /company/contracts/{contract}/terminate
  static String terminateCompanyContract(int contractId) {
    return '/company/contracts/$contractId/terminate';
  }

  /// GET /company/contracts/{contract}/location
  /// PUT /company/contracts/{contract}/location
  static String companyContractLocation(int contractId) {
    return '/company/contracts/$contractId/location';
  }

  /// GET /company/contracts/{contract}/submissions
  static String companyContractSubmissions(
      int contractId,
      ) {
    return '/company/contracts/$contractId/submissions';
  }

  /// GET /company/contracts/{contract}/submissions/{submission}
  static String companyContractSubmission(
      int contractId,
      int submissionId,
      ) {
    return '/company/contracts/$contractId/submissions/$submissionId';
  }

  /// POST /company/contracts/{contract}/submissions/{submission}/approve
  static String approveCompanyContractSubmission(
      int contractId,
      int submissionId,
      ) {
    return '/company/contracts/$contractId/submissions/$submissionId/approve';
  }

  /// POST /company/contracts/{contract}/submissions/{submission}/request-revision
  static String requestRevisionCompanyContractSubmission(
      int contractId,
      int submissionId,
      ) {
    return '/company/contracts/$contractId/submissions/$submissionId/request-revision';
  }

  /// POST /company/contracts/{contract}/reviews
  static String companyContractReview(int contractId) {
    return '/company/contracts/$contractId/reviews';
  }

  // ==========================================================================
  // REVIEWS - PHASE 4
  // ==========================================================================

  /// GET /pilots/{pilotProfile}/reviews
  static String pilotReviews(int pilotProfileId) {
    return '/pilots/$pilotProfileId/reviews';
  }

  /// GET /companies/{companyProfile}/reviews
  static String companyReviews(int companyProfileId) {
    return '/companies/$companyProfileId/reviews';
  }

  // ==========================================================================
  // PAYMENTS
  // ==========================================================================

  /// GET /payments
  static const String payments = '/payments';

  /// GET /payments/{payment}
  static String payment(int paymentId) {
    return '/payments/$paymentId';
  }

  /// GET /company/payments
  static const String companyPayments =
      '/company/payments';

  /// GET /company/payments/{payment}
  static String companyPayment(int paymentId) {
    return '/company/payments/$paymentId';
  }

  // ==========================================================================
  // SUBSCRIPTIONS
  // ==========================================================================

  /// GET /subscription-plans
  static const String subscriptionPlans =
      '/subscription-plans';

  /// GET /subscription
  static const String currentSubscription =
      '/subscription';

  /// POST /subscriptions
  static const String subscriptions =
      '/subscriptions';

  /// POST /subscriptions/{subscription}/cancel
  static String cancelSubscription(
      int subscriptionId,
      ) {
    return '/subscriptions/$subscriptionId/cancel';
  }

  /// POST /subscriptions/{subscription}/change-plan
  static String changeSubscriptionPlan(
      int subscriptionId,
      ) {
    return '/subscriptions/$subscriptionId/change-plan';
  }

  /// GET /subscriptions/history
  static const String subscriptionHistory =
      '/subscriptions/history';

  /// GET /subscription-payments
  static const String subscriptionPayments =
      '/subscription-payments';

  // ==========================================================================
  // ADMIN
  // ==========================================================================

  static const String adminPendingPilots =
      '/admin/pilots/pending';

  static const String adminPendingCompanies =
      '/admin/companies/pending';

  /// GET /admin/companies
  /// Supports: search, status, per_page, page
  static const String adminCompanies =
      '/admin/companies';

  /// GET /admin/users?role=pilot|company&per_page=&page=
  /// Complete account directory (also includes non-pending users).
  static const String adminUsers = '/admin/users';

  // ==========================================================================
  // ADMIN - VERIFICATION ACTIONS
  // ==========================================================================

  static String adminApproveUser(int userId) {
    return '/admin/users/$userId/approve';
  }

  static String adminRejectUser(int userId) {
    return '/admin/users/$userId/reject';
  }

  static String adminSuspendUser(int userId) {
    return '/admin/users/$userId/suspend';
  }

  static String adminReactivateUser(int userId) {
    return '/admin/users/$userId/reactivate';
  }

  static String adminVerificationHistory(
      int userId,
      ) {
    return '/admin/users/$userId/verification-history';
  }

  // ==========================================================================
  // PILOT LICENSES
  // ==========================================================================

  static const String pilotLicenses =
      '/pilot-licenses';

  static String pilotLicense(int licenseId) {
    return '/pilot-licenses/$licenseId';
  }

  // ==========================================================================
  // DASHBOARDS
  // ==========================================================================

  static const String pilotDashboard =
      '/dashboard';

  static const String companyDashboard =
      '/company/dashboard';
}
