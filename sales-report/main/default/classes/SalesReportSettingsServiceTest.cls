@IsTest
private class SalesReportSettingsServiceTest {
  @IsTest
  static void defaultsWhenNoSettingsRecord() {
    Test.startTest();
    String channelId = SalesReportSettingsService.lineLoginChannelId();
    String liffId = SalesReportSettingsService.liffId();
    String level = SalesReportSettingsService.logLevel();
    Test.stopTest();

    Assert.isNull(channelId, 'Channel ID has no default');
    Assert.isNull(liffId, 'LIFF ID has no default');
    Assert.areEqual(
      SalesReportSettingsService.DEFAULT_LOG_LEVEL,
      level,
      'Default log level'
    );
    Assert.areEqual(
      SalesReportSettingsService.DEFAULT_JWT_CERTIFICATE,
      SalesReportSettingsService.jwtCertificateName(),
      'Default certificate'
    );
    Assert.isFalse(
      SalesReportSettingsService.attachmentsEnabled(),
      'Attachments off by default'
    );
  }

  @IsTest
  static void readsOrgDefaults() {
    SalesReportTestFactory.settings(' info ');

    Assert.areEqual(
      SalesReportTestFactory.CHANNEL_ID,
      SalesReportSettingsService.lineLoginChannelId(),
      'Channel ID'
    );
    Assert.areEqual(
      SalesReportTestFactory.LIFF_ID,
      SalesReportSettingsService.liffId(),
      'LIFF ID'
    );
    Assert.areEqual(
      'INFO',
      SalesReportSettingsService.logLevel(),
      'Level is trimmed and upper-cased'
    );
  }

  @IsTest
  static void blankValuesAreTreatedAsMissing() {
    SalesReportTestFactory.settings(
      new Map<String, Object>{ 'Line_Login_Channel_Id__c' => '   ' }
    );

    Assert.isNull(
      SalesReportSettingsService.lineLoginChannelId(),
      'Blank channel ID is missing'
    );
  }

  @IsTest
  static void fixedValues() {
    Assert.areEqual(5, SalesReportSettingsService.linkCodeTtlMinutes(), 'TTL');
    Assert.areEqual(
      2,
      SalesReportSettingsService.accountSearchMinChars(),
      'Min chars'
    );
    Assert.areEqual(
      10,
      SalesReportSettingsService.accountSearchMaxResults(),
      'Max results'
    );
    Assert.areEqual(
      5,
      SalesReportSettingsService.attachmentMaxFiles(),
      'Files'
    );
    Assert.areEqual(4, SalesReportSettingsService.attachmentMaxSizeMb(), 'MB');
    Assert.areEqual(
      new List<String>{ 'jpg', 'jpeg', 'png', 'pdf' },
      SalesReportSettingsService.attachmentFileTypes(),
      'Types'
    );
    Assert.areEqual(
      60,
      SalesReportSettingsService.rateLimitPerMinute(),
      'Rate'
    );
  }

  @IsTest
  static void retentionFollowsSettingsWithinBounds() {
    Assert.areEqual(
      SalesReportSettingsService.DEFAULT_LOG_RETENTION_DAYS,
      SalesReportSettingsService.logRetentionDays(),
      'Default retention'
    );
    SalesReportTestFactory.settings(
      new Map<String, Object>{ 'Log_Retention_Days__c' => 999 }
    );
    Assert.areEqual(
      SalesReportSettingsService.MAX_LOG_RETENTION_DAYS,
      SalesReportSettingsService.logRetentionDays(),
      'Capped'
    );
  }

  @IsTest
  static void reloginDaysFollowSettingsWithinBounds() {
    Assert.areEqual(
      SalesReportSettingsService.DEFAULT_RELOGIN_DAYS,
      SalesReportSettingsService.reloginDays(),
      'Default 30 days'
    );
    SalesReport_Setting__mdt settings = SalesReportTestFactory.settings(
      new Map<String, Object>{ 'Relogin_Days__c' => 7 }
    );
    Assert.areEqual(7, SalesReportSettingsService.reloginDays(), 'Set');
    settings.Relogin_Days__c = 999;
    Assert.areEqual(
      SalesReportSettingsService.MAX_RELOGIN_DAYS,
      SalesReportSettingsService.reloginDays(),
      'Capped'
    );
  }
}
