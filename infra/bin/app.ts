import * as cdk from 'aws-cdk-lib';
import { resolveStageConfig } from '../lib/config.js';
import { FianakamsStack } from '../lib/fianakams-stack.js';

const awsProfile = process.env.AWS_PROFILE;
if (awsProfile && awsProfile !== 'default') {
  throw new Error(
    `AWS_PROFILE=${awsProfile} refusé : Fianakams utilise le profil AWS « default » de ce poste (voir README).`,
  );
}

const app = new cdk.App();
const config = resolveStageConfig((key) => app.node.tryGetContext(key));

const account = process.env.CDK_DEFAULT_ACCOUNT;
const region = process.env.CDK_DEFAULT_REGION;

new FianakamsStack(app, `Fianakams-${config.stage}`, {
  config,
  ...(account && region ? { env: { account, region } } : {}),
  description: `Fianakams (${config.stage}) — socle étape 0, non déployé par défaut.`,
});

cdk.Tags.of(app).add('project', 'fianakams');
cdk.Tags.of(app).add('stage', config.stage);
