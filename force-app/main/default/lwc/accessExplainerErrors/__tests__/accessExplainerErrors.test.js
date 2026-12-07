import { errorMessage } from "c/accessExplainerErrors";

describe("errorMessage", () => {
  it("reads every error shape the components can receive", () => {
    expect(errorMessage(undefined)).toBe("Something went wrong.");
    expect(errorMessage({ body: { message: "Apex says no." } })).toBe("Apex says no.");
    expect(errorMessage({ body: [{ message: "A." }, { message: "B." }] })).toBe("A. B.");
    expect(errorMessage({ body: {}, message: "Network down." })).toBe("Network down.");
    expect(errorMessage({})).toBe("Something went wrong.");
  });
});
