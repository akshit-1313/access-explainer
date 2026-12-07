import { createElement } from "lwc";
import AccessExplainer from "c/accessExplainer";
import explain from "@salesforce/apex/RecordAccessExplainerController.explain";
import listFields from "@salesforce/apex/RecordAccessExplainerController.listFields";
import SAMPLE from "../../accessExplanationView/__tests__/sampleExplanation.json";

jest.mock("@salesforce/apex/RecordAccessExplainerController.explain", () => ({ default: jest.fn() }), {
  virtual: true
});
jest.mock(
  "@salesforce/apex/RecordAccessExplainerController.listFields",
  () => {
    const { createApexTestWireAdapter } = require("@salesforce/sfdx-lwc-jest");
    return { default: createApexTestWireAdapter(jest.fn()) };
  },
  { virtual: true }
);

const flush = () => new Promise((resolve) => setTimeout(resolve, 0));

function render() {
  const element = createElement("c-access-explainer", { is: AccessExplainer });
  element.recordId = "001000000000001AAA";
  document.body.appendChild(element);
  return element;
}

function pickUser(element, recordId) {
  element.shadowRoot
    .querySelector("lightning-record-picker")
    .dispatchEvent(new CustomEvent("change", { detail: { recordId } }));
}

describe("c-access-explainer", () => {
  afterEach(() => {
    while (document.body.firstChild) {
      document.body.removeChild(document.body.firstChild);
    }
    jest.clearAllMocks();
  });

  it("disables the button until a user is chosen", async () => {
    const element = render();
    const button = element.shadowRoot.querySelector("lightning-button");
    expect(button.disabled).toBe(true);
    pickUser(element, "005000000000001AAA");
    await flush();
    expect(button.disabled).toBe(false);
  });

  it("offers the record's fields once they load", async () => {
    const element = render();
    listFields.emit([{ label: "Industry (Industry)", value: "Industry" }]);
    await flush();
    const options = element.shadowRoot.querySelector("lightning-combobox").options;
    expect(options.map((o) => o.value)).toEqual(["", "Industry"]);
  });

  it("explains the chosen user's access, with the chosen field", async () => {
    explain.mockResolvedValue(SAMPLE);
    const element = render();
    pickUser(element, "005000000000001AAA");
    element.shadowRoot
      .querySelector("lightning-combobox")
      .dispatchEvent(new CustomEvent("change", { detail: { value: "Industry" } }));
    await flush();
    element.shadowRoot.querySelector("lightning-button").click();
    await flush();

    expect(explain).toHaveBeenCalledWith({
      userId: "005000000000001AAA",
      recordId: "001000000000001AAA",
      fieldApiName: "Industry"
    });
    expect(element.shadowRoot.querySelector("c-access-explanation-view").explanation).toEqual(SAMPLE);
  });

  it("shows Apex errors as readable messages", async () => {
    explain.mockRejectedValue({ body: { message: "You need the Access Explainer User permission set." } });
    const element = render();
    pickUser(element, "005000000000001AAA");
    await flush();
    element.shadowRoot.querySelector("lightning-button").click();
    await flush();

    expect(element.shadowRoot.querySelector(".error").textContent).toBe(
      "You need the Access Explainer User permission set."
    );
    expect(element.shadowRoot.querySelector("c-access-explanation-view")).toBeNull();
  });
});
