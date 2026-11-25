import { readFile, writeFile } from 'node:fs/promises';
import { env } from '../src/config/env.js';
import { emailClient } from '../src/integrations/emailClient.js';

const args = process.argv.slice(2);
const allowed = new Set(['--verify', '--send', '--recipient-file', '--report']);
let recipientFile, reportFile;
let verify = false, send = false;
for (let index = 0; index < args.length; index++) {
  const arg = args[index];
  if (!allowed.has(arg)) throw new Error('Use --verify, or --verify --send --recipient-file <private JSON> --report <new private JSON>.');
  if (arg === '--verify') verify = true;
  else if (arg === '--send') send = true;
  else {
    const value = args[++index];
    if (!value || value.startsWith('--')) throw new Error('A file path is required.');
    if (arg === '--recipient-file') recipientFile = value;
    else reportFile = value;
  }
}
if (send && (!verify || !recipientFile || !reportFile)) {
  throw new Error('Sending requires --verify, --recipient-file and a new --report path.');
}
const report = { checkedAt: new Date().toISOString(), mode: env.emailMode,
  configuration: 'not_checked', connection: 'not_checked', delivery: 'not_attempted', inbox: 'not_confirmed' };
let reserved = false;
try {
  // An existing report cannot be reused to resend after an uncertain outcome.
  if (reportFile) {
    await writeFile(reportFile, JSON.stringify(report, null, 2), { flag: 'wx', mode: 0o600 });
    reserved = true;
  }
  emailClient.assertConfigured({ passwordReset: false });
  report.configuration = 'ready';
  if (verify) report.connection = (await emailClient.verifyConnection()).status;
  if (send) {
    if (report.connection !== 'connected') throw new Error('SMTP verification is required before this delivery check.');
    const { email } = JSON.parse(await readFile(recipientFile, 'utf8'));
    report.delivery = 'uncertain';
    await writeFile(reportFile, JSON.stringify(report, null, 2));
    const result = await emailClient.sendDeliveryTest({ email });
    report.delivery = result?.accepted?.some(value => String(value).toLowerCase() === email.toLowerCase()) || result?.id
      ? 'provider_accepted' : result?.rejected?.length ? 'provider_rejected' : 'uncertain';
  }
} catch (error) {
  // Never print provider messages, recipient, host, tokens or credentials.
  report.problem = reserved || !reportFile
    ? error.code === 'EAUTH' ? 'authentication_failed'
      : ['EDNS', 'ECONNECTION', 'ETIMEDOUT', 'ECONNREFUSED', 'ESOCKET'].includes(error.code) ? 'connection_failed'
        : 'configuration_or_delivery_check_failed'
    : 'report_exists_or_cannot_be_created';
  process.exitCode = 1;
} finally {
  if (reserved) await writeFile(reportFile, JSON.stringify(report, null, 2));
  process.stdout.write(`${JSON.stringify(report)}\n`);
}
