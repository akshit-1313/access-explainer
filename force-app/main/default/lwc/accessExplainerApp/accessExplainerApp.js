import { LightningElement } from "lwc";
import explain from "@salesforce/apex/RecordAccessExplainerController.explain";
import { errorMessage } from "c/accessExplainerErrors";

const ID_PATTERN = /^[a-zA-Z0-9]{15}([a-zA-Z0-9]{3})?$/;

/**
 * App-page component: any user, any record Id, optionally a field.
 */
export default class AccessExplainerApp extends LightningElement {
  userId;
  recordId = "";
  fieldApiName = "";
  explanation;
  error;
  isLoading = false;

  get cannotExplain() {
    return !this.userId || !ID_PATTERN.test(this.recordId.trim()) || this.isLoading;
  }

  handleUserChange(event) {
    this.userId = event.detail.recordId;
  }

  handleRecordIdChange(event) {
    this.recordId = event.detail.value || "";
  }

  handleFieldChange(event) {
    this.fieldApiName = event.detail.value || "";
  }

  async handleExplain() {
    this.isLoading = true;
    this.error = undefined;
    try {
      this.explanation = await explain({
        userId: this.userId,
        recordId: this.recordId.trim(),
        fieldApiName: this.fieldApiName.trim() || null
      });
    } catch (e) {
      this.explanation = undefined;
      this.error = errorMessage(e);
    } finally {
      this.isLoading = false;
    }
  }
}
