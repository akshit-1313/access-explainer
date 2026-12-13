/**
 * Turns a RecordAccessExplanation into plain English, for the Agentforce action and for anyone
 * who wants the answer as text rather than a tree.
 */
public inherited sharing class RecordAccessNarrator {
  public static String narrate(RecordAccessExplanation explanation) {
    List<String> lines = new List<String>();
    String subject = explanation.userName;
    String thing = recordPhrase(explanation);

    RecordAccessExplanation.LevelVerdict read = explanation.level(RecordAccessExplainer.READ);
    RecordAccessExplanation.LevelVerdict edit = explanation.level(RecordAccessExplainer.EDIT);
    RecordAccessExplanation.LevelVerdict deletion = explanation.level(RecordAccessExplainer.DELETE_LEVEL);

    lines.add(
      subject +
        ' ' +
        (read.hasAccess ? 'can' : 'can\'t') +
        ' read ' +
        thing +
        ', ' +
        (edit.hasAccess ? 'can' : 'can\'t') +
        ' edit it, and ' +
        (deletion.hasAccess ? 'can' : 'can\'t') +
        ' delete it.'
    );
    if (explanation.userIsActive == false) {
      lines.add('Note: ' + subject + ' is an inactive user.');
    }
    for (RecordAccessExplanation.LevelVerdict level : explanation.levels) {
      lines.add(describeLevel(subject, level));
    }
    if (explanation.field != null) {
      lines.add(describeField(subject, explanation.field));
    }
    lines.addAll(explanation.notes);
    if (explanation.fullyExplained != true) {
      lines.add(
        'Salesforce\'s answer and the reasons found don\'t fully match, so something Access Explainer can\'t read is involved (for example an Experience Cloud sharing set or share group, or a custom object with "Grant Access Using Hierarchies" turned off). Salesforce\'s own answer is shown above; the reasons are incomplete.'
      );
    }
    return String.join(lines, '\n');
  }

  private static String describeLevel(String subject, RecordAccessExplanation.LevelVerdict level) {
    String action = level.name.toLowerCase();
    if (level.hasAccess) {
      List<String> reasons = summaries(level.reasons);
      if (reasons.isEmpty()) {
        return 'Can ' + action + ': Salesforce allows it, but no reason was found.';
      }
      return 'Can ' + action + ' because: ' + String.join(reasons, ' ');
    }
    List<String> blockers = summaries(level.blockers);
    if (level.status == RecordAccessExplanation.UNEXPLAINED_DENIAL) {
      // Show what the engine found, so the reader can see which reason Salesforce doesn't honour.
      String text =
        'Can\'t ' +
        action +
        ': Salesforce denies it, although these reasons found should allow it: ' +
        String.join(summaries(level.reasons), ' ');
      return blockers.isEmpty() ? text : text + ' ' + String.join(blockers, ' ');
    }
    if (blockers.isEmpty()) {
      return 'Can\'t ' + action + ': Salesforce denies it.';
    }
    return 'Can\'t ' + action + ': ' + String.join(blockers, ' ');
  }

  private static String describeField(String subject, RecordAccessExplanation.FieldVerdict field) {
    String name = 'the ' + field.label + ' field';
    if (field.isPermissionable == false) {
      return subject + ' can always see ' + name + ': it isn\'t controlled by field-level security.';
    }
    String text =
      subject +
      ' ' +
      (field.canRead ? 'can' : 'can\'t') +
      ' see ' +
      name +
      ' and ' +
      (field.canEdit ? 'can' : 'can\'t') +
      ' edit it.';
    if (!field.readSources.isEmpty()) {
      text += ' Read access comes from ' + String.join(field.readSources, ', ') + '.';
    }
    if (!field.editSources.isEmpty()) {
      text += ' Edit access comes from ' + String.join(field.editSources, ', ') + '.';
    }
    if (String.isNotBlank(field.blocker)) {
      text += ' ' + field.blocker;
    } else if (!field.canRead) {
      text += ' No profile or permission set assigned to them grants it.';
    }
    return text;
  }

  private static String recordPhrase(RecordAccessExplanation explanation) {
    if (String.isNotBlank(explanation.recordLabel)) {
      return explanation.objectLabel + ' "' + explanation.recordLabel + '"';
    }
    return 'this ' + explanation.objectLabel + ' (' + explanation.recordId + ')';
  }

  private static List<String> summaries(List<RecordAccessReason> reasons) {
    List<String> texts = new List<String>();
    for (RecordAccessReason reason : reasons) {
      texts.add(reason.summary);
    }
    return texts;
  }
}
