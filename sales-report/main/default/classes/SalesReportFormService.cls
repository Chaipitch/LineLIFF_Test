/**
 * Builds a LINE form from a field set and the rep's own view of the object, and checks submitted values against it
 * (D-21, D-31, D-35). Used by Log Activity (Task, new record) and Update Opportunity (existing record).
 *
 * Form fields are the members of the field set (packaging rule P3: no static references to org fields). Labels, types,
 * picklist values, defaults and the rep's layout come from three small User Interface API reads **as the rep**
 * (object-info, layout, picklist-values for the rep's default record type — not record-defaults, which returns every
 * related object, ~4.7 MB). A field is required on the form exactly when Salesforce requires it for this rep: required
 * on their layout, required by the database, or ticked Required in the field set. Validation rules run on save.
 * Single-object lookups (e.g. a User) are offered only to forms that search them (Update Opportunity, searchLookup).
 */
public with sharing class SalesReportFormService {
  /** New record (fields the rep can create, Create layout) or existing record (fields the rep can edit, Edit layout). */
  public enum Purpose {
    NEW_RECORD,
    EDIT_RECORD
  }

  @TestVisible
  static final String MASTER_RECORD_TYPE_ID = '012000000000000AAA';
  private static final String SOURCE = 'SalesReportFormService';
  /** UI API dataType → form input type. Other types (lookups, date/time, …) are left off the form. */
  private static final Map<String, String> INPUT_TYPES = new Map<String, String>{
    'String' => 'text',
    'ComboBox' => 'text',
    'TextArea' => 'textarea',
    'Picklist' => 'picklist',
    'MultiPicklist' => 'multipicklist',
    'Date' => 'date',
    'Boolean' => 'boolean',
    'Double' => 'number',
    'Int' => 'number',
    'Currency' => 'number',
    'Percent' => 'number',
    'Email' => 'email',
    'Phone' => 'phone',
    'Url' => 'url'
  };
  private static final Set<String> TEXT_TYPES = new Set<String>{
    'text',
    'textarea',
    'email',
    'phone',
    'url'
  };
  private static final Pattern ISO_DATE = Pattern.compile(
    '\\d{4}-\\d{2}-\\d{2}'
  );
  @TestVisible
  static final Integer MAX_LOOKUP_RESULTS = 10;
  /**
   * Longest screenshot accepted for a rich-text field, as a data URL (~1 MB of base64 ≈ 750 KB image, under the
   * 1 MB rich-text image limit). Salesforce stores the image itself and keeps only a short link in the field
   * (checked in dev5 2026-11-09), so the field's 131,072-character limit is not the constraint.
   */
  @TestVisible
  static final Integer MAX_IMAGE_CHARS = 1000000;
  private static final Pattern IMAGE_DATA_URL = Pattern.compile(
    'data:image/(jpeg|png);base64,[A-Za-z0-9+/]+={0,2}'
  );
  private static final Integer MAX_TERM_LENGTH = 80;

  public final String objectName;
  public final String fieldSetName;
  public final Purpose purpose;
  public final SalesReportFormData form = new SalesReportFormData();
  public final Map<String, SalesReportFormData.Field> byName = new Map<String, SalesReportFormData.Field>();
  /** UI API field infos of the object (label, dataType, required, createable, updateable, length). */
  public final Map<String, Object> fieldInfos;
  /** Picklist defaults of the rep's record type (e.g. Status = Open, Priority = Normal). */
  public final Map<String, Object> defaults = new Map<String, Object>();
  public final Set<String> layoutRequired = new Set<String>();
  /** Picklist values of the rep's record type, kept for conditional field sets added later. */
  private final Map<String, Object> picklists;
  public final String objectLabel;
  /** Lookup field → relationship name (e.g. PreSales_Engineer__c → PreSales_Engineer__r), for reading the name. */
  public final Map<String, String> lookupRelationships = new Map<String, String>();
  /** Lookup fields are offered only by forms that can search them (Update Opportunity). */
  private final Boolean allowLookups;

  public SalesReportFormService(
    SalesReportOrgApiCalloutService api,
    Schema.SObjectType objectType,
    String fieldSetName,
    Purpose purpose
  ) {
    this(api, objectType, fieldSetName, purpose, false);
  }

  public SalesReportFormService(
    SalesReportOrgApiCalloutService api,
    Schema.SObjectType objectType,
    String fieldSetName,
    Purpose purpose,
    Boolean allowLookups
  ) {
    this.allowLookups = allowLookups == true;
    Schema.DescribeSObjectResult describe = objectType.getDescribe();
    this.objectName = describe.getName();
    this.fieldSetName = fieldSetName;
    this.purpose = purpose;
    Schema.FieldSet fieldSet = describe.fieldSets.getMap().get(fieldSetName);
    if (fieldSet == null) {
      throw SalesReportException.of(
        SalesReportException.CONFIG_MISSING,
        503,
        'Field set ' + fieldSetName + ' on ' + objectName + ' is missing.'
      );
    }

    // New records: one record-defaults call returns the object info and the Create layout of the rep's default record
    // type (TerraSky review G3, D-60: 2 API calls instead of 3; checked in dev5 to equal the separate calls).
    Map<String, Object> objectInfo;
    Map<String, Object> layout;
    if (purpose == SalesReportFormService.Purpose.NEW_RECORD) {
      Map<String, Object> defaults = api.uiApi(
        'record-defaults/create/' + objectName
      );
      objectInfo = (Map<String, Object>) ((Map<String, Object>) defaults.get(
          'objectInfos'
        ))
        .get(objectName);
      layout = (Map<String, Object>) defaults.get('layout');
    } else {
      objectInfo = api.uiApi('object-info/' + objectName);
    }
    objectLabel = (String) objectInfo.get('label');
    fieldInfos = (Map<String, Object>) objectInfo.get('fields');
    String recordTypeId = (String) objectInfo.get('defaultRecordTypeId');
    if (String.isBlank(recordTypeId)) {
      recordTypeId = MASTER_RECORD_TYPE_ID;
    }
    if (layout == null) {
      layout = api.uiApi(
        'layout/' +
          objectName +
          '?mode=Edit&layoutType=Full&recordTypeId=' +
          recordTypeId
      );
    }
    readLayout(layout);
    picklists = (Map<String, Object>) api.uiApi(
        'object-info/' + objectName + '/picklist-values/' + recordTypeId
      )
      .get('picklistFieldValues');
    readPicklistDefaults(picklists);

    for (Schema.FieldSetMember member : fieldSet.getFields()) {
      SalesReportFormData.Field field = formField(member);
      if (field != null) {
        form.fields.add(field);
        byName.put(field.name, field);
      }
    }
    addPicklistValues(form.fields);
  }

  /**
   * Adds the members of another field set that are shown only when controllingField has one of the values (D-54),
   * right after the controlling field. Fields already on the form are skipped. A missing field set adds nothing.
   */
  public void addConditionalFieldSet(
    Schema.SObjectType objectType,
    String conditionalFieldSet,
    String controllingField,
    Set<String> values
  ) {
    Schema.FieldSet fieldSet = objectType.getDescribe()
      .fieldSets.getMap()
      .get(conditionalFieldSet);
    if (fieldSet == null || values.isEmpty()) {
      return;
    }
    SalesReportFormData.Condition condition = new SalesReportFormData.Condition();
    condition.field = controllingField;
    condition.values = new List<String>(values);
    List<SalesReportFormData.Field> added = new List<SalesReportFormData.Field>();
    for (Schema.FieldSetMember member : fieldSet.getFields()) {
      if (byName.containsKey(member.getFieldPath())) {
        continue;
      }
      SalesReportFormData.Field field = formField(member);
      if (field != null) {
        field.showWhen = condition;
        added.add(field);
        byName.put(field.name, field);
      }
    }
    addPicklistValues(added);
    Integer position = form.fields.size();
    for (Integer i = 0; i < form.fields.size(); i++) {
      if (form.fields[i].name == controllingField) {
        position = i + 1;
      }
    }
    // Insert after the controlling field and after any conditional fields already placed there.
    while (
      position < form.fields.size() &&
      form.fields[position].showWhen != null
    ) {
      position++;
    }
    for (Integer i = added.size() - 1; i >= 0; i--) {
      if (position >= form.fields.size()) {
        form.fields.add(added[i]);
      } else {
        form.fields.add(position, added[i]);
      }
    }
  }

  /**
   * Submitted values → field values in Salesforce types. A field that is not on the form stops the request; invalid
   * or missing required values are collected in errors (field name → message). When editing, a field sent empty is
   * returned as null so the value is cleared.
   */
  public Map<String, Object> values(
    Map<String, Object> submitted,
    Map<String, String> errors
  ) {
    for (String name : submitted.keySet()) {
      if (!byName.containsKey(name)) {
        throw SalesReportException.of(
          SalesReportException.INVALID_INPUT,
          400,
          'Field ' + name + ' cannot be set from LINE.'
        );
      }
    }
    Map<String, Object> result = new Map<String, Object>();
    for (SalesReportFormData.Field field : form.fields) {
      // A conditional field counts only when its condition holds for the submitted value (D-54).
      if (field.showWhen != null && !conditionMet(field.showWhen, submitted)) {
        continue;
      }
      // An empty screenshot field means "no new screenshot", never "clear it".
      if (field.type == 'image' && isBlank(submitted.get(field.name))) {
        continue;
      }
      Object value = coerced(field, submitted.get(field.name), errors);
      if (field.type == 'boolean' && field.required && value != true) {
        errors.put(field.name, 'Required.');
        continue;
      }
      if (value != null) {
        result.put(field.name, value);
      } else if (errors.containsKey(field.name)) {
        continue;
      } else if (field.required) {
        errors.put(field.name, 'Required.');
      } else if (
        purpose == SalesReportFormService.Purpose.EDIT_RECORD &&
        submitted.containsKey(field.name)
      ) {
        result.put(field.name, null);
      }
    }
    return result;
  }

  private static Boolean conditionMet(
    SalesReportFormData.Condition condition,
    Map<String, Object> submitted
  ) {
    Object value = submitted.get(condition.field);
    return value instanceof String &&
      new Set<String>(condition.values).contains((String) value);
  }

  private static Boolean isBlank(Object raw) {
    return raw == null ||
      (raw instanceof String && String.isBlank((String) raw));
  }

  /** Keeps only the listed picklist values of one form field (e.g. open Opportunity stages). */
  public void restrictOptions(String fieldName, Set<String> allowedValues) {
    SalesReportFormData.Field field = byName.get(fieldName);
    if (field == null || field.options == null) {
      return;
    }
    List<SalesReportFormData.Option> kept = new List<SalesReportFormData.Option>();
    for (SalesReportFormData.Option option : field.options) {
      if (allowedValues.contains(option.value)) {
        kept.add(option);
      }
    }
    field.options = kept;
  }

  /** Adds a picklist value that Salesforce no longer offers (e.g. a record's current, now inactive, stage). */
  public void keepOption(String fieldName, String value) {
    SalesReportFormData.Field field = byName.get(fieldName);
    if (field == null || field.options == null || value == null) {
      return;
    }
    for (SalesReportFormData.Option option : field.options) {
      if (option.value == value) {
        return;
      }
    }
    SalesReportFormData.Option kept = new SalesReportFormData.Option();
    kept.value = value;
    kept.label = value;
    field.options.add(0, kept);
  }

  /** The rep's value in the field's type; null when empty. Invalid values add an error and return null. */
  @TestVisible
  static Object coerced(
    SalesReportFormData.Field field,
    Object raw,
    Map<String, String> errors
  ) {
    if (
      raw == null || (raw instanceof String && String.isBlank((String) raw))
    ) {
      return null;
    }
    switch on field.type {
      when 'boolean' {
        if (raw instanceof Boolean) {
          return raw;
        }
      }
      when 'number' {
        try {
          return Decimal.valueOf(String.valueOf(raw));
        } catch (TypeException e) {
          errors.put(field.name, 'Enter a number.');
          return null;
        }
      }
      when 'date' {
        try {
          if (
            raw instanceof String && ISO_DATE.matcher((String) raw).matches()
          ) {
            return Date.valueOf((String) raw);
          }
        } catch (TypeException e) {
          SalesReportLogService.info(SOURCE, 'Unreadable date: ' + raw);
        }
        errors.put(field.name, 'Enter a valid date.');
        return null;
      }
      when 'picklist' {
        if (raw instanceof String && allowed(field, (String) raw)) {
          return raw;
        }
      }
      when 'image' {
        // A shrunk screenshot from the phone, stored in the rich-text field as an <img> (D-54).
        if (
          raw instanceof String &&
          ((String) raw).length() <= MAX_IMAGE_CHARS &&
          IMAGE_DATA_URL.matcher((String) raw).matches()
        ) {
          return '<p><img src="' +
            (String) raw +
            '" alt="' +
            field.label.escapeHtml4() +
            '"></img></p>';
        }
        errors.put(
          field.name,
          'The screenshot could not be read. Try another image.'
        );
        return null;
      }
      when 'lookup' {
        if (
          raw instanceof String && isRecordOf((String) raw, field.lookupObject)
        ) {
          return raw;
        }
        errors.put(field.name, 'Choose from the list.');
        return null;
      }
      when 'multipicklist' {
        List<Object> items = raw instanceof List<Object>
          ? (List<Object>) raw
          : new List<Object>{ raw };
        List<String> chosen = new List<String>();
        for (Object item : items) {
          if (!(item instanceof String) || !allowed(field, (String) item)) {
            errors.put(field.name, 'Choose from the list.');
            return null;
          }
          chosen.add((String) item);
        }
        return chosen.isEmpty() ? null : String.join(chosen, ';');
      }
      when else {
        if (raw instanceof String) {
          String text = (String) raw;
          if (field.maxLength != null && text.length() > field.maxLength) {
            errors.put(
              field.name,
              'Too long (max ' + field.maxLength + ' characters).'
            );
            return null;
          }
          return text;
        }
      }
    }
    errors.put(
      field.name,
      field.type == 'picklist' ? 'Choose from the list.' : 'Invalid value.'
    );
    return null;
  }

  /**
   * Records for a lookup field of the form, searched **as the rep** by name (only what they can see; active users
   * only for User lookups). The field must be a single-object lookup in the field set: checked with describe, so the
   * search needs no UI API calls.
   */
  public static SalesReportLookupData searchLookup(
    SalesReportOrgApiCalloutService api,
    Schema.SObjectType objectType,
    String fieldSetName,
    String fieldName,
    String rawTerm
  ) {
    Schema.SObjectType target = lookupTarget(
      objectType,
      fieldSetName,
      fieldName
    );
    String term = rawTerm == null
      ? ''
      : rawTerm.normalizeSpace().left(MAX_TERM_LENGTH);
    if (term.length() < SalesReportSettingsService.accountSearchMinChars()) {
      throw SalesReportException.of(
        SalesReportException.QUERY_TOO_SHORT,
        400,
        'Type at least ' +
          SalesReportSettingsService.accountSearchMinChars() +
          ' characters.'
      );
    }
    Boolean isUser = target == User.SObjectType;
    // escapeSingleQuotes escapes quotes and backslashes, then the LIKE wildcards; the object name comes from describe.
    String pattern =
      '\'%' +
      String.escapeSingleQuotes(term).replace('%', '\\%').replace('_', '\\_') +
      '%\'';
    List<Object> records = api.query(
      'SELECT Id, Name' +
        (isUser ? ', Title' : '') +
        ' FROM ' +
        target.getDescribe().getName() +
        ' WHERE Name LIKE ' +
        pattern +
        (isUser ? ' AND IsActive = true' : '') +
        ' ORDER BY Name LIMIT ' +
        MAX_LOOKUP_RESULTS
    );
    SalesReportLookupData data = new SalesReportLookupData();
    for (Object row : records) {
      Map<String, Object> record = (Map<String, Object>) row;
      SalesReportLookupData.Item item = new SalesReportLookupData.Item();
      item.id = (String) record.get('Id');
      item.name = (String) record.get('Name');
      item.detail = isUser ? (String) record.get('Title') : null;
      data.records.add(item);
    }
    return data;
  }

  /** The object a field-set lookup points to; INVALID_INPUT when the field is not a single-object lookup there. */
  private static Schema.SObjectType lookupTarget(
    Schema.SObjectType objectType,
    String fieldSetName,
    String fieldName
  ) {
    Schema.FieldSet fieldSet = objectType.getDescribe()
      .fieldSets.getMap()
      .get(fieldSetName);
    if (fieldSet != null && fieldName != null) {
      for (Schema.FieldSetMember member : fieldSet.getFields()) {
        if (
          member.getFieldPath() == fieldName &&
          member.getType() == Schema.DisplayType.REFERENCE
        ) {
          List<Schema.SObjectType> targets = member.getSObjectField()
            .getDescribe()
            .getReferenceTo();
          if (targets.size() == 1) {
            return targets[0];
          }
        }
      }
    }
    throw SalesReportException.of(
      SalesReportException.INVALID_INPUT,
      400,
      'Field ' + fieldName + ' cannot be searched from LINE.'
    );
  }

  private static Boolean isRecordOf(String value, String objectName) {
    try {
      return Id.valueOf(value).getSObjectType().getDescribe().getName() ==
        objectName;
    } catch (Exception e) {
      return false;
    }
  }

  /** Request body → JSON object; INVALID_INPUT otherwise. */
  public static Map<String, Object> parseBody(String body) {
    Object value;
    try {
      value = JSON.deserializeUntyped(body == null ? '' : body);
    } catch (JSONException e) {
      value = null;
    }
    if (value instanceof Map<String, Object>) {
      return (Map<String, Object>) value;
    }
    throw SalesReportException.of(
      SalesReportException.INVALID_INPUT,
      400,
      'The request body must be a JSON object.'
    );
  }

  /** The body's "values" object (field name → value); empty when missing. */
  public static Map<String, Object> valuesOf(Object raw) {
    if (raw == null) {
      return new Map<String, Object>();
    }
    if (raw instanceof Map<String, Object>) {
      return (Map<String, Object>) raw;
    }
    throw SalesReportException.of(
      SalesReportException.INVALID_INPUT,
      400,
      '"values" must be an object of field name to value.'
    );
  }

  /** A string property of the body, or null. */
  public static String stringOf(Map<String, Object> input, String key) {
    Object value = input.get(key);
    return value instanceof String ? (String) value : null;
  }

  private static Boolean allowed(
    SalesReportFormData.Field field,
    String value
  ) {
    if (field.options == null) {
      return false;
    }
    for (SalesReportFormData.Option option : field.options) {
      if (option.value == value) {
        return true;
      }
    }
    return false;
  }

  private void readPicklistDefaults(Map<String, Object> picklists) {
    for (String name : picklists.keySet()) {
      Map<String, Object> defaultValue = (Map<String, Object>) ((Map<String, Object>) picklists.get(
          name
        ))
        .get('defaultValue');
      if (defaultValue != null && defaultValue.get('value') != null) {
        defaults.put(name, defaultValue.get('value'));
      }
    }
  }

  private void readLayout(Map<String, Object> layout) {
    if (layout == null) {
      return;
    }
    for (Object section : (List<Object>) layout.get('sections')) {
      for (
        Object row : (List<Object>) ((Map<String, Object>) section)
          .get('layoutRows')
      ) {
        for (
          Object item : (List<Object>) ((Map<String, Object>) row)
            .get('layoutItems')
        ) {
          Map<String, Object> layoutItem = (Map<String, Object>) item;
          if (layoutItem.get('required') != true) {
            continue;
          }
          for (
            Object component : (List<Object>) layoutItem.get('layoutComponents')
          ) {
            Object apiName = ((Map<String, Object>) component).get('apiName');
            if (apiName != null) {
              layoutRequired.add((String) apiName);
            }
          }
        }
      }
    }
  }

  /** Null when the rep can't create/edit the field or the form can't show its type. */
  private SalesReportFormData.Field formField(Schema.FieldSetMember member) {
    String name = member.getFieldPath();
    Map<String, Object> info = (Map<String, Object>) fieldInfos.get(name);
    String access = purpose == SalesReportFormService.Purpose.NEW_RECORD
      ? 'createable'
      : 'updateable';
    if (name.contains('.') || info == null || info.get(access) != true) {
      return null;
    }
    String inputType = INPUT_TYPES.get((String) info.get('dataType'));
    String lookupObject = lookupObjectOf(info);
    if (lookupObject != null) {
      inputType = 'lookup';
    }
    // Rich-text fields are offered only as a screenshot picker (D-54), and only on forms that edit records.
    if (info.get('htmlFormatted') == true) {
      inputType = purpose == SalesReportFormService.Purpose.EDIT_RECORD &&
        allowLookups
        ? 'image'
        : null;
    }
    if (inputType == null) {
      SalesReportLogService.warn(
        SOURCE,
        'Field set ' +
          fieldSetName +
          ': ' +
          name +
          ' (' +
          info.get('dataType') +
          ') is not supported on the form and was left out.'
      );
      return null;
    }
    SalesReportFormData.Field field = new SalesReportFormData.Field();
    field.name = name;
    field.label = (String) info.get('label');
    field.type = inputType;
    // A checkbox is required only when the field set says so, and then it must be ticked (e.g. Signed Contract, D-55).
    field.required = inputType == 'boolean'
      ? member.getRequired()
      : (member.getRequired() ||
        info.get('required') == true ||
        layoutRequired.contains(name));
    field.defaultValue = defaults.get(name);
    if (lookupObject != null) {
      field.lookupObject = lookupObject;
      lookupRelationships.put(name, (String) info.get('relationshipName'));
    }
    if (inputType == 'image') {
      field.hasValue = false;
      // Screenshots are always optional on the LINE form, whatever the layout says (user, 2026-11-09).
      field.required = false;
    }
    if (TEXT_TYPES.contains(inputType) && info.get('length') != null) {
      Integer length = Integer.valueOf(info.get('length'));
      field.maxLength = length > 0 ? length : null;
    }
    return field;
  }

  /** The single object a lookup field points to, when this form allows lookups; otherwise null. */
  private String lookupObjectOf(Map<String, Object> info) {
    if (!allowLookups || info.get('dataType') != 'Reference') {
      return null;
    }
    List<Object> targets = (List<Object>) info.get('referenceToInfos');
    if (
      targets == null ||
      targets.size() != 1 ||
      String.isBlank((String) info.get('relationshipName'))
    ) {
      return null;
    }
    return (String) ((Map<String, Object>) targets[0]).get('apiName');
  }

  private void addPicklistValues(List<SalesReportFormData.Field> fields) {
    for (SalesReportFormData.Field field : fields) {
      if (field.type != 'picklist' && field.type != 'multipicklist') {
        continue;
      }
      field.options = new List<SalesReportFormData.Option>();
      Map<String, Object> picklist = (Map<String, Object>) picklists.get(
        field.name
      );
      if (picklist == null) {
        continue;
      }
      for (Object entry : (List<Object>) picklist.get('values')) {
        Map<String, Object> value = (Map<String, Object>) entry;
        SalesReportFormData.Option option = new SalesReportFormData.Option();
        option.value = (String) value.get('value');
        option.label = (String) value.get('label');
        field.options.add(option);
      }
    }
  }
}
