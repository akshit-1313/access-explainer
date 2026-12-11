/**
 * Agentforce (and Flow) action: explains in plain English why a user can or can't access a record.
 * The label and descriptions below are what the agent's reasoning engine reads to decide when to
 * call the action and what to pass, so they say exactly what goes in and what comes out.
 */
public with sharing class ExplainRecordAccessAction {
  /** Each explanation costs about 15 SOQL queries; leave headroom for the rest of the transaction. */
  private static final Integer SOQL_HEADROOM = 20;

  public class Request {
    @InvocableVariable(
      label='User'
      description='The user whose access to explain: their user Id, username, or full name (for example "Priya Sharma").'
      required=true
    )
    public String user;

    @InvocableVariable(label='Record Id' description='The 15- or 18-character Id of the record.' required=true)
    public String recordId;

    @InvocableVariable(
      label='Field API Name'
      description='Optional. The API name of a field on the record, such as Priority or Industry, to also explain field-level access.'
    )
    public String fieldApiName;
  }

  public class Result {
    @InvocableVariable(
      label='Explanation'
      description='Plain-English explanation of whether the user can read, edit and delete the record, and why.'
    )
    public String explanation;

    @InvocableVariable(label='Can Read' description='True if Salesforce lets the user read the record.')
    public Boolean canRead;

    @InvocableVariable(label='Can Edit' description='True if Salesforce lets the user edit the record.')
    public Boolean canEdit;

    @InvocableVariable(label='Can Delete' description='True if Salesforce lets the user delete the record.')
    public Boolean canDelete;
  }

  @InvocableMethod(
    label='Explain Record Access'
    description='Explains why a specific user can or cannot read, edit or delete a specific Salesforce record, and optionally see or edit one of its fields. Use it for questions like "Why can\'t Priya see this case?" or "Who gave Rahul edit access to this account?". Covers ownership, org-wide defaults, role hierarchy, sharing rules, manual shares, queues, account sharing, permission sets, profiles and field-level security. Each call answers a handful of user and record pairs (about 6 to 9); ask about more in separate calls.'
    category='Access Explainer'
  )
  public static List<Result> explain(List<Request> requests) {
    List<Result> results = new List<Result>();
    // One facts instance for every request: a user's roles, groups and permissions are read once.
    RecordAccessFacts facts = RecordAccessExplainerService.facts();
    for (Request request : requests) {
      results.add(explainOne(request, facts));
    }
    return results;
  }

  private static Result explainOne(Request request, RecordAccessFacts facts) {
    Result result = new Result();
    if (request == null || String.isBlank(request.user) || String.isBlank(request.recordId)) {
      result.explanation = 'Give both a user (name, username or Id) and a record Id.';
      return result;
    }
    if (Limits.getLimitQueries() - Limits.getQueries() < SOQL_HEADROOM) {
      result.explanation = 'Too many explanations were requested at once. Ask about fewer records at a time.';
      return result;
    }
    try {
      Id userId = resolveUser(request.user);
      Id recordId = Id.valueOf(request.recordId.trim());
      RecordAccessExplanation explanation = RecordAccessExplainerService.explain(
        userId,
        recordId,
        request.fieldApiName,
        facts
      );
      result.explanation = RecordAccessNarrator.narrate(explanation);
      result.canRead = explanation.level(RecordAccessExplainer.READ).hasAccess;
      result.canEdit = explanation.level(RecordAccessExplainer.EDIT).hasAccess;
      result.canDelete = explanation.level(RecordAccessExplainer.DELETE_LEVEL).hasAccess;
    } catch (UserLookupException e) {
      result.explanation = e.getMessage();
    } catch (RecordAccessExplainerService.AccessExplainerException e) {
      result.explanation = e.getMessage();
    } catch (StringException e) {
      result.explanation = '"' + request.recordId + '" isn\'t a valid record Id.';
    } catch (Exception e) {
      // One bad request must not fail the others in the same call.
      result.explanation = 'Access Explainer couldn\'t explain this request: ' + e.getMessage();
    }
    return result;
  }

  private class UserLookupException extends Exception {
  }

  /**
   * Accepts a user Id, a username, or a full name; refuses ambiguous names instead of guessing.
   * Inactive users are searched too: an inactive user asked about by name must never be silently
   * swapped for an active user with the same name.
   */
  @TestVisible
  private static Id resolveUser(String userText) {
    String value = userText == null ? '' : userText.trim();
    if (value.length() == 15 || value.length() == 18) {
      try {
        Id candidate = Id.valueOf(value);
        if (candidate.getSObjectType() == Schema.User.SObjectType) {
          return candidate;
        }
      } catch (StringException e) {
        // Not an Id; try it as a name below.
        System.debug(LoggingLevel.FINEST, 'Not a user Id: ' + e.getMessage());
      }
    }
    List<User> matches = [
      SELECT Id, Name, Username, IsActive
      FROM User
      WHERE Username = :value OR Name = :value
      WITH USER_MODE
      LIMIT 5
    ];
    if (matches.isEmpty()) {
      throw new UserLookupException('No user is called "' + value + '". Use their full name, username or user Id.');
    }
    if (matches.size() > 1) {
      List<String> usernames = new List<String>();
      for (User match : matches) {
        usernames.add(match.Username + (match.IsActive ? '' : ' (inactive)'));
      }
      throw new UserLookupException(
        'More than one user matches "' + value + '": ' + String.join(usernames, ', ') + '. Which one do you mean?'
      );
    }
    return matches[0].Id;
  }
}
