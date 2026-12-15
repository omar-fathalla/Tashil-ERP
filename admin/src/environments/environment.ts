import type { AdminEnvironment } from './environment.model';

/**
 * Production environment configuration for Firebase Hosting (`tashil-erp-prod`).
 *
 * Replace `apiKey` and `appId` with the public Web App values after registering
 * the Admin Web App in the Firebase Console (never commit private secrets).
 */
export const environment: AdminEnvironment = {
  production: true,
  useEmulators: false,
  functionsRegion: 'europe-west1',
  firebase: {
    projectId: 'tashil-erp-prod',
    authDomain: 'tashil-erp-prod.firebaseapp.com',
    storageBucket: 'tashil-erp-prod.firebasestorage.app',
    messagingSenderId: '419105044872',
    apiKey: 'REPLACE_WITH_PROD_WEB_API_KEY',
    appId: 'REPLACE_WITH_PROD_WEB_APP_ID',
  },
};
