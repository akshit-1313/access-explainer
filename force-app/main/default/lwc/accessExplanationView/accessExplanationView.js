import { LightningElement, api } from "lwc";

const LEVEL_TEXT = {
  Read: { yes: "Can read", no: "Can't read" },
  Edit: { yes: "Can edit", no: "Can't edit" },
  Delete: { yes: "Can delete", no: "Can't delete" }
};

/**
 * Shows one RecordAccessExplanation: Salesforce's verdict for each level, the reasons behind it,
 * field-level security, and a warning whenever the reasons don't fully account for the verdict.
 */
export default class AccessExplanationView extends LightningElement {
  @api explanation;

  get hasExplanation() {
    return Boolean(this.explanation);
  }

  get recordText() {
    const e = this.explanation;
    return e.recordLabel ? `${e.objectLabel} "${e.recordLabel}"` : `${e.objectLabel} ${e.recordId}`;
  }

  get isIncomplete() {
    return this.explanation.fullyExplained === false;
  }

  get isInactive() {
    return this.explanation.userIsActive === false;
  }

  get levels() {
    return (this.explanation.levels || []).map((level) => {
      const text = LEVEL_TEXT[level.name] || { yes: `Can ${level.name}`, no: `Can't ${level.name}` };
      const deniedDespiteReasons = level.status === "UNEXPLAINED_DENIAL";
      // For a denial the engine can't explain, show the reasons it found as well, so the reader can
      // see which one Salesforce doesn't honour.
      const items = deniedDespiteReasons
        ? [...(level.reasons || []), ...(level.blockers || [])]
        : (level.hasAccess ? level.reasons : level.blockers) || [];
      return {
        key: level.name,
        heading: level.hasAccess ? text.yes : text.no,
        iconName: level.hasAccess ? "utility:success" : "utility:ban",
        iconVariant: level.hasAccess ? "success" : "error",
        itemsHeading: deniedDespiteReasons
          ? "Reasons found, which Salesforce doesn't honour"
          : level.hasAccess
            ? "Because"
            : "Blocked by",
        items: items.map((item, index) => ({ key: `${level.name}-${index}`, text: item.summary })),
        hasItems: items.length > 0,
        warning: this.warningFor(level)
      };
    });
  }

  warningFor(level) {
    if (level.status === "UNEXPLAINED_GRANT") {
      return "Salesforce allows this, but Access Explainer found no reason for it.";
    }
    if (level.status === "UNEXPLAINED_DENIAL") {
      return "Salesforce denies this, although the reasons found should allow it.";
    }
    return null;
  }

  /**
   * Notes from the engine, such as a restriction rule that hides the record. When restriction rules
   * couldn't be read, says so wherever Salesforce allows access, because its verdict ignores them.
   */
  get notes() {
    const texts = [...(this.explanation.notes || [])];
    const anyAccess = (this.explanation.levels || []).some((level) => level.hasAccess);
    if (this.explanation.restrictionRulesChecked === false && anyAccess) {
      texts.push(
        "Restriction rules weren't checked: reading them needs the Access_Explainer_Tooling named credential, and Salesforce's verdict ignores them."
      );
    }
    return texts.map((text, index) => ({ key: `note-${index}`, text }));
  }

  get hasNotes() {
    return this.notes.length > 0;
  }

  get hasField() {
    return Boolean(this.explanation.field);
  }

  get fieldHeading() {
    const field = this.explanation.field;
    return `Field: ${field.label} (${field.apiName})`;
  }

  get fieldLines() {
    const field = this.explanation.field;
    if (field.isPermissionable === false) {
      return [{ key: "always", text: "Always visible: this field isn't controlled by field-level security." }];
    }
    const lines = [
      { key: "read", text: `${field.canRead ? "Can see it" : "Can't see it"}${sources(field.readSources)}` },
      { key: "edit", text: `${field.canEdit ? "Can edit it" : "Can't edit it"}${sources(field.editSources)}` }
    ];
    if (field.blocker) {
      lines.push({ key: "blocker", text: field.blocker });
    }
    if (field.status !== "EXPLAINED") {
      lines.push({
        key: "warning",
        text: "Salesforce's answer differs from the profile and permission sets found."
      });
    }
    return lines;
  }
}

function sources(list) {
  return list && list.length ? ` (from ${list.join(", ")})` : "";
}
