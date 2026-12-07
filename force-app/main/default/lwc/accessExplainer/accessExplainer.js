import { LightningElement, api, wire } from "lwc";
import explain from "@salesforce/apex/RecordAccessExplainerController.explain";
import listFields from "@salesforce/apex/RecordAccessExplainerController.listFields";
import { errorMessage } from "c/accessExplainerErrors";

/**
 * Record-page component: pick a user (and optionally a field) and see why they can or can't
 * access the record on the page.
 */
export default class AccessExplainer extends LightningElement {
  @api recordId;
  @api cardTitle = "Why can (or can't) they access this?";

  userId;
  fieldApiName = "";
  explanation;
  error;
  isLoading = false;
  fieldOptions = [{ label: "No field", value: "" }];

  @wire(listFields, { recordId: "$recordId" })
  wiredFields({ data }) {
    if (data) {
      this.fieldOptions = [{ label: "No field", value: "" }, ...data];
    }
  }

  get cannotExplain() {
    return !this.userId || this.isLoading;
  }

  handleUserChange(event) {
    this.userId = event.detail.recordId;
    this.explanation = undefined;
    this.error = undefined;
  }

  handleFieldChange(event) {
    this.fieldApiName = event.detail.value;
  }

  async handleExplain() {
    this.isLoading = true;
    this.error = undefined;
    try {
      this.explanation = await explain({
        userId: this.userId,
        recordId: this.recordId,
        fieldApiName: this.fieldApiName || null
      });
    } catch (e) {
      this.explanation = undefined;
      this.error = errorMessage(e);
    } finally {
      this.isLoading = false;
    }
  }
}
