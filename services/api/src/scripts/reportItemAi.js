// Read-only database evaluation of genuinely stored local assessments and jobs.
import { writeFile } from 'node:fs/promises';
import { connectDatabase, disconnectDatabase } from '../config/database.js';
import { ListingModel } from '../modules/listing/listing.model.js';
import { ItemVisionJobModel } from '../modules/listing/itemVision.model.js';
import { assessmentSnapshot, localRouting } from '../modules/listing/itemAssessment.service.js';
const output = process.argv[process.argv.indexOf('--output') + 1];
if (!process.argv.includes('--output') || !output) throw new Error('Pass --output path/to/new-report.json');
try {
  await connectDatabase();
  const rows = await ListingModel.find({ listingType: 'physical', deletedAt: null, itemVerification: { $exists: true } }).limit(10000).lean();
  const reasons = {}, disagreements = [];
  const localTimes = [];
  const currentSnapshots = new Set();
  let images = 0, required = 0, current = 0, outdated = 0;
  for (const row of rows) {
    const snapshot = await assessmentSnapshot(row);
    const routing = localRouting(row, snapshot);
    if (!routing.localCurrent) { outdated++; continue; }
    current++;
    currentSnapshots.add(`${row.publicId}:${snapshot.key}`);
    const fields = row.itemVerification.extracted_fields ?? {};
    images += fields.images?.length ?? 0;
    if (Number.isFinite(fields.localInferenceMs)) localTimes.push(fields.localInferenceMs);
    if (routing.fallbackRequired) required++;
    for (const reason of routing.fallbackReasons) reasons[reason] = (reasons[reason] ?? 0) + 1;
    if (routing.fallbackReasons.includes('model_disagreement') && disagreements.length < 10) {
      disagreements.push({ listingId: row.publicId, assessedAt: fields.assessedAt,
        views: (fields.images ?? []).map(v => ({ imageIndex: v.imageIndex,
          yolo: (v.detections ?? []).map(d => ({ label: d.label, confidence: d.confidence, source: d.source })),
          cnn: v.attributeCnn?.object })) });
    }
  }
  const jobs = await ItemVisionJobModel.find({ routingPolicy: 'renthub-local-first-v1' })
    .select('listingId snapshot attempts providerDurationMs state fallbackReasons').lean();
  const times = jobs.map(j => j.providerDurationMs).filter(Number.isFinite);
  const mean = values => values.length ? values.reduce((a,b) => a+b,0) / values.length : null;
  const attempted = jobs.filter(j => j.attempts > 0).length;
  const currentAttempted = jobs.filter(j => j.attempts > 0 && currentSnapshots.has(`${j.listingId}:${j.snapshot}`));
  await writeFile(output, JSON.stringify({ generatedAt: new Date().toISOString(), currentAssessments: current,
    outdatedExcluded: outdated, locallyAssessedImages: images, fallbackEligibleAssessments: required,
    fallbackEligibilityProportion: current ? required / current : null, reasons,
    attemptedProviderCalls: jobs.reduce((n,j) => n + (j.attempts ?? 0), 0), distinctAttemptedFallbackJobs: attempted,
    currentAssessmentsWithProviderAttempt: currentAttempted.length,
    currentAssessmentProviderAttemptProportion: current ? currentAttempted.length / current : null,
    meanLocalInferenceMs: mean(localTimes), meanCompletedFallbackInferenceMs: mean(times), disagreements,
    limitations: ['Current local assessments and historical versioned fallback jobs are separate cohorts; their ratio is not an accuracy measure.',
      'No provider is called by this reporting script. Null times mean no measured samples.'] }, null, 2), { flag: 'wx' });
} finally { await disconnectDatabase(); }
