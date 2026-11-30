/**
 * /services/apexrest/salesreport/v1/activity — Log Activity for the linked rep, run as the rep (Option B, D-11).
 * GET: the form definition (fields, labels, required flags; D-31). GET ?accountId=…: the Account's Opportunities and
 * Contacts for "Related To" / "Name" (D-54). POST { accountId, opportunityId?, contactId?, values }: creates the Task.
 * Exposed to the Site guest user (`global` is required by @RestResource).
 */
@RestResource(urlMapping='/salesreport/v1/activity')
global with sharing class SalesReportActivityController {
  @TestVisible
  static final String SOURCE_FORM = 'SalesReportActivityController.form';
  @TestVisible
  static final String SOURCE_CREATE = 'SalesReportActivityController.create';

  @HttpGet
  global static void form() {
    try {
      SalesReportOrgApiCalloutService api = new SalesReportIdentityService()
        .repSession(RestContext.request);
      String accountId = RestContext.request.params.get('accountId');
      SalesReportActivityService service = new SalesReportActivityService(
        SalesReportFeatureService.opportunityEnabled(api.userId)
      );
      SalesReportRestService.ok(
        accountId == null
          ? (Object) service.form(api)
          : (Object) service.related(api, accountId)
      );
    } catch (Exception e) {
      SalesReportRestService.fail(SOURCE_FORM, e);
    } finally {
      SalesReportRestService.finish();
    }
  }

  @HttpPost
  global static void create() {
    try {
      SalesReportOrgApiCalloutService api = new SalesReportIdentityService()
        .repSession(RestContext.request);
      Blob body = RestContext.request.requestBody;
      SalesReportRestService.ok(
        new SalesReportActivityService(
            SalesReportFeatureService.opportunityEnabled(api.userId)
          )
          .create(api, body == null ? null : body.toString())
      );
    } catch (Exception e) {
      SalesReportRestService.fail(SOURCE_CREATE, e);
    } finally {
      SalesReportRestService.finish();
    }
  }
}
