@IsTest
private class SalesReportFeatureServiceTest {
  @IsTest
  static void followsTheUsersOpportunityAccess() {
    User rep = SalesReportTestFactory.rep('feat', true);
    Id profileId = [SELECT ProfileId FROM User WHERE Id = :rep.Id].ProfileId;
    // Sales Report User grants no object access, so the rep's profile decides.
    Boolean expected =
      [
        SELECT COUNT()
        FROM ObjectPermissions
        WHERE
          SobjectType = 'Opportunity'
          AND PermissionsRead = TRUE
          AND Parent.ProfileId = :profileId
      ] > 0;

    Assert.areEqual(
      expected,
      SalesReportFeatureService.opportunityEnabled(rep.Id),
      'Rep'
    );
    Assert.areEqual(
      expected,
      SalesReportFeatureService.opportunityEnabled(rep.Id),
      'Cached'
    );
    Assert.isFalse(
      SalesReportFeatureService.opportunityEnabled(null),
      'No user'
    );
  }

  @IsTest
  static void requireOpportunityRefusesWithNoAccess() {
    SalesReportFeatureService.testOpportunityEnabled = false;
    try {
      SalesReportFeatureService.requireOpportunity(UserInfo.getUserId());
      Assert.fail('Expected NO_ACCESS');
    } catch (SalesReportException e) {
      Assert.areEqual(SalesReportException.NO_ACCESS, e.code, 'Code');
      Assert.areEqual(403, e.statusCode, 'Status');
    }
    SalesReportFeatureService.testOpportunityEnabled = true;
    SalesReportFeatureService.requireOpportunity(UserInfo.getUserId());
  }
}
