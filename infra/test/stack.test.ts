import * as cdk from 'aws-cdk-lib';
import { Match, Template } from 'aws-cdk-lib/assertions';
import { describe, expect, it } from 'vitest';
import { resolveStageConfig } from '../lib/config.js';
import { FianakamsStack, TABLE_NAMES } from '../lib/fianakams-stack.js';

function synth(context: Record<string, string>): Template {
  const app = new cdk.App({ context: { 'aws:cdk:bundling-stacks': [] } });
  const config = resolveStageConfig((key) => context[key]);
  const stack = new FianakamsStack(app, `Test-${config.stage}`, { config });
  return Template.fromStack(stack);
}

describe('configuration des environnements', () => {
  it('exige un stage explicite', () => {
    expect(() => resolveStageConfig(() => undefined)).toThrow(/stage/);
  });

  it('exige une origine https pour staging et prod', () => {
    expect(() => resolveStageConfig((k) => (k === 'stage' ? 'staging' : undefined))).toThrow(/webOrigin/);
    expect(() =>
      resolveStageConfig((k) => ({ stage: 'prod', webOrigin: 'http://exemple.invalid' })[k]),
    ).toThrow(/webOrigin/);
  });

  it('refuse un budget incomplet', () => {
    expect(() => resolveStageConfig((k) => ({ stage: 'dev', budgetMonthlyUsd: '20' })[k])).toThrow(/budget/);
  });
});

describe('pile dev', () => {
  const template = synth({ stage: 'dev' });

  it('crée un client Cognito public sans secret, en Authorization Code', () => {
    template.hasResourceProperties('AWS::Cognito::UserPoolClient', {
      GenerateSecret: false,
      AllowedOAuthFlows: ['code'],
      PreventUserExistenceErrors: 'ENABLED',
      CallbackURLs: Match.arrayWith(['http://localhost:8085/auth/callback', 'fianakams://auth/callback']),
    });
    template.hasResourceProperties('AWS::Cognito::UserPool', {
      AdminCreateUserConfig: { AllowAdminCreateUserOnly: true },
    });
  });

  it('définit les tables DynamoDB à la demande avec restauration à un instant donné', () => {
    const tables = template.findResources('AWS::DynamoDB::GlobalTable');
    expect(Object.keys(tables)).toHaveLength(TABLE_NAMES.length);
    template.allResourcesProperties('AWS::DynamoDB::GlobalTable', {
      BillingMode: 'PAY_PER_REQUEST',
      Replicas: Match.arrayWith([
        Match.objectLike({ PointInTimeRecoverySpecification: { PointInTimeRecoveryEnabled: true } }),
      ]),
    });
  });

  it('bloque tout accès public aux buckets et impose TLS', () => {
    template.allResourcesProperties('AWS::S3::Bucket', {
      PublicAccessBlockConfiguration: {
        BlockPublicAcls: true,
        BlockPublicPolicy: true,
        IgnorePublicAcls: true,
        RestrictPublicBuckets: true,
      },
    });
    const policies = Object.values(template.findResources('AWS::S3::BucketPolicy'));
    expect(policies.length).toBeGreaterThanOrEqual(2);
    for (const policy of policies) {
      expect(JSON.stringify(policy)).toContain('aws:SecureTransport');
    }
  });

  it('protège les routes par l’autoriseur JWT, sauf la santé', () => {
    template.resourceCountIs('AWS::ApiGatewayV2::Authorizer', 1);
    template.hasResourceProperties('AWS::ApiGatewayV2::Authorizer', { AuthorizerType: 'JWT' });
    template.hasResourceProperties('AWS::ApiGatewayV2::Route', {
      RouteKey: 'GET /v1/health',
      AuthorizationType: 'NONE',
    });
    for (const method of ['GET', 'POST', 'PATCH', 'DELETE']) {
      template.hasResourceProperties('AWS::ApiGatewayV2::Route', {
        RouteKey: `${method} /v1/{proxy+}`,
        AuthorizationType: 'JWT',
      });
    }
    template.hasResourceProperties('AWS::ApiGatewayV2::Stage', {
      DefaultRouteSettings: { ThrottlingRateLimit: 10, ThrottlingBurstLimit: 20 },
    });
  });

  it('déploie la Lambda en Node.js 22 arm64', () => {
    template.hasResourceProperties('AWS::Lambda::Function', {
      Runtime: 'nodejs22.x',
      Architectures: ['arm64'],
    });
  });

  it('n’accorde aucune permission IAM générique', () => {
    for (const policy of Object.values(template.findResources('AWS::IAM::Policy'))) {
      const statements = (
        policy as { Properties: { PolicyDocument: { Statement: Array<{ Action: unknown }> } } }
      ).Properties.PolicyDocument.Statement;
      for (const statement of statements) {
        expect([statement.Action].flat()).not.toContain('*');
      }
    }
  });

  it('sert le web via CloudFront avec contrôle d’accès d’origine et en-têtes de sécurité', () => {
    template.resourceCountIs('AWS::CloudFront::OriginAccessControl', 1);
    template.hasResourceProperties('AWS::CloudFront::Distribution', {
      DistributionConfig: Match.objectLike({
        DefaultRootObject: 'index.html',
        DefaultCacheBehavior: Match.objectLike({ ViewerProtocolPolicy: 'redirect-to-https' }),
      }),
    });
    template.resourceCountIs('AWS::CloudFront::Function', 1);
    template.resourceCountIs('AWS::CloudFront::ResponseHeadersPolicy', 1);
  });

  it('ne crée pas de budget sans paramètres explicites', () => {
    template.resourceCountIs('AWS::Budgets::Budget', 0);
  });
});

describe('pile prod', () => {
  const template = synth({
    stage: 'prod',
    webOrigin: 'https://app.exemple.invalid',
    budgetMonthlyUsd: '30',
    budgetEmail: 'alertes@exemple.invalid',
  });

  it('conserve et protège les données', () => {
    const tables = Object.values(template.findResources('AWS::DynamoDB::GlobalTable'));
    for (const table of tables) {
      expect(table).toMatchObject({ DeletionPolicy: 'Retain', UpdateReplacePolicy: 'Retain' });
      expect(JSON.stringify(table)).toContain('"DeletionProtectionEnabled":true');
    }
    template.hasResource('AWS::Cognito::UserPool', {
      DeletionPolicy: 'Retain',
      Properties: Match.objectLike({ DeletionProtection: 'ACTIVE' }),
    });
  });

  it('n’autorise que l’origine web configurée', () => {
    template.hasResourceProperties('AWS::ApiGatewayV2::Api', {
      CorsConfiguration: Match.objectLike({ AllowOrigins: ['https://app.exemple.invalid'] }),
    });
  });

  it('crée le budget demandé', () => {
    template.hasResourceProperties('AWS::Budgets::Budget', {
      Budget: Match.objectLike({ BudgetLimit: { Amount: 30, Unit: 'USD' } }),
    });
  });
});
