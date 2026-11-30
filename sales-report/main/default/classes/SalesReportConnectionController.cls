/**
 * GET /services/apexrest/salesreport/v1/connection — first call of every LIFF page load: verifies the LINE ID token and
 * tells the page who the rep is. When the LINE user is linked, a session of the rep is requested (Option B), which
 * proves the session gate and the JWT exchange pass for this user; the name comes from the link's User (no API call). Exposed to the Site guest user
 * (`global` is required by @RestResource). Order: LINE callout, link lookup (may unlink: DML), then org callouts only
 * when a link was found, then the log flush.
 */
@RestResource(urlMapping='/salesreport/v1/connection')
global with sharing class SalesReportConnectionController {
  @TestVisible
  static final String SOURCE = 'SalesReportConnectionController.getConnection';

  @HttpGet
  global static void getConnection() {
    try {
      SalesReportLineVerifyData identity = new SalesReportIdentityService()
        .identify(RestContext.request);
      SalesReportConnectionData body = new SalesReportConnectionData();
      body.lineDisplayName = identity.name;
      SalesReport_Line_Link__c link = new SalesReportLinkService()
        .findActiveLink(identity.sub);
      if (link != null) {
        // The gate (and JWT exchange) proves this rep may have a session; the name comes from the link's User
        // without an API call (G3, D-60; was GET /userinfo, which also needed the ECA's id scope).
        new SalesReportSessionCalloutService().accessTokenFor(link);
        body.salesforceUserName = link.User__r.Name;
        body.linked = true;
        body.opportunityEnabled = SalesReportFeatureService.opportunityEnabled(
          link.User__c
        );
      }
      SalesReportRestService.ok(body);
    } catch (Exception e) {
      SalesReportRestService.fail(SOURCE, e);
    } finally {
      SalesReportRestService.finish();
    }
  }
}
