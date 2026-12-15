import type { AdminEnvironment } from './environment.model';

/**
 * Local development configuration wired to the Firebase Emulator Suite (`firebase.json`).
 */
export const environment: AdminEnvironment = {
  production: false,
  useEmulators: true,
  functionsRegion: 'europe-west1',
  firebase: {
    projectId: 'tashil-erp-dev',
    authDomain: 'tashil-erp-dev.firebaseapp.com',
    storageBucket: 'tashil-erp-dev.firebasestorage.app',
    messagingSenderId: '1093726331788',
    apiKey: 'demo-tashil-erp-dev',
    appId: '1:1093726331788:web:tashiladmindev',
  },
  emulators: {
    authUrl: 'http://127.0.0.1:9099',
    firestoreHost: '127.0.0.1',
    firestorePort: 8080,
    functionsHost: '127.0.0.1',
    functionsPort: 5001,
  },
};
