/**
 * Controller of the SalesReport_Liff Visualforce page (served by the Site to the guest user). Gives the LIFF app its
 * configuration: LIFF ID, the Apex REST base path (namespace-safe, packaging rule P6) and the UI labels (P11).
 */
public with sharing class SalesReportLiffPageController {
  @TestVisible
  static final String API_VERSION_PATH = 'salesreport/v1';

  /** JSON read by the LIFF app; rendered into an HTML attribute, so Visualforce HTML-encodes it. */
  public String configJson { get; private set; }

  public SalesReportLiffPageController() {
    configJson = JSON.serialize(
      new Map<String, Object>{
        'liffId' => SalesReportSettingsService.liffId(),
        'apiBase' => apiBase(),
        'accountSearch' => new Map<String, Object>{
          'minChars' => SalesReportSettingsService.accountSearchMinChars(),
          'maxResults' => SalesReportSettingsService.accountSearchMaxResults()
        },
        'attachments' => new Map<String, Object>{
          // 0 hides the attachment section in LINE.
          'maxFiles' => SalesReportSettingsService.attachmentsEnabled()
            ? SalesReportSettingsService.attachmentMaxFiles()
            : 0,
          'maxSizeMb' => SalesReportSettingsService.attachmentMaxSizeMb(),
          'types' => SalesReportSettingsService.attachmentFileTypes()
        },
        'labels' => labels()
      }
    );
  }

  @TestVisible
  static String apiBase() {
    String sitePrefix = Site.getPathPrefix();
    return (sitePrefix == null ? '' : sitePrefix) +
      '/services/apexrest/' +
      SalesReportNamespaceService.restPathPrefix() +
      API_VERSION_PATH;
  }

  private static Map<String, String> labels() {
    return new Map<String, String>{
      'accountLabel' => System.Label.SalesReport_Account_Label,
      'accountPlaceholder' => System.Label.SalesReport_Account_Search_Placeholder,
      'accountNoResults' => System.Label.SalesReport_No_Results,
      'accountSearching' => System.Label.SalesReport_Searching,
      'noMatches' => System.Label.SalesReport_No_Matches,
      'relatedToLabel' => System.Label.SalesReport_Related_To_Label,
      'relatedAccountOnly' => System.Label.SalesReport_Related_Account_Only,
      'contactLabel' => System.Label.SalesReport_Contact_Label,
      'noneOption' => System.Label.SalesReport_None_Option,
      'addScreenshot' => System.Label.SalesReport_Add_Screenshot,
      'screenshotSaved' => System.Label.SalesReport_Screenshot_Saved,
      'screenshotAdded' => System.Label.SalesReport_Screenshot_Added,
      'screenshotFailed' => System.Label.SalesReport_Screenshot_Failed,
      'change' => System.Label.SalesReport_Change,
      'activityTitle' => System.Label.SalesReport_Activity_Title,
      'activitySaved' => System.Label.SalesReport_Activity_Saved,
      'attachmentsLabel' => System.Label.SalesReport_Attachments_Label,
      'attachmentLimits' => System.Label.SalesReport_Attachment_Limits,
      'addFile' => System.Label.SalesReport_Add_File,
      'removeFile' => System.Label.SalesReport_Remove_File,
      'fileTooLarge' => System.Label.SalesReport_File_Too_Large,
      'fileTypeNotAllowed' => System.Label.SalesReport_File_Type_Not_Allowed,
      'maxFiles' => System.Label.SalesReport_Max_Files,
      'uploading' => System.Label.SalesReport_Uploading,
      'uploadFailed' => System.Label.SalesReport_Upload_Failed,
      'retry' => System.Label.SalesReport_Retry,
      'checkFields' => System.Label.SalesReport_Check_Fields,
      'chooseAccount' => System.Label.SalesReport_Choose_Account,
      'logAnother' => System.Label.SalesReport_Log_Another,
      'required' => System.Label.SalesReport_Required,
      'save' => System.Label.SalesReport_Save,
      'saving' => System.Label.SalesReport_Saving,
      'selectPlaceholder' => System.Label.SalesReport_Select_Placeholder,
      'connectBody' => System.Label.SalesReport_Connect_Body,
      'connectButton' => System.Label.SalesReport_Connect_Button,
      'connectTitle' => System.Label.SalesReport_Connect_Title,
      'connectWaiting' => System.Label.SalesReport_Connect_Waiting,
      'errorNotAuthorized' => System.Label.SalesReport_Error_Not_Authorized,
      'errorRateLimited' => System.Label.SalesReport_Error_Rate_Limited,
      'linkedAs' => System.Label.SalesReport_Linked_As,
      'close' => System.Label.SalesReport_Close,
      'errorGeneric' => System.Label.SalesReport_Error_Generic,
      'errorReference' => System.Label.SalesReport_Error_Reference,
      'errorOffline' => System.Label.SalesReport_Error_Offline,
      'errorSessionExpired' => System.Label.SalesReport_Error_Session_Expired,
      'errorUnavailable' => System.Label.SalesReport_Error_Unavailable,
      'hello' => System.Label.SalesReport_Hello,
      'loading' => System.Label.SalesReport_Loading,
      'menuTitle' => System.Label.SalesReport_Menu_Title,
      'openInLine' => System.Label.SalesReport_Open_In_Line,
      'opportunityTitle' => System.Label.SalesReport_Opportunity_Title,
      'opportunityLabel' => System.Label.SalesReport_Opportunity_Label,
      'noOpenOpportunities' => System.Label.SalesReport_No_Open_Opportunities,
      'chooseOpportunity' => System.Label.SalesReport_Choose_Opportunity,
      'opportunitySaved' => System.Label.SalesReport_Opportunity_Saved,
      'opportunityUnavailable' => System.Label.SalesReport_Opportunity_Unavailable,
      'updateAnother' => System.Label.SalesReport_Update_Another,
      'errorNoAccess' => System.Label.SalesReport_Error_No_Access,
      'saveFailed' => System.Label.SalesReport_Save_Failed,
      'ruleError' => System.Label.SalesReport_Rule_Error
    };
  }
}
