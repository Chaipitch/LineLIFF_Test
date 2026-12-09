@IsTest
private class SalesReportCleanupServiceTest {
  @IsTest
  static void deletesOnlyExpiredAndOldRows() {
    Datetime now = Datetime.now();
    Database.insert(
      new List<SObject>{
        new SalesReport_Link_Code__c(
          Code_Hash__c = 'a'.repeat(64),
          Line_User_Id__c = SalesReportTestFactory.LINE_USER_ID,
          Expires_At__c = now.addDays(-2)
        ),
        new SalesReport_Link_Code__c(
          Code_Hash__c = 'b'.repeat(64),
          Line_User_Id__c = SalesReportTestFactory.LINE_USER_ID,
          Expires_At__c = now.addMinutes(-5)
        )
      },
      AccessLevel.SYSTEM_MODE
    );
    List<SalesReport_Log__c> logs = new List<SalesReport_Log__c>{
      new SalesReport_Log__c(Level__c = 'WARN', Source__c = 'old'),
      new SalesReport_Log__c(Level__c = 'WARN', Source__c = 'new')
    };
    Database.insert(logs, AccessLevel.SYSTEM_MODE);
    Test.setCreatedDate(
      logs[0].Id,
      now.addDays(-SalesReportSettingsService.logRetentionDays() - 1)
    );

    Test.startTest();
    Map<String, Integer> deleted = new SalesReportCleanupService().run();
    Test.stopTest();

    Assert.areEqual(1, deleted.get('linkCodes'), 'Expired code');
    Assert.areEqual(1, deleted.get('logs'), 'Old log');
    Assert.isFalse(
      deleted.containsKey('rateLimits'),
      'Counters are in the cache'
    );
    Assert.areEqual(
      'b'.repeat(64),
      [SELECT Code_Hash__c FROM SalesReport_Link_Code__c WITH SYSTEM_MODE]
      .Code_Hash__c,
      'Fresh code kept'
    );
    Assert.areEqual(
      1,
      [
        SELECT COUNT()
        FROM SalesReport_Log__c
        WHERE Source__c = 'new'
        WITH SYSTEM_MODE
      ],
      'New log kept'
    );
  }

  @IsTest
  static void schedulesNightlyAndRunsAsJob() {
    Test.startTest();
    String jobId = SalesReportCleanupService.schedule(
      SalesReportCleanupService.JOB_NAME + ' (test)'
    );
    Test.stopTest();

    CronTrigger job = [
      SELECT CronExpression, CronJobDetail.Name
      FROM CronTrigger
      WHERE Id = :jobId
    ];
    Assert.areEqual(SalesReportCleanupService.CRON, job.CronExpression, 'Cron');
    Assert.areEqual(
      SalesReportCleanupService.JOB_NAME + ' (test)',
      job.CronJobDetail.Name,
      'Name'
    );
  }

  @IsTest
  static void nothingToDeleteIsFine() {
    Map<String, Integer> deleted = new SalesReportCleanupService().run();
    Assert.areEqual(0, deleted.get('linkCodes'), 'Codes');
    Assert.areEqual(0, deleted.get('logs'), 'Logs');
    Assert.areEqual(0, deleted.get('linksEnded'), 'Links');
    Assert.areEqual(
      3,
      deleted.size(),
      'Links, codes and logs (counters expire in the cache)'
    );
  }

  @IsTest
  static void endsLinksOfUsersWhoLostAccess() {
    User ok = SalesReportTestFactory.rep('ok', true);
    User none = SalesReportTestFactory.rep('none', false);
    User gone = SalesReportTestFactory.rep('gone', true);
    SalesReport_Line_Link__c keep = SalesReportTestFactory.link(
      'U' + '1'.repeat(32),
      ok.Id,
      SalesReportLinkService.STATUS_ACTIVE
    );
    SalesReport_Line_Link__c noAccess = SalesReportTestFactory.link(
      'U' + '2'.repeat(32),
      none.Id,
      SalesReportLinkService.STATUS_ACTIVE
    );
    SalesReport_Line_Link__c deactivated = SalesReportTestFactory.link(
      'U' + '3'.repeat(32),
      gone.Id,
      SalesReportLinkService.STATUS_ACTIVE
    );
    User old = SalesReportTestFactory.rep('old', true);
    SalesReport_Line_Link__c expired = SalesReportTestFactory.link(
      'U' + '4'.repeat(32),
      old.Id,
      SalesReportLinkService.STATUS_ACTIVE
    );
    Database.update(
      new SalesReport_Line_Link__c(
        Id = expired.Id,
        Linked_At__c = Datetime.now()
          .addDays(-SalesReportSettingsService.reloginDays() - 1)
      ),
      AccessLevel.SYSTEM_MODE
    );
    System.runAs(new User(Id = UserInfo.getUserId())) {
      update new User(Id = gone.Id, IsActive = false);
    }

    Test.startTest();
    Map<String, Integer> result = new SalesReportCleanupService().run();
    Test.stopTest();

    Assert.areEqual(3, result.get('linksEnded'), 'Three links ended');
    Map<Id, SalesReport_Line_Link__c> links = new Map<Id, SalesReport_Line_Link__c>(
      [
        SELECT Id, Status__c, Unlink_Reason__c, Active_Line_Key__c
        FROM SalesReport_Line_Link__c
        WITH SYSTEM_MODE
      ]
    );
    Assert.areEqual(
      SalesReportLinkService.STATUS_ACTIVE,
      links.get(keep.Id).Status__c,
      'Rep with access keeps the link'
    );
    Assert.areEqual(
      SalesReportLinkService.STATUS_UNLINKED,
      links.get(noAccess.Id).Status__c,
      'Ended automatically'
    );
    Assert.areEqual(
      SalesReportLinkService.REASON_ACCESS_REMOVED,
      links.get(noAccess.Id).Unlink_Reason__c,
      'Reason'
    );
    Assert.isNull(
      links.get(noAccess.Id).Active_Line_Key__c,
      'Key cleared by the trigger'
    );
    Assert.areEqual(
      SalesReportLinkService.REASON_DEACTIVATED,
      links.get(deactivated.Id).Unlink_Reason__c,
      'Deactivated'
    );
    Assert.areEqual(
      SalesReportLinkService.REASON_RELOGIN,
      links.get(expired.Id).Unlink_Reason__c,
      'Older than Re-login (days)'
    );
  }
}
