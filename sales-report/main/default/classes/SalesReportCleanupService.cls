/**
 * Nightly housekeeping (L7), scheduled with schedule(): ends Active links whose User may no longer have a session
 * (deactivated, lost Sales Report Access, or now an admin: the same gate as every request, TA review L7, D-57) or
 * that are older than Re-login (days) (L6, D-58),
 * deletes one-time link codes a day after they expired, logs older than Log Retention (days). Up to MAX_ROWS rows of each kind per run (rate-limit counters live in Platform
 * Cache and expire on their own, D-51);
 * anything left over goes the next night.
 *
 * `without sharing` with explicit SYSTEM_MODE (DATA-DICTIONARY §5.3): these rows are owned by the Site guest / default
 * record owner and must be removed whoever runs the job.
 */
public without sharing class SalesReportCleanupService implements Schedulable {
  public static final String JOB_NAME = 'Sales Report cleanup';
  /** Every day at 02:00 in the time zone of the user who schedules it. */
  public static final String CRON = '0 0 2 * * ?';
  @TestVisible
  static final Integer MAX_ROWS = 3000;
  private static final String SOURCE = 'SalesReportCleanupService';

  public static String schedule() {
    return schedule(JOB_NAME);
  }

  /** Job names are unique per org; tests use their own so they don't clash with the real nightly job. */
  @TestVisible
  static String schedule(String jobName) {
    return System.schedule(jobName, CRON, new SalesReportCleanupService());
  }

  public void execute(SchedulableContext context) {
    run();
  }

  /** Returns the number of rows deleted per kind. */
  public Map<String, Integer> run() {
    Datetime dayAgo = Datetime.now().addDays(-1);
    Datetime logCutoff = Datetime.now()
      .addDays(-SalesReportSettingsService.logRetentionDays());
    Map<String, Integer> deleted = new Map<String, Integer>{
      'linksEnded' => endLinksWithoutAccess(),
      'linkCodes' => remove(
        [
          SELECT Id
          FROM SalesReport_Link_Code__c
          WHERE Expires_At__c < :dayAgo
          WITH SYSTEM_MODE
          LIMIT :MAX_ROWS
        ]
      ),
      'logs' => remove(
        [
          SELECT Id
          FROM SalesReport_Log__c
          WHERE CreatedDate < :logCutoff
          WITH SYSTEM_MODE
          LIMIT :MAX_ROWS
        ]
      )
    };
    SalesReportLogService.info(SOURCE, 'Deleted ' + JSON.serialize(deleted));
    SalesReportLogService.flush();
    return deleted;
  }

  /** Status Unlinked (ended automatically, TA review G2), with the reason; the trigger clears the active keys. */
  @TestVisible
  static Integer endLinksWithoutAccess() {
    List<SalesReport_Line_Link__c> links = [
      SELECT Id, User__c, Linked_At__c
      FROM SalesReport_Line_Link__c
      WHERE Status__c = :SalesReportLinkService.STATUS_ACTIVE
      WITH SYSTEM_MODE
      ORDER BY Linked_At__c
      LIMIT :MAX_ROWS
    ];
    Set<Id> userIds = new Set<Id>();
    for (SalesReport_Line_Link__c link : links) {
      if (link.User__c != null) {
        userIds.add(link.User__c);
      }
    }
    Map<Id, String> problems = SalesReportSessionCalloutService.problems(
      userIds
    );
    List<SalesReport_Line_Link__c> ended = new List<SalesReport_Line_Link__c>();
    for (SalesReport_Line_Link__c link : links) {
      String problem = link.User__c == null
        ? SalesReportSessionCalloutService.PROBLEM_INACTIVE
        : problems.get(link.User__c);
      if (problem == null && SalesReportLinkService.isExpired(link)) {
        problem = SalesReportLinkService.REASON_RELOGIN;
      }
      if (problem == null) {
        continue;
      }
      ended.add(
        new SalesReport_Line_Link__c(
          Id = link.Id,
          Status__c = SalesReportLinkService.STATUS_UNLINKED,
          Unlinked_At__c = Datetime.now(),
          Unlink_Reason__c = problem ==
            SalesReportSessionCalloutService.PROBLEM_INACTIVE
            ? SalesReportLinkService.REASON_DEACTIVATED
            : problem == SalesReportLinkService.REASON_RELOGIN
                ? SalesReportLinkService.REASON_RELOGIN
                : SalesReportLinkService.REASON_ACCESS_REMOVED
        )
      );
    }
    Integer count = 0;
    List<Database.SaveResult> results = Database.update(
      ended,
      false,
      AccessLevel.SYSTEM_MODE
    );
    for (Integer i = 0; i < results.size(); i++) {
      if (results[i].isSuccess()) {
        count++;
      } else {
        SalesReportLogService.warn(
          SOURCE,
          'Could not end link ' + ended[i].Id + ': ' + results[i].getErrors()
        );
      }
    }
    return count;
  }

  private static Integer remove(List<SObject> rows) {
    if (rows.isEmpty()) {
      return 0;
    }
    List<Id> deletedIds = new List<Id>();
    for (
      Database.DeleteResult result : Database.delete(
        rows,
        false,
        AccessLevel.SYSTEM_MODE
      )
    ) {
      if (result.isSuccess()) {
        deletedIds.add(result.getId());
      }
    }
    // Temporary rows: keep them out of the Recycle Bin (it counts against data storage for 15 days).
    if (!deletedIds.isEmpty()) {
      Database.emptyRecycleBin(deletedIds);
    }
    return deletedIds.size();
  }
}
