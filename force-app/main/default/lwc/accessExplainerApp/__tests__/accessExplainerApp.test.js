import { createElement } from "lwc";
import AccessExplainerApp from "c/accessExplainerApp";
import explain from "@salesforce/apex/RecordAccessExplainerController.explain";
import SAMPLE from "../../accessExplanationView/__tests__/sampleExplanation.json";

jest.mock("@salesforce/apex/RecordAccessExplainerController.explain", () => ({ default: jest.fn() }), {
  virtual: true
});

const flush = () => new Promise((resolve) => setTimeout(resolve, 0));

function render() {
  const element = createElement("c-access-explainer-app", { is: AccessExplainerApp });
  document.body.appendChild(element);
  return element;
}

function inputs(element) {
  return element.shadowRoot.querySelectorAll("lightning-input");
}

async function fill(element, { userId, recordId, field }) {
  if (userId) {
    element.shadowRoot
      .querySelector("lightning-record-picker")
      .dispatchEvent(new CustomEvent("change", { detail: { recordId: userId } }));
  }
  if (recordId !== undefined) {
    inputs(element)[0].dispatchEvent(new CustomEvent("change", { detail: { value: recordId } }));
  }
  if (field !== undefined) {
    inputs(element)[1].dispatchEvent(new CustomEvent("change", { detail: { value: field } }));
  }
  await flush();
}

describe("c-access-explainer-app", () => {
  afterEach(() => {
    while (document.body.firstChild) {
      document.body.removeChild(document.body.firstChild);
    }
    jest.clearAllMocks();
  });

  it("needs a user and a well-formed record Id", async () => {
    const element = render();
    const button = element.shadowRoot.querySelector("lightning-button");
    await fill(element, { userId: "005000000000001AAA", recordId: "not an id" });
    expect(button.disabled).toBe(true);
    await fill(element, { recordId: " 001000000000001 " });
    expect(button.disabled).toBe(false);
  });

  it("explains any record, trimming the inputs", async () => {
    explain.mockResolvedValue(SAMPLE);
    const element = render();
    await fill(element, { userId: "005000000000001AAA", recordId: " 001000000000001AAA ", field: " Industry " });
    element.shadowRoot.querySelector("lightning-button").click();
    await flush();

    expect(explain).toHaveBeenCalledWith({
      userId: "005000000000001AAA",
      recordId: "001000000000001AAA",
      fieldApiName: "Industry"
    });
    expect(element.shadowRoot.querySelector("c-access-explanation-view")).not.toBeNull();
  });

  it("sends no field when none is given, and shows errors", async () => {
    explain.mockRejectedValue({ body: [{ message: "First." }, { message: "Second." }] });
    const element = render();
    await fill(element, { userId: "005000000000001AAA", recordId: "001000000000001AAA", field: "" });
    element.shadowRoot.querySelector("lightning-button").click();
    await flush();

    expect(explain.mock.calls[0][0].fieldApiName).toBeNull();
    expect(element.shadowRoot.querySelector(".error").textContent).toBe("First. Second.");
  });

  it("treats a cleared input as empty", async () => {
    const element = render();
    await fill(element, { userId: "005000000000001AAA", recordId: null, field: null });
    expect(element.shadowRoot.querySelector("lightning-button").disabled).toBe(true);
  });
});
