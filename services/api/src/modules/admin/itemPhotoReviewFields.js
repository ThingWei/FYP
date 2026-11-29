// Only listing-photo evidence may cross this boundary. Do not relax the generic
// administrator sanitizer: identity OCR/extracted fields must remain private.
const object = value => value && typeof value === 'object' && !Array.isArray(value) ? value : {};
const boolean = value => typeof value === 'boolean';
const nullableBoolean = value => value === null || boolean(value);
const number = (min, max, integer = false) => value => typeof value === 'number' && Number.isFinite(value) &&
  value >= min && value <= max && (!integer || Number.isInteger(value));
const text = value => typeof value === 'string' && value.length <= 160 && !/[\x00-\x1f]/.test(value);
const pick = (value, rules) => Object.fromEntries(Object.entries(rules)
  .filter(([key, validate]) => validate(object(value)[key])).map(([key]) => [key, value[key]]));
const strings = value => Array.isArray(value) ? value.filter(text).slice(0, 100) : [];
const quality = value => pick(value, { isBlurry: boolean, isTooDark: boolean, isTooBright: boolean, hasUsableResolution: boolean });
const jpeg = value => typeof value === 'string' && value.length <= 600000 && value.startsWith('/9j/') && /^[A-Za-z0-9+/]*={0,2}$/.test(value);
const box = value => Array.isArray(value) && value.length === 4 && value.every(number(0, 1));
const predictions = value => Array.isArray(value) ? value.slice(0, 100).map(row => pick(row, { label: text, confidence: number(0, 1), state: text })) : [];
const attributeHeads = ['colour', 'shape', 'element'];
const attributeStates = new Set(['identified', 'not_identified', 'not_trained', 'foreground_unavailable', 'unavailable']);
const supportedAttributes = value => Object.fromEntries(attributeHeads
  .filter(head => Array.isArray(object(value)[head])).map(head => [head, strings(value[head])]));
function attribute(value) {
  const result = pick(value, { status: text, reason: text, modelVersion: text, inputCropJpeg: jpeg,
    cropBox: box, cropSource: text, foregroundStatus: text, gradCamStatus: text });
  if (value.object) result.object = pick(value.object, { label: text, confidence: number(0, 1), supported: boolean });
  if (value.attributeChecks) result.attributeChecks = pick(value.attributeChecks,
    Object.fromEntries(attributeHeads.map(head => [head, value => attributeStates.has(value)])));
  if (value.supportedAttributes) result.supportedAttributes = supportedAttributes(value.supportedAttributes);
  for (const name of ['colours', 'shapes', 'elements']) if (Array.isArray(value[name])) result[name] = predictions(value[name]);
  if (Array.isArray(value.gradCam)) result.gradCam = value.gradCam.slice(0, 2).map(row => pick(row, { head: text, label: text, imageJpeg: jpeg }));
  return result;
}
function decision(value) {
  const result = pick(value, { policyVersion: text, fallbackRequired: boolean, status: text, adminReviewRequired: boolean, authenticityVerified: boolean });
  for (const key of ['fallbackReasons', 'warnings']) if (Array.isArray(value[key])) result[key] = strings(value[key]);
  if (value.thresholds) result.thresholds = pick(value.thresholds, { yolo: number(0, 1), object: number(0, 1), attribute: number(0, 1), photoRisk: number(0, 1) });
  if (Array.isArray(value.views)) result.views = value.views.slice(0, 10).map(row => {
    const view = pick(row, { imageIndex: number(0, 9, true), status: text, agreement: text });
    if (['possible', 'needs_review', 'not_identified'].includes(object(row.itemSummary).status)) {
      view.itemSummary = { status: row.itemSummary.status };
      if (row.itemSummary.status === 'possible' && text(row.itemSummary.label)) view.itemSummary.label = row.itemSummary.label;
    }
    return view;
  });
  return result;
}
function evaluation(value) {
  const result = pick(value, { status: text, scope: text, samples: number(0, 10000000, true), accuracy: number(0, 1) });
  for (const key of ['object', 'colour', 'shape', 'element']) if (value[key]) result[key] = pick(value[key], {
    samples: number(0, 10000000, true), accuracy: number(0, 1), precision: number(0, 1), recall: number(0, 1), f1: number(0, 1) });
  return result;
}

function detection(value) {
  return pick(value, { label: text, confidence: number(0, 1), matchesCategory: boolean,
    rotationDegrees: number(-360, 360), source: text, version: text, modelVersion: text,
    boundingBox: box => Array.isArray(box) && box.length === 4 && box.every(number(0, 1)) });
}
function visibleDescription(value) {
  const data = object(value);
  const result = pick(data, { contract: text, source: text, modelVersion: text,
    status: state => ['ready', 'prepared', 'disabled', 'unavailable', 'not_assessed'].includes(state),
    reason: text, authenticityVerified: value => value === false,
    inferenceMs: number(0, 86400000), cropBox: box, cacheHit: boolean,
    confidenceMeaning: text });
  if (typeof data.summary === 'string' && data.summary.length <= 600 && !/[\x00-\x1f]/.test(data.summary)) result.summary = data.summary;
  for (const key of ['colours', 'shapes', 'elements']) if (Array.isArray(data[key])) result[key] = strings(data[key]).slice(0, 8);
  return result;
}
function image(value) {
  const result = pick(value, { imageIndex: number(0, 9, true), imageWidth: number(1, 100000, true),
    imageHeight: number(1, 100000, true), categoryMatched: nullableBoolean, objectEvidenceStatus: text,
    detectorUnavailable: boolean, riskClassifierUnavailable: boolean, imageRiskScore: number(0, 1), annotatedImageJpeg: jpeg });
  if (value.attributeCnn && typeof value.attributeCnn === 'object') result.attributeCnn = attribute(value.attributeCnn);
  if (value.visibleDescription && typeof value.visibleDescription === 'object') result.visibleDescription = visibleDescription(value.visibleDescription);
  if (value.quality && typeof value.quality === 'object') result.quality = quality(value.quality);
  if (Array.isArray(value.detections)) result.detections = value.detections.slice(0, 100).map(detection);
  if (value.photoContext && typeof value.photoContext === 'object') result.photoContext = pick(value.photoContext, {
    status: text, rotationEvidenceReviewRequired: boolean, depictedContentReviewRequired: boolean,
    listingRelevanceVerified: boolean, physicalItemVerified: boolean,
  });
  return result;
}

export function itemPhotoReviewFields(value) {
  const fields = object(value);
  const result = pick(fields, {
    categoryMatched: nullableBoolean, categoryMatchStatus: text, categorySupport: text,
    matchingViewCount: number(0, 10, true), submittedViewCount: number(0, 10, true),
    analysedViewCount: number(0, 10, true), unconfirmedViewCount: number(0, 10, true),
    photoContextReviewRequired: boolean, openVocabularyEvidenceUsed: boolean,
    syntheticRiskOnly: boolean, detailViewsVerified: boolean,
    expectedCategory: text, expectedSubcategory: text, expectedProductType: text,
    assessedAt: text, localInferenceMs: number(0, 86400000), modelSignature: text,
  });
  if (fields.localDecision && typeof fields.localDecision === 'object') result.localDecision = decision(fields.localDecision);
  if (fields.attributeModel && typeof fields.attributeModel === 'object') {
    result.attributeModel = pick(fields.attributeModel, { status: text, reason: text, modelVersion: text });
    if (Array.isArray(fields.attributeModel.supportedTypes)) result.attributeModel.supportedTypes = strings(fields.attributeModel.supportedTypes);
    if (fields.attributeModel.supportedAttributes) result.attributeModel.supportedAttributes = supportedAttributes(fields.attributeModel.supportedAttributes);
    if (fields.attributeModel.evaluation) result.attributeModel.evaluation = evaluation(fields.attributeModel.evaluation);
  }
  if (Array.isArray(fields.images)) result.images = fields.images.slice(0, 10)
    .filter(value => value && typeof value === 'object' && !Array.isArray(value)).map(image);
  if (fields.models && typeof fields.models === 'object') {
    result.models = pick(fields.models, { detectorAvailable: boolean, riskClassifierAvailable: boolean,
      detectorSource: text, detectorVersion: text, riskClassifierVersion: text });
    if (Array.isArray(fields.models.riskTrainingSource)) result.models.riskTrainingSource = strings(fields.models.riskTrainingSource);
    if (Array.isArray(fields.models.detectors)) result.models.detectors = fields.models.detectors.slice(0, 10)
      .map(value => pick(value, { source: text, version: text, labelScope: text }));
    if (fields.models.visibleDescription) result.models.visibleDescription = visibleDescription(fields.models.visibleDescription);
  }
  if (fields.categoryCoverage && typeof fields.categoryCoverage === 'object') {
    result.categoryCoverage = pick(fields.categoryCoverage, { status: text, evaluationStatus: text,
      allProductsCovered: boolean, specificCategoryVerified: boolean, openVocabularyOnly: boolean });
    if (Array.isArray(fields.categoryCoverage.matchingLabels)) result.categoryCoverage.matchingLabels = strings(fields.categoryCoverage.matchingLabels);
  }
  return result;
}
