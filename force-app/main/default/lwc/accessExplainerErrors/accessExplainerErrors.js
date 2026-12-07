/**
 * Turns an Apex or Lightning Data Service error into one readable message.
 */
export function errorMessage(error) {
  if (!error) {
    return "Something went wrong.";
  }
  if (error.body) {
    if (Array.isArray(error.body)) {
      return error.body.map((part) => part.message).join(" ");
    }
    if (error.body.message) {
      return error.body.message;
    }
  }
  return error.message || "Something went wrong.";
}
