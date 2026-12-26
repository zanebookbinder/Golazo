import { util } from '@aws-appsync/utils';

/**
 * Upserts a CalorieDay. Called by Muse with the API key (see upsertCalorieDay in resource.ts),
 * so there is no identity.sub to check against ownerId the way putOwned.js does. The key is the
 * credential; it authorizes this one operation and nothing else.
 */
export function request(ctx) {
  const args = ctx.args;
  const now = util.time.nowISO8601();
  const item = { createdAt: now, updatedAt: now };
  for (const name of Object.keys(args)) {
    if (name !== 'ownerId' && name !== 'sk') {
      item[name] = args[name];
    }
  }

  return {
    operation: 'PutItem',
    key: util.dynamodb.toMapValues({ ownerId: args.ownerId, sk: args.sk }),
    attributeValues: util.dynamodb.toMapValues(item),
  };
}

export function response(ctx) {
  if (ctx.error) {
    util.error(ctx.error.message, ctx.error.type);
  }
  return ctx.result;
}
