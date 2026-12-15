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
