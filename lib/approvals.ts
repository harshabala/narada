import {
  DEFAULT_APPROVAL_TTL_SECONDS,
  Store,
  openStore,
  type ApprovalRow,
  type ApprovalScope,
  type ApprovalStatus,
  type ListApprovalsOptions,
  type RequestApprovalOptions,
  type ResolveApprovalOptions,
  type WaitForApprovalOptions,
} from "./store.ts";

export {
  DEFAULT_APPROVAL_TTL_SECONDS,
  type ApprovalRow,
  type ApprovalScope,
  type ApprovalStatus,
  type ListApprovalsOptions,
  type RequestApprovalOptions,
  type ResolveApprovalOptions,
  type WaitForApprovalOptions,
};

export const DEFAULT_APPROVAL_TIMEOUT_MS = DEFAULT_APPROVAL_TTL_SECONDS * 1000;

function isStore(v: unknown): v is Store {
  return v instanceof Store || (Boolean(v) && typeof v === "object" && typeof (v as any).requestApproval === "function");
}

export function requestApproval(store: Store, opts: RequestApprovalOptions): ApprovalRow;
export function requestApproval(opts: RequestApprovalOptions & { store?: Store }): ApprovalRow;
export function requestApproval(
  storeOrOpts: Store | (RequestApprovalOptions & { store?: Store }),
  maybeOpts?: RequestApprovalOptions,
): ApprovalRow {
  if (isStore(storeOrOpts)) {
    return storeOrOpts.requestApproval(maybeOpts!);
  }
  const { store, ...opts } = storeOrOpts;
  return (store ?? openStore()).requestApproval(opts);
}

export function resolveApproval(store: Store, opts: ResolveApprovalOptions): ApprovalRow;
export function resolveApproval(opts: ResolveApprovalOptions & { store?: Store }): ApprovalRow;
export function resolveApproval(
  storeOrOpts: Store | (ResolveApprovalOptions & { store?: Store }),
  maybeOpts?: ResolveApprovalOptions,
): ApprovalRow {
  if (isStore(storeOrOpts)) {
    return storeOrOpts.resolveApproval(maybeOpts!);
  }
  const { store, ...opts } = storeOrOpts;
  return (store ?? openStore()).resolveApproval(opts);
}

export function getApproval(store: Store, approvalId: string): ApprovalRow | null;
export function getApproval(approvalId: string, store?: Store): ApprovalRow | null;
export function getApproval(storeOrId: Store | string, idOrStore?: string | Store): ApprovalRow | null {
  if (isStore(storeOrId)) {
    return storeOrId.getApproval(String(idOrStore ?? ""));
  }
  const store = isStore(idOrStore) ? idOrStore : openStore();
  return store.getApproval(storeOrId);
}

export function listApprovals(store: Store, opts?: ListApprovalsOptions): ApprovalRow[];
export function listApprovals(opts?: ListApprovalsOptions & { store?: Store }): ApprovalRow[];
export function listApprovals(
  storeOrOpts?: Store | (ListApprovalsOptions & { store?: Store }),
  maybeOpts?: ListApprovalsOptions,
): ApprovalRow[] {
  if (isStore(storeOrOpts)) {
    return storeOrOpts.listApprovals(maybeOpts);
  }
  const { store, ...opts } = storeOrOpts ?? {};
  return (store ?? openStore()).listApprovals(opts);
}

export function waitForApproval(store: Store, approvalId: string, opts?: WaitForApprovalOptions): Promise<ApprovalRow>;
export function waitForApproval(approvalId: string, opts?: WaitForApprovalOptions & { store?: Store }): Promise<ApprovalRow>;
export function waitForApproval(
  storeOrId: Store | string,
  idOrOpts?: string | (WaitForApprovalOptions & { store?: Store }),
  maybeOpts?: WaitForApprovalOptions,
): Promise<ApprovalRow> {
  if (isStore(storeOrId)) {
    return storeOrId.waitForApproval(String(idOrOpts ?? ""), maybeOpts);
  }
  const { store, ...opts } = (idOrOpts as (WaitForApprovalOptions & { store?: Store }) | undefined) ?? {};
  return (store ?? openStore()).waitForApproval(storeOrId, opts);
}
