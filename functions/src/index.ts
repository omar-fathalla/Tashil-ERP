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

export { health } from "./callables/health";
