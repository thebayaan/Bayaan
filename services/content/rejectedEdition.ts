// The verified edition violates a local content limit. Retrying the same
// version cannot fix it, unlike a failed download or a missing cache.
export class RejectedEditionError extends Error {}
