@IsTest
private class SalesReportSessionCalloutServiceTest {
  private static SalesReport_Line_Link__c activeLink(Id userId) {
    SalesReport_Line_Link__c link = SalesReportTestFactory.link(
      SalesReportTestFactory.LINE_USER_ID,
      userId,
      SalesReportLinkService.STATUS_ACTIVE
    );
    return [
      SELECT Id, Status__c, User__c, Linked_At__c
      FROM SalesReport_Line_Link__c
      WHERE Id = :link.Id
      WITH SYSTEM_MODE
    ];
  }

  private static void consumerKey() {
    SalesReportTestFactory.settings(
      new Map<String, Object>{ 'Eca_Consumer_Key__c' => 'test-consumer-key' }
    );
  }

  private static SalesReportException exchangeExpectingFailure(
    SalesReport_Line_Link__c link
  ) {
    try {
      new SalesReportSessionCalloutService().accessTokenFor(link);
    } catch (SalesReportException e) {
      return e;
    }
    Assert.fail('Expected a SalesReportException');
    return null;
  }

  private static Boolean runningUserIsAdmin() {
    return [
      SELECT PermissionsModifyAllData
      FROM Profile
      WHERE Id = :UserInfo.getProfileId()
    ]
    .PermissionsModifyAllData;
  }

  @IsTest
  static void missingConsumerKeyIsConfigError() {
    SalesReportTestFactory.settings();
    SalesReport_Line_Link__c link = activeLink(
      SalesReportTestFactory.rep('key', true).Id
    );
    SalesReportSessionCalloutService.testAccessToken = 'never-used';

    SalesReportException e = exchangeExpectingFailure(link);

    Assert.areEqual(
      SalesReportException.CONFIG_MISSING,
      e.code,
      'Consumer key required'
    );
    Assert.areEqual(503, e.statusCode, 'Status');
  }

  @IsTest
  static void repWithAccessGetsToken() {
    consumerKey();
    SalesReport_Line_Link__c link = activeLink(
      SalesReportTestFactory.rep('ok', true).Id
    );
    SalesReportSessionCalloutService.testAccessToken = 'session-token';

    String token = new SalesReportSessionCalloutService().accessTokenFor(link);

    Assert.areEqual('session-token', token, 'Token for the rep');
  }

  @IsTest
  static void missingOrEndedLinkIsNotLinked() {
    consumerKey();
    SalesReportSessionCalloutService.testAccessToken = 'never-used';
    SalesReport_Line_Link__c ended = new SalesReport_Line_Link__c(
      User__c = SalesReportTestFactory.rep('ended', true).Id,
      Status__c = SalesReportLinkService.STATUS_REVOKED
    );

    Assert.areEqual(
      SalesReportException.NOT_LINKED,
      exchangeExpectingFailure(null).code,
      'No link'
    );
    Assert.areEqual(
      SalesReportException.NOT_LINKED,
      exchangeExpectingFailure(ended).code,
      'Ended link'
    );
  }

  @IsTest
  static void repWithoutAccessPermissionIsRefused() {
    consumerKey();
    SalesReport_Line_Link__c link = activeLink(
      SalesReportTestFactory.rep('none', false).Id
    );
    SalesReportSessionCalloutService.testAccessToken = 'never-used';

    SalesReportException e = exchangeExpectingFailure(link);

    Assert.areEqual(
      SalesReportException.NOT_AUTHORIZED,
      e.code,
      'No Sales Report Access'
    );
    Assert.areEqual(403, e.statusCode, 'Status');
  }

  @IsTest
  static void inactiveRepIsNotLinked() {
    consumerKey();
    User rep = SalesReportTestFactory.rep('gone', true);
    SalesReport_Line_Link__c link = activeLink(rep.Id);
    System.runAs(new User(Id = UserInfo.getUserId())) {
      update new User(Id = rep.Id, IsActive = false);
    }
    SalesReportSessionCalloutService.testAccessToken = 'never-used';

    Assert.areEqual(
      SalesReportException.NOT_LINKED,
      exchangeExpectingFailure(link).code,
      'Deactivated user'
    );
  }

  @IsTest
  static void adminWithSalesReportAccessGetsSession() {
    // The test runs as an admin (deploy user); without one there is nothing to check here.
    if (!runningUserIsAdmin()) {
      return;
    }
    System.runAs(new User(Id = UserInfo.getUserId())) {
      Id ps = [SELECT Id FROM PermissionSet WHERE Name = 'SalesReport_User'].Id;
      if (
        [
          SELECT COUNT()
          FROM PermissionSetAssignment
          WHERE AssigneeId = :UserInfo.getUserId() AND PermissionSetId = :ps
        ] == 0
      ) {
        insert new PermissionSetAssignment(
          AssigneeId = UserInfo.getUserId(),
          PermissionSetId = ps
        );
      }
    }
    consumerKey();
    // Not inserted: the running user may hold a real active link in the org (unique Active User Key).
    SalesReport_Line_Link__c link = new SalesReport_Line_Link__c(
      User__c = UserInfo.getUserId(),
      Status__c = SalesReportLinkService.STATUS_ACTIVE,
      Linked_At__c = Datetime.now()
    );
    SalesReportSessionCalloutService.testAccessToken = 'session-token';

    Assert.isFalse(
      SalesReportSessionCalloutService.problems(
          new Set<Id>{ UserInfo.getUserId() }
        )
        .containsKey(UserInfo.getUserId()),
      'Admins are allowed (D-65)'
    );
    Assert.areEqual(
      'session-token',
      new SalesReportSessionCalloutService().accessTokenFor(link),
      'Admin gets a session'
    );
  }

  @IsTest
  static void problemsCoverManyUsersAtOnce() {
    User ok = SalesReportTestFactory.rep('ok', true);
    User none = SalesReportTestFactory.rep('none', false);
    User gone = SalesReportTestFactory.rep('gone', true);
    System.runAs(new User(Id = UserInfo.getUserId())) {
      update new User(Id = gone.Id, IsActive = false);
    }

    Map<Id, String> problems = SalesReportSessionCalloutService.problems(
      new Set<Id>{ ok.Id, none.Id, gone.Id }
    );

    Assert.isFalse(problems.containsKey(ok.Id), 'Rep with access passes');
    Assert.areEqual(
      SalesReportSessionCalloutService.PROBLEM_NO_ACCESS,
      problems.get(none.Id),
      'No permission'
    );
    Assert.areEqual(
      SalesReportSessionCalloutService.PROBLEM_INACTIVE,
      problems.get(gone.Id),
      'Inactive'
    );
    Assert.isTrue(
      SalesReportSessionCalloutService.problems(new Set<Id>()).isEmpty(),
      'Nothing to check'
    );
  }

  @IsTest
  static void unknownCertificateFailsCleanly() {
    SalesReportTestFactory.settings(
      new Map<String, Object>{
        'Eca_Consumer_Key__c' => 'test-consumer-key',
        'Jwt_Certificate_Name__c' => 'No_Such_Certificate_' +
        Crypto.getRandomInteger()
      }
    );
    SalesReport_Line_Link__c link = activeLink(
      SalesReportTestFactory.rep('cert', true).Id
    );
    Test.setMock(
      HttpCalloutMock.class,
      new SalesReportHttpMock(400, '{"error":"invalid_grant"}')
    );

    SalesReportException e = exchangeExpectingFailure(link);

    Assert.isTrue(
      e.code == SalesReportException.CONFIG_MISSING ||
        e.code == SalesReportException.NOT_AUTHORIZED,
      'Mapped to a known code: ' + e.code
    );
  }

  @IsTest
  static void audienceAndEndpointFollowTheOrg() {
    Boolean sandbox = [SELECT IsSandbox FROM Organization].IsSandbox;
    Assert.areEqual(
      sandbox
        ? SalesReportSessionCalloutService.SANDBOX_AUDIENCE
        : SalesReportSessionCalloutService.PRODUCTION_AUDIENCE,
      SalesReportSessionCalloutService.audience(),
      'Audience'
    );
    Assert.areEqual(
      URL.getOrgDomainUrl().toExternalForm() + '/services/oauth2/token',
      SalesReportSessionCalloutService.tokenEndpoint(),
      'Own My Domain'
    );
  }

  @IsTest
  static void expiredLinkIsNotLinked() {
    consumerKey();
    SalesReport_Line_Link__c link = activeLink(
      SalesReportTestFactory.rep('old', true).Id
    );
    link.Linked_At__c = Datetime.now()
      .addDays(-SalesReportSettingsService.reloginDays() - 1);
    SalesReportSessionCalloutService.testAccessToken = 'never-used';

    SalesReportException e = exchangeExpectingFailure(link);

    Assert.areEqual(SalesReportException.NOT_LINKED, e.code, 'Re-login');
    Assert.isTrue(e.getMessage().contains('Re-login'), e.getMessage());
  }
}
