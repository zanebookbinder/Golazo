import { defineFunction, secret } from '@aws-amplify/backend';

/** Every 30 minutes, a silent push to each registered iPhone and Watch so Golazo wakes and uploads. */
export const wakeDevices = defineFunction({
  name: 'wake-devices',
  entry: './handler.ts',
  schedule: 'every 30m',
  timeoutSeconds: 60,
  // Reads a data table, so it lives in the data stack (see accept-invite).
  resourceGroupName: 'data',
  environment: {
    /** The APNs .p8 key, base64-encoded. */
    APNS_KEY: secret('APNS_KEY'),
    APNS_KEY_ID: 'VV9CF29XF3',
    APNS_TEAM_ID: 'XFNCN2MARQ',
  },
});
