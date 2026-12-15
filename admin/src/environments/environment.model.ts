import type { FirebaseOptions } from 'firebase/app';

export interface EmulatorEndpoints {
  readonly authUrl: string;
  readonly firestoreHost: string;
  readonly firestorePort: number;
  readonly functionsHost: string;
  readonly functionsPort: number;
}

export interface AdminEnvironment {
  readonly production: boolean;
  readonly useEmulators: boolean;
  readonly functionsRegion: string;
  readonly firebase: FirebaseOptions;
  readonly emulators?: EmulatorEndpoints;
}

export function isProdConfigPlaceholder(env: AdminEnvironment): boolean {
  if (env.useEmulators) {
    return false;
  }
  const apiKey = env.firebase.apiKey ?? '';
  const appId = env.firebase.appId ?? '';
  return (
    apiKey.length === 0 ||
    appId.length === 0 ||
    apiKey.startsWith('REPLACE_WITH_') ||
    appId.startsWith('REPLACE_WITH_')
  );
}
