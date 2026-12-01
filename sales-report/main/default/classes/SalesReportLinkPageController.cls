/**
 * Controller of the SalesReport_Link page (login required, not on the Site). Shows which LINE account is about to be
 * connected and links it to the logged-in rep only after an explicit Confirm (a POST protected by Visualforce's CSRF
 * token), so opening a link alone never changes anything.
 *
 * Fresh login (D-62): linking needs a Salesforce login (password + MFA) from the last MAX_LOGIN_AGE_MINUTES minutes.
 * A phone browser often still holds an older session, which would make the one-time login and the 30-day re-login
 * (D-58) a single tap. With an older login the page asks the rep to log out and connect again from LINE (Salesforce's
 * logout ignores a return address, checked in dev5, so the rep goes back to LINE themselves).
 */
public with sharing class SalesReportLinkPageController {
  public static final String STATE_CONFIRM = 'CONFIRM';
  public static final String STATE_DONE = 'DONE';
  public static final String STATE_INVALID = 'INVALID';
  public static final String STATE_NOT_ALLOWED = 'NOT_ALLOWED';
  /** The rep's Salesforce user already has an active link to another LINE account (D-44). */
  public static final String STATE_ALREADY_LINKED = 'ALREADY_LINKED';
  /** This LINE account is actively linked to another Salesforce user (D-44). */
  public static final String STATE_LINE_IN_USE = 'LINE_IN_USE';
  /** Unexpected failure; the page shows the request ID as a support reference (D-45). */
  public static final String STATE_ERROR = 'ERROR';
  /** The browser's Salesforce login is older than MAX_LOGIN_AGE_MINUTES: log out and connect again (D-62). */
  public static final String STATE_LOGIN_AGAIN = 'LOGIN_AGAIN';
  @TestVisible
  static final Integer MAX_LOGIN_AGE_MINUTES = 10;
  /** Tests set the login time (there is no real session); null in a test = logged in just now. */
  @TestVisible
  static Datetime testLoginTime;
  public static final String ACCESS_PERMISSION = 'SalesReport_Access';
  @TestVisible
  static final String SOURCE = 'SalesReportLinkPageController';
  /** Forms the LIFF app can open (?form=); anything else is ignored. */
  @TestVisible
  static final Set<String> FORMS = new Set<String>{ 'activity', 'opportunity' };

  public String state { get; private set; }
  public String lineDisplayName { get; private set; }
  public String userName { get; private set; }
  public String returnUrl { get; private set; }
  /** Request ID shown on unexpected errors, matching the Sales Report Log entry. */
  public String reference { get; private set; }
  /** Salesforce logout on the org's My Domain, for the LOGIN_AGAIN state. */
  public String logoutUrl { get; private set; }
  private final String code;
  /** Why the page opened in a refused state, logged by logVisit(); null when there is nothing to log. */
  private String refusal;

  public SalesReportLinkPageController() {
    code = wellFormedCode(
      ApexPages.currentPage().getParameters().get('code')?.escapeHtml4()
    );
    userName = UserInfo.getName();
    String liffId = SalesReportSettingsService.liffId();
    returnUrl = liffId == null ? null : 'https://liff.line.me/' + liffId;
    // Back to the form the rep tapped in the rich menu before logging in (passed through the link by the LIFF app).
    String form = ApexPages.currentPage().getParameters().get('form');
    if (returnUrl != null && form != null && FORMS.contains(form)) {
      returnUrl += '?form=' + form;
    }

    if (!isAllowed()) {
      state = STATE_NOT_ALLOWED;
      return;
    }
    if (!loginIsFresh()) {
      return;
    }
    SalesReportLinkService service = new SalesReportLinkService();
    SalesReport_Link_Code__c usable = service.findUsableCode(code);
    if (usable == null) {
      state = STATE_INVALID;
      refusal =
        SalesReportException.LINK_CODE_INVALID +
        ': code ' +
        (code == null ? 'missing or malformed' : service.codeProblem(code));
      return;
    }
    lineDisplayName = usable.Line_Display_Name__c;
    String conflict = service.conflict(
      usable.Line_User_Id__c,
      UserInfo.getUserId()
    );
    if (conflict != null) {
      state = conflict == SalesReportException.ALREADY_LINKED
        ? STATE_ALREADY_LINKED
        : STATE_LINE_IN_USE;
      refusal = conflict + ': linking refused, existing link kept.';
      SalesReportLogService.setLineUserRef(usable.Line_User_Id__c);
      return;
    }
    state = STATE_CONFIRM;
  }

  /** True when the page opened refused and logVisit() still has to log why. */
  public Boolean hasRefusal {
    get {
      return refusal != null;
    }
  }

  /**
   * Logs why the page opened refused (expired, used or unknown code; already linked). Called by the page right after
   * it loads, as a CSRF-protected postback, because a page may not write records while loading. It only writes a log
   * entry, never a link or a code, and logs once.
   */
  public PageReference logVisit() {
    if (refusal != null) {
      SalesReportLogService.warn(SOURCE + '.open', refusal);
      SalesReportLogService.flush();
      refusal = null;
    }
    return null;
  }

  /** Links the rep, then goes straight back to the LIFF form (no "done" page in between) when the LIFF ID is set. */
  public PageReference confirm() {
    PageReference next = null;
    try {
      if (!isAllowed()) {
        state = STATE_NOT_ALLOWED;
        return null;
      }
      if (!loginIsFresh()) {
        SalesReportLogService.warn(SOURCE + '.confirm', refusal);
        refusal = null;
        return null;
      }
      new SalesReportLinkService().consume(code, UserInfo.getUserId());
      state = STATE_DONE;
      SalesReportLogService.info(SOURCE + '.confirm', 'LINE account linked.');
      if (returnUrl != null) {
        next = new PageReference(returnUrl);
        next.setRedirect(true);
      }
    } catch (SalesReportException e) {
      state = e.code == SalesReportException.ALREADY_LINKED
        ? STATE_ALREADY_LINKED
        : e.code == SalesReportException.LINE_IN_USE
            ? STATE_LINE_IN_USE
            : STATE_INVALID;
      SalesReportLogService.warn(
        SOURCE + '.confirm',
        e.code + ': ' + e.getMessage()
      );
    } catch (Exception e) {
      state = STATE_ERROR;
      reference = Request.getCurrent().getRequestId();
      SalesReportLogService.error(SOURCE + '.confirm', e);
    } finally {
      SalesReportLogService.flush();
    }
    return next;
  }

  /** Codes are base64url (letters, digits, '-', '_'), so HTML-escaping never changes a valid one; anything else is dropped. Never rendered. */
  @TestVisible
  static String wellFormedCode(String raw) {
    if (raw == null || !Pattern.matches('[A-Za-z0-9_-]{20,100}', raw)) {
      return null;
    }
    return raw;
  }

  /** False (state LOGIN_AGAIN, reason in refusal) when the login is older than MAX_LOGIN_AGE_MINUTES or unknown. */
  private Boolean loginIsFresh() {
    Datetime loginTime = loginTime();
    if (
      loginTime != null &&
      loginTime >= Datetime.now().addMinutes(-MAX_LOGIN_AGE_MINUTES)
    ) {
      return true;
    }
    state = STATE_LOGIN_AGAIN;
    logoutUrl = URL.getOrgDomainUrl().toExternalForm() + '/secur/logout.jsp';
    refusal =
      'LOGIN_TOO_OLD: last Salesforce login ' +
      (loginTime == null
        ? 'unknown'
        : String.valueOf(
            (Datetime.now().getTime() - loginTime.getTime()) / 60000
          ) + ' minutes ago') +
      ' (' +
      loginTimeSource +
      '); asked to log in again (D-62).';
    return false;
  }

  /** Where loginTime() found the time, for the log ('login history', 'session start' or 'none'). */
  @TestVisible
  static String loginTimeSource = 'none';

  /**
   * When the rep last logged in to Salesforce for this browser session. A Visualforce page runs in a child session;
   * its parent is the browser's main (UI) session. Uses the login history entry of the session when Salesforce links
   * one, else the start of the main UI session (the moment of the password / MFA login; a session that is kept alive
   * keeps its start time). Null when neither is known. Checked in dev5: sessions opened through frontdoor (CLI) have
   * no login history entry, so the session start is used.
   */
  @TestVisible
  static Datetime loginTime() {
    if (Test.isRunningTest()) {
      loginTimeSource = 'test';
      return testLoginTime == null ? Datetime.now() : testLoginTime;
    }
    Map<String, String> session = Auth.SessionManagement.getCurrentSession();
    if (session == null) {
      return null;
    }
    String historyId = session.get('LoginHistoryId');
    Datetime uiSessionStart;
    String parentId = session.get('ParentId');
    if (String.isNotBlank(parentId)) {
      for (AuthSession parent : [
        SELECT LoginHistoryId, SessionType, CreatedDate
        FROM AuthSession
        WHERE Id = :parentId
        WITH SYSTEM_MODE
        LIMIT 1
      ]) {
        if (String.isBlank(historyId)) {
          historyId = parent.LoginHistoryId;
        }
        if (parent.SessionType == 'UI') {
          uiSessionStart = parent.CreatedDate;
        }
      }
    }
    if (String.isNotBlank(historyId)) {
      for (LoginHistory login : [
        SELECT LoginTime
        FROM LoginHistory
        WHERE Id = :historyId
        WITH SYSTEM_MODE
        LIMIT 1
      ]) {
        loginTimeSource = 'login history';
        return login.LoginTime;
      }
    }
    if (uiSessionStart != null) {
      loginTimeSource = 'session start';
    }
    return uiSessionStart;
  }

  private static Boolean isAllowed() {
    return UserInfo.getUserType() == 'Standard' &&
      FeatureManagement.checkPermission(ACCESS_PERMISSION);
  }
}
