/**
 * Optional features per rep (TerraSky review G1, D-59). Update Opportunity, and Opportunities under Log Activity's
 * "Related To", are an add-on: they are offered only to reps who can read Opportunity. Platform licences (e.g.
 * Platform Starter) cannot, so those reps get Log Activity linked to the Account only and never see Update
 * Opportunity. Log Activity itself never needs Opportunity.
 *
 * The check reads the rep's object permissions (profile and permission sets, unexpired assignments) in system mode:
 * no callout and no API call. `without sharing` with explicit SYSTEM_MODE (DATA-DICTIONARY §5.3): the Site guest
 * cannot read another user's permission set assignments itself.
 */
public without sharing class SalesReportFeatureService {
  private static final Map<Id, Boolean> opportunityByUser = new Map<Id, Boolean>();

  /** Tests set this instead of the permission check (test reps get a Platform profile without Opportunity). */
  @TestVisible
  private static Boolean testOpportunityEnabled;

  /** True when the user can read Opportunity; false for no user. Cached per transaction. */
  public static Boolean opportunityEnabled(Id userId) {
    if (Test.isRunningTest() && testOpportunityEnabled != null) {
      return testOpportunityEnabled;
    }
    if (userId == null) {
      return false;
    }
    if (!opportunityByUser.containsKey(userId)) {
      Datetime now = Datetime.now();
      opportunityByUser.put(
        userId,
        ![
            SELECT Id
            FROM ObjectPermissions
            WHERE
              SobjectType = 'Opportunity'
              AND PermissionsRead = TRUE
              AND ParentId IN (
                SELECT PermissionSetId
                FROM PermissionSetAssignment
                WHERE
                  AssigneeId = :userId
                  AND (ExpirationDate = NULL
                  OR ExpirationDate > :now)
              )
            WITH SYSTEM_MODE
            LIMIT 1
          ]
          .isEmpty()
      );
    }
    return opportunityByUser.get(userId);
  }

  /** NO_ACCESS (403, "ask your administrator" in LINE) when the rep cannot use Update Opportunity. */
  public static void requireOpportunity(Id userId) {
    if (!opportunityEnabled(userId)) {
      throw SalesReportException.of(
        SalesReportException.NO_ACCESS,
        403,
        'Update Opportunity is not available: the linked Salesforce user cannot read Opportunity (e.g. a Platform licence).'
      );
    }
  }
}
