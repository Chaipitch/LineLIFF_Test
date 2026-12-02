/**
 * Test data for Sales Report tests. Fake values only.
 */
@IsTest
public with sharing class SalesReportTestFactory {
  public static final String CHANNEL_ID = '1234567890';
  public static final String LIFF_ID = '1234567890-AbCdEfGh';
  public static final String LINE_USER_ID = 'U0123456789abcdef0123456789abcdef';
  public static final String DISPLAY_NAME = 'Test Rep';
  public static final String ID_TOKEN = 'header.payload.signature';

  /** The settings the code reads in this test (custom metadata in memory, D-61); change its fields directly. */
  public static SalesReport_Setting__mdt settings(String logLevel) {
    SalesReport_Setting__mdt s = new SalesReport_Setting__mdt(
      Line_Login_Channel_Id__c = CHANNEL_ID,
      Liff_Id__c = LIFF_ID,
      Log_Level__c = logLevel
    );
    SalesReportSettingsService.cached = s;
    return s;
  }

  /** Only the given fields set (others blank, as with no record). */
  public static SalesReport_Setting__mdt settings(Map<String, Object> values) {
    SalesReport_Setting__mdt s = new SalesReport_Setting__mdt();
    for (String field : values.keySet()) {
      s.put(field, values.get(field));
    }
    SalesReportSettingsService.cached = s;
    return s;
  }

  public static SalesReport_Setting__mdt settings() {
    return settings('DEBUG');
  }

  /** Verify-endpoint success body; expiry in seconds from now (negative = already expired). */
  public static String verifyBody(
    String aud,
    String iss,
    Integer expiresInSeconds
  ) {
    Long now = Datetime.now().getTime() / 1000;
    return JSON.serialize(
      new Map<String, Object>{
        'iss' => iss,
        'sub' => LINE_USER_ID,
        'aud' => aud,
        'exp' => now + expiresInSeconds,
        'iat' => now - 60,
        'name' => DISPLAY_NAME,
        'picture' => 'https://profile.line-scdn.net/test'
      }
    );
  }

  public static String verifyBody() {
    return verifyBody(CHANNEL_ID, 'https://access.line.me', 3600);
  }

  public static String lineError(String description) {
    return JSON.serialize(
      new Map<String, Object>{
        'error' => 'invalid_request',
        'error_description' => description
      }
    );
  }

  public static RestRequest restRequest(String headerName, String token) {
    RestRequest req = new RestRequest();
    req.httpMethod = 'GET';
    req.requestURI = '/salesreport/v1/connection';
    if (headerName != null) {
      req.headers.put(headerName, token);
    }
    RestContext.request = req;
    RestContext.response = new RestResponse();
    return req;
  }

  public static SalesReportLineVerifyData identity(String lineUserId) {
    SalesReportLineVerifyData data = new SalesReportLineVerifyData();
    data.sub = lineUserId;
    data.name = DISPLAY_NAME;
    data.aud = CHANNEL_ID;
    data.iss = 'https://access.line.me';
    return data;
  }

  /**
   * A rep on a non-admin profile (no profile names, P2), optionally with the Sales Report User set. Admins never get a
   * session (D-57), so reps must not share the running test user's (admin) profile.
   */
  public static User rep(String tag, Boolean withSalesReportAccess) {
    String unique =
      tag + String.valueOf(Crypto.getRandomInteger()).replace('-', '');
    User u = new User(
      ProfileId = repProfileId(),
      LastName = 'Rep ' + tag,
      Alias = ('sr' + tag).left(8),
      Email = unique + '@example.invalid',
      Username = unique + '@salesreport.example.invalid',
      TimeZoneSidKey = 'Asia/Bangkok',
      LocaleSidKey = 'en_US',
      LanguageLocaleKey = 'en_US',
      EmailEncodingKey = 'UTF-8'
    );
    // Setup objects in their own context, so tests can insert other records afterwards (no mixed DML).
    System.runAs(new User(Id = UserInfo.getUserId())) {
      insert u;
      if (withSalesReportAccess) {
        insert new PermissionSetAssignment(
          AssigneeId = u.Id,
          PermissionSetId = [
            SELECT Id
            FROM PermissionSet
            WHERE Name = 'SalesReport_User'
            LIMIT 1
          ]
          .Id
        );
      }
    }
    return [SELECT Id, Name, Username, IsActive FROM User WHERE Id = :u.Id];
  }

  private static Id cachedRepProfileId;

  /** A standard-user profile without admin-level permissions whose licence has the most free seats. */
  public static Id repProfileId() {
    if (cachedRepProfileId != null) {
      return cachedRepProfileId;
    }
    Map<Id, Integer> freeSeats = new Map<Id, Integer>();
    for (UserLicense license : [
      SELECT Id, TotalLicenses, UsedLicenses
      FROM UserLicense
      WHERE Status = 'Active'
    ]) {
      freeSeats.put(license.Id, license.TotalLicenses - license.UsedLicenses);
    }
    Integer best = 0;
    for (Profile p : [
      SELECT Id, UserLicenseId
      FROM Profile
      WHERE
        UserType = 'Standard'
        AND PermissionsModifyAllData = FALSE
        AND PermissionsViewAllData = FALSE
        AND PermissionsCustomizeApplication = FALSE
        AND PermissionsManageUsers = FALSE
        AND PermissionsAuthorApex = FALSE
        AND PermissionsModifyMetadata = FALSE
      ORDER BY Name
    ]) {
      Integer free = freeSeats.get(p.UserLicenseId);
      if (free != null && free > best) {
        best = free;
        cachedRepProfileId = p.Id;
      }
    }
    Assert.isNotNull(
      cachedRepProfileId,
      'Needs a non-admin profile with a free licence seat'
    );
    return cachedRepProfileId;
  }

  public static SalesReport_Line_Link__c link(
    String lineUserId,
    Id userId,
    String status
  ) {
    SalesReport_Line_Link__c link = new SalesReport_Line_Link__c(
      Line_User_Id__c = lineUserId,
      User__c = userId,
      Status__c = status,
      Active_User_Key__c = status == SalesReportLinkService.STATUS_ACTIVE
        ? String.valueOf(userId)
        : null,
      Linked_At__c = Datetime.now().addDays(-1)
    );
    Database.insert(link, AccessLevel.SYSTEM_MODE);
    return link;
  }

  /** UI API field info as returned in objectInfos.Task.fields. */
  public static Map<String, Object> fieldInfo(
    String dataType,
    String label,
    Boolean required,
    Integer length
  ) {
    return new Map<String, Object>{
      'dataType' => dataType,
      'label' => label,
      'required' => required,
      'createable' => true,
      'length' => length
    };
  }

  /** Task field infos like dev5's (2026-10-30), with Description labelled "Comments". */
  public static Map<String, Object> taskFieldInfos() {
    return new Map<String, Object>{
      'Subject' => fieldInfo('ComboBox', 'Subject', false, 255),
      'Type' => fieldInfo('Picklist', 'Type', false, 255),
      'ActivityDate' => fieldInfo('Date', 'Due Date Only', false, 0),
      'Description' => fieldInfo('TextArea', 'Comments', false, 32000),
      'ActivityPurpose__c' => fieldInfo(
        'Picklist',
        'Activity Purpose',
        false,
        255
      ),
      'Request_Approval_from_Manager__c' => fieldInfo(
        'Boolean',
        'Request Approval from Manager',
        false,
        0
      ),
      'Status' => fieldInfo('Picklist', 'Status', true, 255),
      'Priority' => fieldInfo('Picklist', 'Priority', true, 20),
      'OwnerId' => fieldInfo('Reference', 'Assigned To', true, 18)
    };
  }

  /** Body of GET ui-api/object-info/Task. */
  public static String taskObjectInfoBody(Map<String, Object> fieldInfos) {
    return JSON.serialize(
      new Map<String, Object>{
        'apiName' => 'Task',
        'label' => 'Task',
        'defaultRecordTypeId' => '012000000000000AAA',
        'fields' => fieldInfos
      }
    );
  }

  public static String taskObjectInfoBody() {
    return taskObjectInfoBody(taskFieldInfos());
  }

  /** Body of GET ui-api/layout/Task?mode=Create: one section, required items = layoutRequired. */
  public static String taskLayoutBody(Set<String> layoutRequired) {
    List<Object> items = new List<Object>();
    for (String name : taskFieldInfos().keySet()) {
      items.add(
        new Map<String, Object>{
          'required' => layoutRequired.contains(name),
          'layoutComponents' => new List<Object>{
            new Map<String, Object>{ 'apiName' => name }
          }
        }
      );
    }
    for (String name : layoutRequired) {
      if (!taskFieldInfos().containsKey(name)) {
        items.add(
          new Map<String, Object>{
            'required' => true,
            'layoutComponents' => new List<Object>{
              new Map<String, Object>{ 'apiName' => name }
            }
          }
        );
      }
    }
    return JSON.serialize(
      new Map<String, Object>{
        'sections' => new List<Object>{
          new Map<String, Object>{
            'layoutRows' => new List<Object>{
              new Map<String, Object>{ 'layoutItems' => items }
            }
          }
        }
      }
    );
  }

  /** dev5's Task layout (2026-10-30) requires Subject, Assigned To, Priority and Status. */
  public static String taskLayoutBody() {
    return taskLayoutBody(
      new Set<String>{ 'Subject', 'OwnerId', 'Priority', 'Status' }
    );
  }

  /** Body of GET ui-api/object-info/Task/picklist-values/<record type>: Type = Visit / Call, defaults Open / Normal. */
  public static String taskPicklistsBody() {
    return '{"picklistFieldValues":{' +
      '"Type":{"defaultValue":null,"values":[' +
      '{"value":"Visit","label":"Customer Visit"},' +
      '{"value":"Call","label":"Phone Call"}]},' +
      '"Status":{"defaultValue":{"value":"Open","label":"Open"},"values":[{"value":"Open","label":"Open"}]},' +
      '"Priority":{"defaultValue":{"value":"Normal","label":"Normal"},"values":[{"value":"Normal","label":"Normal"}]}}}';
  }

  /** Mock answering the rep-session Task calls: object info, layout, picklists, the Account query and the create. */
  public static SalesReportHttpMock taskApiMock(
    String objectInfoBody,
    String layoutBody
  ) {
    return new SalesReportHttpMock(500, '{}')
      .route('api.line.me', 200, verifyBody())
      .route('/ui-api/object-info/Task', 200, objectInfoBody)
      .route('/ui-api/layout/Task', 200, layoutBody)
      .route(
        '/ui-api/record-defaults/create/Task',
        200,
        recordDefaultsBody('Task', objectInfoBody, layoutBody)
      )
      .route(
        '/ui-api/object-info/Task/picklist-values/',
        200,
        taskPicklistsBody()
      )
      .route(
        '/query?q=',
        200,
        '{"totalSize":1,"done":true,"records":[{"Id":"001000000000001AAA","Name":"Toyota Motor Thailand"}]}'
      )
      .route(
        '/sobjects/Task',
        201,
        '{"id":"00T000000000001EAA","success":true,"errors":[]}'
      );
  }

  /** UI API record-defaults: the object info and the Create layout in one response (D-60). */
  public static String recordDefaultsBody(
    String objectName,
    String objectInfoBody,
    String layoutBody
  ) {
    return JSON.serialize(
      new Map<String, Object>{
        'objectInfos' => new Map<String, Object>{
          objectName => JSON.deserializeUntyped(objectInfoBody)
        },
        'layout' => JSON.deserializeUntyped(layoutBody),
        'record' => new Map<String, Object>{
          'fields' => new Map<String, Object>()
        }
      }
    );
  }

  public static SalesReportHttpMock taskApiMock() {
    return taskApiMock(taskObjectInfoBody(), taskLayoutBody());
  }

  private static String apiDate(Datetime value) {
    return value.formatGmt('yyyy-MM-dd\'T\'HH:mm:ss.SSS') + '+0000';
  }

  /** Task query, file count and upload answered like the REST API would (attachments, L5b). */
  public static SalesReportHttpMock taskFileMock(
    Id createdById,
    Datetime createdDate,
    Integer existingFiles
  ) {
    List<String> links = new List<String>();
    for (Integer i = 0; i < existingFiles; i++) {
      links.add('{"Id":"06A00000000000' + i + 'AAA"}');
    }
    return new SalesReportHttpMock(500, '{}')
      .route('api.line.me', 200, verifyBody())
      .route(
        'FROM+Task+WHERE',
        200,
        '{"totalSize":1,"done":true,"records":[{"Id":"' +
          '00T000000000001EAA' +
          '","CreatedById":"' +
          createdById +
          '","CreatedDate":"' +
          apiDate(createdDate) +
          '"}]}'
      )
      .route(
        'FROM+ContentDocumentLink',
        200,
        '{"totalSize":' +
          existingFiles +
          ',"done":true,"records":[' +
          String.join(links, ',') +
          ']}'
      )
      .route(
        '/sobjects/ContentVersion',
        201,
        '{"id":"068000000000001AAA","success":true,"errors":[]}'
      );
  }

  public static final String OPPORTUNITY_ID = '006000000000001AAA';
  public static final String ACCOUNT_ID = '001000000000001AAA';

  /** An active won / lost stage of this org (e.g. 04. Closed Won / 05. Closed Lost), or null when there is none. */
  public static String wonStage() {
    List<OpportunityStage> stages = [
      SELECT ApiName
      FROM OpportunityStage
      WHERE IsActive = TRUE AND IsWon = TRUE
      WITH SYSTEM_MODE
      ORDER BY SortOrder
      LIMIT 1
    ];
    return stages.isEmpty() ? null : stages[0].ApiName;
  }

  public static String lostStage() {
    List<OpportunityStage> stages = [
      SELECT ApiName
      FROM OpportunityStage
      WHERE IsActive = TRUE AND IsClosed = TRUE AND IsWon = FALSE
      WITH SYSTEM_MODE
      ORDER BY SortOrder
      LIMIT 1
    ];
    return stages.isEmpty() ? null : stages[0].ApiName;
  }

  /** An active closed stage of this org (e.g. Closed Won), or null when the org has none. */
  public static String closedStage() {
    List<OpportunityStage> stages = [
      SELECT ApiName
      FROM OpportunityStage
      WHERE IsActive = TRUE AND IsClosed = TRUE
      WITH SYSTEM_MODE
      ORDER BY SortOrder
      LIMIT 1
    ];
    return stages.isEmpty() ? null : stages[0].ApiName;
  }

  /** Active open stages of this org — tests don't depend on the org's stage names. */
  public static List<String> openStages() {
    List<String> stages = new List<String>();
    for (OpportunityStage stage : [
      SELECT ApiName
      FROM OpportunityStage
      WHERE IsActive = TRUE AND IsClosed = FALSE
      WITH SYSTEM_MODE
      ORDER BY SortOrder
    ]) {
      stages.add(stage.ApiName);
    }
    return stages;
  }

  /**
   * Body of GET ui-api/object-info/Opportunity: the BA's form fields (Stage, Amount, Main PreSales Engineer, Next Step,
   * Next Step Due Date). Amount is required by the mock layout; the due date is DB-required here so tests cover a
   * required date.
   */
  public static String opportunityObjectInfoBody() {
    Map<String, Object> engineer = fieldInfo(
      'Reference',
      'Main PreSales Engineer',
      false,
      18
    );
    engineer.put('relationshipName', 'PreSales_Engineer__r');
    engineer.put(
      'referenceToInfos',
      new List<Object>{ new Map<String, Object>{ 'apiName' => 'User' } }
    );
    // A rich-text field: offered as a screenshot picker (D-54).
    Map<String, Object> credenData = fieldInfo(
      'TextArea',
      'Update CredenData Screen shot',
      true,
      131072
    );
    credenData.put('htmlFormatted', true);
    Map<String, Object> infos = new Map<String, Object>{
      'StageName' => fieldInfo('Picklist', 'Stage', true, 255),
      'Amount' => fieldInfo('Currency', 'Target TCV', false, 0),
      'PreSales_Engineer__c' => engineer,
      'Next_Step_Custom__c' => fieldInfo('TextArea', 'Next Step', false, 255),
      'Next_Step_Due_Date__c' => fieldInfo(
        'Date',
        'Next Step Due Date',
        true,
        0
      ),
      'Update_CredenData_Screen_shot__c' => credenData,
      'Please_articulate_the_reason_for_winning__c' => fieldInfo(
        'TextArea',
        'Why We Won (Explain Your Opinion)',
        false,
        32768
      ),
      'Attached_Signed_Contract_Documents__c' => fieldInfo(
        'Boolean',
        'Attached Signed Contract Documents',
        false,
        0
      ),
      'Lost_Main_Reason__c' => fieldInfo(
        'Picklist',
        'Lost Main Reason',
        false,
        255
      ),
      'Lost_Reason_Detail__c' => fieldInfo(
        'String',
        'Specify Other Reason',
        false,
        255
      )
    };
    for (String name : infos.keySet()) {
      ((Map<String, Object>) infos.get(name)).put('updateable', true);
    }
    return JSON.serialize(
      new Map<String, Object>{
        'apiName' => 'Opportunity',
        'label' => 'Opportunity',
        'defaultRecordTypeId' => '012000000000000AAA',
        'fields' => infos
      }
    );
  }

  /** Stage picklist: the org's open stages plus a closed one. */
  public static String opportunityPicklistsBody() {
    List<Object> values = new List<Object>();
    for (String stage : openStages()) {
      values.add(new Map<String, Object>{ 'value' => stage, 'label' => stage });
    }
    for (String stage : new List<String>{ wonStage(), lostStage() }) {
      if (stage != null) {
        values.add(
          new Map<String, Object>{ 'value' => stage, 'label' => stage }
        );
      }
    }
    values.add(
      new Map<String, Object>{
        'value' => 'Closed Test',
        'label' => 'Closed Test'
      }
    );
    return JSON.serialize(
      new Map<String, Object>{
        'picklistFieldValues' => new Map<String, Object>{
          'StageName' => new Map<String, Object>{
            'defaultValue' => null,
            'values' => values
          },
          'Lost_Main_Reason__c' => new Map<String, Object>{
            'defaultValue' => null,
            'values' => new List<Object>{
              new Map<String, Object>{ 'value' => 'Other', 'label' => 'Other' }
            }
          }
        }
      }
    );
  }

  /** One Opportunity row as the REST query returns it. */
  public static String opportunityRecordBody(
    String accountId,
    Boolean isClosed,
    String stage
  ) {
    return JSON.serialize(
      new Map<String, Object>{
        'totalSize' => 1,
        'done' => true,
        'records' => new List<Object>{
          new Map<String, Object>{
            'Id' => OPPORTUNITY_ID,
            'Name' => 'Toyota – CRM renewal',
            'AccountId' => accountId,
            'IsClosed' => isClosed,
            'StageName' => stage,
            'Amount' => 1200000,
            'PreSales_Engineer__c' => UserInfo.getUserId(),
            'PreSales_Engineer__r' => new Map<String, Object>{
              'Name' => 'Engineer One'
            },
            'Next_Step_Custom__c' => 'Send quote',
            'Next_Step_Due_Date__c' => '2026-12-15',
            'Update_CredenData_Screen_shot__c' => '<p>saved screenshot</p>'
          }
        }
      }
    );
  }

  /** Mock answering the rep-session Opportunity calls: UI API, list, record, update. */
  public static SalesReportHttpMock opportunityApiMock(String recordBody) {
    return new SalesReportHttpMock(500, '{}')
      .route('api.line.me', 200, verifyBody())
      .route(
        '/ui-api/object-info/Opportunity',
        200,
        opportunityObjectInfoBody()
      )
      .route(
        '/ui-api/layout/Opportunity',
        200,
        taskLayoutBody(new Set<String>{ 'Amount' })
      )
      .route(
        '/ui-api/object-info/Opportunity/picklist-values/',
        200,
        opportunityPicklistsBody()
      )
      .route(
        'FROM+Opportunity+WHERE+AccountId',
        200,
        '{"totalSize":1,"done":true,"records":[{"Id":"' +
          OPPORTUNITY_ID +
          '","Name":"Toyota – CRM renewal","StageName":"Early Stage","CloseDate":"2026-12-15","Owner":{"Name":"Rep One"}}]}'
      )
      .route('FROM+Opportunity+WHERE+Id', 200, recordBody)
      .route(
        'FROM+User+WHERE+Name',
        200,
        '{"totalSize":1,"done":true,"records":[{"Id":"' +
          UserInfo.getUserId() +
          '","Name":"Engineer One","Title":"PreSales"}]}'
      )
      .route('/sobjects/Opportunity/', 204, '');
  }

  public static SalesReportHttpMock opportunityApiMock() {
    return opportunityApiMock(
      opportunityRecordBody(ACCOUNT_ID, false, openStages()[0])
    );
  }
}
