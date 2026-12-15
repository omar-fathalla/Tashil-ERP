import { EnvironmentProviders } from '@angular/core';
import { getApp, getApps, initializeApp, provideFirebaseApp } from '@angular/fire/app';
import { Auth, connectAuthEmulator, getAuth, provideAuth } from '@angular/fire/auth';
import {
  connectFirestoreEmulator,
  Firestore,
  getFirestore,
  provideFirestore,
} from '@angular/fire/firestore';
import {
  connectFunctionsEmulator,
  Functions,
  getFunctions,
  provideFunctions,
} from '@angular/fire/functions';
import { environment } from '../../../environments/environment';
import type { AdminEnvironment } from '../../../environments/environment.model';

const connectedAuthInstances = new WeakSet<Auth>();
const connectedFirestoreInstances = new WeakSet<Firestore>();
const connectedFunctionsInstances = new WeakSet<Functions>();

/**
 * Configures Firebase App, Auth, Firestore, and Cloud Functions (`europe-west1`),
 * automatically wiring local Firebase Emulators when `env.useEmulators` is enabled.
 */
export function provideAdminFirebase(env: AdminEnvironment = environment): EnvironmentProviders[] {
  return [
    provideFirebaseApp(() =>
      getApps().length > 0 ? getApp() : initializeApp(env.firebase),
    ),
    provideAuth(() => {
      const auth = getAuth();
      if (env.useEmulators && env.emulators && !connectedAuthInstances.has(auth)) {
        connectAuthEmulator(auth, env.emulators.authUrl, { disableWarnings: true });
        connectedAuthInstances.add(auth);
      }
      return auth;
    }),
    provideFirestore(() => {
      const firestore = getFirestore();
      if (env.useEmulators && env.emulators && !connectedFirestoreInstances.has(firestore)) {
        connectFirestoreEmulator(
          firestore,
          env.emulators.firestoreHost,
          env.emulators.firestorePort,
        );
        connectedFirestoreInstances.add(firestore);
      }
      return firestore;
    }),
    provideFunctions(() => {
      const functions = getFunctions(getApp(), env.functionsRegion);
      if (env.useEmulators && env.emulators && !connectedFunctionsInstances.has(functions)) {
        connectFunctionsEmulator(
          functions,
          env.emulators.functionsHost,
          env.emulators.functionsPort,
        );
        connectedFunctionsInstances.add(functions);
      }
      return functions;
    }),
  ];
}
