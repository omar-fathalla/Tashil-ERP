import {
  assertFails,
  initializeTestEnvironment,
  RulesTestEnvironment,
} from "@firebase/rules-unit-testing";
import { doc, getDoc, setDoc } from "firebase/firestore";
import * as fs from "node:fs";
import * as path from "node:path";
import { afterAll, beforeAll, beforeEach, describe, it } from "vitest";

const PROJECT_ID = process.env.GCLOUD_PROJECT ?? "tashil-erp-dev";
const FIRESTORE_HOST_PORT = process.env.FIRESTORE_EMULATOR_HOST ?? "127.0.0.1:8080";
const [HOST = "127.0.0.1", PORT_STR = "8080"] = FIRESTORE_HOST_PORT.split(":");
const PORT = Number(PORT_STR);

describe("Step 02 placeholder firestore.rules (deny-all)", () => {
  let testEnv: RulesTestEnvironment;

  beforeAll(async () => {
    const rules = fs.readFileSync(
      path.resolve(__dirname, "../../../firestore.rules"),
      "utf8"
    );
    testEnv = await initializeTestEnvironment({
      projectId: PROJECT_ID,
      firestore: {
        host: HOST,
        port: PORT,
        rules,
      },
    });
  });

  beforeEach(async () => {
    await testEnv.clearFirestore();
  });

  afterAll(async () => {
    await testEnv.cleanup();
  });

  it("denies unauthenticated reads and writes", async () => {
    const db = testEnv.unauthenticatedContext().firestore();
    await assertFails(getDoc(doc(db, "companies/c1/products/p1")));
    await assertFails(
      setDoc(doc(db, "companies/c1/products/p1"), { name: "Sugar" })
    );
  });

  it("denies authenticated reads and writes until Step 03 rules land", async () => {
    const db = testEnv
      .authenticatedContext("user-1", { cid: "c1", role: "owner" })
      .firestore();
    await assertFails(getDoc(doc(db, "companies/c1/products/p1")));
    await assertFails(
      setDoc(doc(db, "companies/c1/products/p1"), { name: "Sugar" })
    );
    await assertFails(getDoc(doc(db, "users/user-1")));
  });
});
