/**
 * Option B (D-02): a short-lived Salesforce access token for the linked rep, via the OAuth 2.0 JWT bearer flow of the
 * External Client App SalesReport_App, signed with the certificate from settings. The token is used for the current
 * request only and never stored or logged (D-16).
 *
 * Session gate (TA review L4, L7, L8; D-57): this class is the only code that signs a JWT, and the signing is private.
 * Its one entry point, accessTokenFor(link), first checks on every request that
 * - the link is Active, belongs to a User and is younger than Re-login (days) (L6, D-58),
 * - the User is active,
 * - the User has the Sales Report Access custom permission (granted by Sales Report User), and
 * - the User has no admin-level permission (ADMIN_PERMISSIONS, from the profile or any permission set).
 * Only then is the JWT signed. Callers get the link from SalesReportLinkService.findActiveLink() with a verified LINE
 * user ID (SalesReportIdentityService), so no request value can choose the user.
 *
 * `without sharing` with explicit SYSTEM_MODE (DATA-DICTIONARY §5.3): the Site guest must read the rep's user,
 * permission set assignments and custom permission access, which it cannot see itself.
 */
public without sharing class SalesReportSessionCalloutService {
  @TestVisible
  static final String SANDBOX_AUDIENCE = 'https://test.salesforce.com';
  @TestVisible
  static final String PRODUCTION_AUDIENCE = 'https://login.salesforce.com';
  private static final Integer JWT_VALIDITY_SECONDS = 180;
  public static final String ACCESS_PERMISSION = 'SalesReport_Access';

  /** Why a user may not have a session (gate result per User Id; no entry = allowed). */
  public static final String PROBLEM_INACTIVE = 'INACTIVE';
  public static final String PROBLEM_NO_ACCESS = 'NO_ACCESS';
  public static final String PROBLEM_ADMIN = 'ADMIN';

  /** Users with any of these never get a session through LINE: one bug must not hand out admin access (L4). */
  @TestVisible
  static final List<String> ADMIN_PERMISSIONS = new List<String>{
    'PermissionsModifyAllData',
    'PermissionsViewAllData',
    'PermissionsCustomizeApplication',
    'PermissionsManageUsers',
    'PermissionsAuthorApex',
    'PermissionsModifyMetadata'
  };

  /** Tests set this instead of a real exchange (needs a certificate and an External Client App in the org). */
  @TestVisible
  private static String testAccessToken;

  /** Gate, then JWT exchange. NOT_LINKED for an ended link or inactive user; NOT_AUTHORIZED for no access or admin. */
  public String accessTokenFor(SalesReport_Line_Link__c link) {
    if (
      link == null ||
      link.User__c == null ||
      link.Status__c != SalesReportLinkService.STATUS_ACTIVE
    ) {
      throw SalesReportException.of(
        SalesReportException.NOT_LINKED,
        403,
        'This LINE account is not connected to Salesforce.'
      );
    }
    if (SalesReportLinkService.isExpired(link)) {
      throw SalesReportException.of(
        SalesReportException.NOT_LINKED,
        403,
        'The link is older than Re-login (days); the rep must log in to Salesforce again.'
      );
    }
    String problem = problems(new Set<Id>{ link.User__c }).get(link.User__c);
    if (problem == PROBLEM_INACTIVE) {
      throw SalesReportException.of(
        SalesReportException.NOT_LINKED,
        403,
        'The linked Salesforce user is not active.'
      );
    }
    if (problem == PROBLEM_NO_ACCESS) {
      throw SalesReportException.of(
        SalesReportException.NOT_AUTHORIZED,
        403,
        'The linked Salesforce user does not have the Sales Report Access permission (Sales Report User).'
      );
    }
    if (problem == PROBLEM_ADMIN) {
      throw SalesReportException.of(
        SalesReportException.NOT_AUTHORIZED,
        403,
        'The linked Salesforce user has admin-level permissions; Sales Report does not issue sessions for admins.'
      );
    }
    return exchange(
      [
        SELECT Username
        FROM User
        WHERE Id = :link.User__c
        WITH SYSTEM_MODE
        LIMIT 1
      ]
      .Username
    );
  }

  /**
   * The gate for many users at once (also used by the nightly cleanup): User Id → PROBLEM_* for every user who may
   * not have a session. Users missing from the result pass. 4–6 queries, no callouts, no DML.
   */
  public static Map<Id, String> problems(Set<Id> userIds) {
    Map<Id, String> result = new Map<Id, String>();
    if (userIds == null || userIds.isEmpty()) {
      return result;
    }
    Set<Id> active = new Set<Id>();
    for (User u : [
      SELECT Id
      FROM User
      WHERE Id IN :userIds AND IsActive = TRUE
      WITH SYSTEM_MODE
    ]) {
      active.add(u.Id);
    }
    for (Id userId : userIds) {
      if (!active.contains(userId)) {
        result.put(userId, PROBLEM_INACTIVE);
      }
    }
    if (active.isEmpty()) {
      return result;
    }

    Set<Id> withAccess = usersWithAccess(active);
    Set<Id> admins = adminUsers(active);
    for (Id userId : active) {
      if (admins.contains(userId)) {
        result.put(userId, PROBLEM_ADMIN);
      } else if (!withAccess.contains(userId)) {
        result.put(userId, PROBLEM_NO_ACCESS);
      }
    }
    return result;
  }

  /** Users granted Sales Report Access by an unexpired permission set or permission set group assignment. */
  private static Set<Id> usersWithAccess(Set<Id> userIds) {
    Set<Id> users = new Set<Id>();
    List<CustomPermission> permissions = [
      SELECT Id
      FROM CustomPermission
      WHERE DeveloperName = :ACCESS_PERMISSION AND NamespacePrefix = NULL
      WITH SYSTEM_MODE
      LIMIT 1
    ];
    if (permissions.isEmpty()) {
      return users;
    }
    Set<Id> permissionSetIds = new Set<Id>();
    for (SetupEntityAccess access : [
      SELECT ParentId
      FROM SetupEntityAccess
      WHERE SetupEntityId = :permissions[0].Id
      WITH SYSTEM_MODE
    ]) {
      permissionSetIds.add(access.ParentId);
    }
    if (permissionSetIds.isEmpty()) {
      return users;
    }
    Set<Id> groupIds = new Set<Id>();
    for (PermissionSetGroupComponent component : [
      SELECT PermissionSetGroupId
      FROM PermissionSetGroupComponent
      WHERE PermissionSetId IN :permissionSetIds
      WITH SYSTEM_MODE
    ]) {
      groupIds.add(component.PermissionSetGroupId);
    }
    Datetime now = Datetime.now();
    for (PermissionSetAssignment assignment : [
      SELECT AssigneeId
      FROM PermissionSetAssignment
      WHERE
        AssigneeId IN :userIds
        AND (PermissionSetId IN :permissionSetIds
        OR PermissionSetGroupId IN :groupIds)
        AND (ExpirationDate = NULL
        OR ExpirationDate > :now)
      WITH SYSTEM_MODE
    ]) {
      users.add(assignment.AssigneeId);
    }
    return users;
  }

  /** Users with an admin-level permission. Every profile is a permission set too, so profiles are included. */
  private static Set<Id> adminUsers(Set<Id> userIds) {
    List<String> conditions = new List<String>();
    for (String field : ADMIN_PERMISSIONS) {
      conditions.add('PermissionSet.' + field + ' = TRUE');
    }
    Set<Id> users = new Set<Id>();
    List<SObject> rows = Database.queryWithBinds(
      'SELECT AssigneeId FROM PermissionSetAssignment WHERE AssigneeId IN :userIds AND (' +
        String.join(conditions, ' OR ') +
        ')',
      new Map<String, Object>{ 'userIds' => userIds },
      AccessLevel.SYSTEM_MODE
    );
    for (SObject row : rows) {
      users.add((Id) row.get('AssigneeId'));
    }
    return users;
  }

  /** Private: only accessTokenFor(link) reaches the signing, after the gate (L8). */
  private String exchange(String username) {
    String consumerKey = SalesReportSettingsService.ecaConsumerKey();
    if (consumerKey == null) {
      throw SalesReportException.of(
        SalesReportException.CONFIG_MISSING,
        503,
        'Sales Report Settings: ECA Consumer Key is not set.'
      );
    }
    if (Test.isRunningTest() && testAccessToken != null) {
      return testAccessToken;
    }

    Auth.JWTBearerTokenExchange exchange;
    try {
      Auth.JWT jwt = new Auth.JWT();
      jwt.setSub(username);
      jwt.setAud(audience());
      jwt.setIss(consumerKey);
      jwt.setValidityLength(JWT_VALIDITY_SECONDS);
      Auth.JWS jws = new Auth.JWS(
        jwt,
        SalesReportSettingsService.jwtCertificateName()
      );
      exchange = new Auth.JWTBearerTokenExchange(tokenEndpoint(), jws);
    } catch (Exception e) {
      throw SalesReportException.of(
        SalesReportException.CONFIG_MISSING,
        503,
        'Could not sign the JWT (certificate ' +
          SalesReportSettingsService.jwtCertificateName() +
          '): ' +
          e.getMessage()
      );
    }
    try {
      return exchange.getAccessToken();
    } catch (Exception e) {
      throw SalesReportException.of(
        SalesReportException.NOT_AUTHORIZED,
        403,
        'Salesforce refused a session for this user (is the user active and assigned Sales Report User?): ' +
        e.getMessage()
      );
    }
  }

  @TestVisible
  static String audience() {
    Boolean sandbox = [
      SELECT IsSandbox
      FROM Organization
      WITH SYSTEM_MODE
      LIMIT 1
    ]
    .IsSandbox;
    return sandbox ? SANDBOX_AUDIENCE : PRODUCTION_AUDIENCE;
  }

  @TestVisible
  static String tokenEndpoint() {
    return URL.getOrgDomainUrl().toExternalForm() + '/services/oauth2/token';
  }
}
