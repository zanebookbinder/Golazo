import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DeleteCommand, DynamoDBDocumentClient, ScanCommand } from '@aws-sdk/lib-dynamodb';
import { sign } from 'node:crypto';
import { connect, type ClientHttp2Session } from 'node:http2';

const db = DynamoDBDocumentClient.from(new DynamoDBClient({}));

type Device = { ownerId: string; id: string; bundleId: string; environment: string };

const hosts: Record<string, string> = {
  production: 'https://api.push.apple.com',
  sandbox: 'https://api.sandbox.push.apple.com',
};

/** APNs provider token (ES256 JWT); valid for up to an hour, so one per run is plenty. */
function providerToken(): string {
  const encode = (value: object) => Buffer.from(JSON.stringify(value)).toString('base64url');
  const unsigned = `${encode({ alg: 'ES256', kid: process.env.APNS_KEY_ID })}.${encode({ iss: process.env.APNS_TEAM_ID, iat: Math.floor(Date.now() / 1000) })}`;
  const key = Buffer.from(process.env.APNS_KEY ?? '', 'base64').toString('utf8');
  const signature = sign('sha256', new TextEncoder().encode(unsigned), { key, dsaEncoding: 'ieee-p1363' });
  return `${unsigned}.${signature.toString('base64url')}`;
}

function push(session: ClientHttp2Session, jwt: string, device: Device): Promise<{ status: number; reason?: string }> {
  return new Promise((resolve) => {
    const request = session.request({
      ':method': 'POST',
      ':path': `/3/device/${device.id}`,
      authorization: `bearer ${jwt}`,
      'apns-topic': device.bundleId,
      'apns-push-type': 'background',
      'apns-priority': '5',
      // Not worth delivering once the next one is due.
      'apns-expiration': String(Math.floor(Date.now() / 1000) + 25 * 60),
    });
    let status = 0;
    let body = '';
    request.on('response', (headers) => { status = Number(headers[':status']); });
    request.on('data', (chunk) => { body += chunk; });
    request.on('end', () => {
      let reason: string | undefined;
      try { reason = body ? JSON.parse(body).reason : undefined; } catch { /* empty body */ }
      resolve({ status, reason });
    });
    request.on('error', (error) => resolve({ status: 0, reason: error.message }));
    request.end(JSON.stringify({ aps: { 'content-available': 1 } }));
  });
}

export const handler = async () => {
  const devices: Device[] = [];
  let start: Record<string, unknown> | undefined;
  do {
    const page = await db.send(new ScanCommand({ TableName: process.env.DEVICE_TABLE, ExclusiveStartKey: start }));
    devices.push(...((page.Items ?? []) as Device[]));
    start = page.LastEvaluatedKey;
  } while (start);

  const jwt = providerToken();
  const sessions = new Map<string, ClientHttp2Session>();
  let sent = 0;
  for (const device of devices) {
    const host = hosts[device.environment] ?? hosts.production;
    if (!sessions.has(host)) sessions.set(host, connect(host));
    const result = await push(sessions.get(host)!, jwt, device);
    if (result.status === 200) {
      sent++;
    } else if (result.status === 410 || result.reason === 'BadDeviceToken' || result.reason === 'Unregistered') {
      // The app was deleted or the token changed; the app registers its new token on launch.
      await db.send(new DeleteCommand({ TableName: process.env.DEVICE_TABLE, Key: { ownerId: device.ownerId, id: device.id } }));
    } else {
      console.log(`Push to ${device.bundleId} failed: ${result.status} ${result.reason ?? ''}`);
    }
  }
  for (const session of sessions.values()) session.close();
  console.log(`Woke ${sent} of ${devices.length} devices`);
};
