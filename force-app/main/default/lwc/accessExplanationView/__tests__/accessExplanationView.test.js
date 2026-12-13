import { createElement } from "lwc";
import AccessExplanationView from "c/accessExplanationView";
import SAMPLE from "./sampleExplanation.json";

function render(explanation) {
  const element = createElement("c-access-explanation-view", { is: AccessExplanationView });
  element.explanation = explanation;
  document.body.appendChild(element);
  return element;
}

function texts(element, selector) {
  return Array.from(element.shadowRoot.querySelectorAll(selector)).map((node) => node.textContent);
}

function clone() {
  return JSON.parse(JSON.stringify(SAMPLE));
}

describe("c-access-explanation-view", () => {
  afterEach(() => {
    while (document.body.firstChild) {
      document.body.removeChild(document.body.firstChild);
    }
  });

  it("renders nothing without an explanation", () => {
    const element = render(undefined);
    expect(element.shadowRoot.querySelector(".level")).toBeNull();
  });

  it("shows Salesforce's verdict for each level with its reasons or blockers", () => {
    const element = render(clone());
    expect(texts(element, ".level-heading")).toEqual(["Can read", "Can't edit", "Can't delete"]);
    const items = texts(element, ".level-item");
    expect(items).toContain("A manual share gives Priya Viewer Read access directly.");
    expect(items).toContain("Edit needs Edit sharing access. Sharing gives only Read access.");
    expect(element.shadowRoot.textContent).toContain('Account "Acme"');
  });

  it("falls back to the record Id when the viewer can't see the name", () => {
    const explanation = clone();
    explanation.recordLabel = null;
    const element = render(explanation);
    expect(element.shadowRoot.textContent).toContain("Account 001000000000001AAA");
  });

  it("warns when the reasons don't account for Salesforce's verdict", () => {
    const explanation = clone();
    explanation.fullyExplained = false;
    explanation.levels[1].status = "UNEXPLAINED_GRANT";
    explanation.levels[2].status = "UNEXPLAINED_DENIAL";
    const element = render(explanation);
    expect(element.shadowRoot.querySelector(".slds-alert_warning")).not.toBeNull();
    const warnings = texts(element, ".level-warning");
    expect(warnings).toEqual([
      "Salesforce allows this, but Access Explainer found no reason for it.",
      "Salesforce denies this, although the reasons found should allow it."
    ]);
  });

  it("lists the reasons found for a denial Salesforce doesn't explain", () => {
    const explanation = clone();
    explanation.levels[1].status = "UNEXPLAINED_DENIAL";
    explanation.levels[1].reasons = [{ kind: "PARENT_RECORD", summary: "Modify All on Account gives full access." }];
    explanation.levels[1].blockers = [];
    const element = render(explanation);
    expect(element.shadowRoot.textContent).toContain("Reasons found, which Salesforce doesn't honour");
    expect(texts(element, ".level-item")).toContain("Modify All on Account gives full access.");
  });

  it("copes with a denial that comes without any reasons or blockers", () => {
    const explanation = clone();
    explanation.levels[1].status = "UNEXPLAINED_DENIAL";
    delete explanation.levels[1].reasons;
    delete explanation.levels[1].blockers;
    explanation.levels[2].reasons = null;
    explanation.levels[2].blockers = null;
    const element = render(explanation);
    expect(texts(element, ".level-heading")).toEqual(["Can read", "Can't edit", "Can't delete"]);
  });

  it("shows the engine's notes, such as a restriction rule that hides the record", () => {
    const explanation = clone();
    explanation.restrictionRulesChecked = true;
    explanation.notes = [
      "Salesforce's own access check (UserRecordAccess) says Priya Viewer has access, but it ignores restriction rules."
    ];
    const element = render(explanation);
    expect(texts(element, ".note")).toEqual(explanation.notes);
  });

  it("says restriction rules weren't checked only where Salesforce allows access", () => {
    const unchecked = clone();
    unchecked.restrictionRulesChecked = false;
    const element = render(unchecked);
    expect(texts(element, ".note")[0]).toContain("Restriction rules weren't checked");

    const denied = clone();
    denied.restrictionRulesChecked = false;
    denied.levels.forEach((level) => {
      level.hasAccess = false;
    });
    const deniedElement = render(denied);
    expect(deniedElement.shadowRoot.querySelector(".note")).toBeNull();
  });

  it("flags inactive users", () => {
    const explanation = clone();
    explanation.userIsActive = false;
    expect(render(explanation).shadowRoot.textContent).toContain("is an inactive user");
  });

  it("shows field-level security with its sources", () => {
    const element = render(clone());
    expect(texts(element, ".field-line")).toEqual(["Can see it (from profile Standard User)", "Can't edit it"]);
  });

  it("explains fields outside field-level security and field disagreements", () => {
    const always = clone();
    always.field.isPermissionable = false;
    expect(texts(render(always), ".field-line")[0]).toContain("Always visible");

    const differs = clone();
    differs.field.status = "UNEXPLAINED_GRANT";
    expect(texts(render(differs), ".field-line")).toContain(
      "Salesforce's answer differs from the profile and permission sets found."
    );
  });

  it("handles a missing field and unknown level names", () => {
    const explanation = clone();
    explanation.field = null;
    explanation.levels = [{ name: "Transfer", hasAccess: true, status: "EXPLAINED", reasons: [], blockers: [] }];
    const element = render(explanation);
    expect(element.shadowRoot.querySelector(".field")).toBeNull();
    expect(texts(element, ".level-heading")).toEqual(["Can Transfer"]);
  });
});
