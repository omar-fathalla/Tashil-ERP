import { getApps, initializeApp } from "firebase-admin/app";
import { setGlobalOptions } from "firebase-functions/v2";
import { DEFAULT_MAX_INSTANCES, REGION } from "./core/config";

setGlobalOptions({
  region: REGION,
  maxInstances: DEFAULT_MAX_INSTANCES,
});

if (getApps().length === 0) {
  initializeApp();
}

export { activateDevice } from "./callables/activateDevice";
export { createCompany } from "./callables/createCompany";
export { ensureCashCustomer } from "./callables/ensureCashCustomer";
export { health } from "./callables/health";
export { listCompanyBranches } from "./callables/listCompanyBranches";
export { refreshClaims } from "./callables/refreshClaims";
export { resolveDeadLetter } from "./callables/resolveDeadLetter";
export { retryEtaDocument } from "./callables/retryEtaDocument";
export { retryProjectionFailure } from "./callables/retryProjectionFailure";
export { revokeDevice } from "./callables/revokeDevice";
export { setCompanyModules } from "./callables/setCompanyModules";
export { syncPush } from "./callables/syncPush";
export { upsertEtaSettings } from "./callables/upsertEtaSettings";
export { upsertMaster } from "./callables/upsertMaster";
export { upsertMember } from "./callables/upsertMember";
export { upsertRole } from "./callables/upsertRole";
export { processEtaQueue } from "./eta";
export {
  disableRevokedDevicesAuth,
  projectDeviceDocument,
  sweepProjections,
} from "./projector";
